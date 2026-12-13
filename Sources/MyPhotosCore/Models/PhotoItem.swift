import Foundation

public enum PhotoItemType: String, Codable, Hashable, Sendable {
    case photo
    case video
    case live

    public init(rawAPIType: String) {
        switch rawAPIType.lowercased() {
        case "video": self = .video
        case "live": self = .live
        default: self = .photo
        }
    }
}

public struct PhotoResolution: Hashable, Sendable, Decodable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        width = c.decodeIntIfPresent(forKey: .width) ?? 0
        height = c.decodeIntIfPresent(forKey: .height) ?? 0
    }

    enum CodingKeys: String, CodingKey { case width, height }

    public var aspectRatio: Double {
        guard height > 0 else { return 1 }
        return Double(width) / Double(height)
    }

    public var isLandscape: Bool { width >= height }
}

public struct PhotoThumbnailInfo: Hashable, Sendable, Decodable {
    public var cacheKey: String?
    public var unitID: Int?
    public var small: String?
    public var medium: String?
    public var large: String?
    public var preview: String?

    public init(cacheKey: String? = nil, unitID: Int? = nil,
                small: String? = "ready", medium: String? = "ready",
                large: String? = "ready", preview: String? = "ready") {
        self.cacheKey = cacheKey
        self.unitID = unitID
        self.small = small
        self.medium = medium
        self.large = large
        self.preview = preview
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cacheKey = c.decodeLosslessStringIfPresent(forKey: .cacheKey)
        unitID = c.decodeIntIfPresent(forKey: .unitID)
        small = c.decodeLosslessStringIfPresent(forKey: .small)
        medium = c.decodeLosslessStringIfPresent(forKey: .medium)
        large = c.decodeLosslessStringIfPresent(forKey: .large)
        preview = c.decodeLosslessStringIfPresent(forKey: .preview)
    }

    enum CodingKeys: String, CodingKey {
        case cacheKey = "cache_key"
        case unitID = "unit_id"
        case small = "sm"
        case medium = "m"
        case large = "xl"
        case preview = "preview"
    }
}

public struct PhotoEXIF: Hashable, Sendable, Decodable {
    public var camera: String?
    public var lens: String?
    public var aperture: String?
    public var exposureTime: String?
    public var iso: String?
    public var focalLength: String?
    public var software: String?

    public init(camera: String? = nil, lens: String? = nil, aperture: String? = nil,
                exposureTime: String? = nil, iso: String? = nil,
                focalLength: String? = nil, software: String? = nil) {
        self.camera = camera
        self.lens = lens
        self.aperture = aperture
        self.exposureTime = exposureTime
        self.iso = iso
        self.focalLength = focalLength
        self.software = software
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        camera = c.decodeLosslessStringIfPresent(forKey: .camera)
        lens = c.decodeLosslessStringIfPresent(forKey: .lens)
        aperture = c.decodeLosslessStringIfPresent(forKey: .aperture)
        exposureTime = c.decodeLosslessStringIfPresent(forKey: .exposureTime)
        iso = c.decodeLosslessStringIfPresent(forKey: .iso)
        focalLength = c.decodeLosslessStringIfPresent(forKey: .focalLength)
        software = c.decodeLosslessStringIfPresent(forKey: .software)
    }

    enum CodingKeys: String, CodingKey {
        case camera, lens, aperture
        case exposureTime = "exposure_time"
        case iso
        case focalLength = "focal_length"
        case software
    }

    public var isEmpty: Bool {
        [camera, lens, aperture, exposureTime, iso, focalLength]
            .allSatisfy { $0?.isEmpty ?? true }
    }
}

public struct PhotoGPS: Hashable, Sendable, Decodable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        latitude = c.decodeDoubleIfPresent(forKey: .latitude) ?? 0
        longitude = c.decodeDoubleIfPresent(forKey: .longitude) ?? 0
    }

    enum CodingKeys: String, CodingKey { case latitude, longitude }

    public var coordinateText: String {
        String(format: "%.4f, %.4f", latitude, longitude)
    }
}

public struct PhotoAddress: Hashable, Sendable, Decodable {
    public var city: String?
    public var town: String?
    public var village: String?
    public var county: String?
    public var district: String?
    public var state: String?
    public var country: String?
    public var landmark: String?
    public var route: String?

    public init(city: String? = nil, town: String? = nil, village: String? = nil,
                county: String? = nil, district: String? = nil, state: String? = nil,
                country: String? = nil, landmark: String? = nil, route: String? = nil) {
        self.city = city
        self.town = town
        self.village = village
        self.county = county
        self.district = district
        self.state = state
        self.country = country
        self.landmark = landmark
        self.route = route
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        city = c.decodeLosslessStringIfPresent(forKey: .city)
        town = c.decodeLosslessStringIfPresent(forKey: .town)
        village = c.decodeLosslessStringIfPresent(forKey: .village)
        county = c.decodeLosslessStringIfPresent(forKey: .county)
        district = c.decodeLosslessStringIfPresent(forKey: .district)
        state = c.decodeLosslessStringIfPresent(forKey: .state)
        country = c.decodeLosslessStringIfPresent(forKey: .country)
        landmark = c.decodeLosslessStringIfPresent(forKey: .landmark)
        route = c.decodeLosslessStringIfPresent(forKey: .route)
    }

    enum CodingKeys: String, CodingKey {
        case city, town, village, county, district, state, country, landmark, route
    }

    /// Human readable, de-duplicated place name, e.g. "京都 · 日本".
    public var displayText: String {
        var parts: [String] = []
        for value in [landmark, district, city ?? town ?? village, county, state, country] {
            guard let value, !value.isEmpty, !parts.contains(value) else { continue }
            parts.append(value)
        }
        return parts.joined(separator: " · ")
    }
}

public struct PhotoTag: Hashable, Sendable, Decodable, Identifiable {
    public var id: Int?
    public var name: String?

    public init(id: Int? = nil, name: String? = nil) {
        self.id = id
        self.name = name
    }
}

public struct PhotoPersonRef: Hashable, Sendable, Decodable, Identifiable {
    public var id: Int?
    public var name: String?

    public init(id: Int? = nil, name: String? = nil) {
        self.id = id
        self.name = name
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeIntIfPresent(forKey: .id)
        name = c.decodeLosslessStringIfPresent(forKey: .name)
    }

    enum CodingKeys: String, CodingKey { case id, name }
}

public struct PhotoVideoMeta: Hashable, Sendable, Decodable {
    public var duration: Double?
    public var codec: String?

    public init(duration: Double? = nil, codec: String? = nil) {
        self.duration = duration
        self.codec = codec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Synology returns video_meta.duration in milliseconds.
        if let milliseconds = c.decodeDoubleIfPresent(forKey: .durationMS) {
            duration = milliseconds / 1000
        } else if let raw = c.decodeDoubleIfPresent(forKey: .duration) {
            duration = raw / 1000
        } else {
            duration = nil
        }
        codec = c.decodeLosslessStringIfPresent(forKey: .codec)
    }

    enum CodingKeys: String, CodingKey {
        case duration
        case durationMS = "duration_ms"
        case codec
    }
}

public struct PhotoItemAdditional: Hashable, Sendable, Decodable {
    public var thumbnail: PhotoThumbnailInfo?
    public var resolution: PhotoResolution?
    public var orientation: Int?
    public var exif: PhotoEXIF?
    public var tags: [PhotoTag]
    public var itemDescription: String?
    public var gps: PhotoGPS?
    public var address: PhotoAddress?
    public var videoMeta: PhotoVideoMeta?
    public var persons: [PhotoPersonRef]
    public var favorite: Bool?

    public init(thumbnail: PhotoThumbnailInfo? = nil,
                resolution: PhotoResolution? = nil,
                orientation: Int? = nil,
                exif: PhotoEXIF? = nil,
                tags: [PhotoTag] = [],
                itemDescription: String? = nil,
                gps: PhotoGPS? = nil,
                address: PhotoAddress? = nil,
                videoMeta: PhotoVideoMeta? = nil,
                persons: [PhotoPersonRef] = [],
                favorite: Bool? = nil) {
        self.thumbnail = thumbnail
        self.resolution = resolution
        self.orientation = orientation
        self.exif = exif
        self.tags = tags
        self.itemDescription = itemDescription
        self.gps = gps
        self.address = address
        self.videoMeta = videoMeta
        self.persons = persons
        self.favorite = favorite
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        thumbnail = try? c.decodeIfPresent(PhotoThumbnailInfo.self, forKey: .thumbnail)
        resolution = try? c.decodeIfPresent(PhotoResolution.self, forKey: .resolution)
        orientation = c.decodeIntIfPresent(forKey: .orientation)
        exif = try? c.decodeIfPresent(PhotoEXIF.self, forKey: .exif)
        tags = (try? c.decodeIfPresent(FlexibleArray<PhotoTag>.self, forKey: .tag))?.elements ?? []
        itemDescription = c.decodeLosslessStringIfPresent(forKey: .description)
        gps = try? c.decodeIfPresent(PhotoGPS.self, forKey: .gps)
        address = try? c.decodeIfPresent(PhotoAddress.self, forKey: .address)
        videoMeta = try? c.decodeIfPresent(PhotoVideoMeta.self, forKey: .videoMeta)
        persons = (try? c.decodeIfPresent(FlexibleArray<PhotoPersonRef>.self, forKey: .person))?.elements ?? []
        favorite = c.decodeBoolIfPresent(forKey: .favorite)
    }

    enum CodingKeys: String, CodingKey {
        case thumbnail, resolution, orientation, exif, description, gps, address
        case tag
        case videoMeta = "video_meta"
        case person
        case favorite
    }
}

public struct PhotoItem: Identifiable, Hashable, Sendable, Decodable {
    public var id: Int
    public var filename: String
    public var filesize: Int64
    public var folderID: Int?
    public var time: Date
    public var indexedTime: Date?
    public var type: PhotoItemType
    public var liveType: String?
    public var ownerUserID: Int?
    public var additional: PhotoItemAdditional?
    /// Some server versions expose the flag at the item root; usually favorites
    /// are tracked through `SYNO.Foto.Favorite`.
    public var favorite: Bool?

    public var space: PhotoSpace = .personal
    /// Cache/invalidation discriminator for the local thumbnail store.
    public var cacheNamespace: String = ""

    public init(id: Int, filename: String, filesize: Int64 = 0, folderID: Int? = nil,
                time: Date, indexedTime: Date? = nil, type: PhotoItemType = .photo,
                liveType: String? = nil, ownerUserID: Int? = nil,
                additional: PhotoItemAdditional? = nil, favorite: Bool? = nil,
                space: PhotoSpace = .personal, cacheNamespace: String = "") {
        self.id = id
        self.filename = filename
        self.filesize = filesize
        self.folderID = folderID
        self.time = time
        self.indexedTime = indexedTime
        self.type = type
        self.liveType = liveType
        self.ownerUserID = ownerUserID
        self.additional = additional
        self.favorite = favorite
        self.space = space
        self.cacheNamespace = cacheNamespace
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeIntIfPresent(forKey: .id) ?? 0
        filename = c.decodeLosslessStringIfPresent(forKey: .filename) ?? "未命名"
        filesize = Int64(c.decodeLosslessStringIfPresent(forKey: .filesize) ?? "0") ?? 0
        folderID = c.decodeIntIfPresent(forKey: .folderID)
        let rawTime = c.decodeDoubleIfPresent(forKey: .time) ?? 0
        time = Date(timeIntervalSince1970: rawTime)
        if let rawIndexed = c.decodeDoubleIfPresent(forKey: .indexedTime) {
            indexedTime = Date(timeIntervalSince1970: rawIndexed > 1_000_000_000_000 ? rawIndexed / 1000 : rawIndexed)
        } else {
            indexedTime = nil
        }
        type = PhotoItemType(rawAPIType: c.decodeLosslessStringIfPresent(forKey: .type) ?? "photo")
        liveType = c.decodeLosslessStringIfPresent(forKey: .liveType)
        ownerUserID = c.decodeIntIfPresent(forKey: .ownerUserID)
        additional = try? c.decodeIfPresent(PhotoItemAdditional.self, forKey: .additional)
        favorite = c.decodeBoolIfPresent(forKey: .favorite)
        space = .personal
        cacheNamespace = ""
    }

    enum CodingKeys: String, CodingKey {
        case id, filename, filesize, time, type, additional, favorite
        case folderID = "folder_id"
        case indexedTime = "indexed_time"
        case liveType = "live_type"
        case ownerUserID = "owner_user_id"
    }

    public var isVideo: Bool { type == .video }
    public var isLivePhoto: Bool { type == .live || liveType != nil }
    public var isPhoto: Bool { type != .video }

    public var baseName: String {
        (filename as NSString).deletingPathExtension
    }

    public var fileExtension: String {
        (filename as NSString).pathExtension.lowercased()
    }

    public var resolution: PhotoResolution? { additional?.resolution }
    public var exif: PhotoEXIF? { additional?.exif }
    public var address: PhotoAddress? { additional?.address }
    public var thumbnailInfo: PhotoThumbnailInfo? { additional?.thumbnail }
    public var cacheKey: String? { additional?.thumbnail?.cacheKey }

    /// Synology's list `id` is not always the media unit ID. Thumbnails,
    /// downloads and streaming must use the unit ID from the thumbnail block.
    public var unitID: Int { additional?.thumbnail?.unitID ?? id }

    public var duration: TimeInterval? {
        if let duration = additional?.videoMeta?.duration, duration > 0 { return duration }
        return nil
    }

    public var aspectRatio: Double {
        if let resolution, resolution.height > 0 { return resolution.aspectRatio }
        return 1
    }

    public var locationText: String? {
        let text = additional?.address?.displayText
        return (text?.isEmpty ?? true) ? nil : text
    }

    public var cacheKeyString: String {
        let taken = Int(time.timeIntervalSince1970)
        return "\(cacheNamespace)-\(space.rawValue)-\(id)-\(taken)-\(cacheKey ?? "none")"
    }

    /// Stable identifier that changes when the item is re-indexed.
    public var stableKey: String { "\(space.rawValue)-\(id)" }
}
