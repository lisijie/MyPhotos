import AppKit
import Foundation
import Observation
import MyPhotosCore

enum SessionState: Equatable {
    case loggedOut
    case connecting
    case needsOTP
    case ready
}

enum SidebarItemID: Hashable {
    case timeline
    case favorites
    case recentlyAdded
    case people
    case media(MediaKind)
    case folder(id: Int, name: String)
    case album(id: Int, name: String)
    case person(id: Int, name: String)
}

struct ViewerSession: Identifiable {
    let id = UUID()
    var items: [PhotoItem]
    var index: Int

    var current: PhotoItem? {
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }
}

struct PendingConnection {
    let server: String
    let username: String
    let password: String
    let allowSelfSigned: Bool
    let rememberPassword: Bool
    let service: SynologyService
}

@MainActor
@Observable
final class AppModel {
    // Session
    private(set) var sessionState: SessionState = .loggedOut
    private(set) var isDemo = false
    private(set) var accountTitle = ""
    private(set) var serverDisplay = ""
    private(set) var service: (any PhotoLibraryService)?
    private(set) var store: ThumbnailStore?
    private(set) var savedAccount: SavedAccount?
    private(set) var isBootstrapped = false
    var loginError: String?
    private(set) var pendingConnection: PendingConnection?
    var pendingOTP = ""

    // Navigation
    private(set) var selectionID: SidebarItemID = .timeline
    private(set) var currentScope: LibraryScope = .timeline(space: .team)
    private(set) var screenTitle = "所有照片"
    private(set) var showPeopleGallery = false
    private(set) var history: [SidebarItemID] = [.timeline]
    private(set) var historyIndex = 0
    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex + 1 < history.count }

    // Library
    private(set) var items: [PhotoItem] = []
    private(set) var totalCount: Int?
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var errorMessage: String?
    private(set) var folderRows: [(folder: PhotoFolder, depth: Int)] = []
    private(set) var albums: [PhotoAlbum] = []
    private var folderRoots: [PhotoFolder] = []
    private(set) var folderChildrenByParent: [Int: [PhotoFolder]] = [:]
    private var expandedFolderIDs: Set<Int> = []
    private(set) var people: [PhotoPerson] = []
    private(set) var peopleTotal: Int?
    private(set) var isLoadingPeople = false
    private(set) var isLoadingMorePeople = false
    private(set) var peopleHasMore = false
    private(set) var favorites: Set<Int> = []
    private(set) var favoritesAvailable = true

    // Selection & presentation
    var selection: Set<String> = []
    private(set) var lastSelectedKey: String?
    private(set) var inspectorVisible = false
    private(set) var groupMode: GroupMode = .month
    private(set) var zoom: Double = 0.28
    var searchText = ""
    private(set) var isSearchActive = false
    private(set) var searchFocusToken = 0
    var viewer: ViewerSession?
    var viewerInfoVisible = false
    var viewerFilmstripVisible = true
    private(set) var isSlideshowPlaying = false
    private(set) var viewerRequestToken = 0
    private(set) var pendingDeleteItems: [PhotoItem] = []
    private(set) var isDeleting = false
    private(set) var imageRetryToken = 0
    var showAddToAlbumSheet = false
    private(set) var albumItemsToAdd: [PhotoItem] = []
    private(set) var isAddingToAlbum = false
    private(set) var albumMutationError: String?
    private(set) var isMutatingAlbum = false
    var toast: String?

    // Settings/cache
    private(set) var cacheUsage: Int64 = 0
    private(set) var isLoadingCatalogs = false

    // Cover cache
    private var personCovers: [String: NSImage] = [:]

    private var loadGeneration = 0
    private var peopleLoadGeneration = 0
    private var peopleNextOffset = 0
    private var searchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var slideshowTask: Task<Void, Never>?
    /// Internal so the AppModel regression tests can exercise page boundaries
    /// without waiting five seconds per photo.
    var slideshowIntervalNanoseconds: UInt64 = 5_000_000_000
    var pageSize = 200
    private let peoplePageSize = 100

    init() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "myphotos.groupMode"),
           let mode = GroupMode(rawValue: raw) {
            groupMode = mode
        }
        if defaults.object(forKey: "myphotos.zoom") != nil {
            zoom = min(1, max(0, defaults.double(forKey: "myphotos.zoom")))
        }
        inspectorVisible = defaults.bool(forKey: "myphotos.inspectorVisible")
    }

    var selectedItems: [PhotoItem] {
        items.filter { selection.contains($0.stableKey) }
    }

    var singleSelectedItem: PhotoItem? {
        let selected = selectedItems
        return selected.count == 1 ? selected[0] : nil
    }

    var currentItems: [PhotoItem] { items }

    var sections: [DateSection] {
        ItemGrouping.sections(items: items, mode: groupMode)
    }

    var countSubtitle: String {
        if isSearchActive { return items.isEmpty ? "无结果" : "\(items.count) 个结果" }
        if showPeopleGallery {
            if isLoadingPeople && people.isEmpty { return "正在载入…" }
            if let total = peopleTotal, total > people.count {
                return "\(people.count) / \(total) 人"
            }
            return "\(people.count) 人"
        }
        if isLoading && items.isEmpty { return "正在载入…" }
        guard let totalCount else { return "" }
        return DisplayFormat.count(totalCount)
    }

    var viewerItem: PhotoItem? { viewer?.current }

    var isViewerOpen: Bool { viewer != nil }

    var serverHost: String {
        if isDemo { return "演示图库" }
        return URL(string: serverDisplay)?.host ?? serverDisplay
    }

    // MARK: - Bootstrap

    func bootstrap() {
        guard !isBootstrapped else { return }
        isBootstrapped = true

        if CommandLine.arguments.contains("--demo") || CommandLine.arguments.contains("--demo-mode") {
            startDemo()
            return
        }

        if let saved = AccountStore.shared.load() {
            savedAccount = saved
            serverDisplay = saved.server
            accountTitle = "\(saved.username) · \(URL(string: saved.server)?.host ?? "")"
            if saved.rememberPassword,
               let password = CredentialStore.password(for: saved.credentialKey),
               !password.isEmpty {
                Task {
                    await connect(server: saved.server, username: saved.username,
                                  password: password, allowSelfSigned: saved.allowSelfSigned,
                                  rememberPassword: true, isAutomatic: true)
                }
                return
            }
        }
        sessionState = .loggedOut
    }

    // MARK: - Login

    func connect(server rawServer: String, username: String, password: String,
                 allowSelfSigned: Bool, rememberPassword: Bool,
                 isAutomatic: Bool = false) async {
        let server = rawServer.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !server.isEmpty, !user.isEmpty, !password.isEmpty else {
            loginError = "请填写服务器地址、账号和密码。"
            sessionState = .loggedOut
            return
        }

        sessionState = .connecting
        loginError = nil
        pendingConnection = nil

        do {
            let url = try SynologyService.normalizedBaseURL(from: server)
            let configuration = SynologyService.Configuration(
                server: url, username: user, password: password,
                allowSelfSigned: allowSelfSigned
            )
            let service = try SynologyService(configuration: configuration)
            try await service.authenticate()
            await finishLogin(service: service, server: url.absoluteString,
                              username: user, password: password,
                              allowSelfSigned: allowSelfSigned,
                              rememberPassword: rememberPassword)
        } catch let error as SynologyAuthError {
            if case .otpRequired = error {
                do {
                    let url = try SynologyService.normalizedBaseURL(from: server)
                    let configuration = SynologyService.Configuration(
                        server: url, username: user, password: password,
                        allowSelfSigned: allowSelfSigned
                    )
                    let service = try SynologyService(configuration: configuration)
                    pendingConnection = PendingConnection(
                        server: url.absoluteString, username: user, password: password,
                        allowSelfSigned: allowSelfSigned, rememberPassword: rememberPassword,
                        service: service
                    )
                    sessionState = .needsOTP
                    pendingOTP = ""
                    loginError = nil
                } catch {
                    sessionState = .loggedOut
                    loginError = error.localizedDescription
                }
            } else {
                sessionState = .loggedOut
                loginError = error.localizedDescription
                if isAutomatic {
                    savedAccount = nil
                }
            }
        } catch {
            sessionState = .loggedOut
            loginError = error.localizedDescription
        }
    }

    func submitOTP() async {
        guard let pending = pendingConnection else {
            sessionState = .loggedOut
            return
        }
        let code = pendingOTP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            loginError = "请输入两步验证码。"
            return
        }
        sessionState = .connecting
        loginError = nil
        do {
            try await pending.service.authenticate(otpCode: code)
            await finishLogin(service: pending.service, server: pending.server,
                              username: pending.username, password: pending.password,
                              allowSelfSigned: pending.allowSelfSigned,
                              rememberPassword: pending.rememberPassword)
            pendingConnection = nil
            pendingOTP = ""
        } catch {
            sessionState = .needsOTP
            loginError = error.localizedDescription
        }
    }

    func cancelOTP() {
        pendingConnection = nil
        pendingOTP = ""
        loginError = nil
        sessionState = .loggedOut
    }

    private func finishLogin(service: SynologyService, server: String, username: String,
                             password: String, allowSelfSigned: Bool,
                             rememberPassword: Bool) async {
        let account = SavedAccount(
            server: server, username: username, allowSelfSigned: allowSelfSigned,
            rememberPassword: rememberPassword, lastConnected: Date()
        )
        savedAccount = account
        AccountStore.shared.save(account)
        if rememberPassword {
            CredentialStore.save(password: password, account: account.credentialKey)
        } else {
            CredentialStore.delete(account: account.credentialKey)
        }

        self.service = service
        self.store = ThumbnailStore(service: service, namespace: account.credentialKey)
        self.isDemo = false
        self.accountTitle = service.accountTitle
        self.serverDisplay = server
        self.loginError = nil
        self.pendingConnection = nil
        self.sessionState = .ready
        prepareInitialSelection()
        await loadCatalogs()
        await loadFavorites(using: service)
        await loadPage(reset: true)
        refreshCacheUsage()
    }

    func startDemo() {
        guard sessionState != .ready else { return }
        let service = DemoService()
        self.service = service
        self.store = ThumbnailStore(service: service, namespace: "demo")
        self.isDemo = true
        self.accountTitle = "演示图库"
        self.serverDisplay = "内置离线演示"
        self.loginError = nil
        self.pendingConnection = nil
        self.sessionState = .ready
        prepareInitialSelection()
        Task {
            await loadCatalogs()
            await loadFavorites(using: service)
            await loadPage(reset: true)
            refreshCacheUsage()
        }
    }

    private func prepareInitialSelection() {
        selectionID = .timeline
        currentScope = .timeline(space: .team)
        screenTitle = "所有照片"
        showPeopleGallery = false
        selection = []
        lastSelectedKey = nil
        history = [.timeline]
        historyIndex = 0
        items = []
        folderRows = []
        albums = []
        folderRoots = []
        folderChildrenByParent = [:]
        expandedFolderIDs = []
        people = []
        peopleTotal = nil
        isLoadingPeople = false
        isLoadingMorePeople = false
        peopleHasMore = false
        peopleNextOffset = 0
        peopleLoadGeneration += 1
        favorites = []
        favoritesAvailable = true
        personCovers = [:]
        pauseSlideshow()
        viewer = nil
        searchText = ""
        isSearchActive = false
    }

    func signOut(removeAccount: Bool) {
        let currentService = service
        let saved = savedAccount
        Task { await currentService?.signOut() }
        if let saved {
            CredentialStore.delete(account: saved.credentialKey)
            if removeAccount {
                AccountStore.shared.clear()
                savedAccount = nil
            } else {
                var updated = saved
                updated.rememberPassword = false
                savedAccount = updated
                AccountStore.shared.save(updated)
            }
        }
        service = nil
        store = nil
        isDemo = false
        sessionState = .loggedOut
        loginError = nil
        prepareInitialSelection()
        items = []
        totalCount = nil
        toast = nil
    }

    // MARK: - Catalog

    func loadCatalogs() async {
        guard let service else { return }
        isLoadingCatalogs = true
        defer { isLoadingCatalogs = false }

        async let foldersTask = service.fetchFolders(parentID: nil, space: .team)
        async let albumsTask = service.fetchAlbums()

        let rawRoots = (try? await foldersTask) ?? []
        albums = ((try? await albumsTask) ?? []).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }

        // The synthetic "/" root duplicates "所有照片" and the real
        // first-level folders; keep only real folders in the sidebar tree.
        folderRoots = rawRoots.filter { $0.name != "/" }
        folderChildrenByParent = [:]
        expandedFolderIDs = []
        rebuildFolderRows()

        // Keep the sidebar collapsed by default; children are loaded when a
        // folder is expanded (or by the main view's current-folder load).
    }

    func isFolderExpanded(_ id: Int) -> Bool { expandedFolderIDs.contains(id) }

    func toggleFolderExpansion(_ folder: PhotoFolder) {
        if expandedFolderIDs.contains(folder.id) {
            expandedFolderIDs.remove(folder.id)
            rebuildFolderRows()
            return
        }
        expandedFolderIDs.insert(folder.id)
        rebuildFolderRows()
        if folderChildrenByParent[folder.id] == nil {
            Task { await loadFolderChildren(folderID: folder.id) }
        }
    }

    private func loadFolderChildren(folderID: Int) async {
        guard let service else { return }
        let children = (try? await service.fetchFolders(parentID: folderID, space: .team)) ?? []
        guard expandedFolderIDs.contains(folderID) else { return }
        folderChildrenByParent[folderID] = children.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
        rebuildFolderRows()
    }

    private func rebuildFolderRows() {
        var rows: [(folder: PhotoFolder, depth: Int)] = []
        var visited = Set<Int>()

        func append(_ folder: PhotoFolder, depth: Int) {
            guard !visited.contains(folder.id) else { return }
            visited.insert(folder.id)
            rows.append((folder, depth))
            guard expandedFolderIDs.contains(folder.id) else { return }
            let children = (folderChildrenByParent[folder.id] ?? []).sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            for child in children {
                append(child, depth: depth + 1)
            }
        }

        for root in folderRoots.sorted(by: {
            $0.fullPath.localizedStandardCompare($1.fullPath) == .orderedAscending
        }) {
            append(root, depth: 0)
        }
        folderRows = rows
    }

    private func loadFavorites(using service: any PhotoLibraryService) async {
        do {
            favorites = try await service.favoriteIDs(space: .team)
            favoritesAvailable = true
        } catch PhotoLibraryError.unsupported {
            // Only hide the section when the NAS explicitly lacks the API.
            favorites = []
            favoritesAvailable = false
        } catch {
            // A slow/transient NAS failure must not remove the entry; the
            // favorites page can retry and recover on selection or refresh.
            favorites = []
            favoritesAvailable = true
        }
    }

    // MARK: - Navigation

    var isFolderScope: Bool {
        if case .folder = selectionID { return true }
        return false
    }

    /// Immediate child folders of the current folder. Folder browsing is not
    /// recursive: deeper folders are loaded only when the user opens them.
    var currentFolderChildren: [PhotoFolder] {
        guard !isSearchActive, case .folder(let id, _, _) = currentScope else { return [] }
        return (folderChildrenByParent[id] ?? []).sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    func select(_ item: SidebarItemID, pushHistory: Bool = true) {
        // Choosing a sidebar section is an explicit request to browse the list;
        // leave the inline viewer so the new scope's photos are visible.
        if viewer != nil {
            closeViewer()
        }

        let wasSearching = isSearchActive
        if isSearchActive {
            searchText = ""
            isSearchActive = false
        }
        if item == selectionID, !items.isEmpty, !showPeopleGallery, !wasSearching {
            return
        }

        if pushHistory {
            if historyIndex >= 0, historyIndex < history.count - 1 {
                history.removeSubrange((historyIndex + 1)...)
            }
            if history.last != item {
                history.append(item)
            }
            historyIndex = history.count - 1
        }

        selectionID = item
        selection = []
        lastSelectedKey = nil
        searchTask?.cancel()

        switch item {
        case .people:
            showPeopleGallery = true
            screenTitle = "人物"
            currentScope = .timeline(space: .team)
            loadGeneration += 1
            items = []
            totalCount = nil
            errorMessage = nil
            isLoading = false
            isLoadingMore = false
            hasMore = false
            people = []
            peopleTotal = nil
            peopleNextOffset = 0
            peopleHasMore = false
            isLoadingMorePeople = false
            personCovers = [:]
            isLoadingPeople = true
            peopleLoadGeneration += 1
            Task { await reloadPeople() }
        case .timeline:
            configureScope(.timeline(space: .team), title: "所有照片")
        case .favorites:
            guard favoritesAvailable else {
                showToast("当前 NAS 的共享空间不支持收藏")
                return
            }
            configureScope(.favorites(space: .team), title: "收藏")
        case .recentlyAdded:
            configureScope(.recentlyAdded(space: .team), title: "最近添加")
        case .media(let kind):
            configureScope(.media(kind: kind, space: .team), title: kind.displayName)
        case .folder(let id, let name):
            items = []
            errorMessage = nil
            hasMore = false
            isLoadingMore = false
            isLoading = true
            configureScope(.folder(id: id, name: name, space: .team), title: name)
        case .album(let id, let name):
            configureScope(.album(id: id, name: name), title: name)
        case .person(let id, let name):
            configureScope(.person(id: id, name: name, space: .team), title: name)
        }
    }

    /// Navigate to a subfolder shown in the main folder view.
    func openFolder(_ folder: PhotoFolder) {
        select(.folder(id: folder.id, name: folder.displayName))
    }

    /// Clicking the already-selected folder row does not update the List
    /// selection, so refresh it explicitly instead of leaving the click silent.
    func reselectCurrentFolder() {
        guard case .folder(let id, let name, _) = currentScope else { return }
        if viewer != nil { closeViewer() }
        if isSearchActive {
            // Reuse the normal selection path so the search state is cleared
            // and the folder scope is restored.
            select(.folder(id: id, name: name))
            return
        }
        guard !isLoading else { return }
        showToast("正在刷新文件夹…")
        Task { await loadPage(reset: true) }
    }

    /// `List` does not write its selection binding for a click on the already
    /// selected row. The four top-level menu rows (and the synthetic media /
    /// album rows) call this explicitly when that happens.
    func reselectCurrentMenu() {
        if viewer != nil { closeViewer() }
        if isSearchActive {
            select(selectionID)
            return
        }
        switch selectionID {
        case .people:
            guard !isLoadingPeople else { return }
            Task { await reloadPeople(showRefreshToast: true) }
        case .folder:
            reselectCurrentFolder()
        case .timeline, .favorites, .recentlyAdded, .media, .album, .person:
            guard !isLoading else { return }
            showToast("正在刷新…")
            Task { await loadPage(reset: true) }
        }
    }

    private func configureScope(_ scope: LibraryScope, title: String) {
        showPeopleGallery = false
        currentScope = scope
        screenTitle = title
        totalCount = nil
        items = []
        errorMessage = nil
        hasMore = false
        isLoading = true
        isLoadingMore = false
        Task { await loadPage(reset: true) }
    }

    private func reloadCurrentFolderOrPage() async {
        await loadPage(reset: true)
    }

    func goBack() {
        guard canGoBack else { return }
        historyIndex -= 1
        select(history[historyIndex], pushHistory: false)
    }

    func goForward() {
        guard canGoForward else { return }
        historyIndex += 1
        select(history[historyIndex], pushHistory: false)
    }

    func openPerson(_ person: PhotoPerson) {
        select(.person(id: person.id, name: person.displayName))
    }

    /// Loads the shared-space People catalog. The service issues the Photos
    /// web client's count request before listing people with their thumbnail
    /// cache keys.
    func reloadPeople(showRefreshToast: Bool = false) async {
        guard let service else { return }
        peopleLoadGeneration += 1
        let generation = peopleLoadGeneration
        isLoadingPeople = true
        isLoadingMorePeople = false
        peopleHasMore = false
        peopleNextOffset = 0
        if showRefreshToast { showToast("正在刷新人物…") }
        do {
            let page = try await service.fetchPeople(space: .team)
            guard generation == peopleLoadGeneration else { return }
            people = page.people
            peopleTotal = page.total
            peopleNextOffset = page.people.count
            updatePeopleHasMore(after: page.people, nextOffset: peopleNextOffset)
            personCovers = [:]
            isLoadingPeople = false
        } catch {
            guard generation == peopleLoadGeneration else { return }
            isLoadingPeople = false
            if selectionID == .people {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Appends the next 100-person page. The People gallery calls this when
    /// its last visible card appears; a generation check prevents a page from
    /// landing after the menu was refreshed or re-selected.
    func loadMorePeople() async {
        guard let service, !isLoadingPeople, !isLoadingMorePeople, peopleHasMore else {
            return
        }
        let generation = peopleLoadGeneration
        let offset = peopleNextOffset
        isLoadingMorePeople = true
        do {
            let nextPage = try await service.fetchPeoplePage(
                space: .team, offset: offset, limit: peoplePageSize
            )
            guard generation == peopleLoadGeneration else { return }
            let existing = Set(people.map(\.id))
            let fresh = nextPage.filter { !existing.contains($0.id) }
            people.append(contentsOf: fresh)
            peopleNextOffset = offset + nextPage.count
            updatePeopleHasMore(after: nextPage, nextOffset: peopleNextOffset)
            if !nextPage.isEmpty && fresh.isEmpty {
                // Do not keep requesting the same page if the server ignores
                // the offset and returns only people already shown.
                peopleHasMore = false
            }
            isLoadingMorePeople = false
        } catch {
            guard generation == peopleLoadGeneration else { return }
            isLoadingMorePeople = false
            peopleHasMore = false
            if selectionID == .people {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func updatePeopleHasMore(after page: [PhotoPerson], nextOffset: Int) {
        guard !page.isEmpty, page.count >= peoplePageSize else {
            peopleHasMore = false
            return
        }
        if let total = peopleTotal {
            peopleHasMore = nextOffset < total
        } else {
            peopleHasMore = true
        }
    }

    // MARK: - Loading

    func loadPage(reset: Bool) async {
        guard let service, !showPeopleGallery else { return }
        if reset {
            loadGeneration += 1
            let generation = loadGeneration
            isLoading = true
            isLoadingMore = false
            errorMessage = nil
            hasMore = false
            selection = []
            lastSelectedKey = nil
            let scope = currentScope
            if case .folder(let id, _, let space) = scope {
                // Only this folder: its immediate child folders and its own
                // photos. Descendant folders are loaded when opened.
                async let pageTask = service.fetchItems(scope: scope, offset: 0, limit: pageSize)
                async let childrenTask = service.fetchFolders(parentID: id, space: space)
                do {
                    let page = try await pageTask
                    let children = (try? await childrenTask) ?? []
                    guard generation == loadGeneration else { return }
                    folderChildrenByParent[id] = children.sorted {
                        $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
                    }
                    rebuildFolderRows()
                    items = page.items
                    totalCount = page.total ?? knownTotal(for: scope)
                    hasMore = page.hasMore
                    isLoading = false
                    prefetchThumbnails()
                } catch {
                    _ = try? await childrenTask
                    guard generation == loadGeneration else { return }
                    items = []
                    totalCount = nil
                    hasMore = false
                    isLoading = false
                    errorMessage = error.localizedDescription
                }
                return
            }
            do {
                let page = try await service.fetchItems(scope: scope, offset: 0, limit: pageSize)
                guard generation == loadGeneration else { return }
                items = page.items
                totalCount = page.total ?? knownTotal(for: scope)
                hasMore = page.hasMore
                if case .search = scope {
                    screenTitle = "搜索"
                }
                isLoading = false
                prefetchThumbnails()
            } catch {
                guard generation == loadGeneration else { return }
                items = []
                totalCount = nil
                hasMore = false
                isLoading = false
                errorMessage = error.localizedDescription
            }
        } else {
            await loadMore()
        }
    }

    /// Some APIs (notably the shared-space timeline) omit `total`. Use counts
    /// already returned by the catalog APIs instead of showing a loaded count.
    private func knownTotal(for scope: LibraryScope) -> Int? {
        switch scope {
        case .favorites:
            guard favoritesAvailable, !favorites.isEmpty else { return nil }
            return favorites.count
        case .album(let id, _):
            guard let count = albums.first(where: { $0.id == id })?.itemCount,
                  count > 0 else { return nil }
            return count
        case .person(let id, _, _):
            guard let count = people.first(where: { $0.id == id })?.itemCount,
                  count > 0 else { return nil }
            return count
        default:
            return nil
        }
    }

    func loadMore() async {
        guard let service, hasMore, !isLoadingMore, !isLoading else { return }
        let generation = loadGeneration
        isLoadingMore = true
        let scope = currentScope
        let offset = items.count
        do {
            let page = try await service.fetchItems(scope: scope, offset: offset, limit: pageSize)
            guard generation == loadGeneration else { return }
            let existing = Set(items.map(\.stableKey))
            items.append(contentsOf: page.items.filter { !existing.contains($0.stableKey) })
            if let total = page.total { totalCount = total }
            hasMore = page.hasMore
            prefetchThumbnails()
        } catch {
            guard generation == loadGeneration else { return }
            hasMore = false
        }
        isLoadingMore = false
    }

    func retryImages() {
        store?.clearFailures()
        imageRetryToken += 1
    }

    /// After the app becomes active again, let images that failed during an
    /// outage retry immediately instead of waiting for the backoff window.
    func recoverImagesAfterActivation() {
        guard let store, store.hasFailures else { return }
        retryImages()
    }

    /// Called when the service cannot re-login automatically (bad password,
    /// OTP, disabled account). Fall back to the login screen instead of leaving
    /// every image request stuck on "照片加载失败".
    func handleLoginRequired(message: String) {
        guard sessionState == .ready, !isDemo else { return }
        pauseSlideshow()
        viewer = nil
        searchText = ""
        isSearchActive = false
        service = nil
        store = nil
        pendingConnection = nil
        pendingOTP = ""
        sessionState = .loggedOut
        loginError = message
    }

    func refresh() {
        store?.clearFailures()
        Task {
            await loadCatalogs()
            if let service {
                await loadFavorites(using: service)
            }
            if showPeopleGallery {
                await reloadPeople()
            } else {
                await reloadCurrentFolderOrPage()
            }
            refreshCacheUsage()
            showToast("已刷新")
        }
    }

    private func prefetchThumbnails() {
        // PhotoCell requests `.medium`; warm the exact cache keys it uses.
        store?.prefetch(Array(items.prefix(60)), size: .medium, limit: 40, concurrency: 4)
    }

    // MARK: - Search

    func requestSearchFocus() {
        searchFocusToken += 1
    }

    func searchTextChanged() {
        searchTask?.cancel()
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty {
            if isSearchActive {
                isSearchActive = false
                screenTitle = showPeopleGallery ? "人物" : currentScope.title
                Task { await reloadCurrentFolderOrPage() }
            }
            return
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            await self?.performSearch(keyword)
        }
    }

    /// Called directly by the native search field, avoiding SwiftUI binding
    /// timing issues inside the toolbar.
    func updateSearchText(_ value: String) {
        guard value != searchText else { return }
        searchText = value
        searchTextChanged()
    }

    func submitSearch() {
        searchTask?.cancel()
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        Task { await performSearch(keyword) }
    }

    func cancelSearch() {
        searchTask?.cancel()
        guard isSearchActive || !searchText.isEmpty else { return }
        searchText = ""
        isSearchActive = false
        screenTitle = showPeopleGallery ? "人物" : currentScope.title
        Task { await reloadCurrentFolderOrPage() }
    }

    private func performSearch(_ keyword: String) async {
        guard let service else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isSearchActive = true
        isLoading = true
        errorMessage = nil
        selection = []
        lastSelectedKey = nil
        do {
            let page = try await service.searchItems(keyword: keyword, space: .team,
                                                    offset: 0, limit: pageSize)
            guard generation == loadGeneration else { return }
            items = page.items
            totalCount = page.total
            hasMore = page.hasMore
            screenTitle = "搜索"
            isLoading = false
            prefetchThumbnails()
        } catch {
            guard generation == loadGeneration else { return }
            items = []
            totalCount = nil
            hasMore = false
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Selection

    func handleTap(_ item: PhotoItem, modifiers: NSEvent.ModifierFlags) {
        let key = item.stableKey
        if modifiers.contains(.shift),
           let anchor = lastSelectedKey,
           let start = items.firstIndex(where: { $0.stableKey == anchor }),
           let end = items.firstIndex(where: { $0.stableKey == key }) {
            let range = start <= end ? start...end : end...start
            selection = Set(items[range].map(\.stableKey))
        } else if modifiers.contains(.command) {
            if selection.contains(key) { selection.remove(key) } else { selection.insert(key) }
        } else {
            selection = [key]
        }
        lastSelectedKey = key
        if selection.count == 1, singleSelectedItem == nil {
            setInspectorVisible(false)
        }
    }

    func toggleSelection(_ item: PhotoItem) {
        let key = item.stableKey
        if selection.contains(key) {
            selection.remove(key)
        } else {
            selection.insert(key)
        }
        lastSelectedKey = key
    }

    func clearSelection() {
        selection = []
        lastSelectedKey = nil
    }

    func selectOnly(_ item: PhotoItem) {
        selection = [item.stableKey]
        lastSelectedKey = item.stableKey
    }

    func inspect(_ item: PhotoItem) {
        selectOnly(item)
        setInspectorVisible(true)
    }

    func inspectSelection() {
        guard !selection.isEmpty else {
            showToast("请选择项目")
            return
        }
        setInspectorVisible(true)
    }

    func selectAll() {
        selection = Set(items.map(\.stableKey))
    }

    // MARK: - Favorites

    func isFavorite(_ item: PhotoItem) -> Bool {
        item.space == .team && favoritesAvailable && favorites.contains(item.id)
    }

    func toggleFavorite(_ item: PhotoItem) {
        guard favoritesAvailable else {
            showToast("当前 NAS 的共享空间不支持收藏")
            return
        }
        guard item.space == .team else { return }
        guard let service else { return }
        let target = !favorites.contains(item.id)
        if target { favorites.insert(item.id) } else { favorites.remove(item.id) }
        Task {
            do {
                try await service.setFavorite(itemID: item.id, space: .team, favorite: target)
                if case .favorites = currentScope, !target {
                    await loadPage(reset: true)
                }
            } catch {
                if target { favorites.remove(item.id) } else { favorites.insert(item.id) }
                errorMessage = error.localizedDescription
            }
        }
    }

    func favoriteSelected() {
        guard favoritesAvailable else {
            showToast("当前 NAS 的共享空间不支持收藏")
            return
        }
        let selected = selectedItems.filter { $0.space == .team }
        guard !selected.isEmpty, let service else {
            showToast("请选择共享空间中的照片")
            return
        }
        let allFavorite = selected.allSatisfy { favorites.contains($0.id) }
        let target = !allFavorite
        for item in selected {
            if target { favorites.insert(item.id) } else { favorites.remove(item.id) }
        }
        Task {
            for item in selected {
                do {
                    try await service.setFavorite(itemID: item.id, space: .team, favorite: target)
                } catch {
                    for item in selected {
                        if target { favorites.remove(item.id) } else { favorites.insert(item.id) }
                    }
                    errorMessage = error.localizedDescription
                    return
                }
            }
            showToast(target ? "已收藏 \(selected.count) 项" : "已取消收藏")
            if case .favorites = currentScope {
                await loadPage(reset: true)
            }
        }
    }

    // MARK: - Album/person covers

    func coverImage(for person: PhotoPerson, forceRetry: Bool = false) async -> NSImage? {
        let key = personCoverKey(person)
        if let image = personCovers[key] { return image }
        guard let store,
              let image = await store.image(for: person, space: .team,
                                            forceRetry: forceRetry) else { return nil }
        personCovers[key] = image
        return image
    }

    private func personCoverKey(_ person: PhotoPerson) -> String {
        "\(person.id)-\(person.thumbnailCacheKey ?? "none")"
    }

    // MARK: - Viewer

    func openViewer(_ item: PhotoItem) {
        guard let index = items.firstIndex(where: { $0.stableKey == item.stableKey }) else { return }
        pauseSlideshow()
        selection = [item.stableKey]
        lastSelectedKey = item.stableKey
        viewer = ViewerSession(items: items, index: index)
        viewerInfoVisible = false
        viewerFilmstripVisible = true
        viewerRequestToken += 1
    }

    func openViewerForSelection() {
        if let item = singleSelectedItem {
            openViewer(item)
        } else if let first = selectedItems.first {
            openViewer(first)
        } else {
            showToast("请选择一张照片")
        }
    }

    func viewerNext() {
        guard let session = viewer else { return }
        guard session.index + 1 < session.items.count else {
            if hasMore {
                Task {
                    await loadMore()
                    if var updated = viewer {
                        updated.items = items
                        viewer = updated
                    }
                    restartSlideshowTimerIfNeeded()
                }
            }
            return
        }
        moveViewer(to: session.index + 1)
        restartSlideshowTimerIfNeeded()
    }

    func viewerPrevious() {
        guard let session = viewer, session.index > 0 else { return }
        moveViewer(to: session.index - 1)
        restartSlideshowTimerIfNeeded()
    }

    func showViewerItem(_ item: PhotoItem) {
        guard let session = viewer,
              let index = session.items.firstIndex(where: { $0.stableKey == item.stableKey }) else { return }
        moveViewer(to: index)
        restartSlideshowTimerIfNeeded()
    }

    func closeViewer() {
        pauseSlideshow()
        viewer = nil
    }

    // MARK: - Slideshow

    func toggleSlideshow() {
        if isSlideshowPlaying {
            pauseSlideshow()
        } else {
            startSlideshow()
        }
    }

    func startSlideshow() {
        guard viewer != nil else { return }
        guard let current = viewerItem, !current.isVideo else {
            showToast("幻灯片只播放照片")
            return
        }
        guard !isSlideshowPlaying else { return }
        isSlideshowPlaying = true
        scheduleSlideshowTick()
    }

    func pauseSlideshow() {
        slideshowTask?.cancel()
        slideshowTask = nil
        isSlideshowPlaying = false
    }

    private func restartSlideshowTimerIfNeeded() {
        guard isSlideshowPlaying else { return }
        scheduleSlideshowTick()
    }

    /// One sleeping task drives the slideshow; it does not run a polling timer.
    /// Each tick advances the existing viewer, so it uses the same image
    /// loading/caching path as manually browsing photos.
    private func scheduleSlideshowTick() {
        slideshowTask?.cancel()
        let interval = slideshowIntervalNanoseconds
        slideshowTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: interval)
                } catch {
                    return
                }
                guard let self, self.isSlideshowPlaying else { return }
                await self.advanceSlideshow()
            }
        }
    }

    private func advanceSlideshow() async {
        guard isSlideshowPlaying, let session = viewer else { return }
        if let next = nextPhotoIndex(after: session.index, in: session.items) {
            moveViewer(to: next)
            return
        }

        guard hasMore else {
            endSlideshow()
            return
        }

        let previousCount = items.count
        await loadMore()
        guard isSlideshowPlaying, var updated = viewer else { return }
        if items.count > previousCount {
            updated.items = items
            viewer = updated
            if let next = nextPhotoIndex(after: updated.index, in: updated.items) {
                moveViewer(to: next)
                return
            }
        }
        if !hasMore {
            endSlideshow()
        }
    }

    private func nextPhotoIndex(after index: Int, in list: [PhotoItem]) -> Int? {
        guard index + 1 < list.count else { return nil }
        return list[(index + 1)...].firstIndex { !$0.isVideo }
    }

    private func moveViewer(to index: Int) {
        guard var session = viewer, session.items.indices.contains(index) else { return }
        session.index = index
        viewer = session
        if let item = session.current {
            selection = [item.stableKey]
            lastSelectedKey = item.stableKey
        }
    }

    private func endSlideshow() {
        pauseSlideshow()
        showToast("幻灯片播放结束")
    }

    func toggleViewerFavorite() {
        guard let item = viewerItem else { return }
        toggleFavorite(item)
    }

    func toggleViewerFilmstrip() {
        viewerFilmstripVisible.toggle()
    }

    // MARK: - Albums

    func prepareAddToAlbum(for item: PhotoItem) {
        if !selection.contains(item.stableKey) {
            selectOnly(item)
        }
        var targets = selectedItems
        if targets.isEmpty { targets = [item] }
        albumItemsToAdd = targets
        albumMutationError = nil
        showAddToAlbumSheet = true
    }

    func cancelAddToAlbum() {
        guard !isAddingToAlbum else { return }
        showAddToAlbumSheet = false
        albumItemsToAdd = []
        albumMutationError = nil
    }

    func addToAlbum(_ album: PhotoAlbum) {
        guard !isAddingToAlbum, let service, !albumItemsToAdd.isEmpty else { return }
        let targets = albumItemsToAdd
        isAddingToAlbum = true
        albumMutationError = nil
        Task {
            do {
                try await service.addItemsToAlbum(album.id, items: targets)
                isAddingToAlbum = false
                showAddToAlbumSheet = false
                albumItemsToAdd = []
                await refreshAlbums()
                if case .album(let id, _) = currentScope, id == album.id {
                    await loadPage(reset: true)
                }
                showToast("已添加 \(targets.count) 项到「\(album.name)」")
            } catch {
                isAddingToAlbum = false
                albumMutationError = "添加失败：\(error.localizedDescription)"
            }
        }
    }

    func createAlbumAndAdd(named name: String) {
        guard !isAddingToAlbum, let service, !albumItemsToAdd.isEmpty else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            albumMutationError = "相册名称不能为空。"
            return
        }
        let targets = albumItemsToAdd
        isAddingToAlbum = true
        albumMutationError = nil
        Task {
            do {
                try await service.createAlbum(name: trimmed, items: targets)
                isAddingToAlbum = false
                showAddToAlbumSheet = false
                albumItemsToAdd = []
                await refreshAlbums()
                showToast("已新建「\(trimmed)」并添加 \(targets.count) 项")
            } catch {
                isAddingToAlbum = false
                albumMutationError = "新建失败：\(error.localizedDescription)"
            }
        }
    }

    var currentAlbum: PhotoAlbum? {
        guard case .album(let id, _) = currentScope else { return nil }
        return albums.first { $0.id == id }
    }

    func removeFromAlbum(for item: PhotoItem) {
        guard !isMutatingAlbum, let album = currentAlbum, let service else { return }
        if !selection.contains(item.stableKey) { selectOnly(item) }
        let targets = selectedItems.isEmpty ? [item] : selectedItems
        guard !targets.isEmpty else { return }
        isMutatingAlbum = true
        Task {
            do {
                try await service.removeItemsFromAlbum(album.id, items: targets)
                let keys = Set(targets.map(\.stableKey))
                let removed = items.filter { keys.contains($0.stableKey) }.count
                items.removeAll { keys.contains($0.stableKey) }
                selection.subtract(keys)
                if let totalCount { self.totalCount = max(0, totalCount - removed) }
                await refreshAlbums()
                isMutatingAlbum = false
                showToast("已从「\(album.name)」移出 \(targets.count) 项")
            } catch {
                isMutatingAlbum = false
                errorMessage = "移出相册失败：\(error.localizedDescription)"
            }
        }
    }

    func promptRenameAlbum(_ album: PhotoAlbum) {
        guard !isMutatingAlbum else { return }
        let alert = NSAlert()
        alert.messageText = "重命名相册"
        alert.informativeText = "输入新的相册名称。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = album.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "相册名称不能为空。"
            return
        }
        guard let service else { return }
        isMutatingAlbum = true
        Task {
            do {
                try await service.renameAlbum(album.id, name: name)
                await refreshAlbums()
                if case .album(let id, _) = currentScope, id == album.id {
                    currentScope = .album(id: id, name: name)
                    selectionID = .album(id: id, name: name)
                    screenTitle = name
                }
                isMutatingAlbum = false
                showToast("相册已重命名为「\(name)」")
            } catch {
                isMutatingAlbum = false
                errorMessage = "重命名失败：\(error.localizedDescription)"
            }
        }
    }

    func promptDeleteAlbum(_ album: PhotoAlbum) {
        guard !isMutatingAlbum else { return }
        let alert = NSAlert()
        alert.messageText = "删除相册「\(album.name)」？"
        alert.informativeText = "只会删除相册本身，相册中的照片仍会保留在照片库中。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除相册")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let service else { return }
        isMutatingAlbum = true
        let wasCurrent = currentAlbum?.id == album.id
        Task {
            do {
                try await service.deleteAlbum(album.id)
                albums.removeAll { $0.id == album.id }
                isMutatingAlbum = false
                if wasCurrent {
                    select(.timeline)
                }
                showToast("已删除相册「\(album.name)」")
            } catch {
                isMutatingAlbum = false
                errorMessage = "删除相册失败：\(error.localizedDescription)"
            }
        }
    }

    private func refreshAlbums() async {
        guard let service else { return }
        let fetched = (try? await service.fetchAlbums()) ?? []
        albums = fetched.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // MARK: - Delete

    func requestDeleteSelection() {
        guard !isDeleting else { return }
        var targets = selectedItems
        if targets.isEmpty, let viewerItem {
            targets = [viewerItem]
        }
        var seen = Set<String>()
        targets = targets.filter { seen.insert($0.stableKey).inserted }
        guard !targets.isEmpty else {
            showToast("请选择要删除的照片")
            return
        }
        pendingDeleteItems = targets
    }

    func cancelDelete() {
        pendingDeleteItems = []
    }

    func confirmDelete() {
        let targets = pendingDeleteItems
        pendingDeleteItems = []
        guard !targets.isEmpty, !isDeleting else { return }
        Task { await performDelete(targets) }
    }

    private func performDelete(_ targets: [PhotoItem]) async {
        guard let service else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await service.deleteItems(targets)
            let keys = Set(targets.map(\.stableKey))
            let ids = Set(targets.map(\.id))
            let removed = items.filter { keys.contains($0.stableKey) }.count
            items.removeAll { keys.contains($0.stableKey) }
            selection.subtract(keys)
            favorites.subtract(ids)
            if let totalCount {
                self.totalCount = max(0, totalCount - removed)
            }
            if let session = viewer {
                let remaining = session.items.filter { !keys.contains($0.stableKey) }
                if remaining.isEmpty {
                    pauseSlideshow()
                    viewer = nil
                } else {
                    let index = min(session.index, remaining.count - 1)
                    viewer = ViewerSession(items: remaining, index: index)
                    if let next = viewer?.current {
                        selection = [next.stableKey]
                        lastSelectedKey = next.stableKey
                    }
                }
            }
            showToast("已删除 \(targets.count) 项")
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
            await reloadCurrentFolderOrPage()
        }
    }

    // MARK: - Export

    func exportSelected() {
        var itemsToExport = selectedItems
        if itemsToExport.isEmpty, let viewerItem {
            itemsToExport = [viewerItem]
        }
        guard !itemsToExport.isEmpty else {
            showToast("请选择要导出的项目")
            return
        }
        guard let service else { return }

        if itemsToExport.count == 1, let item = itemsToExport.first {
            let panel = NSSavePanel()
            panel.title = "导出照片"
            panel.prompt = "导出"
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = exportFilename(for: item)
            guard panel.runModal() == .OK, let url = panel.url else { return }
            Task {
                do {
                    let data = try await service.originalData(for: item)
                    try data.write(to: url, options: .atomic)
                    showToast("已导出 \(item.filename)")
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } else {
            let panel = NSOpenPanel()
            panel.title = "选择导出位置"
            panel.prompt = "导出到这里"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let directory = panel.url else { return }
            showToast("正在导出 \(itemsToExport.count) 项…")
            Task {
                var succeeded = 0
                var failed = 0
                for item in itemsToExport {
                    do {
                        let data = try await service.originalData(for: item)
                        let url = uniqueURL(in: directory, filename: exportFilename(for: item))
                        try data.write(to: url, options: .atomic)
                        succeeded += 1
                    } catch {
                        failed += 1
                    }
                }
                if failed == 0 {
                    showToast("已导出 \(succeeded) 项")
                } else {
                    showToast("已导出 \(succeeded) 项，\(failed) 项失败")
                }
            }
        }
    }

    private func exportFilename(for item: PhotoItem) -> String {
        let base = item.baseName.replacingOccurrences(of: "/", with: "-")
        if isDemo {
            return base + (item.isVideo ? "_poster.jpg" : ".jpg")
        }
        return item.filename
    }

    private func uniqueURL(in directory: URL, filename: String) -> URL {
        let fileManager = FileManager.default
        var candidate = directory.appendingPathComponent(filename)
        guard fileManager.fileExists(atPath: candidate.path) else { return candidate }
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var index = 2
        while fileManager.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            candidate = directory.appendingPathComponent(name)
            index += 1
        }
        return candidate
    }

    func copyFilenames() {
        let selected = selectedItems.isEmpty ? [viewerItem].compactMap { $0 } : selectedItems
        guard !selected.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(selected.map(\.filename).joined(separator: "\n"), forType: .string)
        showToast(selected.count == 1 ? "已复制文件名" : "已复制 \(selected.count) 个文件名")
    }

    // MARK: - Cache

    func refreshCacheUsage() {
        cacheUsage = store?.diskUsageBytes() ?? 0
    }

    func clearCache() {
        store?.clearAll()
        cacheUsage = 0
        showToast("缩略图缓存已清除")
    }

    // MARK: - Toast & errors

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    func setGroupMode(_ mode: GroupMode) {
        groupMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "myphotos.groupMode")
    }

    func setZoom(_ value: Double) {
        zoom = min(1, max(0, value))
        UserDefaults.standard.set(zoom, forKey: "myphotos.zoom")
    }

    func setInspectorVisible(_ visible: Bool) {
        inspectorVisible = visible
        UserDefaults.standard.set(visible, forKey: "myphotos.inspectorVisible")
    }

    func toggleInspector() {
        setInspectorVisible(!inspectorVisible)
    }

    func zoomIn() {
        setZoom(zoom + 0.12)
    }

    func zoomOut() {
        setZoom(zoom - 0.12)
    }

    func resetZoom() {
        setZoom(0.28)
    }
}
