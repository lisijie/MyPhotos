import XCTest
@testable import MyPhotosCore

/// Minimal URLProtocol that lets the tests exercise the real HTTP layer of
/// `SynologyService` without a NAS.
final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static var requests: [URLRequest] = []

    static func reset() {
        handler = nil
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    // MARK: Helpers shared by the tests

    static func queryItems(_ request: URLRequest) -> [String: String] {
        let components = URLComponents(url: request.url ?? URL(string: "https://invalid")!,
                                       resolvingAgainstBaseURL: false)
        var result: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            result[item.name] = item.value
        }
        if let body = bodyData(request),
           let string = String(data: body, encoding: .utf8) {
            for pair in string.split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { continue }
                let key = String(parts[0]).removingPercentEncoding ?? String(parts[0])
                let value = String(parts[1]).removingPercentEncoding ?? String(parts[1])
                result[key] = value
            }
        }
        return result
    }

    static func bodyData(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    static func isWebThumbnail(_ request: URLRequest) -> Bool {
        guard let path = request.url?.path else { return false }
        return path.contains("/synofoto/api/v2/") && path.hasSuffix("/Thumbnail/get")
    }

    static func json(_ object: Any, for request: URLRequest, status: Int = 200) -> (HTTPURLResponse, Data) {
        let data = try! JSONSerialization.data(withJSONObject: object)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://invalid")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, data)
    }

    static func binary(_ data: Data, for request: URLRequest) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://invalid")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, data)
    }
}

final class SynologyServiceHTTPTests: XCTestCase {
    private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + Array(repeating: 0x42, count: 512) + [0xFF, 0xD9])

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func makeService() throws -> SynologyService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        let config = SynologyService.Configuration(
            server: URL(string: "https://nas.test:5001")!,
            username: "alice",
            password: "secret",
            allowSelfSigned: false
        )
        return try SynologyService(configuration: config, session: session)
    }

    private func loginSuccess(sid: String = "SID123",
                              token: String = "TOKEN123") -> [String: Any] {
        ["success": true, "data": ["sid": sid, "synotoken": token, "did": "dev"]]
    }

    private func itemJSON(id: Int, filename: String, type: String = "photo",
                          favorite: Bool = false, unitID: Int? = nil) -> [String: Any] {
        var item: [String: Any] = [
            "id": id,
            "filename": filename,
            "filesize": 123_456,
            "folder_id": 5,
            "time": 1_700_000_000 + id,
            "indexed_time": (1_700_000_000 + id) * 1000,
            "type": type,
            "additional": [
                "orientation": 1,
                "resolution": ["width": 4032, "height": 3024],
                "thumbnail": ["cache_key": "\(unitID ?? id)_1700000000",
                              "unit_id": unitID ?? id,
                              "sm": "ready", "m": "ready", "xl": "ready"],
                "exif": ["camera": "Test Camera", "aperture": "f/2.8", "iso": "100"],
            ],
        ]
        if favorite { item["favorite"] = true }
        return item
    }

    private func listResponse(_ items: [[String: Any]]) -> [String: Any] {
        ["success": true, "data": ["list": items, "total": items.count]]
    }

    func testLoginProbeAndTimeline() async throws {
        var authParams: [String: String] = [:]
        var authHeaders: [String: String] = [:]
        var listPath: String?
        var itemCookie: String?
        var itemToken: String?

        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            let path = request.url?.path ?? ""
            if path.hasSuffix("/auth.cgi") {
                authParams = params
                authHeaders = [
                    "content-type": request.value(forHTTPHeaderField: "Content-Type") ?? "",
                ]
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if path.hasSuffix("/entry.cgi") {
                if params["api"] == "SYNO.Foto.Browse.Item" {
                    listPath = path
                    itemCookie = request.value(forHTTPHeaderField: "Cookie")
                    itemToken = request.value(forHTTPHeaderField: "X-Syno-Token")
                    return MockURLProtocol.json(
                        self.listResponse([
                            self.itemJSON(id: 101, filename: "IMG_0001.JPG"),
                            self.itemJSON(id: 102, filename: "IMG_0002.JPG"),
                        ]),
                        for: request
                    )
                }
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()

        XCTAssertEqual(authParams["api"], "SYNO.API.Auth")
        XCTAssertEqual(authParams["method"], "login")
        XCTAssertEqual(authParams["account"], "alice")
        XCTAssertEqual(authParams["passwd"], "secret")
        XCTAssertEqual(authParams["session"], "webui")
        XCTAssertEqual(authParams["format"], "cookie")
        XCTAssertEqual(authParams["enable_syno_token"], "yes")
        XCTAssertTrue(authHeaders["content-type"]?.contains("x-www-form-urlencoded") ?? false)

        let page = try await service.fetchItems(scope: .timeline(space: .personal),
                                                offset: 0, limit: 20)
        XCTAssertEqual(page.items.count, 2)
        XCTAssertEqual(page.items.first?.filename, "IMG_0001.JPG")
        XCTAssertEqual(page.total, 2)
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(listPath, "/webapi/entry.cgi")
        XCTAssertEqual(itemCookie, "id=SID123")
        XCTAssertEqual(itemToken, "TOKEN123")
    }

    func testInvalidCredentials() async throws {
        MockURLProtocol.handler = { request in
            MockURLProtocol.json(["success": false, "error": ["code": 400]], for: request)
        }
        let service = try makeService()
        do {
            try await service.authenticate()
            XCTFail("Expected invalid credentials")
        } catch let error as SynologyAuthError {
            guard case .invalidCredentials = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testOTPFlow() async throws {
        var otpSeen: String?
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                if let otp = params["otp_code"], !otp.isEmpty {
                    otpSeen = otp
                    return MockURLProtocol.json(self.loginSuccess(), for: request)
                }
                return MockURLProtocol.json(["success": false, "error": ["code": 403]], for: request)
            }
            return MockURLProtocol.json(self.listResponse([self.itemJSON(id: 1, filename: "A.JPG")]),
                                        for: request)
        }

        let service = try makeService()
        do {
            try await service.authenticate()
            XCTFail("Expected OTP requirement")
        } catch let error as SynologyAuthError {
            guard case .otpRequired = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        try await service.authenticate(otpCode: "654321")
        XCTAssertEqual(otpSeen, "654321")
        let page = try await service.fetchItems(scope: .timeline(space: .personal), offset: 0, limit: 10)
        XCTAssertEqual(page.items.count, 1)
    }

    func testFallsBackToPhotoWebAPIRoot() async throws {
        var paths: [String] = []
        MockURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            let params = MockURLProtocol.queryItems(request)
            paths.append(path)
            if path.hasSuffix("/auth.cgi") {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                if path.hasPrefix("/photo/") {
                    return MockURLProtocol.json(self.listResponse([self.itemJSON(id: 7, filename: "B.JPG")]),
                                                for: request)
                }
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .personal), offset: 0, limit: 10)
        XCTAssertEqual(page.items.count, 1)
        XCTAssertTrue(paths.contains("/photo/webapi/entry.cgi"))
        XCTAssertEqual(page.items.first?.filename, "B.JPG")
    }

    func testSessionExpiryTriggersRelogin() async throws {
        var loginCount = 0
        var browseCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                browseCalls += 1
                // First call is the root probe. Expire the session on the
                // first real listing request.
                if browseCalls == 2 {
                    return MockURLProtocol.json(["success": false, "error": ["code": 119]], for: request)
                }
                return MockURLProtocol.json(self.listResponse([self.itemJSON(id: 9, filename: "C.JPG")]),
                                            for: request)
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .personal), offset: 0, limit: 10)
        XCTAssertEqual(page.items.count, 1)
        XCTAssertGreaterThanOrEqual(loginCount, 2)
    }

    func testHTTP401TriggersReloginAndRetriesList() async throws {
        var loginCount = 0
        var listCalls = 0
        var listCookies: [String] = []
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                return MockURLProtocol.json(
                    self.loginSuccess(sid: "SID\(loginCount)", token: "TOKEN\(loginCount)"),
                    for: request
                )
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                listCalls += 1
                listCookies.append(request.value(forHTTPHeaderField: "Cookie") ?? "")
                if listCalls == 1 {
                    return MockURLProtocol.json(
                        ["success": false, "error": ["code": 119]],
                        for: request,
                        status: 401
                    )
                }
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 9, filename: "C.JPG")]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .team),
                                                offset: 0, limit: 10)
        XCTAssertEqual(page.items.map(\.id), [9])
        XCTAssertEqual(listCalls, 2)
        XCTAssertEqual(loginCount, 2)
        XCTAssertEqual(listCookies, ["id=SID1", "id=SID2"])
    }

    func testFolder803AfterRebootReauthenticatesAndRetries() async throws {
        var loginCount = 0
        var childListCalls = 0
        var retryCookie: String?
        var retryHeaderToken: String?
        var retryQueryToken: String?
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                return MockURLProtocol.json(
                    self.loginSuccess(sid: "SID\(loginCount)", token: "TOKEN\(loginCount)"),
                    for: request
                )
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Folder" {
                if params["method"] == "list_parents" {
                    return MockURLProtocol.json(
                        ["success": true, "data": ["list": [
                            ["id": 1542, "name": "/2016年", "parent": 1]
                        ]]],
                        for: request
                    )
                }
                childListCalls += 1
                if childListCalls == 1 {
                    // DSM discarded the session on reboot; Photos reports the
                    // stale folder request as 803 instead of a session code.
                    return MockURLProtocol.json(
                        ["success": false, "error": ["code": 803]], for: request
                    )
                }
                retryCookie = request.value(forHTTPHeaderField: "Cookie")
                retryHeaderToken = request.value(forHTTPHeaderField: "X-Syno-Token")
                retryQueryToken = params["SynoToken"]
                return MockURLProtocol.json(
                    ["success": true, "data": ["list": [
                        ["id": 1543, "name": "/2016年/01 月", "parent": 1542]
                    ]]],
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let roots = try await service.fetchFolders(parentID: nil, space: .team)
        XCTAssertEqual(roots.map(\.id), [1542])

        let children = try await service.fetchFolders(parentID: 1542, space: .team)
        XCTAssertEqual(children.map(\.id), [1543])
        XCTAssertEqual(loginCount, 2)
        XCTAssertEqual(childListCalls, 2)
        XCTAssertEqual(retryCookie, "id=SID2")
        XCTAssertEqual(retryHeaderToken, "TOKEN2")
        XCTAssertEqual(retryQueryToken, "TOKEN2")
    }

    func testPersistent803StopsAfterOneReLogin() async throws {
        var loginCount = 0
        var itemListCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                itemListCalls += 1
                return MockURLProtocol.json(
                    ["success": false, "error": ["code": 803]], for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        do {
            _ = try await service.fetchItems(
                scope: .folder(id: 1542, name: "2016年", space: .team),
                offset: 0, limit: 50
            )
            XCTFail("Expected a persistent 803 to be surfaced")
        } catch let error as DSMServerError {
            XCTAssertEqual(error.code, 803)
            XCTAssertEqual(error.localizedDescription,
                           "没有该共享空间文件夹的访问权限（代码 803）。")
        }
        XCTAssertEqual(loginCount, 2)
        XCTAssertEqual(itemListCalls, 2)
    }

    func testThumbnailReloginsAfterSessionExpiry() async throws {
        var loginCount = 0
        var thumbnailCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailCalls += 1
                if thumbnailCalls == 1 {
                    return MockURLProtocol.json(
                        ["success": false, "error": ["code": 106]],
                        for: request
                    )
                }
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 55, filename: "D.JPG")]),
                    for: request
                )
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let item = PhotoItem(id: 55, filename: "D.JPG",
                             time: Date(timeIntervalSince1970: 1_700_000_000))
        let data = try await service.thumbnailData(for: item, size: .medium)
        XCTAssertEqual(data, jpeg)
        XCTAssertEqual(thumbnailCalls, 2)
        XCTAssertEqual(loginCount, 2)
    }

    func testThumbnailHTTP401ReloginsAndRetries() async throws {
        var loginCount = 0
        var thumbnailCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailCalls += 1
                if thumbnailCalls == 1 {
                    return MockURLProtocol.json(
                        ["success": false, "error": ["code": 119]],
                        for: request,
                        status: 401
                    )
                }
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let item = PhotoItem(id: 55, filename: "D.JPG",
                             time: Date(timeIntervalSince1970: 1_700_000_000))
        let data = try await service.thumbnailData(for: item, size: .medium)
        XCTAssertEqual(data, jpeg)
        XCTAssertEqual(thumbnailCalls, 2)
        XCTAssertEqual(loginCount, 2)
    }

    func testThumbnail803AfterRebootReauthenticatesAndRetries() async throws {
        var loginCount = 0
        var thumbnailCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailCalls += 1
                if thumbnailCalls == 1 {
                    return MockURLProtocol.json(
                        ["success": false, "error": ["code": 803]],
                        for: request
                    )
                }
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 55, filename: "D.JPG")]),
                    for: request
                )
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let item = PhotoItem(id: 55, filename: "D.JPG",
                             time: Date(timeIntervalSince1970: 1_700_000_000))
        let data = try await service.thumbnailData(for: item, size: .medium)
        XCTAssertEqual(data, jpeg)
        XCTAssertEqual(thumbnailCalls, 2)
        XCTAssertEqual(loginCount, 2)
    }

    func testThumbnailReauthFailureRequestsLogin() async throws {
        var loginCount = 0
        let loginExpectation = expectation(forNotification: .synologyLoginRequired, object: nil)
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                loginCount += 1
                if loginCount == 1 {
                    return MockURLProtocol.json(self.loginSuccess(), for: request)
                }
                return MockURLProtocol.json(
                    ["success": false, "error": ["code": 400]],
                    for: request
                )
            }
            if MockURLProtocol.isWebThumbnail(request) {
                return MockURLProtocol.json(
                    ["success": false, "error": ["code": 106]],
                    for: request
                )
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 56, filename: "E.JPG")]),
                    for: request
                )
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let item = PhotoItem(id: 56, filename: "E.JPG",
                             time: Date(timeIntervalSince1970: 1_700_000_000))
        do {
            _ = try await service.thumbnailData(for: item, size: .medium)
            XCTFail("Expected re-login to fail")
        } catch {
            // Expected.
        }
        await fulfillment(of: [loginExpectation], timeout: 1.0)
        XCTAssertEqual(loginCount, 2)
    }

    func testThumbnailAndDownload() async throws {
        var thumbnailParams: [String: String] = [:]
        var thumbnailPath: String?
        var downloadParams: [String: String] = [:]
        var binaryHeaders: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailPath = request.url?.path
                thumbnailParams = params
                binaryHeaders = [
                    "cookie": request.value(forHTTPHeaderField: "Cookie") ?? "",
                    "token": request.value(forHTTPHeaderField: "X-Syno-Token") ?? "",
                ]
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(self.listResponse([self.itemJSON(id: 55, filename: "D.JPG")]),
                                            for: request)
            case "SYNO.Foto.Download":
                downloadParams = params
                return MockURLProtocol.binary(self.jpeg, for: request)
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .personal), offset: 0, limit: 10)
        let item = try XCTUnwrap(page.items.first)

        let thumb = try await service.thumbnailData(for: item, size: .medium)
        XCTAssertEqual(thumb, jpeg)
        XCTAssertEqual(thumbnailPath, "/synofoto/api/v2/p/Thumbnail/get")
        XCTAssertNil(thumbnailParams["api"])
        XCTAssertNil(thumbnailParams["mode"])
        XCTAssertNil(thumbnailParams["_sid"])
        XCTAssertEqual(thumbnailParams["size"], "\"m\"")
        XCTAssertEqual(thumbnailParams["type"], "\"unit\"")
        XCTAssertEqual(thumbnailParams["id"], "55")
        XCTAssertEqual(thumbnailParams["cache_key"], "\"55_1700000000\"")
        XCTAssertEqual(binaryHeaders["cookie"], "id=SID123")
        XCTAssertEqual(binaryHeaders["token"], "TOKEN123")

        let original = try await service.originalData(for: item)
        XCTAssertEqual(original, jpeg)
        XCTAssertEqual(downloadParams["api"], "SYNO.Foto.Download")
        XCTAssertEqual(downloadParams["unit_id"], "[55]")
        XCTAssertEqual(downloadParams["_sid"], "SID123")
    }

    func testSharedSpaceSearchFavoritesAndItems() async throws {
        var searchAPIs: [String] = []
        var searchMethods: [String] = []
        var searchParams: [String: String] = [:]
        var searchPaths: [String] = []
        var favoriteListParams: [String: String] = [:]
        var setFavoriteAPI: String?
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            let api = params["api"] ?? ""
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["method"] == "set_favorite" {
                setFavoriteAPI = api
                return MockURLProtocol.json(["success": true, "data": [:]], for: request)
            }
            switch api {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 11, filename: "SHARED_1.JPG")]),
                    for: request
                )
            case "SYNO.FotoTeam.Browse.Item":
                if params["favorite_only"] == "true" {
                    favoriteListParams = params
                    return MockURLProtocol.json(
                        self.listResponse([self.itemJSON(id: 14, filename: "SHARED_FAV.JPG",
                                                        favorite: true)]),
                        for: request
                    )
                }
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 12, filename: "SHARED_2.JPG")]),
                    for: request
                )
            case "SYNO.FotoTeam.Search.Search":
                searchAPIs.append(api)
                searchMethods.append(request.httpMethod ?? "")
                searchParams = params
                searchPaths.append(request.url?.path ?? "")
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 13, filename: "SHARED_SEARCH.JPG")]),
                    for: request
                )
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()

        let timeline = try await service.fetchItems(scope: .timeline(space: .team),
                                                   offset: 0, limit: 10)
        XCTAssertEqual(timeline.items.first?.filename, "SHARED_2.JPG")
        XCTAssertTrue(timeline.items.allSatisfy { $0.space == .team })

        let search = try await service.searchItems(keyword: "SHARED", space: .team,
                                                  offset: 0, limit: 10)
        XCTAssertEqual(search.items.first?.filename, "SHARED_SEARCH.JPG")
        XCTAssertEqual(search.items.first?.space, .team)
        XCTAssertEqual(searchAPIs, ["SYNO.FotoTeam.Search.Search"])
        XCTAssertEqual(searchMethods, ["GET"])
        XCTAssertEqual(searchPaths, ["/webapi/entry.cgi"])
        XCTAssertEqual(searchParams["version"], "1")
        XCTAssertEqual(searchParams["keyword"], "\"SHARED\"")
        XCTAssertEqual(searchParams["additional"], "[\"thumbnail\"]")
        XCTAssertEqual(searchParams["_sid"], "SID123")

        let favorites = try await service.favoriteIDs(space: .team)
        XCTAssertEqual(favorites, [14])
        XCTAssertEqual(favoriteListParams["version"], "7")
        XCTAssertEqual(favoriteListParams["favorite_only"], "true")

        try await service.setFavorite(itemID: 14, space: .team, favorite: true)
        XCTAssertEqual(setFavoriteAPI, "SYNO.FotoTeam.Browse.Item")
    }

    func testTeamTimelineWithoutTotalKeepsPaging() async throws {
        var listParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                listParams = params
                return MockURLProtocol.json([
                    "success": true,
                    "data": [
                        "list": [
                            self.itemJSON(id: 21, filename: "A.JPG"),
                            self.itemJSON(id: 22, filename: "B.JPG"),
                        ],
                    ],
                ], for: request)
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .team),
                                                offset: 0, limit: 2)
        XCTAssertEqual(page.items.count, 2)
        XCTAssertNil(page.total)
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(listParams["version"], "7")
        XCTAssertEqual(listParams["api"], "SYNO.FotoTeam.Browse.Item")
    }

    func testRecentlyAddedUsesOnlyItsOwnAPI() async throws {
        var recentlyCalls = 0
        var timelineCalls = 0
        var recentlyParams: [String: String] = [:]
        var fail = false
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            if params["api"] == "SYNO.FotoTeam.Browse.RecentlyAdded" {
                recentlyCalls += 1
                recentlyParams = params
                if fail {
                    return MockURLProtocol.json(
                        ["success": false, "error": ["code": 103]], for: request
                    )
                }
                return MockURLProtocol.json(
                    self.listResponse([
                        self.itemJSON(id: 31, filename: "RECENT_A.JPG"),
                        self.itemJSON(id: 32, filename: "RECENT_B.JPG"),
                    ]),
                    for: request
                )
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                timelineCalls += 1
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 99, filename: "FALLBACK.JPG")]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(
            scope: .recentlyAdded(space: .team), offset: 0, limit: 2
        )
        XCTAssertEqual(page.items.map(\.id), [31, 32])
        XCTAssertEqual(recentlyCalls, 1)
        XCTAssertEqual(timelineCalls, 0)
        XCTAssertEqual(recentlyParams["version"], "6")
        XCTAssertEqual(recentlyParams["offset"], "0")
        XCTAssertEqual(recentlyParams["limit"], "2")
        XCTAssertTrue(recentlyParams["additional"]?.contains("\"thumbnail\"") == true)

        fail = true
        do {
            _ = try await service.fetchItems(
                scope: .recentlyAdded(space: .team), offset: 0, limit: 2
            )
            XCTFail("Expected RecentlyAdded error without fallback")
        } catch let error as DSMServerError {
            XCTAssertEqual(error.code, 103)
        }
        XCTAssertEqual(recentlyCalls, 2)
        XCTAssertEqual(timelineCalls, 0)
    }

    func testThumbnailUsesUnitIDAndVersionTwo() async throws {
        var thumbnailParams: [String: String] = [:]
        var thumbnailPath: String?
        var downloadParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailPath = request.url?.path
                thumbnailParams = params
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 104_802, filename: "IMG_7822.JPG",
                                                    unitID: 104_502)]),
                    for: request
                )
            case "SYNO.Foto.Download":
                downloadParams = params
                return MockURLProtocol.binary(self.jpeg, for: request)
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .personal),
                                                offset: 0, limit: 10)
        let item = try XCTUnwrap(page.items.first)
        XCTAssertEqual(item.unitID, 104_502)

        _ = try await service.thumbnailData(for: item, size: .medium)
        XCTAssertEqual(thumbnailPath, "/synofoto/api/v2/p/Thumbnail/get")
        XCTAssertEqual(thumbnailParams["id"], "104502")
        XCTAssertEqual(thumbnailParams["cache_key"], "\"104502_1700000000\"")

        _ = try await service.originalData(for: item)
        XCTAssertEqual(downloadParams["unit_id"], "[104502]")
        XCTAssertEqual(downloadParams["version"], "2")
    }

    func testThumbnailWebRouteUsesExpectedQueryWithoutAlbumID() async throws {
        var thumbnailParams: [String: String] = [:]
        var thumbnailPath: String?
        var thumbnailCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailCalls += 1
                thumbnailPath = request.url?.path
                thumbnailParams = params
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            case "SYNO.FotoTeam.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 70, filename: "FOLDER.JPG", unitID: 705)]),
                    for: request
                )
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .team),
                                                offset: 0, limit: 10)
        let item = try XCTUnwrap(page.items.first)
        let data = try await service.thumbnailData(for: item, size: .small)

        XCTAssertEqual(data, jpeg)
        XCTAssertEqual(thumbnailCalls, 1)
        XCTAssertEqual(thumbnailPath, "/synofoto/api/v2/t/Thumbnail/get")
        XCTAssertEqual(thumbnailParams["id"], "705")
        XCTAssertEqual(thumbnailParams["type"], "\"unit\"")
        XCTAssertEqual(thumbnailParams["size"], "\"sm\"")
        XCTAssertEqual(thumbnailParams["cache_key"], "\"705_1700000000\"")
        XCTAssertEqual(thumbnailParams["SynoToken"], "TOKEN123")
        XCTAssertNil(thumbnailParams["album_id"])
        XCTAssertNil(thumbnailParams["api"])
        XCTAssertNil(thumbnailParams["version"])
        XCTAssertNil(thumbnailParams["method"])
        XCTAssertNil(thumbnailParams["mode"])
        XCTAssertNil(thumbnailParams["_sid"])
    }

    func testSharedAlbumOwnerZeroUsesTeamThumbnailRoute() async throws {
        var thumbnailPath: String?
        var thumbnailCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailCalls += 1
                thumbnailPath = request.url?.path
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        // Album items are decoded as .personal, but owner_user_id == 0 means
        // Shared Space; the web route uses the team (`t`) prefix.
        let item = PhotoItem(id: 901, filename: "ALBUM.JPG",
                             time: Date(timeIntervalSince1970: 1_700_000_000),
                             ownerUserID: 0, space: .personal)
        let data = try await service.thumbnailData(for: item, size: .medium)

        XCTAssertEqual(data, jpeg)
        XCTAssertEqual(thumbnailCalls, 1)
        XCTAssertEqual(thumbnailPath, "/synofoto/api/v2/t/Thumbnail/get")
    }

    func testThumbnailFallsBackToLegacyRouteAndRemembersIt() async throws {
        var webCalls = 0
        var legacyCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                webCalls += 1
                return MockURLProtocol.json(
                    ["success": false, "error": ["code": 102]], for: request
                )
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            case "SYNO.Foto.Thumbnail":
                legacyCalls += 1
                return MockURLProtocol.binary(self.jpeg, for: request)
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let item = PhotoItem(id: 55, filename: "D.JPG",
                             time: Date(timeIntervalSince1970: 1_700_000_000))

        let first = try await service.thumbnailData(for: item, size: .medium)
        XCTAssertEqual(first, jpeg)
        XCTAssertEqual(webCalls, 2)
        XCTAssertEqual(legacyCalls, 1)

        let second = try await service.thumbnailData(for: item, size: .medium)
        XCTAssertEqual(second, jpeg)
        XCTAssertEqual(webCalls, 2)
        XCTAssertEqual(legacyCalls, 2)
    }

    func testPeopleCountListAndPersonThumbnailRequests() async throws {
        var personRequests: [(method: String, params: [String: String])] = []
        var thumbnailParams: [String: String] = [:]
        var thumbnailPath: String?
        var thumbnailCalls = 0

        let people: [[String: Any]] = [
            [
                "id": 2277,
                "name": "小满",
                "item_count": 12,
                "cover": 42,
                "show": true,
                "additional": [
                    "thumbnail": ["cache_key": "52387_1627687749"],
                ],
            ],
            [
                "id": 2278,
                "name": "阿哲",
                "item_count": 3,
                "show": true,
                "additional": [
                    "thumbnail": ["cache_key": "52388_1627687750"],
                ],
            ],
        ]

        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if MockURLProtocol.isWebThumbnail(request) {
                thumbnailCalls += 1
                thumbnailPath = request.url?.path
                thumbnailParams = params
                return MockURLProtocol.binary(self.jpeg, for: request)
            }
            switch params["api"] {
            case "SYNO.Foto.Browse.Item":
                // Login probe.
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            case "SYNO.FotoTeam.Browse.Person":
                let method = params["method"] ?? ""
                personRequests.append((method, params))
                if method == "count" {
                    return MockURLProtocol.json(
                        ["success": true, "data": ["count": people.count]],
                        for: request
                    )
                }
                if method == "list" {
                    return MockURLProtocol.json(
                        ["success": true, "data": ["list": people]],
                        for: request
                    )
                }
                return MockURLProtocol.json(["success": false, "error": ["code": 103]],
                                            for: request)
            default:
                return MockURLProtocol.json(["success": false, "error": ["code": 102]],
                                            for: request)
            }
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchPeople(space: .team)

        XCTAssertEqual(page.total, 2)
        XCTAssertEqual(page.people.count, 2)
        XCTAssertEqual(page.people.first?.thumbnailCacheKey, "52387_1627687749")
        XCTAssertEqual(personRequests.map(\.method), ["count", "list"])

        let countParams = try XCTUnwrap(personRequests.first?.params)
        XCTAssertEqual(countParams["api"], "SYNO.FotoTeam.Browse.Person")
        XCTAssertEqual(countParams["version"], "1")
        XCTAssertEqual(countParams["show_more"], "true")
        XCTAssertEqual(countParams["show_hidden"], "false")

        let listParams = try XCTUnwrap(personRequests.last?.params)
        XCTAssertEqual(listParams["api"], "SYNO.FotoTeam.Browse.Person")
        XCTAssertEqual(listParams["version"], "1")
        XCTAssertEqual(listParams["additional"], "[\"thumbnail\"]")
        XCTAssertEqual(listParams["offset"], "0")
        XCTAssertEqual(listParams["limit"], "100")
        XCTAssertEqual(listParams["show_more"], "false")
        XCTAssertEqual(listParams["show_hidden"], "false")

        let nextPage = try await service.fetchPeoplePage(space: .team, offset: 100, limit: 100)
        XCTAssertEqual(nextPage.count, 2)
        XCTAssertEqual(personRequests.map(\.method), ["count", "list", "list"])
        let nextParams = try XCTUnwrap(personRequests.last?.params)
        XCTAssertEqual(nextParams["api"], "SYNO.FotoTeam.Browse.Person")
        XCTAssertEqual(nextParams["version"], "1")
        XCTAssertEqual(nextParams["additional"], "[\"thumbnail\"]")
        XCTAssertEqual(nextParams["offset"], "100")
        XCTAssertEqual(nextParams["limit"], "100")
        XCTAssertEqual(nextParams["show_more"], "false")
        XCTAssertEqual(nextParams["show_hidden"], "false")

        let person = try XCTUnwrap(page.people.first)
        let thumbnail = try await service.personThumbnailData(for: person, space: .team)
        XCTAssertEqual(thumbnail, jpeg)
        XCTAssertEqual(thumbnailCalls, 1)
        XCTAssertEqual(thumbnailPath, "/synofoto/api/v2/t/Thumbnail/get")
        XCTAssertEqual(thumbnailParams["id"], "2277")
        XCTAssertEqual(thumbnailParams["cache_key"], "\"52387_1627687749\"")
        XCTAssertEqual(thumbnailParams["type"], "\"person\"")
        XCTAssertEqual(thumbnailParams["SynoToken"], "TOKEN123")
        XCTAssertNil(thumbnailParams["size"])
        XCTAssertNil(thumbnailParams["album_id"])
        XCTAssertNil(thumbnailParams["_sid"])
    }

    func testFoldersUseVersionTwoAndSupportChildren() async throws {
        var folderVersions: [String] = []
        var folderMethods: [String] = []
        var folderSortBy: [String?] = []
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Folder" {
                folderVersions.append(params["version"] ?? "")
                folderMethods.append(params["method"] ?? "")
                folderSortBy.append(params["sort_by"])
                let list: [[String: Any]] = params["method"] == "list_parents"
                    ? [["id": 1542, "name": "/2016年", "parent": 1]]
                    : [["id": 1543, "name": "/2016年/01 月", "parent": 1542]]
                return MockURLProtocol.json(["success": true, "data": ["list": list]], for: request)
            }
            return MockURLProtocol.json(self.listResponse([self.itemJSON(id: 1, filename: "A.JPG")]),
                                        for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let roots = try await service.fetchFolders(parentID: nil, space: .team)
        XCTAssertEqual(roots.first?.displayName, "2016年")
        let children = try await service.fetchFolders(parentID: 1542, space: .team)
        XCTAssertEqual(children.first?.displayName, "01 月")
        XCTAssertEqual(children.first?.parentID, 1542)
        XCTAssertEqual(folderVersions, ["2", "2"])
        XCTAssertEqual(folderMethods, ["list_parents", "list"])
        XCTAssertEqual(folderSortBy, [nil, nil])
    }

    func testFolderItemsRequestAscendingTakentime() async throws {
        var itemCalls = 0
        var itemParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                itemCalls += 1
                itemParams = params
                return MockURLProtocol.json(
                    self.listResponse([
                        self.itemJSON(id: 401, filename: "OLD.JPG"),
                        self.itemJSON(id: 402, filename: "NEW.JPG"),
                    ]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(
            scope: .folder(id: 1542, name: "2016年", space: .team),
            offset: 0, limit: 200
        )
        XCTAssertEqual(page.items.map(\.id), [401, 402])
        XCTAssertEqual(itemCalls, 1)
        XCTAssertEqual(itemParams["folder_id"], "1542")
        XCTAssertEqual(itemParams["sort_by"], "takentime")
        XCTAssertEqual(itemParams["sort_direction"], "asc")
        XCTAssertEqual(itemParams["offset"], "0")
        XCTAssertEqual(itemParams["limit"], "200")
    }

    func testTeamFavoritesUseBrowseItemV7() async throws {
        var listParams: [String: String] = [:]
        var setParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                if params["method"] == "set_favorite" {
                    setParams = params
                    return MockURLProtocol.json(["success": true, "data": [:]], for: request)
                }
                if params["method"] == "list", params["favorite_only"] == "true" {
                    listParams = params
                    return MockURLProtocol.json(
                        self.listResponse([self.itemJSON(id: 77, filename: "FAV.JPG", favorite: true)]),
                        for: request
                    )
                }
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()

        let ids = try await service.favoriteIDs(space: .team)
        XCTAssertEqual(ids, [77])
        XCTAssertEqual(listParams["version"], "7")
        XCTAssertEqual(listParams["favorite_only"], "true")

        try await service.setFavorite(itemID: 77, space: .team, favorite: true)
        XCTAssertEqual(setParams["version"], "7")
        XCTAssertEqual(setParams["id"], "[77]")
        XCTAssertEqual(setParams["favorite"], "true")

        let page = try await service.fetchItems(scope: .favorites(space: .team),
                                                offset: 0, limit: 20)
        XCTAssertEqual(page.items.first?.id, 77)
        XCTAssertEqual(page.items.first?.favorite, true)
    }

    func testDeleteSharedItemsUsesBrowseItemV7() async throws {
        var deleteParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                if params["method"] == "delete" {
                    deleteParams = params
                    return MockURLProtocol.json(["success": true, "data": [:]], for: request)
                }
                return MockURLProtocol.json(
                    self.listResponse([
                        self.itemJSON(id: 102, filename: "B.JPG"),
                        self.itemJSON(id: 101, filename: "A.JPG"),
                    ]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .team),
                                                offset: 0, limit: 10)
        try await service.deleteItems(page.items)
        XCTAssertEqual(deleteParams["version"], "7")
        XCTAssertEqual(deleteParams["id"], "[101,102]")
    }

    func testAlbumItemsUseWebClientParamsOnly() async throws {
        var albumParams: [String: String]?
        var albumListCalls = 0
        var teamItemCalls = 0
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                teamItemCalls += 1
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 999, filename: "WRONG_SPACE.JPG")]),
                    for: request
                )
            }
            if params["api"] == "SYNO.Foto.Browse.Item" {
                guard params["album_id"] == "2" else {
                    // The login probe.
                    return MockURLProtocol.json(
                        self.listResponse([self.itemJSON(id: 1, filename: "PROBE.JPG")]),
                        for: request
                    )
                }
                albumListCalls += 1
                albumParams = params
                return MockURLProtocol.json(
                    self.listResponse([
                        self.itemJSON(id: 41, filename: "A.JPG"),
                        self.itemJSON(id: 42, filename: "B.JPG"),
                    ]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(
            scope: .album(id: 2, name: "2022年精选"), offset: 0, limit: 200
        )

        let params = try XCTUnwrap(albumParams)
        XCTAssertEqual(albumListCalls, 1)
        XCTAssertEqual(teamItemCalls, 0)
        XCTAssertEqual(params["api"], "SYNO.Foto.Browse.Item")
        XCTAssertEqual(params["method"], "list")
        XCTAssertEqual(params["version"], "7")
        XCTAssertEqual(params["album_id"], "2")
        XCTAssertEqual(params["offset"], "0")
        XCTAssertEqual(params["limit"], "200")
        XCTAssertEqual(params["sort_by"], "\"takentime\"")
        XCTAssertEqual(params["sort_direction"], "\"asc\"")
        let additional = params["additional"] ?? ""
        XCTAssertTrue(additional.contains("\"exif\""))
        XCTAssertTrue(additional.contains("\"video_convert\""))
        XCTAssertTrue(additional.contains("\"provider_user_id\""))
        XCTAssertEqual(page.items.map(\.id), [41, 42])
        XCTAssertEqual(page.items.first?.space, .personal)
    }

    func testAlbumAddAndCreateUseNormalAlbumV1() async throws {
        var addParams: [String: String] = [:]
        var createParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 200, filename: "ALBUM.JPG")]),
                    for: request
                )
            }
            if params["api"] == "SYNO.Foto.Browse.NormalAlbum" {
                if params["method"] == "add_item" {
                    addParams = params
                    return MockURLProtocol.json(["success": true, "data": [:]], for: request)
                }
                if params["method"] == "create" {
                    createParams = params
                    return MockURLProtocol.json(["success": true, "data": ["album": ["id": 9]]],
                                                for: request)
                }
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .team),
                                                offset: 0, limit: 10)
        let item = try XCTUnwrap(page.items.first)

        try await service.addItemsToAlbum(77, items: [item])
        XCTAssertEqual(addParams["version"], "1")
        XCTAssertEqual(addParams["id"], "77")
        let itemPayload = try XCTUnwrap(addParams["item"]?.data(using: .utf8))
        let itemObjects = try XCTUnwrap(
            JSONSerialization.jsonObject(with: itemPayload) as? [[String: Any]]
        )
        XCTAssertEqual(itemObjects.first?["id"] as? Int, 200)
        XCTAssertEqual(itemObjects.first?["type"] as? String, "photo")

        try await service.createAlbum(name: "旅行", items: [item])
        XCTAssertEqual(createParams["version"], "1")
        XCTAssertEqual(createParams["name"], "\"旅行\"")
        XCTAssertEqual(createParams["item"], "[200]")
    }

    func testAlbumRenameDeleteAndRemoveItem() async throws {
        var renameParams: [String: String] = [:]
        var deleteParams: [String: String] = [:]
        var removeParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.Foto.Browse.Album" {
                if params["method"] == "set_name" {
                    renameParams = params
                    return MockURLProtocol.json(["success": true, "data": [:]], for: request)
                }
                if params["method"] == "delete" {
                    deleteParams = params
                    return MockURLProtocol.json(["success": true, "data": [:]], for: request)
                }
            }
            if params["api"] == "SYNO.Foto.Browse.NormalAlbum",
               params["method"] == "delete_item" {
                removeParams = params
                return MockURLProtocol.json(["success": true, "data": [:]], for: request)
            }
            if params["api"] == "SYNO.FotoTeam.Browse.Item" {
                return MockURLProtocol.json(
                    self.listResponse([self.itemJSON(id: 300, filename: "IN_ALBUM.JPG")]),
                    for: request
                )
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let page = try await service.fetchItems(scope: .timeline(space: .team),
                                                offset: 0, limit: 10)
        let item = try XCTUnwrap(page.items.first)
        try await service.removeItemsFromAlbum(77, items: [item])
        XCTAssertEqual(removeParams["version"], "1")
        XCTAssertEqual(removeParams["id"], "77")
        XCTAssertTrue(removeParams["item"]?.contains("300") == true)

        try await service.renameAlbum(77, name: "新名字")
        XCTAssertEqual(renameParams["name"], "新名字")
        XCTAssertEqual(renameParams["id"], "77")

        try await service.deleteAlbum(77)
        XCTAssertEqual(deleteParams["id"], "[77]")
    }

    func testFavorites() async throws {
        var favoriteListCalls = 0
        var setFavoriteParams: [String: String] = [:]
        MockURLProtocol.handler = { request in
            let params = MockURLProtocol.queryItems(request)
            if request.url?.path.hasSuffix("/auth.cgi") == true {
                return MockURLProtocol.json(self.loginSuccess(), for: request)
            }
            if params["api"] == "SYNO.Foto.Favorite" {
                favoriteListCalls += 1
                return MockURLProtocol.json(
                    self.listResponse([
                        self.itemJSON(id: 1, filename: "F1.JPG", favorite: true),
                        self.itemJSON(id: 2, filename: "F2.JPG", favorite: true),
                    ]),
                    for: request
                )
            }
            if params["api"] == "SYNO.Foto.Browse.Item", params["method"] == "set_favorite" {
                setFavoriteParams = params
                return MockURLProtocol.json(["success": true, "data": [:]], for: request)
            }
            return MockURLProtocol.json(["success": false, "error": ["code": 102]], for: request)
        }

        let service = try makeService()
        try await service.authenticate()
        let ids = try await service.favoriteIDs(space: .personal)
        XCTAssertEqual(ids, Set([1, 2]))
        XCTAssertEqual(favoriteListCalls, 1)

        try await service.setFavorite(itemID: 3, space: .personal, favorite: true)
        XCTAssertEqual(setFavoriteParams["api"], "SYNO.Foto.Browse.Item")
        XCTAssertEqual(setFavoriteParams["method"], "set_favorite")
        XCTAssertEqual(setFavoriteParams["id"], "[3]")
        XCTAssertEqual(setFavoriteParams["favorite"], "true")
        let updated = try await service.favoriteIDs(space: .personal)
        XCTAssertTrue(updated.contains(3))
    }
}
