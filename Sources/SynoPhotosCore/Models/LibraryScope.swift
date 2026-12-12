import Foundation

public enum PhotoSpace: String, Hashable, Sendable, CaseIterable {
    case personal
    case team

    public var displayName: String {
        switch self {
        case .personal: return "个人空间"
        case .team: return "共享空间"
        }
    }

    public var apiPrefix: String {
        switch self {
        case .personal: return "SYNO.Foto"
        case .team: return "SYNO.FotoTeam"
        }
    }
}

public enum MediaKind: String, Hashable, Sendable, CaseIterable {
    case photo
    case video
    case live

    public var displayName: String {
        switch self {
        case .photo: return "照片"
        case .video: return "视频"
        case .live: return "实况照片"
        }
    }
}

/// Everything the main grid can display. Values are value types so history and
/// sidebar selection are trivial to compare.
public enum LibraryScope: Hashable, Sendable {
    case timeline(space: PhotoSpace)
    case favorites(space: PhotoSpace)
    case recentlyAdded(space: PhotoSpace)
    case album(id: Int, name: String)
    case folder(id: Int, name: String, space: PhotoSpace)
    case person(id: Int, name: String, space: PhotoSpace)
    case media(kind: MediaKind, space: PhotoSpace)
    case search(keyword: String)

    public var space: PhotoSpace {
        switch self {
        case .timeline(let space), .favorites(let space), .recentlyAdded(let space),
             .media(_, let space), .folder(_, _, let space), .person(_, _, let space):
            return space
        case .album, .search:
            return .personal
        }
    }

    public var title: String {
        switch self {
        case .timeline(let space):
            return space == .personal ? "时间线" : "共享空间"
        case .favorites:
            return "收藏"
        case .recentlyAdded(let space):
            return space == .personal ? "最近添加" : "共享空间 · 最近添加"
        case .album(_, let name):
            return name
        case .folder(_, let name, _):
            return name
        case .person(_, let name, _):
            return name
        case .media(let kind, _):
            return kind.displayName
        case .search(let keyword):
            return keyword.isEmpty ? "搜索" : "搜索 “\(keyword)”"
        }
    }

    public var supportsPagination: Bool { true }
}

public struct ItemPage: Sendable {
    public var items: [PhotoItem]
    public var total: Int?
    public var hasMore: Bool
    public var offset: Int

    public init(items: [PhotoItem], total: Int? = nil, hasMore: Bool = false, offset: Int = 0) {
        self.items = items
        self.total = total
        self.hasMore = hasMore
        self.offset = offset
    }
}

public enum ThumbnailSize: Hashable, Sendable {
    case small
    case medium
    case large

    /// Value accepted by `SYNO.Foto.Thumbnail`.
    public var apiValue: String {
        switch self {
        case .small: return "sm"
        case .medium: return "m"
        case .large: return "xl"
        }
    }

    /// Longest-edge pixel size used by the demo renderer and cache heuristics.
    public var pixelSize: Int {
        switch self {
        case .small: return 320
        case .medium: return 720
        case .large: return 1800
        }
    }
}
