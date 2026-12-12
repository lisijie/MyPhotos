import AppKit
import SwiftUI
import SynoPhotosCore

struct RootView: View {
    @Environment(AppModel.self) private var model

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
            model.bootstrap()
        }
    }
}

struct MainLibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model

        NavigationSplitView {
            SidebarView()
        } detail: {
            ZStack {
                if model.showPeopleGallery {
                    PeopleGalleryView()
                } else {
                    LibraryGridView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.windowBackground)
        }
        .navigationSplitViewStyle(.balanced)
        .inspector(isPresented: $model.inspectorVisible) {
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
                if !model.showPeopleGallery {
                    HStack(spacing: 5) {
                        Image(systemName: "photo")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Slider(value: $model.zoom, in: 0...1)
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
                    focused: $searchFocused,
                    onSubmit: { model.submitSearch() },
                    onClear: { model.cancelSearch() },
                    onCancel: { model.cancelSearch() }
                )

                Button {
                    model.inspectorVisible.toggle()
                } label: {
                    Image(systemName: "info.circle")
                }
                .help("显示信息 (⌘I)")
                .keyboardShortcut("i", modifiers: .command)

                Menu {
                    Button {
                        model.refresh()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)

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
                    .keyboardShortcut(",", modifiers: .command)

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
        .onChange(of: model.viewerRequestToken) { _, _ in
            guard model.viewer != nil else { return }
            openWindow(id: "viewer")
        }
        .onChange(of: model.searchText) { _, _ in
            model.searchTextChanged()
        }
        .onChange(of: model.searchFocusToken) { _, _ in
            searchFocused = true
        }
    }
}
