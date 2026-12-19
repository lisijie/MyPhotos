import XCTest
@testable import MyPhotos
import MyPhotosCore

@MainActor
final class FolderBrowseTests: XCTestCase {

    func testSelectingFolderLoadsOnlyImmediateChildrenAndOwnPhotos() async throws {
        let model = AppModel()
        model.startDemo()
        try await waitUntil {
            !model.folderRows.isEmpty && !model.items.isEmpty
                && !model.isLoading && !model.isLoadingCatalogs
        }

        let service = try XCTUnwrap(model.service)
        let root = try XCTUnwrap(
            model.folderRows.first(where: { $0.folder.id == 10 })?.folder
        )
        let expectedChildren = try await service.fetchFolders(
            parentID: root.id, space: .team
        )
        let expectedItems = try await service.fetchItems(
            scope: .folder(id: root.id, name: root.displayName, space: .team),
            offset: 0, limit: 200
        )

        model.select(.folder(id: root.id, name: root.displayName))
        try await waitUntil { !model.isLoading }

        XCTAssertEqual(model.currentScope,
                       .folder(id: root.id, name: root.displayName, space: .team))
        XCTAssertEqual(Set(model.currentFolderChildren.map(\.id)),
                       Set(expectedChildren.map(\.id)))
        XCTAssertEqual(model.items.map(\.id), expectedItems.items.map(\.id))
        XCTAssertEqual(model.hasMore, expectedItems.hasMore)

        XCTAssertEqual(Set(model.folderChildrenByParent.keys), [root.id],
                       "Selecting a folder must not load its descendants")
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
