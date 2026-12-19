import AppKit
import SwiftUI
import MyPhotosCore

struct PeopleGalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    private let columns = [GridItem(.adaptive(minimum: 138, maximum: 180), spacing: 22)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("人物")
                        .font(.system(size: 22, weight: .bold))
                    Text("群晖照片识别人物后，会出现于此。点击人物查看其所有照片。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)

                if model.people.isEmpty {
                    if model.isLoadingPeople {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 260)
                    } else {
                        EmptyStateView(
                            icon: "person.crop.square",
                            title: "还没有识别到人物",
                            subtitle: "请在 Synology Photos 的“设置 → 人物”中启用人脸识别。识别完成后重新载入。"
                        )
                        .frame(minHeight: 300)
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(model.people) { person in
                            PersonCard(person: person)
                                .onAppear {
                                    guard person.id == model.people.last?.id else { return }
                                    Task { await model.loadMorePeople() }
                                }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 30)

                    if model.isLoadingMorePeople {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在载入更多人物…")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 24)
                    } else if !model.peopleHasMore {
                        Text("已显示全部 \(model.people.count) 位人物")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 24)
                    }
                }
            }
        }
        .background(AppTheme.contentBackground(for: colorScheme))
    }
}

struct PersonCard: View {
    let person: PhotoPerson
    @Environment(AppModel.self) private var model
    @State private var image: NSImage?
    @State private var hovered = false

    var body: some View {
        Button {
            model.openPerson(person)
        } label: {
            VStack(spacing: 9) {
                ZStack {
                    if model.isDemo {
                        Circle()
                            .fill(avatarGradient)
                        Text(String(person.displayName.prefix(1)))
                            .font(.system(size: 46, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.94))
                    } else {
                        Circle().fill(.quaternary)
                        if let image {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            Image(systemName: "person.fill")
                                .font(.system(size: 34, weight: .light))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .frame(width: 118, height: 118)
                .clipShape(Circle())
                .overlay(
                    Circle().strokeBorder(.white.opacity(hovered ? 0.55 : 0.18), lineWidth: hovered ? 2 : 1)
                )
                .shadow(color: .black.opacity(hovered ? 0.22 : 0.08),
                        radius: hovered ? 10 : 3, y: hovered ? 4 : 1)

                Text(person.displayName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(person.itemCount) 张照片")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .scaleEffect(hovered ? 1.025 : 1)
            .animation(.easeOut(duration: 0.15), value: hovered)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .task(id: person) {
            guard !model.isDemo else { return }
            image = nil
            image = await model.coverImage(for: person)
            if image == nil, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard !Task.isCancelled else { return }
                image = await model.coverImage(for: person, forceRetry: true)
            }
        }
    }

    private var avatarGradient: LinearGradient {
        let hue = Double((person.id &* 47) % 360) / 360
        return LinearGradient(
            colors: [
                Color(hue: hue, saturation: 0.55, brightness: 0.86),
                Color(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1),
                       saturation: 0.62, brightness: 0.58),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

struct InspectorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let item = model.singleSelectedItem {
                singleInspector(item)
            } else if model.selection.count > 1 {
                multiInspector
            } else {
                noSelection
            }
        }
        .background(AppTheme.chromeTint(for: colorScheme))
    }

    private func singleInspector(_ item: PhotoItem) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack {
                    Color.black.opacity(0.92)
                    RemoteThumbnail(item: item, size: .medium, contentMode: .fit)
                        .padding(8)
                }
                .frame(height: 212)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.white.opacity(0.06), lineWidth: 0.5)
                )
                .contentShape(Rectangle())
                .onTapGesture { model.openViewer(item) }
                .help("在查看器中打开")

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.baseName)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(DisplayFormat.dateTime(item.time))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    if model.favoritesAvailable {
                        InspectorAction(
                            icon: model.isFavorite(item) ? "heart.fill" : "heart",
                            label: model.isFavorite(item) ? "已收藏" : "收藏",
                            tint: model.isFavorite(item) ? Color(hex: 0xFF5A7A) : nil
                        ) {
                            model.toggleFavorite(item)
                        }
                    }
                    InspectorAction(icon: "arrow.down.to.line", label: "导出") {
                        model.selectOnly(item)
                        model.exportSelected()
                    }
                    InspectorAction(icon: "eye", label: "查看") {
                        model.openViewer(item)
                    }
                    InspectorAction(icon: "doc.on.doc", label: "复制") {
                        model.selectOnly(item)
                        model.copyFilenames()
                    }
                }

                Divider().opacity(0.4)

                MetadataContent(item: item)

                Spacer(minLength: 12)
            }
            .padding(16)
        }
        .scrollIndicators(.automatic)
    }

    private var multiInspector: some View {
        let selected = model.selectedItems
        let totalSize = selected.reduce(Int64(0)) { $0 + $1.filesize }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("已选择 \(selected.count) 项")
                    .font(.system(size: 17, weight: .semibold))
                HStack(spacing: 16) {
                    if selected.contains(where: { $0.isVideo }) {
                        Label("\(selected.filter(\.isVideo).count) 个视频", systemImage: "video")
                    }
                    if selected.contains(where: { $0.isPhoto }) {
                        Label("\(selected.filter(\.isPhoto).count) 张照片", systemImage: "photo")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                Text("总大小 \(DisplayFormat.fileSize(totalSize))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Divider().opacity(0.4)
                if model.favoritesAvailable {
                    InspectorAction(icon: "heart", label: "收藏所选") { model.favoriteSelected() }
                }
                InspectorAction(icon: "arrow.down.to.line", label: "导出所选…") { model.exportSelected() }
                InspectorAction(icon: "xmark", label: "取消选择") { model.clearSelection() }
                Divider().opacity(0.4)
                Text("选中项无法显示完整元数据。选择单张照片可查看详细信息。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
            }
            .padding(16)
        }
    }

    private var noSelection: some View {
        VStack(spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 28, weight: .thin))
                .foregroundStyle(.tertiary)
            Text("未选择项目")
                .font(.system(size: 13, weight: .medium))
            Text("选择一张照片查看拍摄信息、位置和相机参数。")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 190)
            if let total = model.totalCount {
                Text(DisplayFormat.count(total))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

struct InspectorAction: View {
    let icon: String
    let label: String
    var tint: Color?
    var action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tint ?? .primary)
                Text(label)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(.quaternary.opacity(hovered ? 0.95 : 0.45))
            }
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}
