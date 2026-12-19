import Foundation

/// Abstraction shared by the live Synology client and the offline demo library.
/// Everything the UI needs goes through this protocol so both data sources are
/// interchangeable.
public protocol PhotoLibraryService: AnyObject, Sendable {
    var accountTitle: String { get }
    var isDemo: Bool { get }

    func fetchItems(scope: LibraryScope, offset: Int, limit: Int) async throws -> ItemPage
    func fetchAlbums() async throws -> [PhotoAlbum]
    func fetchFolders(parentID: Int?, space: PhotoSpace) async throws -> [PhotoFolder]
    func fetchPeople(space: PhotoSpace) async throws -> PersonPage
    /// Loads one additional page of people (without re-sending the count).
    func fetchPeoplePage(space: PhotoSpace, offset: Int, limit: Int) async throws -> [PhotoPerson]
    func favoriteIDs(space: PhotoSpace) async throws -> Set<Int>
    func setFavorite(itemID: Int, space: PhotoSpace, favorite: Bool) async throws
    func deleteItems(_ items: [PhotoItem]) async throws
    func addItemsToAlbum(_ albumID: Int, items: [PhotoItem]) async throws
    func removeItemsFromAlbum(_ albumID: Int, items: [PhotoItem]) async throws
    func createAlbum(name: String, items: [PhotoItem]) async throws
    func renameAlbum(_ albumID: Int, name: String) async throws
    func deleteAlbum(_ albumID: Int) async throws
    func searchItems(keyword: String, space: PhotoSpace,
                     offset: Int, limit: Int) async throws -> ItemPage

    func thumbnailData(for item: PhotoItem, size: ThumbnailSize) async throws -> Data
    /// The square people thumbnail (`type="person"`) from the Photos web route.
    func personThumbnailData(for person: PhotoPerson, space: PhotoSpace) async throws -> Data
    func originalData(for item: PhotoItem) async throws -> Data
    func refreshEXIF(for item: PhotoItem) async throws -> PhotoEXIF?
    func albumCover(for album: PhotoAlbum) async throws -> PhotoItem?
    /// A playable URL for Synology video streaming. Demo mode returns nil and
    /// the viewer animates the generated still instead.
    func videoURL(for item: PhotoItem) async throws -> URL?
    func signOut() async
}

public extension PhotoLibraryService {
    func albumCover(for album: PhotoAlbum) async throws -> PhotoItem? {
        let page = try await fetchItems(scope: .album(id: album.id, name: album.name), offset: 0, limit: 1)
        return page.items.first
    }

    func fetchPeople(space: PhotoSpace) async throws -> PersonPage {
        PersonPage(people: [], total: 0)
    }

    func fetchPeoplePage(space: PhotoSpace, offset: Int, limit: Int) async throws -> [PhotoPerson] {
        []
    }

    func personThumbnailData(for person: PhotoPerson, space: PhotoSpace) async throws -> Data {
        throw PhotoLibraryError.unsupported("人物头像")
    }

    func videoURL(for item: PhotoItem) async throws -> URL? { nil }

    func signOut() async {}
}

public enum PhotoLibraryError: LocalizedError, Sendable {
    case notAuthenticated
    case invalidResponse
    case server(message: String)
    case network(String)
    case cancelled
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "登录已失效，请重新连接 NAS。"
        case .invalidResponse:
            return "NAS 返回了无法识别的数据。"
        case .server(let message):
            return message
        case .network(let message):
            return "网络错误：\(message)"
        case .cancelled:
            return nil
        case .unsupported(let feature):
            return "当前 NAS 不支持\(feature)。"
        }
    }
}
