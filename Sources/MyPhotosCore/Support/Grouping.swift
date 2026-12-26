import Foundation

public enum GroupMode: String, CaseIterable, Identifiable, Sendable {
    case year
    case month
    case day

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .year: return "按年"
        case .month: return "按月"
        case .day: return "按日"
        }
    }

    public var shortTitle: String {
        switch self {
        case .year: return "年"
        case .month: return "月"
        case .day: return "日"
        }
    }
}

public struct DateSection: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let date: Date
    public var items: [PhotoItem]

    public init(id: String, title: String, date: Date, items: [PhotoItem]) {
        self.id = id
        self.title = title
        self.date = date
        self.items = items
    }
}

public enum ItemGrouping {
    public static func sections(
        items: [PhotoItem],
        mode: GroupMode,
        ascending: Bool = false,
        calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "zh_CN")
    ) -> [DateSection] {
        guard !items.isEmpty else { return [] }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone

        var buckets: [String: [PhotoItem]] = [:]
        var dates: [String: Date] = [:]
        var order: [String] = []

        for item in items {
            let components = calendar.dateComponents([.year, .month, .day], from: item.time)
            let key: String
            switch mode {
            case .year:
                key = String(format: "%04d", components.year ?? 0)
            case .month:
                key = String(format: "%04d-%02d", components.year ?? 0, components.month ?? 0)
            case .day:
                key = String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
            }
            let startOfDay = calendar.startOfDay(for: item.time)
            if buckets[key] == nil {
                buckets[key] = []
                dates[key] = startOfDay
                order.append(key)
            }
            buckets[key]?.append(item)
        }

        let sections = order.compactMap { key -> DateSection? in
            guard let items = buckets[key], let date = dates[key] else { return nil }
            let title: String
            switch mode {
            case .year:
                formatter.dateFormat = "yyyy年"
            case .month:
                formatter.dateFormat = "yyyy年M月"
            case .day:
                formatter.dateFormat = "yyyy年M月d日 EEEE"
            }
            title = formatter.string(from: date)
            return DateSection(id: key, title: title, date: date, items: items)
        }
        // Follow the order the list was fetched in. The timeline is newest
        // first, while folder/album pages are requested oldest first.
        return sections.sorted { ascending ? $0.date < $1.date : $0.date > $1.date }
    }
}

public enum DisplayFormat {
    private static let locale = Locale(identifier: "zh_CN")

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = format
        formatter.timeZone = .current
        return formatter
    }

    private static let shortDateFormatter = formatter("M月d日")
    private static let fullDateFormatter = formatter("yyyy年M月d日")
    private static let dateTimeFormatter = formatter("yyyy年M月d日 HH:mm")
    private static let monthFormatter = formatter("yyyy年M月")

    public static func shortDate(_ date: Date) -> String {
        shortDateFormatter.string(from: date)
    }

    public static func fullDate(_ date: Date) -> String {
        fullDateFormatter.string(from: date)
    }

    public static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    public static func month(_ date: Date) -> String {
        monthFormatter.string(from: date)
    }

    public static func relativeDay(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        return fullDate(date)
    }

    public static func fileSize(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "—" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        if index == 0 {
            return "\(bytes) B"
        }
        return String(format: value >= 100 ? "%.0f %@" : "%.1f %@", value, units[index])
    }

    public static func duration(_ seconds: TimeInterval?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let total = Int(seconds.rounded())
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    public static func dimensions(_ resolution: PhotoResolution?) -> String? {
        guard let resolution, resolution.width > 0, resolution.height > 0 else { return nil }
        return "\(resolution.width) × \(resolution.height)"
    }

    public static func count(_ count: Int) -> String {
        "\(count) 项"
    }
}
