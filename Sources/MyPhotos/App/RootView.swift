import AppKit
import SwiftUI
import MyPhotosCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            if model.sessionState == .ready {
                MainLibraryView()
                    .transition(.opacity)
            } else {
                LoginView()
                    .transition(.opacity)
            }

            if let toast = model.toast {
                VStack {
                    Spacer()
                    ToastView(message: toast)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(minWidth: 1000, minHeight: 640)
        .background {
            // Keep the window transparent once the library is ready so the
            // sidebar's behind-window vibrancy can reach the desktop.
            if model.sessionState != .ready {
                AppTheme.windowBackground
            }
        }
        .tint(AppTheme.accent)
        .animation(.easeInOut(duration: 0.25), value: model.sessionState)
        .alert(
            "发生错误",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.dismissError() } }
            )
        ) {
            Button("好") { model.dismissError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .confirmationDialog(
            "删除照片？",
            isPresented: Binding(
                get: { !model.pendingDeleteItems.isEmpty },
                set: { if !$0 { model.cancelDelete() } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除 \(model.pendingDeleteItems.count) 项", role: .destructive) {
                model.confirmDelete()
            }
            Button("取消", role: .cancel) {
                model.cancelDelete()
            }
        } message: {
            Text("照片会进入群晖回收站（若已启用），否则永久删除。")
        }
        .task {
            WindowCoordinator.shared.openWindow = openWindow
            model.bootstrap()
        }
    }
}

struct MainLibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var visibilityBeforeViewer: NavigationSplitViewVisibility?
    @State private var sidebarWidth: CGFloat = 224

    var body: some View {
        @Bindable var model = model

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
        } detail: {
            HStack(spacing: 0) {
                ZStack {
                    if model.showPeopleGallery {
                        PeopleGalleryView()
                    } else {
                        // Keep the grid mounted while the inline viewer is open.
                        // Removing it from the hierarchy destroys the underlying
                        // NSScrollView and resets the list to the top on Esc.
                        LibraryGridView()
                            .opacity(model.isViewerOpen ? 0 : 1)
                            .allowsHitTesting(!model.isViewerOpen)
                            .accessibilityHidden(model.isViewerOpen)
                    }

                    if model.isViewerOpen {
                        ViewerWindowView()
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if model.inspectorVisible && !model.isViewerOpen {
                    Divider()
                    InspectorView()
                        .frame(width: 322)
                        .transition(.move(edge: .trailing))
                }
            }
            // The scroll view extends under the transparent toolbar; clip the
            // scrolling content to the safe area while the background below
            // still paints behind the titlebar.
            .clipped()
            .background(AppTheme.contentBackground(for: colorScheme)
                .ignoresSafeArea(.container, edges: .top))
            .animation(.easeInOut(duration: 0.18),
                       value: model.inspectorVisible && !model.isViewerOpen)
        }
        .navigationSplitViewStyle(.balanced)
        .onPreferenceChange(SidebarWidthPreferenceKey.self) { width in
            if width > 0 { sidebarWidth = width }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 2) {
                    Button {
                        model.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!model.canGoBack)
                    .help("后退")

                    Button {
                        model.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!model.canGoForward)
                    .help("前进")
                }
            }

            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    VStack(spacing: 0) {
                    Text(model.screenTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if !model.countSubtitle.isEmpty {
                        Text(model.countSubtitle)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 160)
                if !model.showPeopleGallery && !model.isViewerOpen {
                    HStack(spacing: 5) {
                        Image(systemName: "photo")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(get: { model.zoom }, set: { model.setZoom($0) }), in: 0...1)
                            .controlSize(.mini)
                            .frame(width: 88)
                            .help("缩略图大小")
                        Image(systemName: "photo")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                }

                ToolbarSearchField(
                    text: $model.searchText,
                    focusToken: model.searchFocusToken,
                    onTextChange: { model.updateSearchText($0) }
                )

                HStack(spacing: 5) {
                if model.isViewerOpen {
                    Button {
                        model.toggleSlideshow()
                    } label: {
                        Image(systemName: model.isSlideshowPlaying
                              ? "pause.rectangle" : "play.rectangle")
                    }
                    .help(model.isSlideshowPlaying
                          ? "暂停幻灯片 (P)" : "播放幻灯片 (P)")
                }

                if model.isViewerOpen, model.favoritesAvailable {
                    Button {
                        model.toggleViewerFavorite()
                    } label: {
                        Image(systemName: (model.viewerItem.map { model.isFavorite($0) } ?? false)
                              ? "heart.fill" : "heart")
                    }
                    .help("收藏/取消收藏 (F)")
                }

                Button {
                    model.isViewerOpen
                        ? model.viewerInfoVisible.toggle()
                        : model.toggleInspector()
                } label: {
                    Image(systemName: "info.circle")
                }
                .help(model.isViewerOpen ? "显示查看器信息 (I)" : "显示信息 (⌘I)")

                Button {
                    model.exportSelected()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .disabled(model.selection.isEmpty && model.viewerItem == nil)
                .help("导出所选 (⇧⌘E)")

                if model.isViewerOpen {
                    Button {
                        model.toggleViewerFilmstrip()
                    } label: {
                        Image(systemName: model.viewerFilmstripVisible
                              ? "rectangle.bottomthird.inset.filled" : "rectangle")
                    }
                    .help("显示/隐藏胶片带")
                }

                Menu {
                    Button {
                        model.refresh()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    Divider()

                    Picker("分组方式", selection: Binding(
                        get: { model.groupMode },
                        set: { model.setGroupMode($0) }
                    )) {
                        ForEach(GroupMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Divider()

                    Button {
                        model.selectAll()
                    } label: {
                        Label("全选", systemImage: "checkmark.circle")
                    }
                    .disabled(model.items.isEmpty)

                    Button {
                        model.clearSelection()
                    } label: {
                        Label("取消选择", systemImage: "xmark.circle")
                    }
                    .disabled(model.selection.isEmpty)

                    Divider()

                    Button {
                        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    } label: {
                        Label("设置…", systemImage: "gearshape")
                    }
                    Button {
                        model.signOut(removeAccount: false)
                    } label: {
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help("更多")
                }
                }
                .offset(x: columnVisibility == .all ? -sidebarWidth / 2 : 0)
            }
        }
        .sheet(isPresented: Binding(
            get: { model.showAddToAlbumSheet },
            set: { if !$0 { model.cancelAddToAlbum() } }
        )) {
            AddToAlbumSheet()
                .environment(model)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.black.opacity(colorScheme == .dark ? 0.78 : 0.12))
                .frame(height: 1)
                .allowsHitTesting(false)
        }
        .background(ScrollChromeConfigurator())
        .background(WindowVibrancyConfigurator())
        .onChange(of: model.isViewerOpen) { _, isOpen in
            updateSidebarVisibilityForViewer(isOpen: isOpen, enteringFullScreen: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.recoverImagesAfterActivation()
        }
        .onReceive(NotificationCenter.default.publisher(for: .synologyLoginRequired)) { note in
            model.handleLoginRequired(
                message: note.userInfo?["message"] as? String ?? "登录会话已失效，请重新连接。"
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            guard let window = note.object as? NSWindow,
                  window == NSApp.mainWindow,
                  model.isViewerOpen else { return }
            hideSidebarForFullScreenViewer()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            guard let window = note.object as? NSWindow,
                  window == NSApp.mainWindow,
                  model.isViewerOpen else { return }
            restoreSidebarAfterFullScreen()
        }
    }

    private func updateSidebarVisibilityForViewer(isOpen: Bool, enteringFullScreen: Bool) {
        if isOpen {
            let fullScreen = enteringFullScreen ||
                (NSApp.keyWindow?.styleMask.contains(.fullScreen) ?? false)
            if fullScreen { hideSidebarForFullScreenViewer() }
        } else {
            restoreSidebarAfterFullScreen()
        }
    }

    private func hideSidebarForFullScreenViewer() {
        guard columnVisibility != .detailOnly else { return }
        visibilityBeforeViewer = columnVisibility
        columnVisibility = .detailOnly
    }

    private func restoreSidebarAfterFullScreen() {
        guard let previous = visibilityBeforeViewer else { return }
        columnVisibility = previous
        visibilityBeforeViewer = nil
    }
}
