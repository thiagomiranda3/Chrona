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

public struct Report: Sendable {
    public var sessions: [Session] = []
    public var total: Double = 0
    public var daily: [Date: Double] = [:]
    public var hourly: [Int: Double] = [:]
    public var heat: [Date: [Int: Double]] = [:]
    public var apps: [String: Double] = [:]
    public var categories: [String: Double] = [:]
    public var tags: [String: Double] = [:]
    public var projects: [String: Double] = [:]
    public var domains: [String: Double] = [:]
    public var ratings: [String: Double] = [:]
    public var journeys: [String: Journey] = [:]
    public var weekends = DayGroup()
    public var weekdays = DayGroup()
    public var edges: [String: [String: Int]] = [:]
    public var categoryHours: [Int: [String: Double]] = [:]
    public var transitions: [String: Int] = [:]
    public var switches = 0
    public var returns = 0
    public var interruptions = 0
    public var focus: [DateInterval] = []
    public var histogram = [0, 0, 0, 0, 0]
    public var focusSeconds: Double { focus.reduce(0) { $0 + $1.duration } }
    public var longest: Double { journeys.values.map(\.longest).max() ?? 0 }
    public var span: Double {
        guard let first = sessions.first, let last = sessions.last else { return 0 }
        return last.end.timeIntervalSince(first.start)
    }
    public var peak: Int? { hourly.max { $0.value < $1.value }?.key }

    public init(
        _ archive: Archive, in interval: DateInterval? = nil, calendar cal: Calendar = .current,
        workdays: Set<Int> = [2, 3, 4, 5, 6], focusMinutes: Int = 25, asOf: Date = .now
    ) {
        let info = Dictionary(uniqueKeysWithValues: archive.apps.map { ($0.id, $0) })
        var context = ""
        var block: DateInterval?
        func saveBlock(_ block: DateInterval?, _ focus: inout [DateInterval]) {
            if let block, block.duration >= Double(focusMinutes) * 60 { focus.append(block) }
        }
        for original in archive.sessions {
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
            for t in Set(app.tags.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }))
            where !t.isEmpty {
                tags[t, default: 0] += seconds
            }
            histogram[[10.0, 60, 300, 1500].firstIndex(where: { seconds < $0 }) ?? 4] += 1
            let group = app.groupName.isEmpty ? app.id : app.groupName
            if let previous = sessions.last, s.start.timeIntervalSince(previous.end) < 1 {
                if previous.app != s.app {
                    switches += 1
                    edges[previous.app, default: [:]][s.app, default: 0] += 1
                    transitions[(info[previous.app]?.name ?? previous.app) + " → " + app.name, default: 0] += 1
                    if sessions.count >= 2 && sessions[sessions.count - 2].app == s.app
                        && previous.start.timeIntervalSince(sessions[sessions.count - 2].end) < 1
                    {
                        returns += 1
                    }
                }
                if group != context { interruptions += 1 }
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
                let day = cal.startOfDay(for: cursor)
                let hour = cal.component(.hour, from: cursor)
                let next = min(cal.dateInterval(of: .hour, for: cursor)?.end ?? s.end, s.end)
                guard next > cursor else { break }
                let length = next.timeIntervalSince(cursor)
                let isNewDay = daily[day] == nil
                daily[day, default: 0] += length
                hourly[hour, default: 0] += length
                categoryHours[hour, default: [:]][app.category, default: 0] += length
                heat[day, default: [:]][hour, default: 0] += length
                if workdays.contains(cal.component(.weekday, from: cursor)) {
                    weekdays.seconds += length
                    weekdays.apps[s.app, default: 0] += length
                    if isNewDay { weekdays.days += 1 }
                } else {
                    weekends.seconds += length
                    weekends.apps[s.app, default: 0] += length
                    if isNewDay { weekends.days += 1 }
                }
                let distance =
                    cal.dateComponents([.day], from: cal.startOfDay(for: journey.last), to: day).day ?? 0
                if distance > 0 { journey.days += 1 }
                if distance > 1 {
                    journey.gaps.append(cursor)
                    journey.longestAbsence = max(journey.longestAbsence, distance - 1)
                }
                journey.last = max(cursor, next.addingTimeInterval(-0.0001))
                cursor = next
            }
            journey.daysSinceUse = max(
                0,
                cal.dateComponents([.day], from: cal.startOfDay(for: journey.last), to: cal.startOfDay(for: asOf))
                    .day ?? 0)
            journeys[s.app] = journey
        }
        saveBlock(block, &focus)
        if total > 0 {
            weekdays.share = weekdays.seconds / total
            weekends.share = weekends.seconds / total
        }
        for id in journeys.keys { journeys[id]?.last.addTimeInterval(0.0001) }
    }
}

extension Double {
    public var elapsed: String {
        let n = Int(max(0, self))
        if n < 60 { return "\(n)s" }
        if n < 3600 { return "\(n / 60)m \(n % 60)s" }
        return String(format: "%dh %02dm", n / 3600, (n / 60) % 60)
    }
}
