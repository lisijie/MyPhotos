import Foundation

/// Offline implementation of the photo service backed by `DemoLibrary`.
public actor DemoService: PhotoLibraryService {
    public nonisolated let accountTitle: String
    public nonisolated let isDemo: Bool = true

    private let library: DemoLibrary
    private let latencyEnabled: Bool
    private var favorites: Set<Int>
    private var deletedIDs: Set<Int> = []
    private var imageCache: [String: Data] = [:]
    private var cacheOrder: [String] = []

    public init(accountTitle: String = "演示图库", latencyEnabled: Bool = true) {
        self.accountTitle = accountTitle
        self.library = DemoLibrary.shared
        self.latencyEnabled = latencyEnabled
        self.favorites = DemoLibrary.shared.initialFavoriteIDs
    }

    // MARK: - Browsing

    public func fetchItems(scope: LibraryScope, offset: Int, limit: Int) async throws -> ItemPage {
        try await simulateLatency()
        let all: [PhotoItem]
        switch scope {
        case .timeline(let space):
            all = library.allItems(space: space)
        case .favorites(let space):
            let ids = favorites
            all = library.allItems(space: space).filter { ids.contains($0.id) }
        case .recentlyAdded(let space):
            all = library.allItems(space: space).sorted {
                ($0.indexedTime ?? $0.time) > ($1.indexedTime ?? $1.time)
            }
        case .album(let id, _):
            all = library.items(forAlbum: id)
        case .folder(let id, _, let space):
            // Folder scopes are direct only; the UI loads each level on demand.
            all = itemsInSpace(library.items(forFolder: id, includingChildren: false), space: space)
        case .person(let id, _, let space):
            all = itemsInSpace(library.items(forPerson: id), space: space)
        case .media(let kind, let space):
            let base = library.allItems(space: space)
            switch kind {
            case .photo: all = base.filter { $0.type == .photo }
            case .video: all = base.filter { $0.type == .video }
            case .live: all = base.filter { $0.isLivePhoto }
            }
        case .search(let keyword):
            all = library.allItems(space: .team).filter { item in
                let needle = keyword.lowercased()
                guard !needle.isEmpty else { return true }
                return item.filename.lowercased().contains(needle)
                    || (item.locationText?.lowercased().contains(needle) ?? false)
                    || (item.exif?.camera?.lowercased().contains(needle) ?? false)
                    || (item.additional?.itemDescription?.lowercased().contains(needle) ?? false)
            }
        }
        return makePage(all.filter { !deletedIDs.contains($0.id) },
                        offset: offset, limit: limit)
    }

    public func fetchAlbums() async throws -> [PhotoAlbum] {
        try await simulateLatency()
        return library.albums
    }

    public func fetchFolders(parentID: Int?, space: PhotoSpace) async throws -> [PhotoFolder] {
        try await simulateLatency()
        let folders = parentID == nil
            ? library.folders.filter { $0.parentID == nil }
            : library.folders.filter { $0.parentID == parentID }
        return folders.map { folder in
            var copy = folder
            copy.space = space
            return copy
        }
    }

    public func fetchPeople(space: PhotoSpace) async throws -> PersonPage {
        try await simulateLatency()
        return PersonPage(people: library.people, total: library.people.count)
    }

    public func fetchPeoplePage(space: PhotoSpace, offset: Int,
                                limit: Int) async throws -> [PhotoPerson] {
        try await simulateLatency()
        let all = library.people
        guard offset >= 0, limit > 0, offset < all.count else { return [] }
        let end = min(all.count, offset + limit)
        return Array(all[offset..<end])
    }

    public func favoriteIDs(space: PhotoSpace) async throws -> Set<Int> {
        favorites.subtracting(deletedIDs)
    }

    public func setFavorite(itemID: Int, space: PhotoSpace, favorite: Bool) async throws {
        try await simulateLatency(milliseconds: 40)
        if favorite { favorites.insert(itemID) } else { favorites.remove(itemID) }
    }

    public func searchItems(keyword: String, space: PhotoSpace,
                            offset: Int, limit: Int) async throws -> ItemPage {
        try await fetchItems(scope: .search(keyword: keyword), offset: offset, limit: limit)
    }

    public func deleteItems(_ items: [PhotoItem]) async throws {
        try await simulateLatency(milliseconds: 60)
        let ids = Set(items.map(\.id))
        deletedIDs.formUnion(ids)
        favorites.subtract(ids)
    }

    public func addItemsToAlbum(_ albumID: Int, items: [PhotoItem]) async throws {
        throw PhotoLibraryError.unsupported("在演示库中添加相册")
    }

    public func createAlbum(name: String, items: [PhotoItem]) async throws {
        throw PhotoLibraryError.unsupported("在演示库中新建相册")
    }

    public func removeItemsFromAlbum(_ albumID: Int, items: [PhotoItem]) async throws {
        throw PhotoLibraryError.unsupported("在演示库中移出相册")
    }

    public func renameAlbum(_ albumID: Int, name: String) async throws {
        throw PhotoLibraryError.unsupported("在演示库中重命名相册")
    }

    public func deleteAlbum(_ albumID: Int) async throws {
        throw PhotoLibraryError.unsupported("在演示库中删除相册")
    }

    public func albumCover(for album: PhotoAlbum) async throws -> PhotoItem? {
        library.coverItem(forAlbum: album.id)
    }

    // MARK: - Images

    public func thumbnailData(for item: PhotoItem, size: ThumbnailSize) async throws -> Data {
        try await simulateLatency(milliseconds: 35)
        return try imageData(for: item, longestEdge: size.pixelSize, quality: 0.84)
    }

    public func personThumbnailData(for person: PhotoPerson, space: PhotoSpace) async throws -> Data {
        // The demo UI uses generated initials avatars instead of network covers.
        throw PhotoLibraryError.unsupported("演示模式的人物头像")
    }

    public func originalData(for item: PhotoItem) async throws -> Data {
        try await simulateLatency(milliseconds: 180)
        return try imageData(for: item, longestEdge: 2400, quality: 0.93)
    }

    public func refreshEXIF(for item: PhotoItem) async throws -> PhotoEXIF? {
        item.additional?.exif
    }

    public func videoURL(for item: PhotoItem) async throws -> URL? {
        nil // The demo viewer animates the generated still.
    }

    public func signOut() async {
        favorites = library.initialFavoriteIDs
        deletedIDs.removeAll()
    }

    // MARK: - Helpers

    private func imageData(for item: PhotoItem, longestEdge: Int, quality: CGFloat) throws -> Data {
        let key = "\(item.id)-\(longestEdge)"
        if let cached = imageCache[key] { return cached }

        let aspect = item.aspectRatio
        let width: Int
        let height: Int
        if aspect >= 1 {
            width = longestEdge
            height = max(1, Int(Double(longestEdge) / aspect))
        } else {
            height = longestEdge
            width = max(1, Int(Double(longestEdge) * aspect))
        }
        let data: Data
        if let photo = DemoPhotoLibrary.imageData(
            itemID: item.id, aspect: aspect,
            longestEdge: longestEdge, quality: quality
        ) {
            data = photo
        } else {
            let seed = UInt64(item.id) &* 7919 &+ 90_000
            guard let artwork = DemoArtwork.jpegData(
                seed: seed, width: width, height: height, quality: quality
            ) else {
                throw PhotoLibraryError.invalidResponse
            }
            data = artwork
        }
        imageCache[key] = data
        cacheOrder.append(key)
        if cacheOrder.count > 160 {
            let removed = cacheOrder.removeFirst()
            imageCache.removeValue(forKey: removed)
        }
        return data
    }

    private func itemsInSpace(_ items: [PhotoItem], space: PhotoSpace) -> [PhotoItem] {
        items.map { item in
            var copy = item
            copy.space = space
            copy.cacheNamespace = item.cacheNamespace
            return copy
        }
    }

    private func makePage(_ all: [PhotoItem], offset: Int, limit: Int) -> ItemPage {
        guard offset < all.count else {
            return ItemPage(items: [], total: all.count, hasMore: false, offset: offset)
        }
        let end = min(all.count, offset + max(1, limit))
        let slice = Array(all[offset..<end])
        return ItemPage(items: slice, total: all.count, hasMore: end < all.count, offset: offset)
    }

    private func simulateLatency(milliseconds: Int = 90) async throws {
        guard latencyEnabled else { return }
        try? await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
    }
}
