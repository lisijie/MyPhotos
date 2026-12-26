import XCTest
@testable import MyPhotosCore

final class GroupingTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func item(_ id: Int, _ date: Date) -> PhotoItem {
        PhotoItem(id: id, filename: "IMG_\(id).JPG", time: date)
    }

    private func sampleItems() -> [PhotoItem] {
        [
            item(1, date(2026, 12, 12, 10)),
            item(2, date(2026, 12, 1)),
            item(3, date(2026, 11, 20)),
            item(4, date(2025, 1, 5)),
            item(5, date(2024, 7, 7)),
        ]
    }

    func testMonthSections() {
        let sections = ItemGrouping.sections(items: sampleItems(), mode: .month,
                                             calendar: calendar)
        XCTAssertEqual(sections.map(\.id), ["2026-12", "2026-11", "2025-01", "2024-07"])
        XCTAssertEqual(sections.map(\.items.count), [2, 1, 1, 1])
        XCTAssertEqual(sections[0].title, "2026年12月")
        XCTAssertEqual(sections[1].title, "2026年11月")
    }

    func testSectionsCanFollowAscendingInputOrder() {
        let ascendingItems = Array(sampleItems().reversed())
        let sections = ItemGrouping.sections(items: ascendingItems, mode: .month,
                                             ascending: true, calendar: calendar)
        XCTAssertEqual(sections.map(\.id), ["2024-07", "2025-01", "2026-11", "2026-12"])
        XCTAssertEqual(sections.flatMap(\.items).map(\.id), [5, 4, 3, 2, 1])
    }

    func testYearSections() {
        let sections = ItemGrouping.sections(items: sampleItems(), mode: .year,
                                             calendar: calendar)
        XCTAssertEqual(sections.map(\.id), ["2026", "2025", "2024"])
        XCTAssertEqual(sections.map(\.items.count), [3, 1, 1])
        XCTAssertEqual(sections[0].title, "2026年")
    }

    func testDaySections() {
        let sections = ItemGrouping.sections(items: sampleItems(), mode: .day,
                                             calendar: calendar)
        XCTAssertEqual(sections.first?.id, "2026-12-12")
        XCTAssertEqual(sections.first?.items.count, 1)
        XCTAssertEqual(sections.first?.title, "2026年12月12日 星期六")
        XCTAssertEqual(sections.count, 5)
    }

    func testEmptyInput() {
        XCTAssertTrue(ItemGrouping.sections(items: [], mode: .month, calendar: calendar).isEmpty)
    }

    func testDisplayFormatting() {
        XCTAssertEqual(DisplayFormat.fileSize(0), "—")
        XCTAssertEqual(DisplayFormat.fileSize(999), "999 B")
        XCTAssertEqual(DisplayFormat.fileSize(1024), "1.0 KB")
        XCTAssertEqual(DisplayFormat.fileSize(13_078_975), "12.5 MB")
        XCTAssertEqual(DisplayFormat.duration(16), "0:16")
        XCTAssertEqual(DisplayFormat.duration(3661), "1:01:01")
        XCTAssertNil(DisplayFormat.duration(nil))
        XCTAssertEqual(DisplayFormat.dimensions(PhotoResolution(width: 6000, height: 4000)),
                       "6000 × 4000")
    }
}
