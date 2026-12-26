import AppKit
import QuartzCore
import SwiftUI
import MyPhotosCore

struct LibraryGridView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    @State private var scrollPager = GridScrollPager()
    @State private var lastVisibleItemKey: String?

    private let gridPadding: CGFloat = 18

    private var cellSize: CGFloat {
        104 + CGFloat(model.zoom) * 260
    }

    private var spacing: CGFloat {
        3 + CGFloat(model.zoom) * 4
    }

    var body: some View {
        GeometryReader { proxy in
            let available = max(200, proxy.size.width - gridPadding * 2)
            let count = max(2, Int((available + spacing) / (cellSize + spacing)))
            let grid = Array(repeating: GridItem(.flexible(minimum: 60), spacing: spacing), count: count)
            let columnWidth = max(60, (available - spacing * CGFloat(count - 1)) / CGFloat(count))
            let folderColumnCount = max(1, min(4, Int((available + 10) / 250)))
            let folderColumns = Array(
                repeating: GridItem(.flexible(minimum: 110), spacing: 10, alignment: .leading),
                count: folderColumnCount
            )

            ZStack(alignment: .bottom) {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        Group {
                            if model.isLoading && model.items.isEmpty {
                                skeletonGrid(columns: grid, cellWidth: columnWidth)
                            } else if model.items.isEmpty && model.currentFolderChildren.isEmpty {
                                emptyState
                            } else {
                                contentGrid(columns: grid, folderColumns: folderColumns,
                                            cellWidth: columnWidth)
                            }
                        }
                        .padding(.top, 1)
                        .background(GridScrollViewReader(pager: scrollPager) {
                            noteUserScroll()
                        })
                    }
                    .scrollIndicators(.automatic)
                    .onChange(of: model.selectionID) { _, _ in
                        scrollProxy.scrollTo("top", anchor: .top)
                    }
                    .onChange(of: model.currentScope) { _, _ in
                        lastVisibleItemKey = nil
                    }
                    .onChange(of: model.groupMode) { _, _ in
                        scrollProxy.scrollTo("top", anchor: .top)
                    }
                    .background(
                        KeyDownMonitor { event in
                            handleGridKey(event, columns: count, scrollProxy: scrollProxy)
                        }
                    )
                }
            }
            .background(AppTheme.contentBackground(for: colorScheme))
            .animation(.easeOut(duration: 0.18), value: model.zoom)
        }
    }

    private func handleGridKey(_ event: NSEvent, columns: Int,
                               scrollProxy: ScrollViewProxy) -> Bool {
        guard !model.isViewerOpen, !model.showPeopleGallery,
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              !isTextOrSidebarResponder(event.window?.firstResponder)
        else { return false }

        // Forward Delete (the full-size keyboard's Del key, or Fn-Delete on
        // compact keyboards). It uses the same confirmation flow as ⌘⌫.
        if event.keyCode == 117 {
            guard !model.selection.isEmpty else { return false }
            model.requestDeleteSelection()
            return true
        }

        switch event.keyCode {
        case 116:                                  // page up
            noteUserScroll()
            scrollPager.page(up: true)
            return true
        case 121:                                  // page down
            noteUserScroll()
            scrollPager.page(up: false)
            return true
        default:
            break
        }

        let offset: Int
        switch event.keyCode {
        case 123: offset = -1                      // left
        case 124: offset = 1                       // right
        case 126: offset = -max(1, columns)        // up
        case 125: offset = max(1, columns)         // down
        default: return false
        }

        let ordered = model.sections.flatMap(\.items)
        guard !ordered.isEmpty else { return false }

        let currentIndex = ordered.firstIndex(where: { $0.stableKey == model.lastSelectedKey })
            ?? ordered.firstIndex(where: { model.selection.contains($0.stableKey) })
        let targetIndex: Int
        if let currentIndex {
            targetIndex = min(max(0, currentIndex + offset), ordered.count - 1)
        } else {
            targetIndex = 0
        }
        guard targetIndex != currentIndex || model.selection.count != 1 else { return true }

        let item = ordered[targetIndex]
        noteUserScroll()
        model.selectOnly(item)
        DispatchQueue.main.async {
            scrollProxy.scrollTo(item.stableKey, anchor: .center)
        }
        return true
    }

    /// A wheel, trackpad, or keyboard scroll resumes automatic bottom loading
    /// after a delete. If the last loaded cell is already visible (deleting can
    /// bring it in without a scroll), ask for the next page right away instead
    /// of waiting for another onAppear that may never come.
    private func noteUserScroll() {
        model.noteListUserScroll()
        if lastVisibleItemKey == model.items.last?.stableKey,
           model.hasMore, !model.isLoadingMore, !model.isLoading {
            Task { await model.loadMoreAfterLastCellAppeared() }
        }
    }

    private func isTextOrSidebarResponder(_ responder: NSResponder?) -> Bool {
        guard let responder else { return false }
        if responder is NSTextView || responder is NSTextField { return true }
        if responder is NSTableView || responder is NSOutlineView { return true }
        return responder is NSControl
    }

    private func contentGrid(columns: [GridItem], folderColumns: [GridItem],
                             cellWidth: CGFloat) -> some View {
        let folders = model.currentFolderChildren
        return LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
            Color.clear.frame(height: 0).id("top")
            if !folders.isEmpty {
                folderSection(folders, columns: folderColumns)
            }
            ForEach(model.sections) { section in
                Section {
                    LazyVGrid(columns: columns, spacing: spacing) {
                        ForEach(section.items) { item in
                            PhotoCell(item: item, side: cellWidth)
                                .id(item.stableKey)
                                .onAppear {
                                    if item.stableKey == model.items.last?.stableKey {
                                        lastVisibleItemKey = item.stableKey
                                        Task { await model.loadMoreAfterLastCellAppeared() }
                                    }
                                }
                                .onDisappear {
                                    if lastVisibleItemKey == item.stableKey {
                                        lastVisibleItemKey = nil
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, gridPadding)
                    .padding(.top, 2)
                    .padding(.bottom, 20)
                } header: {
                    GridSectionHeader(section: section)
                }
            }

            if model.items.isEmpty && !folders.isEmpty {
                Text("这个文件夹里没有照片")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else if model.isLoadingMore {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在载入更多…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 24)
            } else if !model.hasMore && model.items.count > 80 {
                Text("已显示全部 \(model.items.count) 项")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 22)
            }
        }
    }

    /// Non-recursive folder browsing: show only the current directory's
    /// immediate children above its own photos. Opening a child replaces this
    /// view with that child's own subfolders and photos.
    private func folderSection(_ folders: [PhotoFolder], columns: [GridItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("子文件夹")
                    .font(.system(size: 14, weight: .semibold))
                Text("\(folders.count)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 9) {
                ForEach(folders, id: \.id) { folder in
                    FolderContentsTile(folder: folder)
                }
            }
        }
        .padding(.horizontal, gridPadding)
        .padding(.top, 14)
        .padding(.bottom, 18)
    }

    private func skeletonGrid(columns: [GridItem], cellWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ShimmerPlaceholder(cornerRadius: 4)
                .frame(width: 150, height: 22)
                .padding(.horizontal, gridPadding)
                .padding(.top, 18)
                .padding(.bottom, 12)
            LazyVGrid(columns: columns, spacing: spacing) {
                ForEach(0..<24, id: \.self) { index in
                    ShimmerPlaceholder()
                        .frame(height: cellWidth)
                        .opacity(index < 16 ? 1 : 0.6)
                }
            }
            .padding(.horizontal, gridPadding)
        }
        .task {
            while model.isLoading && model.items.isEmpty {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if let error = model.errorMessage {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 40, weight: .thin))
                    .foregroundStyle(.secondary)
                Text("无法载入照片")
                    .font(.system(size: 16, weight: .semibold))
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                Button("重试") {
                    Task { await model.loadPage(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, minHeight: 420)
            .padding(40)
        } else {
            EmptyStateView(
                icon: emptyIcon,
                title: emptyTitle,
                subtitle: emptySubtitle
            )
            .frame(minHeight: 420)
        }
    }

    private var emptyIcon: String {
        switch model.selectionID {
        case .favorites: return "heart"
        case .recentlyAdded: return "clock"
        case .media(.video): return "video"
        case .media(.live): return "livephoto"
        default: return "photo.on.rectangle.angled"
        }
    }

    private var emptyTitle: String {
        switch model.selectionID {
        case .favorites: return "还没有收藏的照片"
        case .recentlyAdded: return "最近没有新照片"
        case .media(.video): return "没有视频"
        case .media(.live): return "没有实况照片"
        case .folder: return "这个文件夹是空的"
        default: return "共享空间中还没有照片"
        }
    }

    private var emptySubtitle: String? {
        switch model.selectionID {
        case .favorites: return "在照片上点击心形按钮即可收藏。"
        default: return nil
        }
    }
}

@MainActor
private final class GridScrollPager {
    weak var scrollView: NSScrollView?

    func page(up: Bool) {
        guard let scrollView else { return }
        let clip = scrollView.contentView
        let pageHeight = max(1, clip.bounds.height * 0.9)
        var origin = clip.bounds.origin
        origin.y += up ? -pageHeight : pageHeight
        let target = clip.constrainBoundsRect(
            CGRect(origin: origin, size: clip.bounds.size)
        )
        clip.scroll(to: target.origin)
        scrollView.reflectScrolledClipView(clip)
    }
}

/// Captures the grid's AppKit scroll view so Page Up/Down can scroll by a
/// viewport instead of an approximate item offset, and smooths discrete
/// mouse-wheel scrolling. Trackpad scrolling keeps its native momentum; the
/// wheel animation provides an exponential ease-out (damped) response instead
/// of jumping by whole notches.
///
/// The animation is stepped by a `CADisplayLink` anchored to the scroll view's
/// screen, so every step lands on a display refresh. A timer fires on its own
/// cadence: it can tick twice in one frame (or miss a frame when the main
/// thread is busy), which makes the content move in uneven jumps and read as
/// dragging/ghosting even though the easing math itself is smooth.
private struct GridScrollViewReader: NSViewRepresentable {
    let pager: GridScrollPager
    let onUserScroll: () -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.pager = pager
        context.coordinator.view = view
        context.coordinator.pager = pager
        context.coordinator.onUserScroll = onUserScroll
        context.coordinator.installScrollMonitor()
        return view
    }

    func updateNSView(_ nsView: ReaderView, context: Context) {
        nsView.pager = pager
        nsView.captureScrollView()
        context.coordinator.pager = pager
        context.coordinator.onUserScroll = onUserScroll
    }

    static func dismantleNSView(_ nsView: ReaderView, coordinator: Coordinator) {
        coordinator.removeScrollMonitor()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class ReaderView: NSView {
        weak var pager: GridScrollPager?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            captureScrollView()
        }

        func captureScrollView() {
            guard let pager else { return }
            // `enclosingScrollView` is not resolved until the hosting view is
            // installed in the AppKit hierarchy.
            DispatchQueue.main.async { [weak self, weak pager] in
                guard let self, let scrollView = self.enclosingScrollView else { return }
                // Keep the native rubber-band bounce at the list edges.
                scrollView.verticalScrollElasticity = .allowed
                pager?.scrollView = scrollView
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var view: ReaderView?
        weak var pager: GridScrollPager?
        var onUserScroll: (() -> Void)?
        private var scrollMonitor: Any?
        private var displayLink: CADisplayLink?
        private var targetY: CGFloat = 0
        private var lastAppliedY: CGFloat = 0
        private var lastTick: CFTimeInterval = 0
        private var isSmoothing = false

        func installScrollMonitor() {
            guard scrollMonitor == nil else { return }
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                return self.handleScrollWheel(event) ? nil : event
            }
        }

        func removeScrollMonitor() {
            if let scrollMonitor {
                NSEvent.removeMonitor(scrollMonitor)
                self.scrollMonitor = nil
            }
            stopSmoothing()
        }

        private func handleScrollWheel(_ event: NSEvent) -> Bool {
            guard let view, let pager, let scrollView = pager.scrollView,
                  let window = scrollView.window,
                  event.window === window,
                  !view.isHiddenOrHasHiddenAncestor,
                  event.scrollingDeltaY != 0,
                  pointerIsOver(scrollView, event: event)
            else { return false }

            onUserScroll?()

            // Trackpads already deliver fine-grained deltas with system
            // momentum, so leave that physics alone and stop any in-flight
            // wheel animation before it can fight the native scroll.
            guard !event.hasPreciseScrollingDeltas else {
                stopSmoothing()
                return false
            }

            beginSmoothingIfNeeded(for: scrollView)
            let points = event.scrollingDeltaY * max(1, scrollView.verticalLineScroll)
            let direction: CGFloat = scrollView.contentView.isFlipped ? -1 : 1
            targetY = constrainedOriginY(targetY + direction * points, in: scrollView)
            startDisplayLinkIfNeeded(for: scrollView)
            return true
        }

        /// Only consume wheel events whose pointer is over the grid. This keeps
        /// the sidebar, inspector, viewer and filmstrip scrolling untouched.
        private func pointerIsOver(_ scrollView: NSScrollView, event: NSEvent) -> Bool {
            guard let window = scrollView.window,
                  let themeFrame = window.contentView?.superview else { return false }
            let point = themeFrame.convert(event.locationInWindow, from: nil)
            guard let hit = themeFrame.hitTest(point) else { return false }
            var current: NSView? = hit
            while let view = current {
                if view === scrollView { return true }
                current = view.superview
            }
            return false
        }

        private func beginSmoothingIfNeeded(for scrollView: NSScrollView) {
            guard !isSmoothing else { return }
            targetY = scrollView.contentView.bounds.origin.y
            lastAppliedY = targetY
            lastTick = CACurrentMediaTime()
            isSmoothing = true
        }

        private func constrainedOriginY(_ y: CGFloat, in scrollView: NSScrollView) -> CGFloat {
            let clip = scrollView.contentView
            let rect = CGRect(x: clip.bounds.origin.x, y: y,
                              width: clip.bounds.width, height: clip.bounds.height)
            return clip.constrainBoundsRect(rect).origin.y
        }

        private func startDisplayLinkIfNeeded(for scrollView: NSScrollView) {
            guard displayLink == nil, scrollView.window != nil else { return }
            let link = scrollView.displayLink(target: self,
                                              selector: #selector(displayLinkFired(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        /// Invoked by the display link on the main thread once per visible
        /// frame. Using the link rather than a run-loop timer keeps the step
        /// cadence locked to the display's refresh and avoids both double
        /// steps in one frame and dropped frames that show up as trailing.
        @objc private func displayLinkFired(_ link: CADisplayLink) {
            stepSmoothing()
        }

        private func stepSmoothing() {
            guard let pager, let scrollView = pager.scrollView,
                  scrollView.window != nil else {
                stopSmoothing()
                return
            }
            let clip = scrollView.contentView
            let origin = clip.bounds.origin

            // A precise (trackpad) scroll, a Page Up/Down jump or SwiftUI's
            // scrollTo can move the clip view while a wheel animation is still
            // settling. Hand control to the new owner instead of pulling the
            // content back to the now-stale wheel target.
            guard abs(origin.y - lastAppliedY) < 1.0 else {
                stopSmoothing()
                return
            }

            let now = CACurrentMediaTime()
            let dt = min(1.0 / 30.0, max(1.0 / 240.0, now - lastTick))
            lastTick = now

            let remaining = targetY - origin.y
            if abs(remaining) < 0.25 {
                if origin.y != targetY {
                    clip.scroll(to: NSPoint(x: origin.x, y: targetY))
                    scrollView.reflectScrolledClipView(clip)
                }
                stopSmoothing()
                return
            }

            // Exponential approach: critically damped feel without overshoot.
            let factor = 1 - exp(-dt / 0.085)
            let nextY = origin.y + remaining * factor
            clip.scroll(to: NSPoint(x: origin.x, y: nextY))
            scrollView.reflectScrolledClipView(clip)
            lastAppliedY = nextY
        }

        private func stopSmoothing() {
            displayLink?.invalidate()
            displayLink = nil
            isSmoothing = false
        }
    }
}

private struct FolderContentsTile: View {
    let folder: PhotoFolder
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    var body: some View {
        Button {
            model.openFolder(folder)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 32, height: 32)
                    .background(
                        Color.accentColor.opacity(colorScheme == .dark ? 0.15 : 0.10),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(folder.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(folder.fullPath)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(
                        hovered
                            ? (colorScheme == .dark ? 0.09 : 0.06)
                            : (colorScheme == .dark ? 0.04 : 0.025)
                    ))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(hovered ? 0.16 : 0.07), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(folder.fullPath)
    }
}

struct PhotoCell: View {
    let item: PhotoItem
    let side: CGFloat
    @Environment(AppModel.self) private var model

    @State private var hovered = false

    private var selected: Bool { model.selection.contains(item.stableKey) }
    private var favorite: Bool { model.isFavorite(item) }

    var body: some View {
        ZStack {
            RemoteThumbnail(item: item, size: .medium, contentMode: .fill)
                .frame(width: side, height: side)
                .clipped()

            if hovered || selected {
                LinearGradient(
                    colors: [.black.opacity(0.28), .clear, .black.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }

            if selected {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.10))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.white.opacity(hovered ? 0.20 : 0.06),
                              lineWidth: selected ? 3 : 1)
        )
        .overlay {
            PhotoClickCatcher(
                onSingle: { flags in model.handleTap(item, modifiers: flags) },
                onDouble: { model.openViewer(item) }
            )
        }
        .overlay(alignment: .topTrailing) {
            if model.favoritesAvailable && (favorite || hovered) {
                favoriteButton.padding(7)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if item.isLivePhoto {
                badge("实况", systemImage: "livephoto").padding(7)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if item.isVideo {
                badge(DisplayFormat.duration(item.duration) ?? "视频", systemImage: "video.fill")
                    .padding(7)
            }
        }
        .shadow(color: .black.opacity(hovered ? 0.20 : 0.06),
                radius: hovered ? 8 : 2, y: hovered ? 3 : 1)
        .scaleEffect(hovered && !selected ? 1.008 : 1)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .onHover { hovered = $0 }
        .contentShape(Rectangle())
        .contextMenu { contextMenu }
        .help("\(item.filename)\n\(DisplayFormat.dateTime(item.time))")
    }

    private var favoriteButton: some View {
        Button {
            model.toggleFavorite(item)
        } label: {
            Image(systemName: favorite ? "heart.fill" : "heart")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(favorite ? Color(hex: 0xFF5A7A) : .white)
                .padding(5)
                .background(.black.opacity(0.34), in: Circle())
        }
        .buttonStyle(.plain)
        .help(favorite ? "取消收藏" : "收藏")
    }

    private func badge(_ text: String, systemImage: String? = nil) -> some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 8, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 5)
        .padding(.vertical, 2.5)
        .background(.black.opacity(0.52), in: Capsule())
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button("打开") { model.openViewer(item) }
        Button("显示信息") { model.inspect(item) }
        Divider()
        if model.favoritesAvailable {
            Button(favorite ? "取消收藏" : "收藏") { model.toggleFavorite(item) }
        }
        Button("导出…") {
            model.selectOnly(item)
            model.exportSelected()
        }
        Button("复制文件名") {
            model.selectOnly(item)
            model.copyFilenames()
        }
        Button("添加到相册…") {
            model.prepareAddToAlbum(for: item)
        }
        if model.currentAlbum != nil {
            Button("从相册中移出") {
                model.removeFromAlbum(for: item)
            }
        }
        Divider()
        Button("删除照片…", role: .destructive) {
            model.selectOnly(item)
            model.requestDeleteSelection()
        }
        Divider()
        Button("全选") { model.selectAll() }
        if !model.selection.isEmpty {
            Button("取消选择") { model.clearSelection() }
        }
    }
}


/// SwiftUI's single+double tap combination delays the single tap until the
/// double-click timeout. This transparent AppKit layer selects on the first
/// mouse-up and opens the viewer on the second click, with no added latency.
private struct PhotoClickCatcher: NSViewRepresentable {
    let onSingle: (NSEvent.ModifierFlags) -> Void
    let onDouble: () -> Void

    func makeNSView(context: Context) -> ClickView {
        let view = ClickView()
        view.onSingle = onSingle
        view.onDouble = onDouble
        return view
    }

    func updateNSView(_ nsView: ClickView, context: Context) {
        nsView.onSingle = onSingle
        nsView.onDouble = onDouble
    }

    final class ClickView: NSView {
        var onSingle: ((NSEvent.ModifierFlags) -> Void)?
        var onDouble: (() -> Void)?

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            // Route arrow keys to the grid after any photo click.
            window?.makeFirstResponder(self)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let type = NSApp.currentEvent?.type else {
                return super.hitTest(point)
            }
            switch type {
            case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
                return self
            default:
                // Let right-clicks, scrolling and hover tracking reach SwiftUI.
                return nil
            }
        }

        override func mouseUp(with event: NSEvent) {
            if event.clickCount >= 2 {
                onDouble?()
            } else {
                onSingle?(event.modifierFlags)
            }
        }
    }
}
