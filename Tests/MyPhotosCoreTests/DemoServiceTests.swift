import XCTest
@testable import MyPhotosCore

final class DemoServiceTests: XCTestCase {
    private func makeService() -> DemoService {
        DemoService(latencyEnabled: false)
    }

    func testDemoPhotoLibraryIsBundled() throws {
        XCTAssertTrue(DemoPhotoLibrary.isAvailable)
        let data = try XCTUnwrap(DemoPhotoLibrary.imageData(
            itemID: 10_000, aspect: 4.0 / 3.0, longestEdge: 320
        ))
        XCTAssertGreaterThan(data.count, 2_000)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
    }

    func testTimelineAndPagination() async throws {
        let service = makeService()
        let page = try await service.fetchItems(scope: .timeline(space: .personal),
                                                offset: 0, limit: 500)
        XCTAssertGreaterThanOrEqual(page.items.count, 70)
        XCTAssertEqual(page.total, page.items.count)
        XCTAssertFalse(page.hasMore)
        XCTAssertTrue(page.items.allSatisfy { $0.space == .personal })

        let teamPage = try await service.fetchItems(scope: .timeline(space: .team),
                                                   offset: 0, limit: 500)
        XCTAssertEqual(teamPage.items.count, page.items.count)
        XCTAssertTrue(teamPage.items.allSatisfy { $0.space == .team })

        let firstPage = try await service.fetchItems(scope: .timeline(space: .personal),
                                                     offset: 0, limit: 10)
        XCTAssertEqual(firstPage.items.count, 10)
        XCTAssertTrue(firstPage.hasMore)
        let secondPage = try await service.fetchItems(scope: .timeline(space: .personal),
                                                      offset: 10, limit: 10)
        XCTAssertEqual(secondPage.items.count, 10)
        XCTAssertTrue(Set(firstPage.items.map(\.id)).isDisjoint(with: Set(secondPage.items.map(\.id))))
    }

    func testDeletingDemoItemsRemovesThemFromLists() async throws {
        let service = makeService()
        let initial = try await service.fetchItems(scope: .timeline(space: .team),
                                                   offset: 0, limit: 500)
        let targets = Array(initial.items.prefix(2))
        try await service.deleteItems(targets)
        let after = try await service.fetchItems(scope: .timeline(space: .team),
                                                 offset: 0, limit: 500)
        XCTAssertEqual(after.total, (initial.total ?? 0) - 2)
        let deletedKeys = Set(targets.map(\.stableKey))
        XCTAssertFalse(after.items.contains { deletedKeys.contains($0.stableKey) })
    }

    func testTeamSpace() async throws {
        let service = makeService()
        let page = try await service.fetchItems(scope: .timeline(space: .team),
                                                offset: 0, limit: 500)
        XCTAssertFalse(page.items.isEmpty)
        XCTAssertTrue(page.items.allSatisfy { $0.space == .team })
    }

    func testAlbumsAndAlbumItems() async throws {
        let service = makeService()
        let albums = try await service.fetchAlbums()
        XCTAssertEqual(albums.count, 7)
        let album = try XCTUnwrap(albums.first)
        XCTAssertGreaterThan(album.itemCount, 0)
        let page = try await service.fetchItems(
            scope: .album(id: album.id, name: album.name), offset: 0, limit: 500
        )
        XCTAssertEqual(page.items.count, album.itemCount)
        let cover = try await service.albumCover(for: album)
        XCTAssertNotNil(cover)
    }

    func testFoldersAndFolderItems() async throws {
        let service = makeService()
        let roots = try await service.fetchFolders(parentID: nil, space: .personal)
        XCTAssertFalse(roots.isEmpty)
        let children = try await service.fetchFolders(parentID: roots[0].id, space: .personal)
        XCTAssertFalse(children.isEmpty)
        let page = try await service.fetchItems(
            scope: .folder(id: roots[0].id, name: roots[0].displayName, space: .personal),
            offset: 0, limit: 500
        )
        XCTAssertFalse(page.items.isEmpty)
    }

    func testMediaFilters() async throws {
        let service = makeService()
        let videos = try await service.fetchItems(
            scope: .media(kind: .video, space: .personal), offset: 0, limit: 500
        )
        XCTAssertFalse(videos.items.isEmpty)
        XCTAssertTrue(videos.items.allSatisfy { $0.type == .video })
        XCTAssertTrue(videos.items.allSatisfy { $0.duration != nil })

        let photos = try await service.fetchItems(
            scope: .media(kind: .photo, space: .personal), offset: 0, limit: 500
        )
        XCTAssertTrue(photos.items.allSatisfy { $0.type == .photo })
    }

    func testFavoritesToggle() async throws {
        let service = makeService()
        let initial = try await service.favoriteIDs(space: .team)
        XCTAssertFalse(initial.isEmpty)

        let page = try await service.fetchItems(scope: .timeline(space: .personal),
                                                offset: 0, limit: 500)
        let candidate = try XCTUnwrap(page.items.first { !initial.contains($0.id) })
        try await service.setFavorite(itemID: candidate.id, space: .team, favorite: true)
        let afterAdd = try await service.favoriteIDs(space: .team)
        XCTAssertTrue(afterAdd.contains(candidate.id))

        let favoritesPage = try await service.fetchItems(
            scope: .favorites(space: .team), offset: 0, limit: 500
        )
        XCTAssertTrue(favoritesPage.items.contains { $0.id == candidate.id })

        try await service.setFavorite(itemID: candidate.id, space: .team, favorite: false)
        let afterRemove = try await service.favoriteIDs(space: .team)
        XCTAssertFalse(afterRemove.contains(candidate.id))
    }

    func testSearch() async throws {
        let service = makeService()
        let results = try await service.searchItems(keyword: "DSC", space: .team,
                                                    offset: 0, limit: 500)
        XCTAssertFalse(results.items.isEmpty)
        XCTAssertTrue(results.items.allSatisfy {
            $0.filename.localizedCaseInsensitiveContains("DSC")
        })

        let empty = try await service.searchItems(keyword: "zzzzzz-no-such-photo", space: .team,
                                                  offset: 0, limit: 100)
        XCTAssertTrue(empty.items.isEmpty)
    }

    func testPeople() async throws {
        let service = makeService()
        let peoplePage = try await service.fetchPeople(space: .personal)
        XCTAssertEqual(peoplePage.people.count, 5)
        XCTAssertEqual(peoplePage.total, 5)
        let nextPage = try await service.fetchPeoplePage(space: .personal, offset: 2, limit: 2)
        XCTAssertEqual(nextPage.map(\.id), peoplePage.people.dropFirst(2).prefix(2).map(\.id))
        let person = try XCTUnwrap(peoplePage.people.first)
        let page = try await service.fetchItems(
            scope: .person(id: person.id, name: person.displayName, space: .personal),
            offset: 0, limit: 500
        )
        XCTAssertFalse(page.items.isEmpty)
    }

    func testThumbnailsAndOriginalsAreImages() async throws {
        let service = makeService()
        let page = try await service.fetchItems(scope: .timeline(space: .personal),
                                                offset: 0, limit: 1)
        let item = try XCTUnwrap(page.items.first)
        for size in [ThumbnailSize.small, .medium, .large] {
            let data = try await service.thumbnailData(for: item, size: size)
            XCTAssertGreaterThan(data.count, 1_000)
            XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
        }
        let original = try await service.originalData(for: item)
        XCTAssertGreaterThan(original.count, 5_000)
        XCTAssertEqual(Array(original.prefix(2)), [0xFF, 0xD8])
    }

    func testRecentlyAdded() async throws {
        let service = makeService()
        let page = try await service.fetchItems(scope: .recentlyAdded(space: .personal),
                                                offset: 0, limit: 20)
        XCTAssertFalse(page.items.isEmpty)
        let indexed = page.items.compactMap(\.indexedTime)
        XCTAssertEqual(indexed, indexed.sorted(by: >))
    }
}
