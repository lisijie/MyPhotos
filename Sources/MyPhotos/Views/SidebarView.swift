import SwiftUI
import MyPhotosCore

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        List(selection: selectionBinding) {
            Section("共享空间") {
                Label("所有照片", systemImage: "photo.on.rectangle.angled")
                    .tag(SidebarItemID.timeline)
                if model.favoritesAvailable {
                    Label("收藏", systemImage: "heart")
                        .badge(model.favorites.count)
                        .tag(SidebarItemID.favorites)
                }
                Label("最近添加", systemImage: "clock")
                    .tag(SidebarItemID.recentlyAdded)
                Label("人物", systemImage: "person.crop.square")
                    .tag(SidebarItemID.people)
            }

            if !model.albums.isEmpty {
                Section("相册") {
                    ForEach(model.albums) { album in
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
                        .tag(SidebarItemID.album(id: album.id, name: album.name))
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

            if !model.folderRows.isEmpty {
                Section("文件夹") {
                    ForEach(model.folderRows, id: \.folder.id) { row in
                        FolderSidebarRow(folder: row.folder, depth: row.depth)
                    }
                }
            }

            Section("媒体类型") {
                Label("视频", systemImage: "video")
                    .tag(SidebarItemID.media(.video))
                Label("照片", systemImage: "photo")
                    .tag(SidebarItemID.media(.photo))
                Label("实况照片", systemImage: "livephoto")
                    .tag(SidebarItemID.media(.live))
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
                if let newValue {
                    model.select(newValue)
                }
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
        sidebarTint.opacity(0.94)
    }

    private var sidebarTint: Color {
        AppTheme.chromeTint(for: colorScheme)
    }
}

struct FolderSidebarRow: View {
    let folder: PhotoFolder
    let depth: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 5) {
            Button {
                model.toggleFolderExpansion(folder)
            } label: {
                Image(systemName: model.isFolderExpanded(folder.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .controlSize(.mini)
            Image(systemName: "folder")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Text(folder.displayName)
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, CGFloat(min(depth, 5)) * 12)
        .tag(SidebarItemID.folder(id: folder.id, name: folder.displayName))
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
