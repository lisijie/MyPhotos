import XCTest
@testable import MyPhotos
import MyPhotosCore

@MainActor
final class MenuBrowseTests: XCTestCase {

    func testMenuSwitchClearsOldItemsAndRepeatedClickReloads() async throws {
        let model = AppModel()
        model.startDemo()
        try await waitUntil {
            !model.folderRows.isEmpty && !model.items.isEmpty
                && !model.isLoading && !model.isLoadingCatalogs
        }
        XCTAssertEqual(model.currentScope, .timeline(space: .team))

        // Switching to another menu must immediately drop the previous list
        // and show the loading state instead of stale timeline photos.
        model.select(.favorites)
        XCTAssertEqual(model.selectionID, .favorites)
        XCTAssertTrue(model.isLoading)
        XCTAssertTrue(model.items.isEmpty)
        try await waitUntil { !model.isLoading }
        XCTAssertEqual(model.currentScope, .favorites(space: .team))

        model.select(.recentlyAdded)
        XCTAssertTrue(model.isLoading)
        XCTAssertTrue(model.items.isEmpty)
        try await waitUntil { !model.isLoading }
        XCTAssertEqual(model.currentScope, .recentlyAdded(space: .team))

        model.select(.timeline)
        XCTAssertTrue(model.isLoading)
        XCTAssertTrue(model.items.isEmpty)
        try await waitUntil { !model.isLoading }

        // The sidebar calls this when the already-selected menu row is
        // clicked again (List does not update the selection binding itself).
        model.reselectCurrentMenu()
        try await waitUntil { model.isLoading }
        try await waitUntil { !model.isLoading }
        XCTAssertEqual(model.selectionID, .timeline)
        XCTAssertEqual(model.currentScope, .timeline(space: .team))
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
