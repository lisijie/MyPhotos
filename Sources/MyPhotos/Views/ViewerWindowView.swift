import AVKit
import AppKit
import SwiftUI
import MyPhotosCore

struct ViewerWindowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showFilmstrip = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let item = model.viewerItem {
                ViewerStage(item: item)
                    .padding(.top, 50)
                    .padding(.bottom, showFilmstrip ? 78 : 14)
                    .padding(.trailing, model.viewerInfoVisible ? 312 : 0)

                VStack(spacing: 0) {
                    viewerTopBar(item: item)
                    Spacer()
                }
                .zIndex(3)

                if showFilmstrip, let session = model.viewer, session.items.count > 1 {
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
                            Color.clear.frame(height: 50)
                            ViewerInfoPanel(item: item)
                        }
                        .frame(width: 312)
                        .background(Color.black.opacity(0.78))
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
        .frame(minWidth: 860, minHeight: 600)
        .background(Color.black)
        .preferredColorScheme(.dark)
        .background(
            KeyDownMonitor { event in
                if event.modifierFlags.contains(.command) { return false }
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
                    return false
                }
            }
            .frame(width: 0, height: 0)
        )
        .onExitCommand { close() }
        .onAppear {
            guard model.viewer == nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if model.viewer == nil { dismiss() }
            }
        }
        .onDisappear {
            if model.viewer != nil {
                model.closeViewer()
            }
        }
    }

    private func close() {
        model.closeViewer()
        dismiss()
    }

    private func viewerTopBar(item: PhotoItem) -> some View {
        HStack(spacing: 12) {
            Spacer().frame(width: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.baseName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 7) {
                    Text(DisplayFormat.fullDate(item.time))
                    if let location = item.locationText {
                        Text("·")
                        Text(location)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()

            viewerToolButton(
                icon: model.isFavorite(item) ? "heart.fill" : "heart",
                help: model.isFavorite(item) ? "取消收藏" : "收藏",
                tint: model.isFavorite(item) ? Color(hex: 0xFF5A7A) : .white
            ) {
                model.toggleViewerFavorite()
            }
            viewerToolButton(icon: "info.circle", help: "信息 (I)", active: model.viewerInfoVisible) {
                model.viewerInfoVisible.toggle()
            }
            viewerToolButton(icon: "arrow.down.to.line", help: "导出") {
                model.exportSelected()
            }
            viewerToolButton(icon: showFilmstrip ? "rectangle.bottomthird.inset.filled" : "rectangle",
                             help: "胶片带", active: showFilmstrip) {
                showFilmstrip.toggle()
            }
            viewerToolButton(icon: "arrow.up.left.and.arrow.down.right", help: "全屏") {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
            viewerToolButton(icon: "xmark", help: "关闭 (Esc)") {
                close()
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 26)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.78), .black.opacity(0.35), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func viewerToolButton(icon: String, help: String, tint: Color = .white,
                                  active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(
                    Circle().fill(active ? .white.opacity(0.18) : .white.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .help(help)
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

struct ViewerPhotoView: View {
    let item: PhotoItem
    @Environment(AppModel.self) private var model
    @State private var image: NSImage?
    @State private var isLoading = true
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragOffset: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(scale)
                        .offset(x: offset.width + dragOffset.width,
                                y: offset.height + dragOffset.height)
                        .contentShape(Rectangle())
                        .gesture(magnification)
                        .simultaneousGesture(dragGesture(size: proxy.size))
                        .onTapGesture(count: 2) {
                            withAnimation(.easeOut(duration: 0.22)) {
                                if scale > 1.01 {
                                    scale = 1
                                    lastScale = 1
                                    offset = .zero
                                } else {
                                    scale = 2.4
                                    lastScale = 2.4
                                }
                            }
                        }
                } else {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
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
        }
        .task(id: item.stableKey) {
            await load()
        }
    }

    private var magnification: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(5, max(0.8, lastScale * value.magnification))
            }
            .onEnded { _ in
                if scale <= 1 {
                    withAnimation(.easeOut(duration: 0.18)) {
                        scale = 1
                        offset = .zero
                    }
                }
                lastScale = max(1, scale)
            }
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1.01 else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
                guard scale > 1.01 else {
                    dragOffset = .zero
                    return
                }
                var next = CGSize(width: offset.width + value.translation.width,
                                  height: offset.height + value.translation.height)
                let maxX = size.width * (scale - 1) / 2
                let maxY = size.height * (scale - 1) / 2
                next.width = min(maxX, max(-maxX, next.width))
                next.height = min(maxY, max(-maxY, next.height))
                offset = next
                dragOffset = .zero
            }
    }

    private func load() async {
        guard let store = model.store else { return }
        if model.isDemo {
            image = await store.image(for: item, size: .large)
            isLoading = false
            return
        }
        let quick = await store.image(for: item, size: .large)
        if image == nil {
            image = quick
        }
        isLoading = true
        if let original = await store.originalImage(for: item) {
            image = original
        }
        isLoading = false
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
                LinearGradient(colors: [.clear, .black.opacity(0.65), .black.opacity(0.9)],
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
