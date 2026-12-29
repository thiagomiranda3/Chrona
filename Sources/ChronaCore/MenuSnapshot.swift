import Foundation
import GRDB

/// Keep only presentation values between samples. The live app may enter the top five after the snapshot.
public struct MenuSnapshot: Sendable {
    public private(set) var total = 0.0
    public private(set) var focusSeconds = 0.0
    public private(set) var hourly = [Int: Double]()
    public private(set) var apps = [String: Double]()
    // The presentation list is capped. A category rule may need every app in the day.
    private var ruleTotals: [String: Double]?
    public func categorySeconds(
        _ category: String, apps info: [String: AppInfo], excluding: Set<String>
    ) -> Double? {
        ruleTotals?.reduce(0.0) { total, item in
            guard !excluding.contains(item.key), item.key != Confidential.id,
                let app = info[item.key], !app.ignored, app.category == category else { return total }
            return total + item.value
        }
    }
    public private(set) var bins = [TimeBin]()
    public private(set) var runSeconds = 0.0

    public func breakDue(minutes: Int, now: Date, last: Date) -> Bool {
        guard minutes > 0, let end, now >= end, now.timeIntervalSince(end) < 65 else { return false }
        let threshold = Double(minutes) * 60
        return runSeconds >= threshold && now.timeIntervalSince(last) >= threshold
    }

    public private(set) var runStart: Date?
    public private(set) var end: Date?
    private var liveID: String?
    private var liveApp: String?
    public init() {}

    public func liveTotal(at now: Date, active: Session?, calendar: Calendar = .current) -> Double {
        guard let active, active.id == liveID, let end, now >= end, calendar.isDate(end, inSameDayAs: now)
        else { return total }
        return total + now.timeIntervalSince(end)
    }

    public func liveApps(at now: Date, active: Session?) -> [String: Double] {
        var result = apps
        let extra = liveTotal(at: now, active: active) - total
        if let liveApp, extra > 0 { result[liveApp, default: 0] += extra }
        return result
    }

    init(
        db: Database, sql: String, arguments: StatementArguments, interval: DateInterval, current: Session?,
        apps info: [String: AppInfo], focus: Int, idle: Int, chart: Bool, calendar: Calendar,
        includeHourly: Bool, categoryRule: Bool, windows: WindowsApps
    ) throws {
        var blockStart: Date?
        var group = ""
        var hourEnd = Date.distantPast
        var hour = 0
        var points = [(Date, Date, String)]()
        func finishBlock() {
            guard let blockStart, let end else { return }
            let length = end.timeIntervalSince(blockStart)
            if length >= Double(focus) * 60 { focusSeconds += length }
        }
        func append(_ id: String, _ rawID: String, _ start: Date, _ finish: Date) {
            let appID = windows.representative(rawID)
            let a = max(start, interval.start)
            let b = min(finish, interval.end)
            guard b > a, let app = info[appID] else { return }
            let seconds = b.timeIntervalSince(a)
            total += seconds
            apps[appID, default: 0] += seconds
            let key = app.groupName.isEmpty ? appID : app.groupName
            let gap = end.map { a.timeIntervalSince($0) } ?? .infinity
            if gap >= Double(idle) * 60 {
                runStart = a
                runSeconds = 0
            }
            runSeconds += seconds
            if gap >= 1 || key != group {
                finishBlock()
                blockStart = a
                group = key
            }
            end = b
            liveID = id
            if chart { points.append((a, b, app.category)) }
            guard includeHourly else { return }
            var cursor = a
            while cursor < b {
                if cursor >= hourEnd {
                    hourEnd = calendar.dateInterval(of: .hour, for: cursor)?.end ?? b
                    hour = calendar.component(.hour, from: cursor)
                }
                let next = min(hourEnd, b)
                guard next > cursor else { break }
                hourly[hour, default: 0] += next.timeIntervalSince(cursor)
                cursor = next
            }
        }
        let rows = try Row.fetchCursor(db, sql: sql, arguments: arguments)
        while let row = try rows.next() {
            let id: String = row["id"]
            if id != current?.id { append(id, row["app"], row["start"], row["end"]) }
        }
        if let current {
            liveApp = windows.representative(current.app)
            append(current.id, current.app, current.start, interval.end)
        }
        finishBlock()
        if chart { bins = TimeBin.series(points, interval: nil, isDay: true, calendar: calendar, checking: {}) { $0 } }
        if categoryRule { ruleTotals = apps }
        if apps.count > 5 {
            let leaders = apps.keys.sorted { apps[$0]! == apps[$1]! ? $0 < $1 : apps[$0]! > apps[$1]! }
            let keep = Set(leaders.prefix(5))
            apps = apps.filter { keep.contains($0.key) || $0.key == liveApp }
        }
    }
}
