import XCTest
@testable import MyPhotos
import MyPhotosCore

@MainActor
final class SlideshowTests: XCTestCase {

    func testSlideshowSkipsVideosAndContinuesAcrossPages() async throws {
        let model = AppModel()
        model.pageSize = 12
        model.slideshowIntervalNanoseconds = 300_000_000
        model.startDemo()
        try await waitUntil {
            model.items.count == 12 && !model.isLoading && !model.isLoadingCatalogs
        }
        XCTAssertTrue(model.hasMore)

        let videoIndex = try XCTUnwrap(
            model.items.indices.first { index in
                index + 1 < model.items.count && model.items[index].isVideo
            }
        )
        let startIndex = try XCTUnwrap(
            model.items[..<videoIndex].lastIndex { !$0.isVideo }
        )
        let expectedNext = try XCTUnwrap(
            model.items[(videoIndex + 1)...].firstIndex { !$0.isVideo }
        )

        model.openViewer(model.items[startIndex])
        model.startSlideshow()
        XCTAssertTrue(model.isSlideshowPlaying)

        try await waitUntil { (model.viewer?.index ?? startIndex) != startIndex }
        XCTAssertEqual(model.viewer?.index, expectedNext)
        XCTAssertEqual(model.viewer?.current?.isVideo, false)

        // Reaching the end of the loaded photos loads the next page without
        // leaving slideshow mode, then continues with its first photo.
        try await waitUntil(timeout: 10) {
            model.items.count > 12 && model.viewer?.items.count == model.items.count
        }
        XCTAssertTrue(model.isSlideshowPlaying)

        let pausedIndex = model.viewer?.index
        model.toggleSlideshow()
        XCTAssertFalse(model.isSlideshowPlaying)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(model.viewer?.index, pausedIndex)

        model.startSlideshow()
        XCTAssertTrue(model.isSlideshowPlaying)
        try await waitUntil { model.viewer?.index != pausedIndex }
        model.closeViewer()
        XCTAssertNil(model.viewer)
        XCTAssertFalse(model.isSlideshowPlaying)
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline {
                XCTFail("Timed out waiting for slideshow state")
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
