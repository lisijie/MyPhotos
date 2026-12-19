import XCTest
@testable import MyPhotosCore

final class URLAndUtilityTests: XCTestCase {
    func testNormalizesBareHost() throws {
        let url = try SynologyService.normalizedBaseURL(from: "192.168.1.10:5001")
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "192.168.1.10")
        XCTAssertEqual(url.port, 5001)
        XCTAssertEqual(url.path, "")
    }

    func testStripsPhotoWebAPIPaths() throws {
        let url = try SynologyService.normalizedBaseURL(from: "http://nas.local:5000/photo/webapi/")
        XCTAssertEqual(url.scheme, "http")
        XCTAssertEqual(url.host, "nas.local")
        XCTAssertEqual(url.port, 5000)
        XCTAssertEqual(url.path, "")
    }

    func testPreservesReverseProxyPrefix() throws {
        let url = try SynologyService.normalizedBaseURL(from: "https://example.com/synology/photo")
        XCTAssertEqual(url.host, "example.com")
        XCTAssertEqual(url.path, "/synology")
    }

    func testStripsWebAPISuffixOnly() throws {
        let url = try SynologyService.normalizedBaseURL(from: "https://example.com/synology/webapi")
        XCTAssertEqual(url.path, "/synology")
    }

    func testInvalidURLsThrow() {
        XCTAssertThrowsError(try SynologyService.normalizedBaseURL(from: "   "))
        XCTAssertThrowsError(try SynologyService.normalizedBaseURL(from: "https://"))
    }

    func testZipDetection() {
        XCTAssertTrue(ZipExtractor.isZip(Data([0x50, 0x4B, 0x03, 0x04, 0x00])))
        XCTAssertFalse(ZipExtractor.isZip(Data([0xFF, 0xD8, 0xFF, 0xE0])))
    }

    func testDemoLibraryInvariants() {
        let library = DemoLibrary.shared
        XCTAssertEqual(library.albums.count, 7)
        XCTAssertEqual(library.people.count, 5)
        XCTAssertGreaterThan(library.items.count, 70)
        XCTAssertEqual(Set(library.items.map(\.id)).count, library.items.count)
        XCTAssertEqual(library.items, library.items.sorted { $0.time > $1.time })
        XCTAssertTrue(library.items.allSatisfy { $0.additional?.thumbnail != nil })
        XCTAssertTrue(library.items.allSatisfy { $0.time <= Date() })
    }

    func testErrorMessages() {
        XCTAssertTrue(DSMServerError(code: 400, api: "x").localizedDescription.contains("密码"))
        XCTAssertTrue(DSMServerError(code: 119, api: "x").isAuthenticationExpired)
        XCTAssertFalse(DSMServerError(code: 105, api: "x").isAuthenticationExpired)
        XCTAssertFalse(DSMServerError(code: 803, api: "x").isAuthenticationExpired)
        XCTAssertTrue(DSMServerError(code: 803, api: "x").canRetryAfterReauthentication)
        XCTAssertTrue(DSMServerError(code: 803, api: "x").localizedDescription.contains("权限"))
        XCTAssertEqual(SynologyAuthError.otpRequired.errorDescription?.isEmpty, false)
    }
}
