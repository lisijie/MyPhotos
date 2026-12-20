import AVKit
import AppKit
import Observation
import SwiftUI
import MyPhotosCore

struct ViewerWindowView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            AppTheme.darkCanvas.ignoresSafeArea()

            if let item = model.viewerItem {
                ViewerStage(item: item)
                    .padding(.top, 12)
                    .padding(.bottom, model.viewerFilmstripVisible ? 78 : 14)
                    .padding(.trailing, model.viewerInfoVisible ? 312 : 0)

                if model.viewerFilmstripVisible, let session = model.viewer, session.items.count > 1 {
                    VStack {
                        Spacer()
                        ViewerFilmstrip(session: session)
                    }
                    .padding(.trailing, model.viewerInfoVisible ? 312 : 0)
                    .zIndex(2)
                }

                if model.viewerInfoVisible {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        VStack(spacing: 0) {
                            ViewerInfoPanel(item: item)
                        }
                        .frame(width: 312)
                        .background(AppTheme.darkCanvas.opacity(0.96))
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(2)
                }

                if model.viewer?.items.count ?? 0 > 1 {
                    HStack {
                        viewerArrow(systemImage: "chevron.left", disabled: (model.viewer?.index ?? 0) <= 0) {
                            model.viewerPrevious()
                        }
                        Spacer()
                        viewerArrow(systemImage: "chevron.right",
                                    disabled: (model.viewer?.index ?? 0) + 1 >= (model.viewer?.items.count ?? 0)) {
                            model.viewerNext()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.trailing, model.viewerInfoVisible ? 312 : 0)
                    .zIndex(2)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo")
                        .font(.system(size: 34, weight: .thin))
                        .foregroundStyle(.secondary)
                    Text("没有可显示的照片")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                    Button("关闭") { close() }
                        .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.darkCanvas)
        .environment(\.colorScheme, .dark)
        .background(
            KeyDownMonitor { event in
                if event.modifierFlags.contains(.command) { return false }
                if event.keyCode == 117,
                   event.modifierFlags.intersection([.option, .control, .shift]).isEmpty {
                    model.requestDeleteSelection()
                    return true
                }
                switch event.keyCode {
                case 123:
                    model.viewerPrevious()
                    return true
                case 124:
                    model.viewerNext()
                    return true
                case 53:
                    close()
                    return true
                default:
                    let characters = event.charactersIgnoringModifiers?.lowercased()
                    if characters == "i" {
                        model.viewerInfoVisible.toggle()
                        return true
                    }
                    if characters == "f" {
                        model.toggleViewerFavorite()
                        return true
                    }
                    if characters == "p" {
                        model.toggleSlideshow()
                        return true
                    }
                    return false
                }
            }
            .frame(width: 0, height: 0)
        )
        .onExitCommand { close() }
        .onDisappear {
            NSCursor.arrow.set()
            if model.viewer != nil {
                model.closeViewer()
            }
        }
    }

    private func close() {
        model.closeViewer()
    }

    private func viewerArrow(systemImage: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(disabled ? 0.2 : 0.9))
                .frame(width: 40, height: 40)
                .background(Circle().fill(.black.opacity(0.34)))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0 : 1)
    }
}

// MARK: - Stage

struct ViewerStage: View {
    let item: PhotoItem
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if item.isVideo {
                if model.isDemo {
                    DemoVideoView(item: item)
                } else {
                    SynologyVideoView(item: item)
                }
            } else {
                ViewerPhotoView(item: item)
            }
        }
        .id(item.stableKey)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Reference-backed zoom state so a burst of scroll events always reads the
/// latest scale and offset instead of a value captured at the last render.
@Observable
private final class ViewerZoom {
    var scale: CGFloat = 1
    var lastScale: CGFloat = 1
    var offset: CGSize = .zero
    var dragOffset: CGSize = .zero
    var isDragging = false

    func reset() {
        scale = 1
        lastScale = 1
        offset = .zero
        dragOffset = .zero
        isDragging = false
    }
}

/// AppKit-backed image view so HDR originals keep their extended range.
/// SwiftUI's `Image(nsImage:)` still tone-maps NSImage-backed HDR content even
/// with `.allowedDynamicRange(.high)`, which made the viewer flash bright (HDR
/// thumbnail) and then turn dark (SDR original).
private struct HDRPhotoView: NSViewRepresentable {
    let image: NSImage

    func makeNSView(context: Context) -> PassthroughImageView {
        let view = PassthroughImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.imageAlignment = .alignCenter
        view.imageFrameStyle = .none
        view.animates = false
        view.isEditable = false
        view.focusRingType = .none
        view.preferredImageDynamicRange = .high
        return view
    }

    func updateNSView(_ nsView: PassthroughImageView, context: Context) {
        nsView.image = image
        nsView.preferredImageDynamicRange = .high
    }

    /// Let SwiftUI keep the zoom/pan/double-click gestures instead of the
    /// NSImageView swallowing mouse events.
    final class PassthroughImageView: NSImageView {
        override var intrinsicContentSize: NSSize {
            NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

struct ViewerPhotoView: View {
    let item: PhotoItem
    @Environment(AppModel.self) private var model
    @State private var image: NSImage?
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var zoom = ViewerZoom()

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    HDRPhotoView(image: image)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(zoom.scale)
                        .offset(x: zoom.offset.width + zoom.dragOffset.width,
                                y: zoom.offset.height + zoom.dragOffset.height)
                        .contentShape(Rectangle())
                        .gesture(magnification)
                        .simultaneousGesture(dragGesture(size: proxy.size))
                        .onTapGesture(count: 2) {
                            withAnimation(.easeOut(duration: 0.22)) {
                                if zoom.scale > 1.01 {
                                    zoom.reset()
                                } else {
                                    zoom.scale = 2.4
                                    zoom.lastScale = 2.4
                                }
                            }
                        }
                } else if isLoading {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                        Text("正在连接 NAS…")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 28, weight: .thin))
                        Text("照片加载失败")
                            .font(.system(size: 14, weight: .medium))
                        Text("NAS 可能暂时不可达或网络已断开。")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.65))
                        Button("重试") {
                            model.retryImages()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .foregroundStyle(.white.opacity(0.9))
                }

                if isLoading && image != nil {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                        .padding(8)
                        .background(.black.opacity(0.5), in: Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(18)
                }
            }
            .background(
                ViewerScrollWheelMonitor(isDragging: { zoom.isDragging }) { delta, isPrecise, anchor in
                    zoomWithScrollWheel(delta: delta, isPrecise: isPrecise, anchor: anchor, viewSize: proxy.size)
                }
            )
        }
        .task(id: "\(item.stableKey)-\(model.imageRetryToken)") {
            await load()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if loadFailed, !isLoading {
                model.retryImages()
            }
        }
    }

    private var magnification: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                zoom.scale = min(5, max(0.8, zoom.lastScale * value.magnification))
            }
            .onEnded { _ in
                if zoom.scale <= 1 {
                    withAnimation(.easeOut(duration: 0.18)) {
                        zoom.scale = 1
                        zoom.offset = .zero
                    }
                }
                zoom.lastScale = max(1, zoom.scale)
            }
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                zoom.isDragging = true
                NSCursor.closedHand.set()
                zoom.dragOffset = value.translation
            }
            .onEnded { value in
                zoom.isDragging = false
                NSCursor.openHand.set()
                guard zoom.scale > 1.01 else {
                    // At fit scale the photo can be tugged around, then it
                    // springs back to the center.
                    zoom.offset = .zero
                    withAnimation(.easeOut(duration: 0.2)) {
                        zoom.dragOffset = .zero
                    }
                    return
                }
                var next = CGSize(width: zoom.offset.width + value.translation.width,
                                  height: zoom.offset.height + value.translation.height)
                let maxX = size.width * (zoom.scale - 1) / 2
                let maxY = size.height * (zoom.scale - 1) / 2
                next.width = min(maxX, max(-maxX, next.width))
                next.height = min(maxY, max(-maxY, next.height))
                zoom.offset = next
                zoom.dragOffset = .zero
            }
    }

    /// Zooms with the mouse wheel (or a two-finger scroll) around the pointer,
    /// keeping the content under the cursor in place. `anchor` is the pointer
    /// position relative to the view's center, in SwiftUI's top-left origin.
    private func zoomWithScrollWheel(delta: CGFloat, isPrecise: Bool, anchor: CGPoint, viewSize: CGSize) {
        guard image != nil else { return }
        // Mouse wheels report whole notches; trackpads report fine-grained
        // point deltas, so they need a much smaller per-event step.
        let step = isPrecise ? Double(delta) * 0.008 : Double(delta) * 0.12
        let target = min(5, max(1, zoom.scale * CGFloat(exp(step))))
        guard abs(target - zoom.scale) > 0.0005 else { return }

        let ratio = target / zoom.scale
        var next = CGSize(width: anchor.x - (anchor.x - zoom.offset.width) * ratio,
                          height: anchor.y - (anchor.y - zoom.offset.height) * ratio)
        let maxX = viewSize.width * (target - 1) / 2
        let maxY = viewSize.height * (target - 1) / 2
        next.width = min(maxX, max(-maxX, next.width))
        next.height = min(maxY, max(-maxY, next.height))

        zoom.scale = target
        zoom.lastScale = target
        zoom.offset = target <= 1.001 ? .zero : next
    }

    private func load() async {
        image = nil
        loadFailed = false
        isLoading = true
        guard let store = model.store else {
            isLoading = false
            loadFailed = true
            return
        }
        if model.isDemo {
            image = await store.image(for: item, size: .large)
            isLoading = false
            loadFailed = image == nil
            return
        }
        let force = model.imageRetryToken > 0
        let quick = await store.image(for: item, size: .large, forceRetry: force)
        if image == nil {
            image = quick
        }
        if let original = await store.originalImage(for: item) {
            image = original
        }
        guard !Task.isCancelled else { return }
        isLoading = false
        loadFailed = image == nil
    }
}

// MARK: - Video

struct SynologyVideoView: View {
    let item: PhotoItem
    @Environment(AppModel.self) private var model
    @State private var player: AVPlayer?
    @State private var errorMessage: String?
    @State private var poster: NSImage?
    @State private var isPreparing = true
    @State private var statusMessage = "正在准备视频…"
    @State private var localFile: URL?

    var body: some View {
        ZStack {
            Color.black
            if let player {
                AVPlayerSurface(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let poster {
                Image(nsImage: poster)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }

            if let errorMessage {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 26, weight: .thin))
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    Button("下载原片到…") {
                        model.exportSelected()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(22)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
            } else if isPreparing {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large)
                    Text(statusMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(20)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .task(id: item.stableKey) {
            await prepareVideo()
        }
        .onDisappear {
            player?.pause()
            if let localFile {
                try? FileManager.default.removeItem(at: localFile)
            }
        }
    }

    private func prepareVideo() async {
        player?.pause()
        player = nil
        errorMessage = nil
        isPreparing = true
        statusMessage = "正在准备视频…"
        poster = await model.store?.image(for: item, size: .large)

        guard let service = model.service else {
            errorMessage = "尚未连接 NAS。"
            isPreparing = false
            return
        }

        if let url = try? await service.videoURL(for: item) {
            let asset = AVURLAsset(url: url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": "MyPhotos/1.0 (macOS)"]
            ])
            let playerItem = AVPlayerItem(asset: asset)
            let newPlayer = AVPlayer(playerItem: playerItem)
            player = newPlayer
            newPlayer.play()

            for _ in 0..<40 {
                if playerItem.status == .readyToPlay {
                    isPreparing = false
                    return
                }
                if playerItem.status == .failed { break }
                try? await Task.sleep(nanoseconds: 500_000_000)
                if Task.isCancelled { return }
            }
            newPlayer.pause()
            player = nil
        }

        statusMessage = "正在下载视频…"
        do {
            let data = try await service.originalData(for: item)
            let ext = item.fileExtension.isEmpty ? "mov" : item.fileExtension
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("MyPhotos-\(item.id)-\(UUID().uuidString).\(ext)")
            try data.write(to: file, options: .atomic)
            localFile = file
            let newPlayer = AVPlayer(url: file)
            player = newPlayer
            newPlayer.play()
            isPreparing = false
        } catch {
            errorMessage = "无法播放此视频：\(error.localizedDescription)"
            isPreparing = false
        }
    }
}

struct DemoVideoView: View {
    let item: PhotoItem
    @Environment(AppModel.self) private var model
    @State private var playing = true
    @State private var elapsed: Double = 0
    @State private var poster: NSImage?

    private var duration: Double {
        max(1, item.duration ?? 12)
    }

    private var progress: Double {
        min(1, elapsed / duration)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                Group {
                    if let poster {
                        Image(nsImage: poster)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        PhotoPlaceholder(seed: item.id)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(1 + 0.10 * progress)
                .offset(x: -progress * proxy.size.width * 0.025)
                .clipped()
                .overlay(Color.black.opacity(0.10))

                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)

                VStack {
                    HStack {
                        Label("演示视频", systemImage: "video.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.45), in: Capsule())
                        Spacer()
                        Text(DisplayFormat.duration(duration) ?? "0:00")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.45), in: Capsule())
                    }
                    .foregroundStyle(.white)
                    .padding(18)

                    Spacer()

                    Button {
                        playing.toggle()
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 58, height: 58)
                            .background(.black.opacity(0.35), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .opacity(playing ? 0.35 : 1)

                    Spacer()

                    HStack(spacing: 10) {
                        Text(DisplayFormat.duration(elapsed) ?? "0:00")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                        GeometryReader { bar in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.22))
                                Capsule().fill(.white.opacity(0.85))
                                    .frame(width: max(0, bar.size.width * progress))
                            }
                        }
                        .frame(height: 3)
                        Text(DisplayFormat.duration(duration) ?? "0:00")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 26)
                }
            }
        }
        .task(id: item.stableKey) {
            poster = await model.store?.image(for: item, size: .large)
        }
        .onReceive(Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()) { _ in
            guard playing else { return }
            elapsed += 0.1
            if elapsed >= duration {
                elapsed = duration
                playing = false
            }
        }
    }
}

// MARK: - Filmstrip and info

struct ViewerFilmstrip: View {
    let session: ViewerSession
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 5) {
                    ForEach(session.items) { item in
                        Button {
                            model.showViewerItem(item)
                        } label: {
                            RemoteThumbnail(item: item, size: .small, contentMode: .fill)
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(item.stableKey == session.current?.stableKey
                                                      ? Color.white
                                                      : Color.white.opacity(0.12),
                                                      lineWidth: item.stableKey == session.current?.stableKey ? 2 : 0.5)
                                )
                                .opacity(item.stableKey == session.current?.stableKey ? 1 : 0.65)
                        }
                        .buttonStyle(.plain)
                        .id(item.stableKey)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
            }
            .scrollIndicators(.hidden)
            .background(
                LinearGradient(colors: [.clear,
                                        AppTheme.darkCanvas.opacity(0.72),
                                        AppTheme.darkCanvas],
                               startPoint: .top, endPoint: .bottom)
            )
            .onAppear {
                scroll(proxy: proxy)
            }
            .onChange(of: session.index) { _, _ in
                scroll(proxy: proxy)
            }
        }
        .frame(height: 66)
    }

    private func scroll(proxy: ScrollViewProxy) {
        guard let current = session.current else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo(current.stableKey, anchor: .center)
        }
    }
}

struct ViewerInfoPanel: View {
    let item: PhotoItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(item.baseName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                HStack(spacing: 6) {
                    Image(systemName: item.isVideo ? "video" : (item.isLivePhoto ? "livephoto" : "photo"))
                    Text(item.isVideo ? "视频" : (item.isLivePhoto ? "实况照片" : "照片"))
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
                Divider().overlay(.white.opacity(0.12))
                MetadataContent(item: item, dark: true)
            }
            .padding(18)
        }
        .scrollIndicators(.automatic)
    }
}

// MARK: - Key monitor

struct KeyDownMonitor: NSViewRepresentable {
    let handler: (NSEvent) -> Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.view = view
        context.coordinator.handler = handler
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.handler = handler
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        weak var view: NSView?
        var handler: (NSEvent) -> Bool = { _ in false }
        private var monitor: Any?

        func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let view = self.view, !view.isHiddenOrHasHiddenAncestor,
                      event.window === view.window else {
                    return event
                }
                return self.handler(event) ? nil : event
            }
        }

        func remove() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}


// MARK: - Scroll wheel monitor

/// SwiftUI has no scroll-wheel gesture, so the viewer's image zoom is driven by
/// a local AppKit event monitor. The monitor only consumes events whose pointer
/// is inside this view, which keeps the filmstrip and info panel scrollable.
struct ViewerScrollWheelMonitor: NSViewRepresentable {
    let isDragging: () -> Bool
    let handler: (_ delta: CGFloat, _ isPrecise: Bool, _ anchor: CGPoint) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = PassthroughView(frame: .zero)
        view.isDragging = isDragging
        context.coordinator.view = view
        context.coordinator.handler = handler
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? PassthroughView)?.isDragging = isDragging
        context.coordinator.handler = handler
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Transparent to mouse clicks so tap and drag gestures still reach the
    /// SwiftUI image beneath it. Cursor changes are driven by mouse events.
    private final class PassthroughView: NSView {
        var isDragging: () -> Bool = { false }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.acceptsMouseMovedEvents = true
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class Coordinator {
        weak var view: NSView?
        var handler: (CGFloat, Bool, CGPoint) -> Void = { _, _, _ in }
        private var scrollMonitor: Any?
        private var mouseMonitor: Any?
        private var wasInside = false

        func install() {
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.handle(event) else { return event }
                return nil
            }
            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                self?.handleMouse(event)
                return event
            }
        }

        func remove() {
            if let scrollMonitor {
                NSEvent.removeMonitor(scrollMonitor)
                self.scrollMonitor = nil
            }
            if let mouseMonitor {
                NSEvent.removeMonitor(mouseMonitor)
                self.mouseMonitor = nil
            }
        }

        /// Keeps the closed hand visible for the whole drag and restores the
        /// open hand (or arrow) when the button is released.
        private func handleMouse(_ event: NSEvent) {
            guard let view = view as? PassthroughView, let window = view.window,
                  event.window === window,
                  !view.isHiddenOrHasHiddenAncestor else { return }
            let point = view.convert(event.locationInWindow, from: nil)
            let inside = view.bounds.contains(point)
            switch event.type {
            case .mouseMoved:
                if inside {
                    if !view.isDragging() { NSCursor.openHand.set() }
                } else if wasInside {
                    NSCursor.arrow.set()
                }
                wasInside = inside
            case .leftMouseDragged:
                if inside || view.isDragging() { NSCursor.closedHand.set() }
            case .leftMouseUp:
                (inside ? NSCursor.openHand : NSCursor.arrow).set()
                wasInside = inside
            default:
                break
            }
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let view, let window = view.window,
                  event.window === window,
                  !view.isHiddenOrHasHiddenAncestor,
                  event.momentumPhase.isEmpty,
                  event.scrollingDeltaY != 0 else {
                return false
            }
            let point = view.convert(event.locationInWindow, from: nil)
            guard view.bounds.contains(point) else { return false }

            // Flip AppKit's bottom-left origin to SwiftUI's top-left origin.
            let anchor = CGPoint(x: point.x - view.bounds.midX,
                                 y: view.bounds.midY - point.y)
            handler(event.scrollingDeltaY, event.hasPreciseScrollingDeltas, anchor)
            return true
        }
    }
}

// MARK: - AppKit video surface

/// AVKit's SwiftUI `VideoPlayer` intermittently crashes during Swift runtime
/// metadata initialization on this toolchain. Host AVPlayerView directly from
/// AppKit instead.
private struct AVPlayerSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = false
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}
