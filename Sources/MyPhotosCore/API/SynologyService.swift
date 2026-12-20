import Foundation

/// Live Synology Photos client. Talks to the unofficial `SYNO.Foto.*` and
/// `SYNO.FotoTeam.*` web APIs exposed by DSM 7 / Synology Photos.
public actor SynologyService: PhotoLibraryService {

    // MARK: - Configuration

    public struct Configuration: Sendable {
        public var server: URL
        public var username: String
        public var password: String
        public var allowSelfSigned: Bool

        public init(server: URL, username: String, password: String, allowSelfSigned: Bool) {
            self.server = server
            self.username = username
            self.password = password
            self.allowSelfSigned = allowSelfSigned
        }
    }

    public nonisolated let accountTitle: String
    public nonisolated let isDemo: Bool = false
    public nonisolated let baseURL: URL
    public nonisolated let username: String

    private let password: String
    private let allowSelfSigned: Bool
    private let namespace: String
    private let roots: [URL]
    private let session: URLSession
    private let decoder = JSONDecoder.synology()

    private var photoRoot: URL?
    private var sid: String?
    private var synoToken: String?
    private var loginTask: Task<Void, Error>?
    private var favoriteCache: [PhotoSpace: Set<Int>] = [:]
    private var webThumbnailRouteUnavailable = false

    // MARK: - Init

    public init(configuration: Configuration) throws {
        try self.init(configuration: configuration, session: nil)
    }

    /// Test seam: allows injecting a URLSession backed by a mock protocol.
    init(configuration: Configuration, session injectedSession: URLSession?) throws {
        let normalized = try Self.normalizedBaseURL(configuration.server)
        self.baseURL = normalized
        self.username = configuration.username
        self.password = configuration.password
        self.allowSelfSigned = configuration.allowSelfSigned
        self.accountTitle = "\(configuration.username) · \(normalized.host ?? "")"
        self.namespace = "live-\(normalized.host ?? "nas")-\(configuration.username)"

        var candidateRoots: [URL] = []
        let base = normalized.appendingPathComponent("webapi")
        candidateRoots.append(base)
        candidateRoots.append(normalized.appendingPathComponent("photo/webapi"))
        var seen = Set<String>()
        self.roots = candidateRoots.filter { seen.insert($0.absoluteString).inserted }

        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = 45
        sessionConfiguration.timeoutIntervalForResource = 300
        sessionConfiguration.httpShouldSetCookies = false
        sessionConfiguration.httpCookieStorage = nil
        sessionConfiguration.requestCachePolicy = .reloadIgnoringLocalCacheData
        sessionConfiguration.urlCache = nil
        if !configuration.allowSelfSigned {
            sessionConfiguration.tlsMinimumSupportedProtocolVersion = .TLSv12
        }
        if let injectedSession {
            self.session = injectedSession
        } else {
            let delegate = SynologyTrustDelegate(
                allowSelfSigned: configuration.allowSelfSigned,
                host: normalized.host
            )
            self.session = URLSession(configuration: sessionConfiguration,
                                     delegate: delegate, delegateQueue: nil)
        }
    }

    // MARK: - URL normalization

    public static func normalizedBaseURL(_ raw: URL) throws -> URL {
        var string = raw.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        if string.isEmpty { throw SynologyAuthError.invalidServer }
        if !string.contains("://") { string = "https://" + string }
        guard var components = URLComponents(string: string),
              let host = components.host, !host.isEmpty else {
            throw SynologyAuthError.invalidServer
        }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        for suffix in ["/webapi", "/photo"] where path.hasSuffix(suffix) {
            path.removeLast(suffix.count)
        }
        components.path = path
        components.query = nil
        components.fragment = nil
        components.scheme = (components.scheme ?? "https").lowercased()
        guard let url = components.url else { throw SynologyAuthError.invalidServer }
        return url
    }

    /// Convenience used by the login form.
    public static func normalizedBaseURL(from string: String) throws -> URL {
        var value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { throw SynologyAuthError.invalidServer }
        if !value.contains("://") { value = "https://" + value }
        guard let url = URL(string: value) else { throw SynologyAuthError.invalidServer }
        return try normalizedBaseURL(url)
    }

    // MARK: - Authentication

    public func authenticate(otpCode: String? = nil) async throws {
        if otpCode == nil, sid != nil, photoRoot != nil { return }
        if otpCode == nil, let existing = loginTask {
            try await existing.value
            return
        }
        let task = Task { try await self.performLogin(otpCode: otpCode) }
        loginTask = task
        do {
            try await task.value
            loginTask = nil
        } catch {
            loginTask = nil
            throw error
        }
    }

    private func ensureLoggedIn() async throws {
        if sid != nil, photoRoot != nil { return }
        try await authenticate()
        guard sid != nil else { throw SynologyAuthError.notConnected }
    }

    private func performLogin(otpCode: String?) async throws {
        sid = nil
        synoToken = nil
        photoRoot = nil
        favoriteCache = [:]

        var lastError: Error = SynologyAuthError.invalidServer
        for root in roots {
            let authURL = root.appendingPathComponent("auth.cgi")
            var params: [String: String] = [
                "api": "SYNO.API.Auth",
                "version": "6",
                "method": "login",
                "account": username,
                "passwd": password,
                "session": "webui",
                "format": "cookie",
                "enable_syno_token": "yes",
                "client": "browser",
            ]
            if let otpCode, !otpCode.isEmpty {
                params["otp_code"] = otpCode
            }

            do {
                let data = try await post(authURL, params: params, authorized: false)
                let envelope: LoginEnvelope
                do {
                    envelope = try decoder.decode(LoginEnvelope.self, from: data)
                } catch {
                    lastError = SynologyAuthError.invalidServer
                    continue
                }

                if envelope.success == true, let payload = envelope.data,
                   let sid = payload.sid, !sid.isEmpty {
                    self.sid = sid
                    self.synoToken = payload.synotoken
                    if await probe(root: root) {
                        photoRoot = root
                    } else {
                        for candidate in roots where candidate != root {
                            if await probe(root: candidate) {
                                photoRoot = candidate
                                break
                            }
                        }
                    }
                    if photoRoot == nil { photoRoot = root }
                    return
                }

                let code = envelope.error?.code ?? -1
                switch code {
                case 400:
                    throw SynologyAuthError.invalidCredentials
                case 401, 402:
                    throw SynologyAuthError.accountDisabled
                case 403, 404:
                    if let otpCode, !otpCode.isEmpty {
                        throw SynologyAuthError.otpInvalid
                    }
                    throw SynologyAuthError.otpRequired
                case 407:
                    throw SynologyAuthError.ipBlocked
                default:
                    throw SynologyAuthError.server(
                        code: code,
                        message: DSMServerError(code: code, api: "SYNO.API.Auth").localizedDescription
                    )
                }
            } catch let error as SynologyAuthError {
                switch error {
                case .invalidCredentials, .otpRequired, .otpInvalid, .accountDisabled, .ipBlocked:
                    throw error
                default:
                    lastError = error
                    continue
                }
            } catch {
                lastError = error
                continue
            }
        }

        if let authError = lastError as? SynologyAuthError { throw authError }
        throw SynologyAuthError.network(lastError.localizedDescription)
    }

    private func probe(root: URL) async -> Bool {
        let params: [String: String] = [
            "api": "SYNO.Foto.Browse.Item",
            "version": "1",
            "method": "list",
            "offset": "0",
            "limit": "1",
            "additional": "[\"thumbnail\"]",
        ]
        do {
            let url = entryURL(root: root, api: "SYNO.Foto.Browse.Item",
                               version: "1", method: "list")
            var probeParams = params
            probeParams.removeValue(forKey: "api")
            probeParams.removeValue(forKey: "version")
            probeParams.removeValue(forKey: "method")
            let data = try await post(url, params: probeParams, authorized: true)
            let envelope = try decoder.decode(SuccessEnvelope.self, from: data)
            if envelope.success == true { return true }
            if let code = envelope.error?.code, [102, 103, 104, 105].contains(code) {
                // 105 (permission) still means the Photos API lives at this
                // root, which is all the probe needs to know.
                return code == 105
            }
            return true
        } catch {
            return false
        }
    }

    public func signOut() async {
        guard let root = photoRoot ?? roots.first else { return }
        let params = [
            "api": "SYNO.API.Auth",
            "version": "6",
            "method": "logout",
            "session": "webui",
        ]
        _ = try? await post(root.appendingPathComponent("auth.cgi"),
                            params: params, authorized: true)
        sid = nil
        synoToken = nil
        photoRoot = nil
        favoriteCache = [:]
    }

    // MARK: - Browsing

    public func fetchItems(scope: LibraryScope, offset: Int, limit: Int) async throws -> ItemPage {
        try await ensureLoggedIn()
        switch scope {
        case .timeline(let space):
            return try await listPage(
                api: "\(space.apiPrefix).Browse.Item", space: space,
                params: [:], offset: offset, limit: limit
            )
        case .album(let id, _):
            // The Photos web client lists album items exclusively through the
            // personal-space Browse.Item API, passing the album id and the
            // default sort. Do not probe team-space or `id` aliases.
            //
            // Its request body JSON-encodes every parameter value, so the
            // string sort values are sent quoted (numeric ids are not).
            return try await listPage(
                api: "SYNO.Foto.Browse.Item", space: .personal,
                params: [
                    "album_id": String(id),
                    "sort_by": "\"takentime\"",
                    "sort_direction": "\"asc\"",
                ],
                offset: offset, limit: limit,
                additionalJSON: Self.albumAdditionalJSON
            )
        case .folder(let id, _, let space):
            return try await listPage(
                api: "\(space.apiPrefix).Browse.Item", space: space,
                params: ["folder_id": String(id), "sort_by": "takentime", "sort_direction": "asc"],
                offset: offset, limit: limit
            )
        case .person(let id, _, let space):
            return try await listPage(
                api: "\(space.apiPrefix).Browse.Item", space: space,
                params: ["person_id": String(id)],
                offset: offset, limit: limit
            )
        case .media(let kind, let space):
            return try await listPage(
                api: "\(space.apiPrefix).Browse.Item", space: space,
                params: ["type": kind.rawValue],
                offset: offset, limit: limit
            )
        case .favorites(let space):
            return try await favoritesPage(space: space, offset: offset, limit: limit)
        case .recentlyAdded(let space):
            return try await recentlyAddedPage(space: space, offset: offset, limit: limit)
        case .search(let keyword):
            return try await searchItems(keyword: keyword, space: .team,
                                         offset: offset, limit: limit)
        }
    }

    public func fetchAlbums() async throws -> [PhotoAlbum] {
        try await ensureLoggedIn()
        // Synology Photos 1.9.1 rejects sort_by=name on album list (120).
        let payload: AlbumListPayload = try await apiData(
            api: "SYNO.Foto.Browse.Album", method: "list",
            params: ["version": "5", "offset": "0", "limit": "500"]
        )
        return payload.list ?? []
    }

    public func addItemsToAlbum(_ albumID: Int, items: [PhotoItem]) async throws {
        guard !items.isEmpty else { return }
        try await ensureLoggedIn()
        var seen = Set<Int>()
        let unique = items.filter { seen.insert($0.id).inserted }
        let typed: [[String: Any]] = unique.map {
            ["id": $0.id, "type": $0.type.rawValue]
        }
        let asPhoto: [[String: Any]] = unique.map {
            ["id": $0.id, "type": $0.isVideo ? "video" : "photo"]
        }
        let ids = unique.map(\.id)
        let variants: [[String: String]] = [
            ["version": "1", "id": String(albumID), "item": try Self.jsonString(typed)],
            ["version": "1", "id": String(albumID), "item": try Self.jsonString(asPhoto)],
            ["version": "1", "id": String(albumID), "item": try Self.jsonString(ids)],
            ["version": "1", "id": String(albumID), "ids": try Self.jsonString(ids)],
        ]
        var lastError: Error?
        for params in variants {
            do {
                try await apiSuccess(
                    api: "SYNO.Foto.Browse.NormalAlbum", method: "add_item", params: params
                )
                return
            } catch {
                if Self.needsSessionRefresh(error) { throw error }
                lastError = error
            }
        }
        throw lastError ?? PhotoLibraryError.invalidResponse
    }

    public func removeItemsFromAlbum(_ albumID: Int, items: [PhotoItem]) async throws {
        guard !items.isEmpty else { return }
        try await ensureLoggedIn()
        var seen = Set<Int>()
        let unique = items.filter { seen.insert($0.id).inserted }
        let typed: [[String: Any]] = unique.map {
            ["id": $0.id, "type": $0.type.rawValue]
        }
        let ids = unique.map(\.id)
        let variants: [[String: String]] = [
            ["version": "1", "id": String(albumID), "item": try Self.jsonString(typed)],
            ["version": "1", "id": String(albumID), "item": try Self.jsonString(ids)],
            ["version": "1", "id": String(albumID), "ids": try Self.jsonString(ids)],
        ]
        var lastError: Error?
        for params in variants {
            do {
                try await apiSuccess(
                    api: "SYNO.Foto.Browse.NormalAlbum", method: "delete_item", params: params
                )
                return
            } catch {
                if Self.needsSessionRefresh(error) { throw error }
                lastError = error
            }
        }
        throw lastError ?? PhotoLibraryError.invalidResponse
    }

    public func renameAlbum(_ albumID: Int, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PhotoLibraryError.server(message: "相册名称不能为空。") }
        try await ensureLoggedIn()
        let quoted = String(try Self.jsonString([trimmed]).dropFirst().dropLast())
        do {
            try await apiSuccess(
                api: "SYNO.Foto.Browse.Album", method: "set_name",
                params: ["version": "1", "id": String(albumID), "name": trimmed]
            )
        } catch {
            if Self.needsSessionRefresh(error) { throw error }
            try await apiSuccess(
                api: "SYNO.Foto.Browse.Album", method: "set_name",
                params: ["version": "1", "id": String(albumID), "name": quoted]
            )
        }
    }

    public func deleteAlbum(_ albumID: Int) async throws {
        try await ensureLoggedIn()
        let ids = try Self.jsonString([albumID])
        try await apiSuccess(
            api: "SYNO.Foto.Browse.Album", method: "delete",
            params: ["version": "5", "id": ids]
        )
    }

    public func createAlbum(name: String, items: [PhotoItem]) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PhotoLibraryError.server(message: "相册名称不能为空。") }
        try await ensureLoggedIn()
        var seen = Set<Int>()
        let ids = items.compactMap { item in
            seen.insert(item.id).inserted ? item.id : nil
        }
        let itemJSON = try Self.jsonString(ids)
        let nameArray = try Self.jsonString([trimmed])
        let quotedName = String(nameArray.dropFirst().dropLast())
        try await apiSuccess(
            api: "SYNO.Foto.Browse.NormalAlbum", method: "create",
            params: ["version": "1", "name": quotedName, "item": itemJSON]
        )
    }

    public func fetchFolders(parentID: Int?, space: PhotoSpace) async throws -> [PhotoFolder] {
        try await ensureLoggedIn()
        let api = "\(space.apiPrefix).Browse.Folder"
        var payload: FolderListPayload
        if let parentID {
            payload = try await apiData(
                api: api, method: "list",
                // Photos 1.9.x rejects sort_by=name on folder children with
                // error 120; the API returns them in a stable order already.
                params: ["version": "2", "offset": "0", "limit": "500",
                         "id": String(parentID)]
            )
        } else {
            do {
                payload = try await apiData(
                    api: api, method: "list_parents",
                    params: ["version": "2", "offset": "0", "limit": "500"]
                )
            } catch let error as DSMServerError where error.code == 103 {
                payload = try await apiData(
                    api: api, method: "list",
                    params: ["version": "2", "offset": "0", "limit": "500", "id": "0"]
                )
            }
        }
        return (payload.list ?? []).map {
            var folder = $0
            folder.space = space
            return folder
        }
    }

    public func fetchPeople(space: PhotoSpace) async throws -> PersonPage {
        try await ensureLoggedIn()
        let api = "\(space.apiPrefix).Browse.Person"
        do {
            // Match the Photos web client: count first (with show_more), then
            // list the visible people with the thumbnail block. The list's
            // `additional.thumbnail.cache_key` is what the person thumbnail
            // endpoint needs.
            let countPayload: PersonCountPayload = try await apiData(
                api: api, method: "count",
                params: ["version": "1", "show_more": "true", "show_hidden": "false"]
            )
            let total = max(0, countPayload.count)
            let people = try await fetchPersonList(api: api, offset: 0, limit: 100)
            return PersonPage(people: people, total: total)
        } catch let error as DSMServerError where [102, 103, 105].contains(error.code) {
            return PersonPage(people: [], total: 0)
        }
    }

    public func fetchPeoplePage(space: PhotoSpace, offset: Int,
                                limit: Int) async throws -> [PhotoPerson] {
        guard offset >= 0, limit > 0 else { return [] }
        try await ensureLoggedIn()
        let api = "\(space.apiPrefix).Browse.Person"
        do {
            return try await fetchPersonList(api: api, offset: offset, limit: limit)
        } catch let error as DSMServerError where [102, 103, 105].contains(error.code) {
            return []
        }
    }

    private func fetchPersonList(api: String, offset: Int,
                                 limit: Int) async throws -> [PhotoPerson] {
        let payload: PersonListPayload = try await apiData(
            api: api, method: "list",
            params: [
                "version": "1",
                "additional": "[\"thumbnail\"]",
                "offset": String(offset),
                "limit": String(limit),
                "show_more": "false",
                "show_hidden": "false",
            ]
        )
        return payload.list ?? []
    }

    public func searchItems(keyword: String, space: PhotoSpace,
                            offset: Int, limit: Int) async throws -> ItemPage {
        try await ensureLoggedIn()
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ItemPage(items: [], total: 0, hasMore: false, offset: offset)
        }

        // The search API is GET-only. Its `additional` parameter accepts only
        // `["thumbnail"]`; the full Browse.Item set (or a POST) returns code 120.
        // Quoted keywords are preferred; some DSM builds accept the raw keyword.
        func perform(_ term: String) async throws -> ItemListPayload {
            try await apiDataGET(
                api: "\(space.apiPrefix).Search.Search", method: "list_item",
                params: [
                    "version": "1",
                    "offset": String(offset),
                    "limit": String(limit),
                    "keyword": term,
                    "additional": "[\"thumbnail\"]",
                ]
            )
        }

        var payload: ItemListPayload?
        var lastError: Error?
        for term in ["\"\(trimmed)\"", trimmed] {
            do {
                let candidate = try await perform(term)
                if !(candidate.list ?? []).isEmpty {
                    payload = candidate
                    break
                }
                if payload == nil { payload = candidate }
            } catch {
                if Self.needsSessionRefresh(error) { throw error }
                lastError = error
            }
        }

        guard let payload else {
            if let error = lastError as? DSMServerError, [102, 103].contains(error.code) {
                throw PhotoLibraryError.unsupported("搜索")
            }
            throw lastError ?? PhotoLibraryError.invalidResponse
        }

        let items = decorate(payload.list ?? [], space: space)
        let total = payload.total
        let hasMore = total.map { offset + items.count < $0 } ?? (items.count >= limit)
        return ItemPage(items: items, total: total, hasMore: hasMore, offset: offset)
    }

    // MARK: - Favorites

    public func favoriteIDs(space: PhotoSpace) async throws -> Set<Int> {
        if let cached = favoriteCache[space] { return cached }
        try await ensureLoggedIn()
        if space == .team {
            // Photos 1.9.x has no SYNO.FotoTeam.Favorite list API. Shared
            // favorites are queried through Browse.Item v7 with favorite_only.
            var lastError: Error?
            for params in [
                ["version": "7", "offset": "0", "limit": "2000",
                 "favorite_only": "true", "additional": Self.additionalJSON],
                ["version": "7", "offset": "0", "limit": "2000",
                 "favorite": "[true]", "additional": Self.additionalJSON],
                ["version": "7", "offset": "0", "limit": "2000",
                 "favorite": "true", "additional": Self.additionalJSON]
            ] {
                do {
                    let payload: ItemListPayload = try await apiData(
                        api: "SYNO.FotoTeam.Browse.Item", method: "list", params: params
                    )
                    let ids = Set((payload.list ?? []).map(\.id))
                    favoriteCache[space] = ids
                    return ids
                } catch {
                    if Self.needsSessionRefresh(error) { throw error }
                    lastError = error
                }
            }
            if let error = lastError as? DSMServerError,
               [102, 103, 104, 105].contains(error.code) {
                throw PhotoLibraryError.unsupported("共享空间收藏")
            }
            throw lastError ?? PhotoLibraryError.unsupported("共享空间收藏")
        }
        do {
            let payload: ItemListPayload = try await apiData(
                api: "SYNO.Foto.Favorite", method: "list",
                params: ["offset": "0", "limit": "2000"]
            )
            let ids = Set((payload.list ?? []).map(\.id))
            favoriteCache[space] = ids
            return ids
        } catch let error as DSMServerError where [102, 103, 104, 105].contains(error.code) {
            throw PhotoLibraryError.unsupported("收藏")
        }
    }

    public func setFavorite(itemID: Int, space: PhotoSpace, favorite: Bool) async throws {
        try await ensureLoggedIn()
        let api = "\(space.apiPrefix).Browse.Item"
        let params = ["version": "7", "id": "[\(itemID)]",
                      "favorite": favorite ? "true" : "false"]
        do {
            try await apiSuccess(api: api, method: "set_favorite", params: params)
        } catch let error as DSMServerError where error.code == 103 {
            // Older Photos builds expose the favorite flag through `set`.
            try await apiSuccess(api: api, method: "set", params: params)
        }
        var ids = favoriteCache[space] ?? []
        if favorite { ids.insert(itemID) } else { ids.remove(itemID) }
        favoriteCache[space] = ids
    }

    public func deleteItems(_ items: [PhotoItem]) async throws {
        guard !items.isEmpty else { return }
        try await ensureLoggedIn()
        let grouped = Dictionary(grouping: items, by: \.space)
        for (space, group) in grouped {
            let allIDs = Array(Set(group.map(\.id))).sorted()
            for start in stride(from: 0, to: allIDs.count, by: 500) {
                let end = min(allIDs.count, start + 500)
                let ids = Array(allIDs[start..<end])
                let json = "[" + ids.map(String.init).joined(separator: ",") + "]"
                try await apiSuccess(
                    api: "\(space.apiPrefix).Browse.Item", method: "delete",
                    params: ["version": "7", "id": json]
                )
            }
            if var cached = favoriteCache[space] {
                cached.subtract(allIDs)
                favoriteCache[space] = cached
            }
        }
    }

    // MARK: - Item listing helpers

    private func listPage(api: String, space: PhotoSpace, params: [String: String],
                          offset: Int, limit: Int,
                          additionalJSON: String? = nil) async throws -> ItemPage {
        var params = params
        params["version"] = "7"
        params["offset"] = String(offset)
        params["limit"] = String(limit)
        params["additional"] = additionalJSON ?? Self.additionalJSON
        let payload: ItemListPayload
        do {
            payload = try await apiData(api: api, method: "list", params: params)
        } catch let error as DSMServerError where error.code == 101 {
            params["additional"] = Self.minimalAdditionalJSON
            payload = try await apiData(api: api, method: "list", params: params)
        }
        let items = decorate(payload.list ?? [], space: space)
        let total = payload.total ?? payload.count
        let hasMore = total.map { offset + items.count < $0 } ?? (items.count >= limit)
        return ItemPage(items: items, total: total, hasMore: hasMore, offset: offset)
    }

    private func favoritesPage(space: PhotoSpace, offset: Int, limit: Int) async throws -> ItemPage {
        if space == .team {
            let page = try await listPage(
                api: "SYNO.FotoTeam.Browse.Item", space: .team,
                params: ["favorite_only": "true"], offset: offset, limit: limit
            )
            var items = page.items
            for index in items.indices { items[index].favorite = true }
            return ItemPage(items: items, total: page.total,
                            hasMore: page.hasMore, offset: page.offset)
        }
        let payload: ItemListPayload = try await apiData(
            api: "SYNO.Foto.Favorite", method: "list",
            params: ["version": "2", "offset": String(offset), "limit": String(limit),
                     "additional": Self.additionalJSON]
        )
        var items = decorate(payload.list ?? [], space: space)
        for index in items.indices { items[index].favorite = true }
        let total = payload.total ?? payload.count
        let hasMore = total.map { offset + items.count < $0 } ?? (items.count >= limit)
        return ItemPage(items: items, total: total, hasMore: hasMore, offset: offset)
    }

    private func recentlyAddedPage(space: PhotoSpace, offset: Int, limit: Int) async throws -> ItemPage {
        let payload: ItemListPayload = try await apiData(
            api: "\(space.apiPrefix).Browse.RecentlyAdded", method: "list",
            params: ["version": "6", "offset": String(offset), "limit": String(limit),
                     "additional": Self.additionalJSON]
        )
        let items = decorate(payload.list ?? [], space: space)
        let total = payload.total ?? payload.count
        let hasMore = total.map { offset + items.count < $0 } ?? (items.count >= limit)
        return ItemPage(items: items, total: total, hasMore: hasMore, offset: offset)
    }

    private func decorate(_ items: [PhotoItem], space: PhotoSpace) -> [PhotoItem] {
        items.map { item in
            var copy = item
            copy.space = space
            copy.cacheNamespace = namespace
            return copy
        }
    }

    // MARK: - Images

    public func thumbnailData(for item: PhotoItem, size: ThumbnailSize) async throws -> Data {
        do {
            return try await thumbnailDataOnce(for: item, size: size)
        } catch {
            guard Self.needsSessionRefresh(error) else { throw error }
            try await refreshSessionOrNotify()
            return try await thumbnailDataOnce(for: item, size: size)
        }
    }

    /// People use `type="person"` with the person ID (not a media unit ID)
    /// and no `size` parameter on the Photos web thumbnail route.
    public func personThumbnailData(for person: PhotoPerson, space: PhotoSpace) async throws -> Data {
        do {
            return try await personThumbnailDataOnce(for: person, space: space)
        } catch {
            guard Self.needsSessionRefresh(error) else { throw error }
            try await refreshSessionOrNotify()
            return try await personThumbnailDataOnce(for: person, space: space)
        }
    }

    private func personThumbnailDataOnce(for person: PhotoPerson,
                                         space: PhotoSpace) async throws -> Data {
        try await ensureLoggedIn()
        guard sid != nil else { throw SynologyAuthError.notConnected }
        guard let url = webPersonThumbnailURL(for: person, space: space) else {
            throw PhotoLibraryError.invalidResponse
        }
        let data = try await getData(url: url, api: "\(space.apiPrefix).Thumbnail")
        guard Self.looksLikeImage(data) else { throw PhotoLibraryError.invalidResponse }
        return data
    }

    private func thumbnailDataOnce(for item: PhotoItem, size: ThumbnailSize) async throws -> Data {
        try await ensureLoggedIn()
        guard sid != nil else { throw SynologyAuthError.notConnected }

        // The Photos web client fetches thumbnails through its own
        // `/synofoto/api/v2/{p|t}/Thumbnail/get` route, which takes the unit
        // id and JSON-encoded query values directly (no album id or `_sid`).
        // A Shared Space album item comes back from the album API with
        // `owner_user_id == 0`, even though its bytes are in the team space,
        // so use that to pick the `t` prefix before trying the other prefix.
        var webError: Error?
        if !webThumbnailRouteUnavailable {
            let preferred: PhotoSpace = item.ownerUserID == 0 ? .team : item.space
            let spaces: [PhotoSpace] = preferred == .team ? [.team, .personal] : [.personal, .team]
            for space in spaces {
                let api = "\(space.apiPrefix).Thumbnail"
                guard let url = webThumbnailURL(for: item, size: size, space: space) else {
                    webError = PhotoLibraryError.invalidResponse
                    continue
                }
                do {
                    let data = try await getData(url: url, api: api)
                    if Self.looksLikeImage(data) { return data }
                    webError = PhotoLibraryError.invalidResponse
                } catch {
                    if Self.isDefinitiveSessionExpiry(error) { throw error }
                    webError = error
                }
            }
        }

        // Fall back to the pre-existing entry.cgi request for older DSM /
        // Synology Photos builds. Remember a working legacy fallback so we do
        // not pay the failed web-route attempt for every thumbnail.
        do {
            let data = try await legacyThumbnailData(for: item, size: size)
            webThumbnailRouteUnavailable = true
            return data
        } catch {
            if Self.isDefinitiveSessionExpiry(error) { throw error }
            throw webError ?? error
        }
    }

    private func legacyThumbnailData(for item: PhotoItem, size: ThumbnailSize) async throws -> Data {
        try await ensureLoggedIn()
        guard let sid else { throw SynologyAuthError.notConnected }
        // Album items are sometimes returned by the personal album API even
        // when their bytes live in the shared space; try the item's own space
        // first, then the other space.
        let spaces: [PhotoSpace] = item.space == .personal ? [.personal, .team] : [.team, .personal]
        let candidateIDs = item.unitID == item.id ? [item.unitID] : [item.unitID, item.id]
        var lastError: Error = PhotoLibraryError.invalidResponse
        for space in spaces {
            let api = "\(space.apiPrefix).Thumbnail"
            for id in candidateIDs {
                var params: [String: String] = [
                    "api": api,
                    "version": "2",
                    "method": "get",
                    "id": String(id),
                    "type": "unit",
                    "size": size.apiValue,
                    "mode": "download",
                    "_sid": sid,
                ]
                if let cacheKey = item.cacheKey { params["cache_key"] = cacheKey }
                if let synoToken { params["SynoToken"] = synoToken }
                guard let url = makeGETURL(root: photoRoot ?? roots[0], params: params) else {
                    throw PhotoLibraryError.invalidResponse
                }
                do {
                    let data = try await getData(url: url, api: api)
                    if Self.looksLikeImage(data) { return data }
                    lastError = PhotoLibraryError.invalidResponse
                } catch {
                    if Self.isDefinitiveSessionExpiry(error) { throw error }
                    lastError = error
                }
            }
        }
        throw lastError
    }

    private func webThumbnailURL(for item: PhotoItem, size: ThumbnailSize,
                                 space: PhotoSpace) -> URL? {
        let side = space == .team ? "t" : "p"
        let endpoint = baseURL
            .appendingPathComponent("synofoto")
            .appendingPathComponent("api")
            .appendingPathComponent("v2")
            .appendingPathComponent(side)
            .appendingPathComponent("Thumbnail")
            .appendingPathComponent("get")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "id", value: String(item.unitID)),
            URLQueryItem(name: "type", value: Self.jsonQuotedString("unit")),
            URLQueryItem(name: "size", value: Self.jsonQuotedString(size.apiValue)),
        ]
        if let cacheKey = item.cacheKey {
            items.append(URLQueryItem(name: "cache_key",
                                      value: Self.jsonQuotedString(cacheKey)))
        }
        if let synoToken {
            items.append(URLQueryItem(name: "SynoToken", value: synoToken))
        }
        components?.queryItems = items
        return components?.url
    }

    private func webPersonThumbnailURL(for person: PhotoPerson,
                                       space: PhotoSpace) -> URL? {
        let side = space == .team ? "t" : "p"
        let endpoint = baseURL
            .appendingPathComponent("synofoto")
            .appendingPathComponent("api")
            .appendingPathComponent("v2")
            .appendingPathComponent(side)
            .appendingPathComponent("Thumbnail")
            .appendingPathComponent("get")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "id", value: String(person.id)),
        ]
        if let cacheKey = person.thumbnailCacheKey {
            items.append(URLQueryItem(name: "cache_key",
                                      value: Self.jsonQuotedString(cacheKey)))
        }
        items.append(URLQueryItem(name: "type", value: Self.jsonQuotedString("person")))
        if let synoToken {
            items.append(URLQueryItem(name: "SynoToken", value: synoToken))
        }
        components?.queryItems = items
        return components?.url
    }

    /// The web client JSON-encodes string query values (quotes included);
    /// numbers such as `id` and `album_id` are left unquoted.
    private static func jsonQuotedString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value,
                                                     options: [.fragmentsAllowed]),
              let quoted = String(data: data, encoding: .utf8) else {
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }
        return quoted
    }

    public func originalData(for item: PhotoItem) async throws -> Data {
        do {
            return try await originalDataOnce(for: item)
        } catch {
            guard Self.needsSessionRefresh(error) else { throw error }
            try await refreshSessionOrNotify()
            return try await originalDataOnce(for: item)
        }
    }

    private func originalDataOnce(for item: PhotoItem) async throws -> Data {
        try await ensureLoggedIn()
        guard let sid else { throw SynologyAuthError.notConnected }
        let api = "\(item.space.apiPrefix).Download"
        var params: [String: String] = [
            "api": api,
            "version": "2",
            "method": "download",
            "unit_id": "[\(item.unitID)]",
            "_sid": sid,
        ]
        if let synoToken { params["SynoToken"] = synoToken }
        guard let url = makeGETURL(root: photoRoot ?? roots[0], params: params) else {
            throw PhotoLibraryError.invalidResponse
        }
        let data = try await getData(url: url, api: api)
        if ZipExtractor.isZip(data) {
            return try await Task.detached(priority: .userInitiated) {
                try ZipExtractor.extractLargestFile(from: data)
            }.value
        }
        return data
    }

    public func refreshEXIF(for item: PhotoItem) async throws -> PhotoEXIF? {
        if let exif = item.additional?.exif, !exif.isEmpty { return exif }
        try await ensureLoggedIn()
        let data = try await apiRawData(
            api: "\(item.space.apiPrefix).Browse.Item", method: "get_exif",
            params: ["id": String(item.id)]
        )
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var dictionary = (root["data"] as? [String: Any]) ?? root
        if let exif = dictionary["exif"] as? [String: Any] { dictionary = exif }
        if let list = dictionary["list"] as? [[String: Any]],
           let additional = list.first?["additional"] as? [String: Any],
           let exif = additional["exif"] as? [String: Any] {
            dictionary = exif
        }
        func text(_ key: String) -> String? {
            if let value = dictionary[key] as? String, !value.isEmpty { return value }
            if let value = dictionary[key] as? NSNumber { return value.stringValue }
            return nil
        }
        let exif = PhotoEXIF(
            camera: text("camera"),
            lens: text("lens"),
            aperture: text("aperture"),
            exposureTime: text("exposure_time"),
            iso: text("iso"),
            focalLength: text("focal_length"),
            software: text("software")
        )
        return exif.isEmpty ? nil : exif
    }

    public func videoURL(for item: PhotoItem) async throws -> URL? {
        guard item.isVideo else { return nil }
        try await ensureLoggedIn()
        guard let sid else { throw SynologyAuthError.notConnected }
        let api = "\(item.space.apiPrefix).Streaming"
        var params: [String: String] = [
            "api": api,
            "version": "2",
            "method": "streaming",
            "id": String(item.unitID),
            "quality": "original",
            "_sid": sid,
        ]
        if let synoToken { params["SynoToken"] = synoToken }
        return makeGETURL(root: photoRoot ?? roots[0], params: params)
    }

    // MARK: - HTTP

    private func entryURL(root: URL, api: String, version: String, method: String) -> URL {
        var components = URLComponents(
            url: root.appendingPathComponent("entry.cgi"),
            resolvingAgainstBaseURL: false
        )!
        var items = [
            URLQueryItem(name: "api", value: api),
            URLQueryItem(name: "version", value: version),
            URLQueryItem(name: "method", value: method),
        ]
        if let synoToken {
            items.append(URLQueryItem(name: "SynoToken", value: synoToken))
        }
        components.queryItems = items
        return components.url ?? root.appendingPathComponent("entry.cgi")
    }

    private func makeGETURL(root: URL, params: [String: String]) -> URL? {
        var components = URLComponents(
            url: root.appendingPathComponent("entry.cgi"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = params
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        return components?.url
    }

    private func applyAuthHeaders(_ request: inout URLRequest) {
        if let sid {
            request.setValue("id=\(sid)", forHTTPHeaderField: "Cookie")
        }
        if let synoToken {
            request.setValue(synoToken, forHTTPHeaderField: "X-Syno-Token")
        }
        request.setValue("MyPhotos/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
    }

    private func post(_ url: URL, params: [String: String], authorized: Bool) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8",
                         forHTTPHeaderField: "Content-Type")
        var body = params
        if authorized, let sid, body["_sid"] == nil {
            body["_sid"] = sid
        }
        request.httpBody = Self.formBody(body).data(using: .utf8)
        if authorized {
            applyAuthHeaders(&request)
            request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw SynologyAuthError.network("无法解析服务器响应。")
            }
            guard (200..<300).contains(http.statusCode) else {
                throw SynologyAuthError.http(http.statusCode)
            }
            return data
        } catch let error as SynologyAuthError {
            throw error
        } catch {
            throw SynologyAuthError.network(Self.friendlyNetworkMessage(error))
        }
    }

    private func getData(url: URL, api: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyAuthHeaders(&request)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw PhotoLibraryError.invalidResponse
            }
            guard (200..<300).contains(http.statusCode) else {
                throw SynologyAuthError.http(http.statusCode)
            }
            if data.first == 0x7B, let code = Self.errorCode(in: data) {
                throw DSMServerError(code: code, api: api)
            }
            guard !data.isEmpty else { throw PhotoLibraryError.invalidResponse }
            return data
        } catch let error as DSMServerError {
            throw error
        } catch let error as SynologyAuthError {
            throw error
        } catch {
            throw SynologyAuthError.network(Self.friendlyNetworkMessage(error))
        }
    }

    // MARK: - JSON envelopes

    private func ensureFreshSession() async throws {
        sid = nil
        synoToken = nil
        photoRoot = nil
        try await authenticate()
    }

    /// Re-login after an expired session (including the 803 that Synology
    /// Photos can return for a stale Shared Space folder request). If the
    /// login cannot proceed without the user (bad password, OTP, disabled
    /// account), ask the app to show the login screen instead of leaving every
    /// request silently failing.
    private func refreshSessionOrNotify() async throws {
        do {
            try await ensureFreshSession()
        } catch let error as SynologyAuthError {
            switch error {
            case .invalidCredentials, .otpRequired, .otpInvalid,
                 .accountDisabled, .ipBlocked:
                let message = error.localizedDescription
                await MainActor.run {
                    NotificationCenter.default.post(
                        name: .synologyLoginRequired,
                        object: nil,
                        userInfo: ["message": message]
                    )
                }
            default:
                break
            }
            throw error
        }
    }

    /// Session expiry can arrive either as a DSM error envelope (106/107/119
    /// and the folder-specific 803) or as an HTTP authentication failure from
    /// a gateway/web route. Both are eligible for one fresh login and retry.
    private static func isDefinitiveSessionExpiry(_ error: Error) -> Bool {
        if let error = error as? DSMServerError {
            return error.canRetryAfterReauthentication
        }
        if let error = error as? SynologyAuthError,
           case .http(let status) = error {
            return status == 401
        }
        return false
    }

    private static func needsSessionRefresh(_ error: Error) -> Bool {
        if isDefinitiveSessionExpiry(error) { return true }
        if let error = error as? SynologyAuthError,
           case .http(let status) = error {
            // 403 can also be a real route permission failure. It is only
            // treated as an expired session at the outer public-call boundary,
            // after route fallbacks have had a chance to succeed.
            return status == 403
        }
        return false
    }

    private func apiData<T: Decodable>(api: String, method: String,
                                       params: [String: String] = [:],
                                       retryAuth: Bool = true) async throws -> T {
        try await ensureLoggedIn()
        let root = photoRoot ?? roots[0]
        let version = params["version"] ?? "1"
        let url = entryURL(root: root, api: api, version: version, method: method)

        let data: Data
        do {
            data = try await post(url, params: params, authorized: true)
        } catch {
            guard retryAuth, Self.needsSessionRefresh(error) else { throw error }
            try await refreshSessionOrNotify()
            return try await apiData(api: api, method: method, params: params, retryAuth: false)
        }
        let envelope: Envelope<T>
        do {
            envelope = try decoder.decode(Envelope<T>.self, from: data)
        } catch {
            if let code = Self.errorCode(in: data) {
                throw DSMServerError(code: code, api: api)
            }
            throw PhotoLibraryError.invalidResponse
        }

        if envelope.success == true {
            if let payload = envelope.data { return payload }
            if let empty = EmptyPayload() as? T { return empty }
            if let code = envelope.error?.code {
                throw DSMServerError(code: code, api: api)
            }
            throw PhotoLibraryError.invalidResponse
        }

        let code = envelope.error?.code ?? -1
        if retryAuth, DSMServerError(code: code, api: api).canRetryAfterReauthentication {
            try await refreshSessionOrNotify()
            return try await apiData(api: api, method: method, params: params, retryAuth: false)
        }
        throw DSMServerError(code: code, api: api)
    }

    /// GET counterpart of `apiData` for endpoints that reject form POSTs
    /// (currently search). Query parameters are sent in the URL and `_sid`
    /// accompanies the cookie so the NAS accepts the request.
    private func apiDataGET<T: Decodable>(api: String, method: String,
                                          params: [String: String] = [:],
                                          retryAuth: Bool = true) async throws -> T {
        try await ensureLoggedIn()
        let root = photoRoot ?? roots[0]
        var query = params
        query["api"] = api
        query["version"] = params["version"] ?? "1"
        query["method"] = method
        if let sid { query["_sid"] = sid }
        guard let url = makeGETURL(root: root, params: query) else {
            throw PhotoLibraryError.invalidResponse
        }
        do {
            let data = try await getData(url: url, api: api)
            let envelope: Envelope<T>
            do {
                envelope = try decoder.decode(Envelope<T>.self, from: data)
            } catch {
                if let code = Self.errorCode(in: data) {
                    throw DSMServerError(code: code, api: api)
                }
                throw PhotoLibraryError.invalidResponse
            }
            if envelope.success == true {
                if let payload = envelope.data { return payload }
                if let empty = EmptyPayload() as? T { return empty }
                if let code = envelope.error?.code {
                    throw DSMServerError(code: code, api: api)
                }
                throw PhotoLibraryError.invalidResponse
            }
            throw DSMServerError(code: envelope.error?.code ?? -1, api: api)
        } catch {
            guard retryAuth, Self.needsSessionRefresh(error) else { throw error }
            try await refreshSessionOrNotify()
            return try await apiDataGET(api: api, method: method,
                                        params: params, retryAuth: false)
        }
    }

    private func apiSuccess(api: String, method: String,
                            params: [String: String] = [:], retryAuth: Bool = true) async throws {
        try await ensureLoggedIn()
        let root = photoRoot ?? roots[0]
        let version = params["version"] ?? "1"
        let url = entryURL(root: root, api: api, version: version, method: method)
        do {
            let data = try await post(url, params: params, authorized: true)
            let envelope = try decoder.decode(SuccessEnvelope.self, from: data)
            if envelope.success == true { return }
            throw DSMServerError(code: envelope.error?.code ?? -1, api: api)
        } catch {
            guard retryAuth, Self.needsSessionRefresh(error) else { throw error }
            try await refreshSessionOrNotify()
            return try await apiSuccess(api: api, method: method, params: params, retryAuth: false)
        }
    }

    private func apiRawData(api: String, method: String,
                            params: [String: String] = [:], retryAuth: Bool = true) async throws -> Data {
        try await ensureLoggedIn()
        let root = photoRoot ?? roots[0]
        let version = params["version"] ?? "1"
        let url = entryURL(root: root, api: api, version: version, method: method)
        do {
            let data = try await post(url, params: params, authorized: true)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let success = (json["success"] as? Bool) ?? ((json["success"] as? NSNumber)?.boolValue ?? false)
                if !success {
                    let code = ((json["error"] as? [String: Any])?["code"] as? NSNumber)?.intValue ?? -1
                    throw DSMServerError(code: code, api: api)
                }
            }
            return data
        } catch {
            guard retryAuth, Self.needsSessionRefresh(error) else { throw error }
            try await refreshSessionOrNotify()
            return try await apiRawData(api: api, method: method, params: params, retryAuth: false)
        }
    }

    // MARK: - Helpers

    private static func jsonString(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        guard let string = String(data: data, encoding: .utf8) else {
            throw PhotoLibraryError.invalidResponse
        }
        return string
    }

    private static func looksLikeImage(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(12))
        guard bytes.count >= 4 else { return false }
        if bytes[0] == 0xFF, bytes[1] == 0xD8 { return true } // JPEG
        if bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 { return true } // PNG
        if bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46 { return true } // GIF
        if bytes.count >= 12,
           String(bytes: bytes[4..<8], encoding: .ascii) == "ftyp" { return true } // HEIC/AVIF
        if bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46 { return true } // WebP
        return false
    }

    private static func formBody(_ params: [String: String]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=")
        return params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    private static func errorCode(in data: Data) -> Int? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let error = object["error"] as? [String: Any],
           let code = error["code"] as? NSNumber {
            return code.intValue
        }
        return nil
    }

    private static func friendlyNetworkMessage(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorCannotFindHost:
                return "找不到服务器地址。"
            case NSURLErrorCannotConnectToHost:
                return "无法连接到服务器，请检查端口和网络。"
            case NSURLErrorServerCertificateUntrusted,
                 NSURLErrorSecureConnectionFailed:
                return "HTTPS 证书不受信任。如果 NAS 使用自签名证书，请开启“信任自签名证书”。"
            case NSURLErrorTimedOut:
                return "连接超时。"
            case NSURLErrorNotConnectedToInternet:
                return "设备未连接网络。"
            case NSURLErrorCancelled:
                return "请求已取消。"
            default:
                return nsError.localizedDescription
            }
        }
        return error.localizedDescription
    }

    private static let additionalJSON = "[\"thumbnail\",\"resolution\",\"orientation\",\"exif\",\"tag\",\"description\",\"gps\",\"address\",\"person\",\"favorite\",\"video_meta\"]"
    // The web client's album request also asks for these two fields; the
    // remaining fields are the metadata MyPhotos displays in its info panel.
    private static let albumAdditionalJSON = "[\"thumbnail\",\"resolution\",\"orientation\",\"exif\",\"tag\",\"description\",\"gps\",\"address\",\"person\",\"favorite\",\"video_meta\",\"video_convert\",\"provider_user_id\"]"
    private static let minimalAdditionalJSON = "[\"thumbnail\",\"resolution\",\"orientation\"]"
}

// MARK: - Envelope payloads

private struct EmptyPayload: Decodable {}

private struct ErrorPayload: Decodable {
    let code: Int?
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = container.decodeIntIfPresent(forKey: .code)
    }
    enum CodingKeys: String, CodingKey { case code }
}

private struct Envelope<T: Decodable>: Decodable {
    let success: Bool?
    let data: T?
    let error: ErrorPayload?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let bool = try? container.decode(Bool.self, forKey: .success) {
            success = bool
        } else if let int = try? container.decode(Int.self, forKey: .success) {
            success = int != 0
        } else {
            success = nil
        }
        data = try? container.decodeIfPresent(T.self, forKey: .data)
        error = try? container.decodeIfPresent(ErrorPayload.self, forKey: .error)
    }

    enum CodingKeys: String, CodingKey { case success, data, error }
}

private struct SuccessEnvelope: Decodable {
    let success: Bool?
    let error: ErrorPayload?
}

private struct LoginEnvelope: Decodable {
    let success: Bool?
    let data: LoginPayload?
    let error: ErrorPayload?
}

private struct LoginPayload: Decodable {
    let sid: String?
    let synotoken: String?
    let did: String?
}

private struct ItemListPayload: Decodable {
    let list: [PhotoItem]?
    let total: Int?
    let count: Int?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        list = try? container.decodeIfPresent([PhotoItem].self, forKey: .list)
        total = container.decodeIntIfPresent(forKey: .total)
        count = container.decodeIntIfPresent(forKey: .count)
    }

    enum CodingKeys: String, CodingKey { case list, total, count }
}

private struct AlbumListPayload: Decodable {
    let list: [PhotoAlbum]?
    let total: Int?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        list = try? container.decodeIfPresent([PhotoAlbum].self, forKey: .list)
        total = container.decodeIntIfPresent(forKey: .total)
    }

    enum CodingKeys: String, CodingKey { case list, total }
}

private struct FolderListPayload: Decodable {
    let list: [PhotoFolder]?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        list = try? container.decodeIfPresent([PhotoFolder].self, forKey: .list)
    }

    enum CodingKeys: String, CodingKey { case list }
}

private struct PersonListPayload: Decodable {
    let list: [PhotoPerson]?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        list = try? container.decodeIfPresent([PhotoPerson].self, forKey: .list)
    }

    enum CodingKeys: String, CodingKey { case list }
}

private struct PersonCountPayload: Decodable {
    let count: Int

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        count = container.decodeIntIfPresent(forKey: .count) ?? 0
    }

    enum CodingKeys: String, CodingKey { case count }
}

// MARK: - TLS trust

private final class SynologyTrustDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let allowSelfSigned: Bool
    private let host: String?

    init(allowSelfSigned: Bool, host: String?) {
        self.allowSelfSigned = allowSelfSigned
        self.host = host
    }

    private func handle(_ challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard allowSelfSigned,
              challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              challenge.protectionSpace.host == host,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge, completionHandler: completionHandler)
    }
}
