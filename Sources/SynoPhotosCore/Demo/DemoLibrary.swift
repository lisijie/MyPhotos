import Foundation

/// In-memory demo library used by "浏览演示图库". It is deterministic apart from
/// being anchored to the current date, so screenshots and QA are repeatable.
public final class DemoLibrary: @unchecked Sendable {
    public static let shared = DemoLibrary()

    public let items: [PhotoItem]
    public let albums: [PhotoAlbum]
    public let folders: [PhotoFolder]
    public let people: [PhotoPerson]
    public let initialFavoriteIDs: Set<Int>

    private let albumsByID: [Int: PhotoAlbum]
    private let folderItems: [Int: [Int]]
    private let albumItems: [Int: [Int]]
    private let personItems: [Int: [Int]]
    private let teamItemIDs: Set<Int>
    private let itemsByID: [Int: PhotoItem]

    private init() {
        var rng = SplitMix64(seed: 0xC0FFEE_2026)
        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current

        let locations: [(String, String, String?, Double, Double)] = [
            ("京都", "日本", "清水寺", 35.0116, 135.7681),
            ("雷克雅未克", "冰岛", "哈尔格林姆斯教堂", 64.1466, -21.9426),
            ("上海", "中国", "外滩", 31.2304, 121.4737),
            ("杭州", "中国", "西湖", 30.2741, 120.1551),
            ("大理", "中国", "洱海", 25.6065, 100.2676),
            ("厦门", "中国", "沙坡尾", 24.4798, 118.0894),
            ("东京", "日本", "代官山", 35.6762, 139.6503),
            ("因特拉肯", "瑞士", "图恩湖", 46.6863, 7.8632),
            ("阿那亚", "中国", "孤独图书馆", 39.7333, 119.3167),
            ("巴黎", "法国", "塞纳河", 48.8566, 2.3522),
            ("香港", "中国", "坚尼地城", 22.3193, 114.1694),
            ("阿勒泰", "中国", "禾木村", 47.8449, 88.1396),
        ]

        let cameras: [(String, String, String, String, String, String, String)] = [
            ("iPhone 16 Pro", "iPhone 16 Pro 主摄", "f/1.78", "1/250", "64", "24 mm", "HEIC"),
            ("Fujifilm X-T5", "XF23mmF1.4 R LM WR", "f/2.8", "1/500", "125", "23 mm", "JPG"),
            ("Sony ILCE-7M4", "FE 24-70mm F2.8 GM II", "f/4", "1/800", "200", "50 mm", "ARW"),
            ("DJI Mini 4 Pro", "24 mm 广角", "f/1.7", "1/320", "100", "24 mm", "DNG"),
            ("Canon EOS R5", "RF 50mm F1.2 L USM", "f/1.6", "1/160", "400", "50 mm", "CR3"),
            ("Leica Q3", "Summilux 28mm", "f/2.0", "1/1000", "100", "28 mm", "DNG"),
        ]

        let descriptions = [
            "傍晚的风把云吹成了粉色。",
            "海水比想象中更冷，但很清澈。",
            "在巷子里迷路，遇到一整面墙的光。",
            "等一场落日，最后等来了整片橘色。",
            "雨后空气很好闻，山脊线很清楚。",
            "临时起意的一次散步，走了两个小时。",
            "胶片洗出来才发现，这一张过曝得刚刚好。",
            "屋顶上晒着太阳，猫在旁边睡了一下午。",
            "早餐是一杯手冲和一个刚出炉的可颂。",
            "雪落在屋檐上，整个世界都安静了。",
            "很普通的一天，但想记下来。",
            "从山顶往下看，城市像一块发光的电路板。",
            "朋友说这道菜要趁热吃。",
            "车窗外的风景太快，只来得及按一次快门。",
            "旅行的最后一天，把没走完的街走完了。",
        ]

        let tags = ["旅行", "日常", "风景", "人像", "胶片", "海滩", "城市", "山", "食物", "夜景"]

        // Time clusters (days-ago start, span, count) roughly modelling trips.
        let clusters: [(Int, Int, Int)] = [
            (1, 10, 10),
            (18, 7, 6),
            (55, 16, 8),
            (110, 24, 9),
            (210, 12, 7),
            (310, 30, 10),
            (470, 40, 9),
            (650, 25, 7),
            (860, 55, 10),
            (1080, 40, 8),
        ]

        var builtItems: [PhotoItem] = []
        var favoriteIDs: Set<Int> = []
        var teamIDs: Set<Int> = []
        var folderIndexByItem: [Int: Int] = [:]
        var itemIndex = 0

        for (clusterIndex, cluster) in clusters.enumerated() {
            for slot in 0..<cluster.2 {
                let daysAgo = cluster.0 + Int(rng.unit() * CGFloat(cluster.1))
                guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: day)
                components.hour = 7 + Int(rng.next() % 14)
                components.minute = Int(rng.next() % 60)
                components.second = Int(rng.next() % 60)
                guard let takenAt = calendar.date(from: components) else { continue }

                let id = 10_000 + itemIndex
                let cameraTuple = cameras[itemIndex % cameras.count]
                let location = locations[(clusterIndex * 3 + slot) % locations.count]
                let isVideo = itemIndex % 13 == 3
                let isLive = !isVideo && itemIndex % 11 == 5
                let fileType = isVideo ? "MOV" : cameraTuple.6
                let filename: String
                switch cameraTuple.0 {
                case "iPhone 16 Pro":
                    filename = "IMG_\(String(format: "%04d", 2100 + itemIndex)).\(fileType)"
                case "Canon EOS R5":
                    filename = "IMG_\(String(format: "%04d", 7300 + itemIndex)).\(fileType)"
                case "Leica Q3":
                    filename = "L\(String(format: "%07d", 100000 + itemIndex)).\(fileType)"
                case "DJI Mini 4 Pro":
                    filename = "DJI_\(String(format: "%04d", 1200 + itemIndex)).\(fileType)"
                case "Sony ILCE-7M4":
                    filename = "DSC0\(String(format: "%04d", 4100 + itemIndex)).\(fileType)"
                default:
                    filename = "DSCF\(String(format: "%04d", 8600 + itemIndex)).\(fileType)"
                }

                let isLandscape = itemIndex % 5 != 2
                let width = isLandscape ? (isVideo ? 3840 : 4032) : (isVideo ? 2160 : 3024)
                let height = isLandscape ? (isVideo ? 2160 : 3024) : (isVideo ? 3840 : 4032)
                let seed = UInt64(90_000 + itemIndex * 7919)
                let thumbCacheKey = "\(id)_\(Int(takenAt.timeIntervalSince1970))"

                let resolution = PhotoResolution(width: width, height: height)
                var thumbnail = PhotoThumbnailInfo(cacheKey: thumbCacheKey, unitID: id)
                thumbnail.large = "ready"
                let exif = PhotoEXIF(
                    camera: cameraTuple.0,
                    lens: cameraTuple.1,
                    aperture: cameraTuple.2,
                    exposureTime: cameraTuple.3,
                    iso: cameraTuple.4,
                    focalLength: cameraTuple.5,
                    software: cameraTuple.0.contains("iPhone") ? "iOS 19.2" : "1.32"
                )
                let gps = PhotoGPS(latitude: location.3, longitude: location.4)
                let address = PhotoAddress(city: location.0, district: location.2, country: location.1)
                let itemTags = [
                    PhotoTag(id: itemIndex % tags.count, name: tags[itemIndex % tags.count]),
                    PhotoTag(id: (itemIndex + 3) % tags.count, name: tags[(itemIndex + 3) % tags.count]),
                ]
                let videoMeta = isVideo ? PhotoVideoMeta(duration: Double(8 + Int(rng.next() % 110)), codec: "HEVC") : nil
                let additional = PhotoItemAdditional(
                    thumbnail: thumbnail,
                    resolution: resolution,
                    orientation: isLandscape ? 1 : 6,
                    exif: exif,
                    tags: itemTags,
                    itemDescription: descriptions[itemIndex % descriptions.count],
                    gps: gps,
                    address: address,
                    videoMeta: videoMeta
                )

                var item = PhotoItem(
                    id: id,
                    filename: filename,
                    filesize: Int64((isVideo ? 18_000_000 : 3_500_000) + Int(rng.unit() * 12_000_000)),
                    folderID: nil,
                    time: takenAt,
                    indexedTime: takenAt.addingTimeInterval(Double(3600 + rng.next() % 7200)),
                    type: isVideo ? .video : (isLive ? .live : .photo),
                    liveType: isLive ? "photo" : nil,
                    ownerUserID: 2,
                    additional: additional,
                    space: .personal,
                    cacheNamespace: "demo"
                )
                item.additional?.favorite = itemIndex % 9 == 2
                if itemIndex % 9 == 2 { favoriteIDs.insert(id) }
                if itemIndex % 6 == 3 { teamIDs.insert(id) }

                // Folder assignment: year folder, with special trips.
                let year = calendar.component(.year, from: takenAt)
                let folderID: Int
                if itemIndex % 29 == 7 {
                    folderID = 14 // 家庭
                } else if itemIndex % 17 == 5 {
                    folderID = 13 // 旅行
                } else {
                    folderID = 10 + max(0, 2026 - year)
                }
                folderIndexByItem[id] = folderID
                item.folderID = folderID

                builtItems.append(item)
                itemIndex += 1
            }
        }

        builtItems.sort { $0.time > $1.time }
        let itemLookup = Dictionary(uniqueKeysWithValues: builtItems.map { ($0.id, $0) })
        self.items = builtItems
        self.itemsByID = itemLookup
        self.teamItemIDs = teamIDs
        self.initialFavoriteIDs = favoriteIDs

        // Albums
        func pickItems(_ indices: [Int]) -> [PhotoItem] {
            indices.compactMap { index in
                guard index >= 0, index < builtItems.count else { return nil }
                return builtItems[index]
            }
        }
        let albumSpecs: [(String, [Int], Int)] = [
            ("冰岛环岛 2025", Array(builtItems.indices.filter { $0 % 23 < 4 }).prefix(18).map { $0 }, 0),
            ("城市漫步", Array(builtItems.indices.filter { $0 % 4 == 1 }).prefix(24).map { $0 }, 1),
            ("夏日海边", Array(builtItems.indices.filter { $0 % 5 == 2 }).prefix(16).map { $0 }, 2),
            ("家的日常", Array(builtItems.indices.filter { $0 % 7 == 3 }).prefix(14).map { $0 }, 3),
            ("胶片练习", Array(builtItems.indices.filter { $0 % 6 == 4 }).prefix(15).map { $0 }, 4),
            ("札幌雪国", Array(builtItems.indices.filter { $0 % 9 >= 6 }).prefix(12).map { $0 }, 5),
            ("山里来信", Array(builtItems.indices.filter { $0 % 8 >= 5 }).prefix(11).map { $0 }, 6),
        ]
        var albumList: [PhotoAlbum] = []
        var membership: [Int: [Int]] = [:]
        var albumCoverMap: [Int: PhotoItem] = [:]
        for (index, spec) in albumSpecs.enumerated() {
            let albumID = 500 + index
            let selected = pickItems(spec.1)
            albumList.append(PhotoAlbum(
                id: albumID,
                name: spec.0,
                itemCount: selected.count,
                ownerUserID: 2,
                shared: false,
                type: "normal",
                startTime: selected.map(\.time).min(),
                endTime: selected.map(\.time).max(),
                createTime: Date().addingTimeInterval(-Double(1000 + index * 86_400)),
                cover: selected.first
            ))
            membership[albumID] = selected.map(\.id)
            albumCoverMap[albumID] = selected.first
        }
        self.albums = albumList
        self.albumsByID = Dictionary(uniqueKeysWithValues: albumList.map { ($0.id, $0) })
        self.albumItems = membership

        // Folders
        let folderSpecs: [(Int, String, Int?)] = [
            (10, "/2026", nil),
            (11, "/2025", nil),
            (12, "/2024", nil),
            (13, "/旅行", nil),
            (14, "/家庭", nil),
            (20, "/2026/冬日", 10),
            (21, "/2026/春节", 10),
            (22, "/2025/环岛", 11),
            (23, "/2025/夏天", 11),
            (24, "/2024/秋天", 12),
        ]
        self.folders = folderSpecs.map { spec in
            PhotoFolder(id: spec.0, name: spec.1, parentID: spec.2,
                        ownerUserID: 2, shared: false, space: .personal,
                        itemCount: folderIndexByItem.values.filter { $0 == spec.0 }.count)
        }

        // Add a handful of items to the trip folders for a richer tree.
        var folderItems: [Int: [Int]] = [:]
        for (id, folderID) in folderIndexByItem {
            folderItems[folderID, default: []].append(id)
            if let year = itemLookup[id].map({ calendar.component(.year, from: $0.time) }) {
                let childID: Int
                switch year {
                case 2026: childID = id % 2 == 0 ? 20 : 21
                case 2025: childID = id % 3 == 0 ? 22 : 23
                default: childID = 24
                }
                if folderID == 10 + max(0, 2026 - year) {
                    folderItems[childID, default: []].append(id)
                }
            }
        }
        self.folderItems = folderItems

        // People
        let personNames = ["小满", "阿哲", "妈妈", "团子", "外婆"]
        var peopleList: [PhotoPerson] = []
        var personMembership: [Int: [Int]] = [:]
        for (index, name) in personNames.enumerated() {
            let personID = 700 + index
            let members = builtItems.enumerated().filter { entry in
                entry.offset % 11 == index * 2 || entry.offset % 17 == index
            }.map { $0.element }
            let limited = Array(members.prefix(26))
            peopleList.append(PhotoPerson(
                id: personID,
                name: name,
                itemCount: limited.count,
                cover: limited.first
            ))
            personMembership[personID] = limited.map(\.id)
        }
        self.people = peopleList
        self.personItems = personMembership
    }

    // MARK: - Queries

    public func allItems(space: PhotoSpace) -> [PhotoItem] {
        switch space {
        case .personal:
            return items
        case .team:
            return items.filter { teamItemIDs.contains($0.id) }.map {
                var copy = $0
                copy.space = .team
                return copy
            }
        }
    }

    public func items(forAlbum id: Int) -> [PhotoItem] {
        (albumItems[id] ?? []).compactMap { itemsByID[$0] }
    }

    public func items(forFolder id: Int, includingChildren: Bool = true) -> [PhotoItem] {
        var ids = folderItems[id] ?? []
        if includingChildren {
            for folder in folders where folder.parentID == id {
                ids.append(contentsOf: folderItems[folder.id] ?? [])
            }
        }
        return Array(Set(ids)).compactMap { itemsByID[$0] }.sorted { $0.time > $1.time }
    }

    public func items(forPerson id: Int) -> [PhotoItem] {
        (personItems[id] ?? []).compactMap { itemsByID[$0] }
    }

    public func album(id: Int) -> PhotoAlbum? { albumsByID[id] }

    public func teamCount() -> Int { teamItemIDs.count }

    public func coverItem(forAlbum id: Int) -> PhotoItem? {
        items(forAlbum: id).first
    }
}
