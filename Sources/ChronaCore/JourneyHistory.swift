import Foundation

extension Report {
    public enum JourneyOrder: String, CaseIterable, Sendable {
        case duration, first, recent, activeDays, returns, absence
    }

    public func journeyIDs(
        order: JourneyOrder, query: String, apps: [String: AppInfo], categoryLabel: (String) -> String = { $0 }
    ) -> [String] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let rows = journeys.filter { id, _ in
            guard !terms.isEmpty else { return true }
            let app = apps[id]
            let category = app?.category ?? ""
            let text = [id, app?.name ?? "", category, categoryLabel(category), app?.tags ?? ""].joined(
                separator: " ")
            return terms.allSatisfy { text.localizedStandardContains($0) }
        }
        return rows.sorted { lhs, rhs in
            let a = lhs.value
            let b = rhs.value
            switch order {
            case .first where a.first != b.first: return a.first < b.first
            case .recent where a.last != b.last: return a.last > b.last
            case .activeDays where a.days != b.days: return a.days > b.days
            case .returns where a.gaps.count != b.gaps.count: return a.gaps.count > b.gaps.count
            case .absence where a.longestAbsence != b.longestAbsence: return a.longestAbsence > b.longestAbsence
            default: return a.seconds == b.seconds ? lhs.key < rhs.key : a.seconds > b.seconds
            }
        }.map(\.key)
    }
}

extension TimeBin {
    /// Build one shared time axis for all apps in the filtered report.
    public static func journey(_ data: Report, interval: DateInterval?, calendar: Calendar = .current) -> [TimeBin]
    {
        journey(data, interval: interval, calendar: calendar, checking: {})
    }

    public static func journey(
        _ data: Report, interval: DateInterval?, calendar: Calendar = .current, checking check: () throws -> Void
    ) rethrows -> [TimeBin] {
        try series(data.sessions, interval: interval, isDay: false, calendar: calendar, checking: check) {
            ($0.start, $0.end, $0.app)
        }
    }

    /// Materialize a single app only when its card is visible.
    public func journeyValue(for id: String, category: String) -> Self {
        let slice = values[id].map { [category: $0] } ?? [:]
        return TimeBin(start: start, end: end, values: slice)
    }
}
