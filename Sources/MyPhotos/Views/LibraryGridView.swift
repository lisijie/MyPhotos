import AppKit
import SwiftUI
import MyPhotosCore

struct LibraryGridView: View {
    @Environment(AppModel.self) private var model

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

            ZStack(alignment: .bottom) {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        Group {
                            if model.isLoading && model.items.isEmpty && model.folderChildren.isEmpty {
                                skeletonGrid(columns: grid, cellWidth: columnWidth)
                            } else if model.items.isEmpty && model.folderChildren.isEmpty
                                        && !model.isLoadingFolderChildren {
                                emptyState
                            } else {
                                contentGrid(columns: grid, cellWidth: columnWidth)
                            }
                        }
                        .padding(.top, 1)
                    }
                    .scrollIndicators(.automatic)
                    .onChange(of: model.selectionID) { _, _ in
                        scrollProxy.scrollTo("top", anchor: .top)
                    }
                    .onChange(of: model.isSearchActive) { _, _ in
                        scrollProxy.scrollTo("top", anchor: .top)
                    }
                    .onChange(of: model.groupMode) { _, _ in
                        scrollProxy.scrollTo("top", anchor: .top)
                    }
                }

                if !model.selection.isEmpty {
                    SelectionBar()
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .background(AppTheme.windowBackground)
            .animation(.easeOut(duration: 0.18), value: model.selection.isEmpty)
            .animation(.easeOut(duration: 0.18), value: model.zoom)
        }
    }

    private func contentGrid(columns: [GridItem], cellWidth: CGFloat) -> some View {
        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
            Color.clear.frame(height: 0).id("top")
            if model.isFolderScope && !model.isSearchActive
                && (!model.folderChildren.isEmpty || model.isLoadingFolderChildren) {
                folderSection
            }
            ForEach(model.sections) { section in
                Section {
                    LazyVGrid(columns: columns, spacing: spacing) {
                        ForEach(section.items) { item in
                            PhotoCell(item: item, side: cellWidth)
                                .onAppear {
                                    if item.id == model.items.last?.id {
                                        Task { await model.loadMore() }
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

            if model.isLoadingMore {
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

    private var folderSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("子文件夹")
                    .font(.system(size: 15, weight: .semibold))
                if !model.folderChildren.isEmpty {
                    Text("\(model.folderChildren.count)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                if model.isLoadingFolderChildren {
                    ProgressView().controlSize(.mini)
                }
                Spacer()
            }
            if model.folderChildren.isEmpty {
                if model.isLoadingFolderChildren {
                    Text("正在载入子文件夹…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 168, maximum: 260), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(model.folderChildren) { folder in
                        FolderTile(folder: folder)
                    }
                }
            }
            if model.items.isEmpty && !model.folderChildren.isEmpty && !model.isLoadingFolderChildren {
                Text("此文件夹没有直接照片，请选择上面的子文件夹继续浏览。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, gridPadding)
        .padding(.top, 14)
        .padding(.bottom, model.items.isEmpty ? 24 : 10)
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
        if model.isSearchActive { return "magnifyingglass" }
        switch model.selectionID {
        case .favorites: return "heart"
        case .recentlyAdded: return "clock"
        case .media(.video): return "video"
        case .media(.live): return "livephoto"
        default: return "photo.on.rectangle.angled"
        }
    }

    private var emptyTitle: String {
        if model.isSearchActive { return "没有找到相关照片" }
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
        if model.isSearchActive { return "试试其他关键词，或按名称、地点、相机型号搜索。" }
        switch model.selectionID {
        case .favorites: return "在照片上点击心形按钮即可收藏。"
        default: return nil
        }
    }
}

struct FolderTile: View {
    let folder: PhotoFolder
    @Environment(AppModel.self) private var model
    @State private var hovered = false

    var body: some View {
        Button {
            model.select(.folder(id: folder.id, name: folder.displayName))
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.quaternary)
                    Image(systemName: "folder.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 32, height: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text(folder.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text("文件夹")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovered ? Color.secondary.opacity(0.16) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.white.opacity(hovered ? 0.14 : 0.05), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct SelectionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            Text("已选择 \(model.selection.count) 项")
                .font(.system(size: 12, weight: .medium))
                .padding(.leading, 4)
            Divider().frame(height: 16)
            Button {
                model.favoriteSelected()
            } label: {
                Label("收藏", systemImage: "heart")
            }
            .buttonStyle(.borderless)
            .disabled(!model.favoritesAvailable)
            Button {
                model.exportSelected()
            } label: {
                Label("导出", systemImage: "arrow.down.to.line")
            }
            .buttonStyle(.borderless)
            Button {
                model.inspectSelection()
            } label: {
                Label("信息", systemImage: "info.circle")
            }
            .buttonStyle(.borderless)
            Divider().frame(height: 16)
            Button {
                model.clearSelection()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("取消选择")
            .padding(.trailing, 2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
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
        .overlay(alignment: .topLeading) {
            if selected || hovered {
                selectionCircle.padding(7)
            }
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
        .onTapGesture(count: 2) {
            model.openViewer(item)
        }
        .onTapGesture {
            model.handleTap(item, modifiers: NSEvent.modifierFlags)
        }
        .contextMenu { contextMenu }
        .help("\(item.filename)\n\(DisplayFormat.dateTime(item.time))")
    }

    private var selectionCircle: some View {
        Button {
            model.toggleSelection(item)
        } label: {
            ZStack {
                Circle()
                    .fill(selected ? Color.accentColor : Color.black.opacity(0.28))
                    .frame(width: 19, height: 19)
                Circle()
                    .strokeBorder(.white.opacity(0.9), lineWidth: 1.4)
                    .frame(width: 19, height: 19)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .buttonStyle(.plain)
        .opacity(selected || hovered ? 1 : 0)
        .allowsHitTesting(selected || hovered)
        .help("选择")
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
        Divider()
        Button("全选") { model.selectAll() }
        if !model.selection.isEmpty {
            Button("取消选择") { model.clearSelection() }
        }
    }
}
