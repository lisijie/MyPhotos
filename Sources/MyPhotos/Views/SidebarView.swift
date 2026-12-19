import SwiftUI
import MyPhotosCore

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(selection: selectionBinding) {
            Section("共享空间") {
                MenuSidebarRow(.timeline) {
                    Label("所有照片", systemImage: "photo.on.rectangle.angled")
                }
                if model.favoritesAvailable {
                    MenuSidebarRow(.favorites) {
                        Label("收藏", systemImage: "heart")
                            .badge(model.favorites.count)
                    }
                }
                MenuSidebarRow(.recentlyAdded) {
                    Label("最近添加", systemImage: "clock")
                }
                MenuSidebarRow(.people) {
                    Label("人物", systemImage: "person.crop.square")
                }
            }

            if !model.albums.isEmpty {
                Section("相册") {
                    ForEach(model.albums) { album in
                        MenuSidebarRow(.album(id: album.id, name: album.name)) {
                            Label {
                                HStack(spacing: 4) {
                                    Text(album.name).lineLimit(1)
                                    Spacer(minLength: 2)
                                    if album.itemCount > 0 {
                                        Text("\(album.itemCount)")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } icon: {
                                Image(systemName: "rectangle.stack")
                            }
                            .contextMenu {
                                Button("重命名相册…") {
                                    model.promptRenameAlbum(album)
                                }
                                Button("删除相册…", role: .destructive) {
                                    model.promptDeleteAlbum(album)
                                }
                            }
                        }
                    }
                }
            }

            if !model.folderRows.isEmpty {
                Section("文件夹") {
                    ForEach(model.folderRows, id: \.folder.id) { row in
                        FolderSidebarRow(folder: row.folder, depth: row.depth)
                    }
                }
            }

            Section("媒体类型") {
                MenuSidebarRow(.media(.video)) {
                    Label("视频", systemImage: "video")
                }
                MenuSidebarRow(.media(.photo)) {
                    Label("照片", systemImage: "photo")
                }
                MenuSidebarRow(.media(.live)) {
                    Label("实况照片", systemImage: "livephoto")
                }
            }
        }
        .listStyle(.sidebar)
        .labelStyle(SidebarIconLabelStyle())
        .scrollContentBackground(.hidden)
        .background {
            sidebarBackground
                .ignoresSafeArea(.container, edges: .top)
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: SidebarWidthPreferenceKey.self,
                                       value: proxy.size.width)
            }
        }
        .navigationSplitViewColumnWidth(min: 196, ideal: 224, max: 300)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            accountFooter
        }
    }

    private var selectionBinding: Binding<SidebarItemID?> {
        Binding(
            get: { model.selectionID },
            set: { newValue in
                guard let newValue else { return }

                if model.isViewerOpen {
                    model.closeViewer()
                }

                model.select(newValue)
            }
        )
    }

    private var accountFooter: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.4)
            HStack(spacing: 7) {
                Circle()
                    .fill(model.isDemo ? Color.orange : Color.green)
                    .frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.isDemo ? "演示模式" : model.accountTitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                    if !model.isDemo {
                        Text(model.serverHost)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                SettingsLink {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("设置")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(sidebarBackground)
    }

    private var sidebarBackground: some View {
        SidebarGlassBackground()
    }
}

/// The top-level sidebar rows need a repeated-click path: SwiftUI `List` does
/// not write its selection binding when the already-selected row is clicked.
/// Keep the `.tag` on the wrapper so normal selection still works.
private struct MenuSidebarRow<Content: View>: View {
    let item: SidebarItemID
    let content: Content
    @Environment(AppModel.self) private var model

    init(_ item: SidebarItemID, @ViewBuilder content: () -> Content) {
        self.item = item
        self.content = content()
    }

    var body: some View {
        Group {
            if model.selectionID == item {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { model.reselectCurrentMenu() }
            } else {
                content.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .tag(item)
    }
}

struct FolderSidebarRow: View {
    let folder: PhotoFolder
    let depth: Int
    @Environment(AppModel.self) private var model

    private var isSelected: Bool {
        model.selectionID == .folder(id: folder.id, name: folder.displayName)
    }

    @ViewBuilder
    var body: some View {
        if isSelected {
            // The List does not notify us when the already-selected row is
            // clicked again; reload the folder so the click has a visible result.
            rowContent
                .contentShape(Rectangle())
                .onTapGesture { model.reselectCurrentFolder() }
        } else {
            rowContent
        }
    }

    private var rowContent: some View {
        HStack(spacing: 5) {
            Button {
                model.toggleFolderExpansion(folder)
            } label: {
                Image(systemName: model.isFolderExpanded(folder.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .controlSize(.mini)
            Image(systemName: "folder")
                .font(.system(size: 11.5))
                .foregroundStyle(isSelected ? Color.white : Color.secondary)
            Text(folder.displayName)
                .font(.system(size: 12))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, CGFloat(min(depth, 5)) * 12)
        .tag(SidebarItemID.folder(id: folder.id, name: folder.displayName))
    }
}

/// A sidebar click must also leave the inline viewer when the clicked row is
/// already the current selection: in that case `List` never updates the
/// selection binding, so `AppModel.select` is not called.
private struct ViewerDismissOnTap: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content.simultaneousGesture(TapGesture().onEnded { action() })
    }
}

private extension View {
    func dismissViewerOnTap(_ model: AppModel) -> some View {
        modifier(ViewerDismissOnTap {
            if model.isViewerOpen {
                model.closeViewer()
            }
        })
    }
}


private struct SidebarIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            configuration.icon
                .foregroundStyle(.secondary)
                .frame(width: 16)
            configuration.title
        }
    }
}


struct SidebarWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
