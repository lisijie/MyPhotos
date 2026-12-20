import SwiftUI
import MyPhotosCore

@main
struct MyPhotosApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("MyPhotos", id: "main") {
            RootView()
                .environment(model)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentMinSize)
        .commands {
            AppCommands(model: model)
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) { }

        CommandMenu("照片") {
            Button("打开") {
                model.openViewerForSelection()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!hasSelection)

            Button(model.isSlideshowPlaying ? "暂停幻灯片" : "播放幻灯片") {
                model.toggleSlideshow()
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(model.viewer == nil)

            Button("显示信息") {
                model.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: .command)

            Divider()

            Button("删除所选照片…") {
                model.requestDeleteSelection()
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled((model.selection.isEmpty && model.viewerItem == nil) || model.isDeleting)

            Divider()

            Button(model.selectedItems.allSatisfy { model.isFavorite($0) } && !model.selection.isEmpty
                   ? "取消收藏所选" : "收藏所选") {
                model.favoriteSelected()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(model.selection.isEmpty || !model.favoritesAvailable)

            Button("导出…") {
                model.exportSelected()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(model.selection.isEmpty && model.viewerItem == nil)

            Button("复制文件名") {
                model.copyFilenames()
            }
            .disabled(model.selection.isEmpty && model.viewerItem == nil)

            Divider()

            Button("全选") {
                model.selectAll()
            }
            .disabled(model.items.isEmpty)

            Button("取消选择") {
                model.clearSelection()
            }
            .disabled(model.selection.isEmpty)

            Divider()

            Button("刷新") {
                model.refresh()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model.sessionState != .ready)
        }

        CommandGroup(after: .toolbar) {
            Button("放大缩略图") {
                model.zoomIn()
            }
            .keyboardShortcut("=", modifiers: .command)
            .disabled(model.showPeopleGallery || model.sessionState != .ready)

            Button("缩小缩略图") {
                model.zoomOut()
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(model.showPeopleGallery || model.sessionState != .ready)

            Button("恢复默认大小") {
                model.resetZoom()
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(model.showPeopleGallery || model.sessionState != .ready)

            Divider()

            Button("搜索") {
                model.requestSearchFocus()
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(model.sessionState != .ready)

            Picker("分组方式", selection: Binding(
                get: { model.groupMode },
                set: { model.setGroupMode($0) }
            )) {
                ForEach(GroupMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        }
    }

    private var hasSelection: Bool {
        !model.selection.isEmpty || model.viewerItem != nil
    }
}
