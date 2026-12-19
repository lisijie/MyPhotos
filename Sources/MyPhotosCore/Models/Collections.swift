import Foundation

public struct PhotoAlbum: Identifiable, Hashable, Sendable, Decodable {
    public var id: Int
    public var name: String
    public var itemCount: Int
    public var ownerUserID: Int?
    public var shared: Bool
    public var type: String?
    public var startTime: Date?
    public var endTime: Date?
    public var createTime: Date?
    public var cover: PhotoItem?

    public init(id: Int, name: String, itemCount: Int = 0, ownerUserID: Int? = nil,
                shared: Bool = false, type: String? = nil, startTime: Date? = nil,
                endTime: Date? = nil, createTime: Date? = nil, cover: PhotoItem? = nil) {
        self.id = id
        self.name = name
        self.itemCount = itemCount
        self.ownerUserID = ownerUserID
        self.shared = shared
        self.type = type
        self.startTime = startTime
        self.endTime = endTime
        self.createTime = createTime
        self.cover = cover
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeIntIfPresent(forKey: .id) ?? 0
        name = c.decodeLosslessStringIfPresent(forKey: .name) ?? "未命名相簿"
        itemCount = c.decodeIntIfPresent(forKey: .itemCount) ?? 0
        ownerUserID = c.decodeIntIfPresent(forKey: .ownerUserID)
        shared = c.decodeBoolIfPresent(forKey: .shared) ?? false
        type = c.decodeLosslessStringIfPresent(forKey: .type)
        startTime = c.decodeDoubleIfPresent(forKey: .startTime).map { Date(timeIntervalSince1970: $0) }
        endTime = c.decodeDoubleIfPresent(forKey: .endTime).map { Date(timeIntervalSince1970: $0) }
        createTime = c.decodeDoubleIfPresent(forKey: .createTime).map { Date(timeIntervalSince1970: $0) }
        cover = nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, shared, type, cover
        case itemCount = "item_count"
        case ownerUserID = "owner_user_id"
        case startTime = "start_time"
        case endTime = "end_time"
        case createTime = "create_time"
    }

    public var isConditionAlbum: Bool { type == "condition" }
}

public struct PhotoFolder: Identifiable, Hashable, Sendable, Decodable {
    public var id: Int
    public var name: String
    public var parentID: Int?
    public var ownerUserID: Int?
    public var shared: Bool
    public var space: PhotoSpace = .personal
    public var itemCount: Int?

    public init(id: Int, name: String, parentID: Int? = nil, ownerUserID: Int? = nil,
                shared: Bool = false, space: PhotoSpace = .personal, itemCount: Int? = nil) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.ownerUserID = ownerUserID
        self.shared = shared
        self.space = space
        self.itemCount = itemCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeIntIfPresent(forKey: .id) ?? 0
        name = c.decodeLosslessStringIfPresent(forKey: .name) ?? "未命名文件夹"
        parentID = c.decodeIntIfPresent(forKey: .parent)
        ownerUserID = c.decodeIntIfPresent(forKey: .ownerUserID)
        shared = c.decodeBoolIfPresent(forKey: .shared) ?? false
        space = .personal
        itemCount = nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, parent, shared
        case ownerUserID = "owner_user_id"
    }

    /// The API returns full paths like "/2024/Trip"; the sidebar wants the leaf.
    public var displayName: String {
        let leaf = (name as NSString).lastPathComponent
        return leaf.isEmpty || leaf == "/" ? "所有文件夹" : leaf
    }

    public var fullPath: String {
        name.hasPrefix("/") ? name : "/" + name
    }

    public var depth: Int {
        name.split(separator: "/").count - 1
    }
}

public struct PhotoPerson: Identifiable, Hashable, Sendable, Decodable {
    public var id: Int
    public var name: String
    public var itemCount: Int
    public var cover: PhotoItem?
    public var coverID: Int?
    /// `additional.thumbnail.cache_key` from `Browse.Person.list`.
    /// Person thumbnails are requested with `type="person"` and this key.
    public var thumbnailCacheKey: String?

    public init(id: Int, name: String, itemCount: Int = 0, cover: PhotoItem? = nil,
                coverID: Int? = nil, thumbnailCacheKey: String? = nil) {
        self.id = id
        self.name = name
        self.itemCount = itemCount
        self.cover = cover
        self.coverID = coverID
        self.thumbnailCacheKey = thumbnailCacheKey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeIntIfPresent(forKey: .id) ?? 0
        name = c.decodeLosslessStringIfPresent(forKey: .name) ?? "未命名"
        itemCount = c.decodeIntIfPresent(forKey: .itemCount)
            ?? c.decodeIntIfPresent(forKey: .count) ?? 0
        cover = nil
        coverID = c.decodeIntIfPresent(forKey: .coverID)
        thumbnailCacheKey = try? c.decodeIfPresent(PersonAdditional.self, forKey: .additional)?
            .thumbnail?.cacheKey
    }

    enum CodingKeys: String, CodingKey {
        case id, name, count, additional
        case itemCount = "item_count"
        case coverID = "cover"
    }

    private struct PersonAdditional: Decodable {
        let thumbnail: PhotoThumbnailInfo?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            thumbnail = try? c.decodeIfPresent(PhotoThumbnailInfo.self, forKey: .thumbnail)
        }

        enum CodingKeys: String, CodingKey { case thumbnail }
    }

    public var displayName: String {
        name.isEmpty || name == "Unnamed" ? "未命名人物" : name
    }
}

public struct PersonPage: Sendable {
    public var people: [PhotoPerson]
    /// Total from `Browse.Person.count`. The list and count methods use
    /// different `show_more` values, so this can exceed `people.count`.
    public var total: Int

    public init(people: [PhotoPerson], total: Int) {
        self.people = people
        self.total = total
    }
}
