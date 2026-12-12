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
        .background(AppTheme.windowBackground)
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
        .task {
            WindowCoordinator.shared.openWindow = openWindow
            model.bootstrap()
        }
    }
}

struct MainLibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var visibilityBeforeViewer: NavigationSplitViewVisibility?

    var body: some View {
        @Bindable var model = model

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
        } detail: {
            ZStack {
                if model.isViewerOpen {
                    ViewerWindowView()
                        .transition(.opacity)
                } else if model.showPeopleGallery {
                    PeopleGalleryView()
                } else {
                    LibraryGridView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.windowBackground)
        }
        .navigationSplitViewStyle(.balanced)
        .inspector(isPresented: Binding(
            get: { model.inspectorVisible && !model.isViewerOpen },
            set: { model.setInspectorVisible($0) }
        )) {
            InspectorView()
                .inspectorColumnWidth(min: 286, ideal: 322, max: 420)
        }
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
                VStack(spacing: 0) {
                    Text(model.screenTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(model.countSubtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(minWidth: 160)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                HStack(spacing: 14) {
                if !model.showPeopleGallery {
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
                Button {
                    model.exportSelected()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .disabled(model.selection.isEmpty && model.viewerItem == nil)
                .help("导出所选 (⇧⌘E)")

                Button {
                    model.toggleInspector()
                } label: {
                    Image(systemName: "info.circle")
                }
                .help("显示信息 (⌘I)")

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
            }
        }
        .onChange(of: model.isViewerOpen) { _, isOpen in
            updateSidebarVisibilityForViewer(isOpen: isOpen, enteringFullScreen: false)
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
