import XCTest
@testable import MyPhotos
import MyPhotosCore

@MainActor
final class ListLoadingTests: XCTestCase {

    func testDeleteRemovesLocallyAndPausesAutomaticNextPageUntilScroll() async throws {
        let model = AppModel()
        model.pageSize = 3
        model.startDemo()
        try await waitUntil {
            model.items.count == 3 && !model.isLoading && !model.isLoadingCatalogs
        }

        // Scrolling to the last loaded cell normally appends the next page.
        await model.loadMoreAfterLastCellAppeared()
        XCTAssertEqual(model.items.count, 6)
        XCTAssertTrue(model.hasMore)

        let victim = try XCTUnwrap(model.items.last)
        model.selectOnly(victim)
        model.requestDeleteSelection()
        XCTAssertEqual(model.pendingDeleteItems.map(\.stableKey), [victim.stableKey])
        model.confirmDelete()
        try await waitUntil {
            !model.isDeleting
                && !model.items.contains { $0.stableKey == victim.stableKey }
        }
        XCTAssertEqual(model.items.count, 5)
        XCTAssertFalse(model.selection.contains(victim.stableKey))

        // Removing a row shortens the list and can make the new last cell
        // appear. Its onAppear must not fetch another page after the delete.
        await model.loadMoreAfterLastCellAppeared()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(model.items.count, 5,
                       "A successful delete must not trigger another list request")
        XCTAssertTrue(model.hasMore)

        // The next real user scroll resumes the normal bottom-of-list loading.
        model.noteListUserScroll()
        await model.loadMoreAfterLastCellAppeared()
        XCTAssertGreaterThan(model.items.count, 5)
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline {
                XCTFail("Timed out waiting for AppModel state")
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
