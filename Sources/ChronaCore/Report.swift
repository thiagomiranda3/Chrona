import Foundation

public struct Journey: Sendable, Codable {
    public var first: Date
    public var last: Date
    public var days = 1
    public var seconds: Double = 0
    public var visits = 0
    public var longest: Double = 0
    public var gaps: [Date] = []
    public var longestAbsence = 0
    public var daysSinceUse = 0
}

public struct DayGroup: Sendable, Codable {
    public var seconds: Double = 0
    public var days = 0
    public var apps: [String: Double] = [:]
    public var average: Double { seconds / Double(max(days, 1)) }
    public var share: Double = 0
}

extension AppInfo {
    var tagSet: Set<String> {
        Set(tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }).subtracting([""])
    }
}

public struct Report: Sendable {
    public var sessions: [Session] = []
    public var total: Double = 0
    public var daily: [Date: Double] = [:]
    public var hourly: [Int: Double] = [:]
    public var heat: [Date: [Int: Double]] = [:]
    public var apps: [String: Double] = [:]
    public var categories: [String: Double] = [:]
    public var appCategories: [String: String] = [:]
    public var tags: [String: Double] = [:]
    public var projects: [String: Double] = [:]
    public var domains: [String: Double] = [:]
    public var ratings: [String: Double] = [:]
    public var journeys: [String: Journey] = [:]
    public private(set) var journeyPatterns: [String: JourneyPattern] = [:]
    public var weekends = DayGroup()
    public var weekdays = DayGroup()
    public var edges: [String: [String: Int]] = [:]
    private var appHours: [String: [Int: Double]] = [:]
    public var categoryHours: [Int: [String: Double]] = [:]
    public var transitions: [String: Int] = [:]
    public var switches = 0
    public var returns = 0
    public private(set) var quickReturns = 0
    public private(set) var quickReturnSeconds: Double = 0
    public private(set) var quickReturnsByApp: [String: Int] = [:]
    public var interruptions = 0
    public var focus: [DateInterval] = []
    public var histogram = [0, 0, 0, 0, 0]
    public var focusSeconds: Double { focus.reduce(0) { $0 + $1.duration } }
    public var longest: Double { journeys.values.map(\.longest).max() ?? 0 }
    public var span: Double {
        guard let first = sessions.first, let last = sessions.last else { return 0 }
        return last.end.timeIntervalSince(first.start)
    }
    public var peak: Int? {
        hourly.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
    }

    public init(
        _ archive: Archive, in interval: DateInterval? = nil, calendar cal: Calendar = .current,
        workdays: Set<Int> = [2, 3, 4, 5, 6], focusMinutes: Int = 25, asOf: Date = .now
    ) {
        self.init(
            archive, in: interval, calendar: cal, workdays: workdays, focusMinutes: focusMinutes,
            asOf: asOf, checking: {})
    }

    public init(
        _ archive: Archive, in interval: DateInterval? = nil, calendar cal: Calendar = .current,
        workdays: Set<Int> = [2, 3, 4, 5, 6], focusMinutes: Int = 25, asOf: Date = .now,
        checking check: () throws -> Void
    ) rethrows {
        try check()
        var info = [String: AppInfo]()
        var appTags = [String: Set<String>]()
        info.reserveCapacity(archive.apps.count)
        appCategories.reserveCapacity(archive.apps.count)
        appTags.reserveCapacity(archive.apps.count)
        for (index, app) in archive.apps.enumerated() {
            if index > 0 && index.isMultiple(of: 512) { try check() }
            info[app.id] = app
            appCategories[app.id] = app.category
            appTags[app.id] = app.tagSet
        }
        var lastDay = [String: Date]()
        // Sessions are chronological. Reuse the calendar boundaries only within the same
        // absolute hour so repeated hours during a fall-back still contribute separately.
        var hourStart = Date.distantPast
        var hourEnd = Date.distantPast
        var day = Date.distantPast
        var hour = 0
        var working = false
        var context = ""
        // A project or domain change can split one foreground visit into multiple sessions.
        var departure: (app: String, end: Date)?
        var block: DateInterval?
        func saveBlock(_ block: DateInterval?, _ focus: inout [DateInterval]) {
            if let block, block.duration >= Double(focusMinutes) * 60 { focus.append(block) }
        }
        var boundaries = 0
        for (index, original) in archive.sessions.enumerated() {
            if index.isMultiple(of: 1024) { try check() }
            var s = original
            if let interval {
                guard let clipped = s.clipped(to: interval) else { continue }
                s = clipped
            }
            guard s.seconds > 0, let app = info[s.app] else { continue }
            let seconds = s.seconds
            total += seconds
            apps[s.app, default: 0] += seconds
            categories[app.category, default: 0] += seconds
            ratings[app.rating, default: 0] += seconds
            projects[s.project, default: 0] += seconds
            if !s.domain.isEmpty { domains[s.domain, default: 0] += seconds }
            for t in appTags[s.app] ?? [] { tags[t, default: 0] += seconds }
            histogram[[10.0, 60, 300, 1500].firstIndex(where: { seconds < $0 }) ?? 4] += 1
            let group = app.groupName.isEmpty ? app.id : app.groupName
            if let previous = sessions.last, s.start.timeIntervalSince(previous.end) < 1 {
                if previous.app != s.app {
                    switches += 1
                    edges[previous.app, default: [:]][s.app, default: 0] += 1
                    transitions[(info[previous.app]?.name ?? previous.app) + " → " + app.name, default: 0] += 1
                    if let departure, departure.app == s.app {
                        returns += 1
                        let elapsed = s.start.timeIntervalSince(departure.end)
                        if elapsed > 0 && elapsed < 10 {
                            quickReturns += 1
                            quickReturnSeconds += elapsed
                            quickReturnsByApp[previous.app, default: 0] += 1
                        }
                    }
                    departure = (previous.app, previous.end)
                }
                if group != context { interruptions += 1 }
            } else {
                departure = nil
            }
            if let prior = block, group == context, s.start.timeIntervalSince(prior.end) < 1 {
                block = DateInterval(start: prior.start, end: s.end)
            } else {
                saveBlock(block, &focus)
                block = DateInterval(start: s.start, end: s.end)
            }
            context = group
            sessions.append(s)
            var journey = journeys[s.app] ?? Journey(first: s.start, last: s.start)
            journey.seconds += seconds
            journey.visits += 1
            journey.longest = max(journey.longest, seconds)
            var cursor = s.start
            while cursor < s.end {
                if cursor < hourStart || cursor >= hourEnd {
                    boundaries += 1
                    if boundaries.isMultiple(of: 256) { try check() }
                    let bounds = cal.dateInterval(of: .hour, for: cursor)
                    hourStart = bounds?.start ?? cursor
                    hourEnd = bounds?.end ?? s.end
                    day = cal.startOfDay(for: cursor)
                    hour = cal.component(.hour, from: cursor)
                    working = workdays.contains(cal.component(.weekday, from: cursor))
                }
                let next = min(hourEnd, s.end)
                guard next > cursor else { break }
                let length = next.timeIntervalSince(cursor)
                let isNewDay = daily[day] == nil
                daily[day, default: 0] += length
                hourly[hour, default: 0] += length
                appHours[s.app, default: [:]][hour, default: 0] += length
                categoryHours[hour, default: [:]][app.category, default: 0] += length
                heat[day, default: [:]][hour, default: 0] += length
                if working {
                    weekdays.seconds += length
                    weekdays.apps[s.app, default: 0] += length
                    if isNewDay { weekdays.days += 1 }
                } else {
                    weekends.seconds += length
                    weekends.apps[s.app, default: 0] += length
                    if isNewDay { weekends.days += 1 }
                }
                let previous = lastDay[s.app]
                if previous == nil {
                    journeyPatterns[s.app] = JourneyPattern(day: day)
                } else if let previous, previous != day {
                    let distance = cal.dateComponents([.day], from: previous, to: day).day ?? 0
                    journeyPatterns[s.app]?.record(day: day, at: cursor, distance: distance)
                    if distance > 0 { journey.days += 1 }
                    if distance > 1 {
                        journey.gaps.append(cursor)
                        journey.longestAbsence = max(journey.longestAbsence, distance - 1)
                    }
                }
                lastDay[s.app] = day
                cursor = next
            }
            journey.last = s.end
            journeys[s.app] = journey
        }
        saveBlock(block, &focus)
        if total > 0 {
            weekdays.share = weekdays.seconds / total
            weekends.share = weekends.seconds / total
        }
        let today = cal.startOfDay(for: asOf)
        for (index, pair) in lastDay.enumerated() {
            if index.isMultiple(of: 1024) { try check() }
            let (id, day) = pair
            journeys[id]?.daysSinceUse = max(0, cal.dateComponents([.day], from: day, to: today).day ?? 0)
        }
        try check()
    }
}

extension Double {
    public var preciseElapsed: String {
        let milliseconds = Int((max(0, self) * 1000).rounded())
        if milliseconds < 1000 { return "\(milliseconds) ms" }
        let wholeSeconds = milliseconds / 1000
        let clock = String(
            format: "%02d:%02d:%02d", wholeSeconds / 3600, (wholeSeconds / 60) % 60, wholeSeconds % 60)
        return milliseconds % 1000 == 0 ? clock : clock + String(format: ".%03d", milliseconds % 1000)
    }
    public var elapsed: String {
        let n = Int(max(0, self))
        if n < 60 { return "\(n)s" }
        if n < 3600 { return "\(n / 60)m \(n % 60)s" }
        return String(format: "%dh %02dm", n / 3600, (n / 60) % 60)
    }
}

/// Browse the selected period backwards, with bounded work even across many years.
public struct DayWindow: Sendable {
    public let bins: [TimeBin]
    public let page: Int
    public let pages: Int

    public init?(
        daily: [Date: Double], interval: DateInterval?, page: Int, calendar cal: Calendar = .current
    ) {
        guard let first = interval?.start ?? daily.keys.min(),
            let last = interval?.displayEnd ?? daily.keys.max(), first <= last
        else { return nil }
        let from = cal.startOfDay(for: first)
        let to = cal.startOfDay(for: last)
        guard let days = cal.dateComponents([.day], from: from, to: to).day, days >= 0 else { return nil }
        let length = 31
        pages = days / length + 1
        self.page = min(pages - 1, max(0, page))
        let lastOffset = days - self.page * length
        let firstOffset = max(0, lastOffset - length + 1)
        guard var date = cal.date(byAdding: .day, value: firstOffset, to: from) else { return nil }
        var result: [TimeBin] = []
        for _ in firstOffset...lastOffset {
            guard let day = cal.dateInterval(of: .day, for: date) else { return nil }
            let values = daily[day.start].map { ["": $0] } ?? [:]
            result.append(TimeBin(start: day.start, end: day.end, values: values))
            date = day.end
        }
        bins = result
    }
}

/// A calendar-aligned column in the overview. Keep empty columns so gaps remain visible.
public struct TimeBin: Sendable, Identifiable {
    public let start: Date
    public let end: Date
    public var id: Date { start }
    public var values: [String: Double] = [:]
    public var total: Double { values.values.reduce(0, +) }
    public func duration(in category: String?) -> Double {
        guard let category else { return total }
        return values[category, default: 0]
    }

    /// The selection includes the last bar, even when the pointer travels backward.
    public static func selection(in bins: [TimeBin], from first: Int, through last: Int) -> DateInterval? {
        guard bins.indices.contains(first), bins.indices.contains(last) else { return nil }
        return DateInterval(start: bins[min(first, last)].start, end: bins[max(first, last)].end)
    }

    public static func series(
        _ data: Report, interval: DateInterval?, isDay: Bool, calendar cal: Calendar = .current
    ) -> [TimeBin] {
        series(data, interval: interval, isDay: isDay, calendar: cal, checking: {})
    }

    static func series(
        _ data: Report, interval: DateInterval?, isDay: Bool, calendar cal: Calendar,
        checking check: () throws -> Void
    ) rethrows -> [TimeBin] {
        try series(data.sessions, interval: interval, isDay: isDay, calendar: cal, checking: check) {
            ($0.start, $0.end, data.appCategories[$0.app] ?? AppInfo.otherApps)
        }
    }

    static func series<Row>(
        _ rows: [Row], interval: DateInterval?, isDay: Bool, calendar cal: Calendar,
        checking check: () throws -> Void,
        point: (Row) -> (start: Date, end: Date, category: String)
    ) rethrows -> [TimeBin] {
        try check()
        guard let first = rows.first.map(point), let last = rows.last.map(point) else { return [] }
        let start: Date
        let end: Date
        var stride: Double = 0
        var component: Calendar.Component = .day
        var step = 1
        if isDay {
            let length = last.end.timeIntervalSince(first.start)
            let width = [15.0, 30, 60, 120, 300, 600, 900, 1800].first { length <= $0 * 52 } ?? 1800
            stride = width
            let midnight = cal.startOfDay(for: first.start)
            let a = max(0, floor(first.start.timeIntervalSince(midnight) / width) - 2)
            let b = max(a + 20, ceil(last.end.timeIntervalSince(midnight) / width) + 2)
            let tomorrow = cal.date(byAdding: .day, value: 1, to: midnight)!
            end = min(tomorrow, midnight.addingTimeInterval(b * width))
            start = max(midnight, min(midnight.addingTimeInterval(a * width), end.addingTimeInterval(-20 * width)))
        } else {
            start = interval?.start ?? cal.startOfDay(for: first.start)
            end = interval?.end ?? cal.dateInterval(of: .day, for: last.end.addingTimeInterval(-0.001))!.end
            let count = cal.dateComponents([.day], from: start, to: end).day ?? 1
            if count > 80 {
                component = .month
                step = max(1, Int(ceil(Double(count) / 1800)))
            }
        }
        var bins = [TimeBin]()
        var cursor = start
        while cursor < end {
            // A partial first month must end at a calendar boundary, even for a Jan 31 start.
            let origin = component == .month ? cal.dateInterval(of: .month, for: cursor)?.start ?? cursor : cursor
            let stop = min(
                end,
                stride > 0
                    ? cursor.addingTimeInterval(stride)
                    : cal.date(byAdding: component, value: step, to: origin) ?? end)
            guard stop > cursor else { break }
            bins.append(TimeBin(start: cursor, end: stop))
            cursor = stop
        }
        var index = 0
        for (offset, element) in rows.enumerated() {
            if offset.isMultiple(of: 1024) { try check() }
            let row = point(element)
            while index < bins.count && bins[index].end <= row.start { index += 1 }
            var n = index
            while n < bins.count && bins[n].start < row.end {
                let overlap = min(row.end, bins[n].end).timeIntervalSince(max(row.start, bins[n].start))
                if overlap > 0 {
                    bins[n].values[row.category, default: 0] += overlap
                }
                n += 1
            }
        }
        try check()
        return bins
    }
}

extension Report {
    /// Comparison panels only need totals. Do not hold two full timelines in memory.
    public static func comparison(_ archive: Archive, in interval: DateInterval?) -> Self {
        var value = Report(Archive(apps: [], sessions: []))
        let groups = Dictionary(uniqueKeysWithValues: archive.apps.map { ($0.id, $0.category) })
        for row in archive.sessions {
            guard let key = groups[row.app] else { continue }
            let length: Double
            if let interval {
                length = min(row.end, interval.end).timeIntervalSince(max(row.start, interval.start))
            } else {
                length = row.seconds
            }
            guard length > 0 else { continue }
            value.total += length
            value.categories[key, default: 0] += length
            value.apps[row.app, default: 0] += length
        }
        return value
    }
}

/// Foreground totals for a local clock hour across all dates of each period.
/// A missing period has no baseline. An inactive hour in a recorded period has zero.
public struct HourComparison: Identifiable, Sendable {
    public let id: Int
    public let baseline: Double?
    public let current: Double?
    public var difference: Double? {
        guard let current, let baseline else { return nil }
        return current - baseline
    }
    public var maximum: Double { max(baseline ?? 0, current ?? 0) }

    public static func hours(before: Report, after: Report, category: String? = nil) -> [Self] {
        func value(_ report: Report, _ hour: Int) -> Double? {
            guard report.total > 0 else { return nil }
            if let category { return report.categoryHours[hour]?[category] ?? 0 }
            return report.hourly[hour] ?? 0
        }
        return (0..<24).map { hour in
            Self(id: hour, baseline: value(before, hour), current: value(after, hour))
        }
    }
}

public struct CategoryChange: Identifiable, Sendable {
    public let id: String
    public let baseline: Double
    public let current: Double
    /// Use the same precision for all three displayed numbers in a comparison row.
    public var displayedDelta: Double { current.rounded(.down) - baseline.rounded(.down) }
    public var relativeChange: Double? { baseline > 0 ? (current - baseline) / baseline : nil }
    public var maximum: Double { max(baseline, current) }
}

extension Report {
    /// Average over all active days in the group, including days a particular app was absent.
    /// Missing activity for a whole group gives no comparison.
    public func dayOffChanges(byApp: Bool) -> [CategoryChange] {
        guard weekdays.days > 0, weekends.days > 0 else { return [] }
        func totals(_ group: DayGroup) -> [String: Double] {
            if byApp { return group.apps }
            var result = [String: Double]()
            for (id, seconds) in group.apps {
                result[appCategories[id] ?? AppInfo.otherApps, default: 0] += seconds
            }
            return result
        }
        let work = totals(weekdays)
        let rest = totals(weekends)
        let workCount = Double(weekdays.days)
        let restCount = Double(weekends.days)
        return Set(work.keys).union(rest.keys).map { key in
            CategoryChange(
                id: key, baseline: work[key, default: 0] / workCount,
                current: rest[key, default: 0] / restCount)
        }.sorted { a, b in
            let left = abs(a.displayedDelta)
            let right = abs(b.displayedDelta)
            if left != right { return left > right }
            return a.maximum == b.maximum ? a.id < b.id : a.maximum > b.maximum
        }
    }

    /// Include apps and categories present on either side. Use a stable order for ties.
    public func changes(since baseline: Report, byApp: Bool = false) -> [CategoryChange] {
        let before = byApp ? baseline.apps : baseline.categories
        let after = byApp ? apps : categories
        return Self.changes(before: before, after: after, byApp: byApp)
    }

    /// Use hourly app aggregates already available in the dashboard, even after sessions are released.
    public func changes(since baseline: Report, hour: Int, category: String? = nil) -> [CategoryChange] {
        guard (0..<24).contains(hour) else { return [] }
        func values(_ report: Report) -> [String: Double] {
            var result = [String: Double]()
            for (id, hours) in report.appHours {
                guard let seconds = hours[hour], category == nil || report.appCategories[id] == category else { continue }
                result[id] = seconds
            }
            return result
        }
        return Self.changes(before: values(baseline), after: values(self), byApp: true)
    }

    private static func changes(
        before: [String: Double], after: [String: Double], byApp: Bool
    ) -> [CategoryChange] {
        return Set(after.keys).union(before.keys).map { key in
            CategoryChange(id: key, baseline: before[key, default: 0], current: after[key, default: 0])
        }.sorted { a, b in
            if byApp {
                let movementA = abs(a.current - a.baseline)
                let movementB = abs(b.current - b.baseline)
                if movementA != movementB { return movementA > movementB }
            }
            return a.maximum == b.maximum ? a.id < b.id : a.maximum > b.maximum
        }
    }
}

extension DateInterval {
    /// The last whole second touched by a half-open interval. A partial first second
    /// must never put the displayed end before the start, even at midnight.
    public var displayEnd: Date {
        let second = end.timeIntervalSinceReferenceDate.rounded(.up) - 1
        return max(start, Date(timeIntervalSinceReferenceDate: second))
    }

    /// Compare the same elapsed duration, even on 23- or 25-hour days.
    /// A shorter prior month must never spill into the current one.
    public func matchingElapsedTime(in previous: DateInterval, asOf now: Date) -> DateInterval? {
        let length = now.timeIntervalSince(start)
        guard length > 0, now < end, length < previous.duration, previous.end <= start else { return nil }
        return DateInterval(start: previous.start, duration: length)
    }
}

/// Namespaces prevent a tag from accidentally selecting an app or category of the same name.
public enum UsageFilter: Hashable, Sendable, Codable {
    case app(String)
    case category(String)
    case tag(String)

    public func matches(_ info: AppInfo) -> Bool {
        switch self {
        case .app(let id): info.id == id
        case .category(let name): info.category == name
        case .tag(let name):
            info.tags.split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == name }
        }
    }
}

public struct AppProfile: Sendable {
    public struct SwitchCount: Identifiable, Sendable, Equatable {
        public let id: String
        public let count: Int
    }
    public let journey: Journey
    public let share: Double
    public let hourly: [Int: Double]
    public let incoming: [SwitchCount]
    public let outgoing: [SwitchCount]
    public var averageVisit: Double { journey.seconds / Double(max(1, journey.visits)) }
    public var peakHour: Int? { hourly.keys.sorted().max { hourly[$0, default: 0] < hourly[$1, default: 0] } }
}

extension Report {
    private func ranked(_ values: [String: Int]) -> [AppProfile.SwitchCount] {
        values.map { AppProfile.SwitchCount(id: $0.key, count: $0.value) }.sorted {
            $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count
        }
    }

    public var quickReturnApps: [AppProfile.SwitchCount] { ranked(quickReturnsByApp) }

    public func profile(for id: String) -> AppProfile? {
        guard let journey = journeys[id], total > 0 else { return nil }
        let incoming = edges.compactMapValues { $0[id] }
        return AppProfile(
            journey: journey, share: journey.seconds / total, hourly: appHours[id] ?? [:],
            incoming: ranked(incoming), outgoing: ranked(edges[id] ?? [:]))
    }
}

/// Selected weekdays identify the start of a shift. A Friday night shift may include Saturday morning.
public struct WorkSchedule: Equatable, Sendable {
    public let workdays: Set<Int>
    public let start: Int
    public let end: Int

    public init(workdays: Set<Int>, start: Int, end: Int) {
        self.workdays = workdays
        self.start = start
        self.end = end
    }

    public func contains(weekday: Int, hour: Int) -> Bool {
        guard start != end else { return false }
        if start < end {
            return workdays.contains(weekday) && hour >= start && hour < end
        }
        let previous = weekday == 1 ? 7 : weekday - 1
        return (hour >= start && workdays.contains(weekday)) || (hour < end && workdays.contains(previous))
    }
}

public struct WeekdayUsage: Identifiable, Sendable {
    public let id: Int
    public var days = 0
    public var scheduled = 0.0
    public var outside = 0.0
    public var total: Double { scheduled + outside }
    public var average: Double? { days > 0 ? total / Double(days) : nil }
}

extension Report {
    /// A day without a recorded session is not evidence that the Mac was unused.
    public func weekdayUsage(schedule: WorkSchedule, calendar: Calendar = .current) -> [WeekdayUsage] {
        var result = (1...7).map { WeekdayUsage(id: $0) }
        for (day, hours) in heat {
            let weekday = calendar.component(.weekday, from: day)
            result[weekday - 1].days += 1
            for (hour, seconds) in hours {
                if schedule.contains(weekday: weekday, hour: hour) {
                    result[weekday - 1].scheduled += seconds
                } else {
                    result[weekday - 1].outside += seconds
                }
            }
        }
        return (0..<7).map { result[(calendar.firstWeekday - 1 + $0) % 7] }
    }
}

extension Report {
    /// Stream rows to an adjacent temporary file so a failed export cannot truncate a previous one.
    public func writeSessions(to url: URL, asCSV: Bool) throws {
        let manager = FileManager.default
        let temp = url.deletingLastPathComponent().appending(path: ".chrona-\(UUID().uuidString)")
        guard manager.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? manager.removeItem(at: temp) }
        let handle = try FileHandle(forWritingTo: temp)
        let time = ISO8601DateFormatter()
        time.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        func cell(_ text: String) -> String {
            let lead = text.trimmingCharacters(in: .whitespacesAndNewlines).first ?? " "
            let safe = "=+-@".contains(lead) || "\t\r\n".contains(text.first ?? " ") ? "'" + text : text
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var chunk = Data((asCSV ? "bundleID,start,end,seconds,project,domain\n" : "[").utf8)
        do {
            for (index, item) in sessions.enumerated() {
                if asCSV {
                    let fields = [
                        item.app, time.string(from: item.start), time.string(from: item.end),
                        String(item.seconds), item.project, item.domain,
                    ]
                    chunk.append(contentsOf: fields.map(cell).joined(separator: ",").utf8)
                    chunk.append(10)
                } else {
                    if index > 0 { chunk.append(44) }
                    var exported = item
                    exported.context = nil
                    exported.purpose = nil
                    chunk.append(try encoder.encode(exported))
                }
                if chunk.count >= 65536 {
                    try handle.write(contentsOf: chunk)
                    chunk.removeAll(keepingCapacity: true)
                }
            }
            if !asCSV { chunk.append(93) }
            try handle.write(contentsOf: chunk)
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        if manager.fileExists(atPath: url.path) {
            _ = try manager.replaceItemAt(url, withItemAt: temp, options: .usingNewMetadataOnly)
        } else {
            try manager.moveItem(at: temp, to: url)
        }
    }
}

/// A timeline uses the same ordered, disjoint, half-open sessions as Report.
/// Drawing may merge subpixel gaps, but inspection and totals always use the source times.
public struct TimelineSlice: Sendable {
    public struct Lane: Sendable {
        public let app: String?
        public let seconds: Double
        public fileprivate(set) var runs: [DateInterval] = []
    }
    public let rows: [Session]
    public let range: DateInterval?
    public let lanes: [Lane]
    public let total: Double

    public init(_ sessions: [Session], selection: DateInterval? = nil, hideShort: Bool = false) throws {
        let bounds =
            selection
            ?? sessions.first.flatMap { first in
                sessions.last.map { DateInterval(start: first.start, end: $0.end) }
            }
        range = bounds
        var kept = [Session]()
        var totals = [String: Double]()
        var sum = 0.0
        for (i, row) in sessions.enumerated() {
            if i.isMultiple(of: 4096) { try Task.checkCancellation() }
            if let selection, row.start >= selection.end { break }
            if hideShort && row.seconds < 10 { continue }
            let clipped: Session
            if let selection {
                guard let part = row.clipped(to: selection) else { continue }
                clipped = part
            } else {
                clipped = row
            }
            if hideShort || selection != nil { kept.append(clipped) }
            totals[clipped.app, default: 0] += clipped.seconds
            sum += clipped.seconds
        }
        total = sum
        let visible = hideShort || selection != nil ? kept : sessions
        rows = visible
        let ranked = totals.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        let top = ranked.prefix(ranked.count > 6 ? 5 : 6)
        let index = Dictionary(uniqueKeysWithValues: top.enumerated().map { ($0.element.key, $0.offset) })
        var tracks = top.map { Lane(app: $0.key, seconds: $0.value) }
        if top.count < ranked.count {
            tracks.append(Lane(app: nil, seconds: ranked.dropFirst(top.count).reduce(0) { $0 + $1.value }))
        }
        let resolution = (bounds?.duration ?? 0) / 4096
        for (i, row) in visible.enumerated() {
            if i.isMultiple(of: 4096) { try Task.checkCancellation() }
            let lane = index[row.app] ?? top.count
            if let end = tracks[lane].runs.last?.end, row.start.timeIntervalSince(end) < resolution {
                let last = tracks[lane].runs.count - 1
                tracks[lane].runs[last].end = row.end
            } else {
                tracks[lane].runs.append(DateInterval(start: row.start, end: row.end))
            }
        }
        lanes = tracks
    }

    public func index(at instant: Date) -> Int? {
        var low = 0
        var high = rows.count
        while low < high {
            let mid = low + (high - low) / 2
            if rows[mid].end <= instant { low = mid + 1 } else { high = mid }
        }
        guard low < rows.count, rows[low].start <= instant else { return nil }
        return low
    }

    /// A click centers a quarter-width zoom. Dragging selects either direction.
    public func zoom(from first: Double, to last: Double? = nil) -> DateInterval? {
        guard let range, range.duration > 60, first.isFinite, (last ?? first).isFinite else { return nil }
        let a = min(1, max(0, first))
        let b = min(1, max(0, last ?? first))
        let length = max(60, range.duration * (last == nil ? 0.25 : abs(a - b)))
        let center = range.duration * (a + b) / 2
        let offset = max(0, min(range.duration - length, center - length / 2))
        return DateInterval(start: range.start.addingTimeInterval(offset), duration: length)
    }
}

extension Report {
    /// Only advance the open row included in this snapshot. Never count the same checkpoint twice.
    public func liveTotal(at now: Date, active: Session?, calendar: Calendar = .current) -> Double {
        guard let active, let last = sessions.last, active.id == last.id, now >= last.end,
            calendar.isDate(now, inSameDayAs: last.end)
        else { return total }
        return total + now.timeIntervalSince(last.end)
    }
    public func liveApps(at now: Date, active: Session?) -> [String: Double] {
        var totals = apps
        let delta = liveTotal(at: now, active: active) - total
        if let active, delta > 0 { totals[active.app, default: 0] += delta }
        return totals
    }
}

/// Estimate from the period's foreground time and the currently configured hourly rates.
public struct ProjectBreakdown: Sendable {
    public struct Row: Identifiable, Sendable {
        public let id: String
        public var seconds: Double = 0
        public var estimate: Double = 0
        public var count = 0
    }
    public let byProject: [Row]
    public let byClient: [Row]
    public let unassigned: Double
    public var assigned: Double { byProject.reduce(0) { $0 + $1.seconds } }
    public var estimate: Double { byProject.reduce(0) { $0 + $1.estimate } }
    public init(times: [String: Double], projects: [Project]) {
        let lookup = Dictionary(projects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        unassigned = times["", default: 0]
        var rows = [Row]()
        var clients = [String: Row]()
        for id in Set(times.keys).union(lookup.keys) where !id.isEmpty {
            let project = lookup[id]
            let seconds = times[id, default: 0]
            let value = seconds / 3600 * (project?.rate ?? 0)
            rows.append(Row(id: id, seconds: seconds, estimate: value, count: 1))
            let client = project?.client ?? ""
            var group = clients[client] ?? Row(id: client)
            group.seconds += seconds
            group.estimate += value
            group.count += 1
            clients[client] = group
        }
        func sorted(_ a: Row, _ b: Row) -> Bool { a.seconds == b.seconds ? a.id < b.id : a.seconds > b.seconds }
        byProject = rows.sorted(by: sorted)
        byClient = clients.values.sorted(by: sorted)
    }
}
