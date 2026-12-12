import SwiftUI
import SynoPhotosCore

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(selection: selectionBinding) {
            Section("图库") {
                Label("时间线", systemImage: "photo.on.rectangle.angled")
                    .tag(SidebarItemID.timeline)
                Label("收藏", systemImage: "heart")
                    .badge(model.favorites.count)
                    .tag(SidebarItemID.favorites)
                Label("最近添加", systemImage: "clock")
                    .tag(SidebarItemID.recentlyAdded)
                Label("人物", systemImage: "person.crop.square")
                    .tag(SidebarItemID.people)
                Label("共享空间", systemImage: "person.2")
                    .tag(SidebarItemID.sharedSpace)
            }

            Section("相簿") {
                if model.albums.isEmpty {
                    Text(model.isLoadingCatalogs ? "载入中…" : "暂无相簿")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 2)
                } else {
                    ForEach(model.albums) { album in
                        AlbumSidebarRow(album: album)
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
        .scrollContentBackground(.hidden)
        .background(.thinMaterial)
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
        .background(.thinMaterial)
    }
}

struct AlbumSidebarRow: View {
    let album: PhotoAlbum
    @Environment(AppModel.self) private var model
    @State private var image: NSImage?

    var body: some View {
        HStack(spacing: 8) {
            CoverThumbnail(image: image, size: 25, seed: album.id)
            VStack(alignment: .leading, spacing: 1) {
                Text(album.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Text("\(album.itemCount) 项")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if album.isConditionAlbum {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
        }
        .tag(SidebarItemID.album(id: album.id, name: album.name))
        .task(id: album.id) {
            image = await model.coverImage(for: album)
        }
    }
}

struct FolderSidebarRow: View {
    let folder: PhotoFolder
    let depth: Int

    var body: some View {
        HStack(spacing: 7) {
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
