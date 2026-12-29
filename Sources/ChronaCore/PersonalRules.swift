import Foundation
import GRDB

/// Only in the Personal preferences domain. Portable history cannot enable external actions.
public struct PersonalRules: Codable, Equatable, Sendable {
    public var launch = false
    public var app = ""
    public var focusMinutes = 25
    public var suggestBreak = false
    public var category = ""
    public var breakMinutes = 30
    public var quiet = false
    public var displays = false
    public var external = ""
    public var internalBoard = ""
    public var scheduled = false
    public var weekday = 6
    public var hour = 17
    public var goalID: UUID?
    public var shortcut = ""
    public var shortcutEnabled = false
    public init() {}
    public var valid: Bool {
        (1...240).contains(focusMinutes) && (1...1440).contains(breakMinutes)
            && (1...7).contains(weekday) && (0...23).contains(hour)
            && (!launch || !app.isEmpty) && (!suggestBreak || !category.isEmpty)
            && (!displays || !external.isEmpty)
            && (!shortcutEnabled || (goalID != nil && Self.safeName(shortcut)))
    }
    public static func safeName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 256 && !name.hasPrefix("-")
            && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && name.rangeOfCharacter(from: .controlCharacters) == nil
    }
    public func beginsFocus(on info: AppInfo, excluded: Set<String>, busy: Bool) -> Bool {
        launch && valid && !busy && app == info.id && !info.ignored && app != Confidential.id
            && !excluded.contains(app)
    }
    public func silence(category: String?, presence: Presence?) -> Bool {
        quiet && (category == "Meetings" || presence == .meeting)
    }
    public func dueForBreak(
        seconds: Double, current: String?, now: Date, last: Date?, calendar cal: Calendar = .current
    ) -> Bool {
        guard valid, suggestBreak, current == category, seconds >= Double(breakMinutes) * 60 else { return false }
        return last.map { !cal.isDate($0, inSameDayAs: now) } ?? true
    }
    public func scheduleDate(now: Date, calendar cal: Calendar = .current) -> Date? {
        guard scheduled, valid else { return nil }
        let today = cal.startOfDay(for: now)
        let offset = (cal.component(.weekday, from: today) - weekday + 7) % 7
        guard let day = cal.date(byAdding: .day, value: -offset, to: today),
            let slot = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day)
        else { return nil }
        return slot <= now ? slot : cal.date(byAdding: .day, value: -7, to: slot)
    }
    public func layout(connected: Bool, prior: Bool?) -> String? {
        guard displays, prior != connected else { return nil }
        let name = connected ? external : internalBoard
        return name.isEmpty ? nil : name
    }
}

/// Retain the last crossing to avoid replay after a restart, edit or a downward correction.
public struct RuleThreshold: Codable, Sendable, Equatable {
    public let period: Date
    public let reached: Bool
    public init(period: Date, reached: Bool) {
        self.period = period
        self.reached = reached
    }
    public func advance(period next: Date, reached hit: Bool) -> (state: Self, trigger: Bool) {
        guard next >= period else { return (self, false) }
        let done = next == period && reached
        return (Self(period: next, reached: done || hit), hit && !done)
    }
}

public struct LocalRecap: Codable, Sendable {
    public let scheduled: Date
    public let range: DateInterval
    public let seconds: Double
    public let categories: [String: Double]
    public let applications: Int
    public init(store: Store, scheduled: Date, excluding: Set<String>, calendar cal: Calendar = .current) throws {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        let end = cal.startOfDay(for: scheduled)
        guard let start = cal.date(byAdding: .day, value: -7, to: end) else { throw HistoryError.invalid }
        self.scheduled = scheduled
        range = DateInterval(start: start, end: end)
        let data = try store.comparison(in: range, visibleOnly: true)
        let apps = try store.apps().filter {
            !$0.ignored && !excluding.contains($0.id) && $0.id != Confidential.id
        }
        var result = [String: Double]()
        var count = 0
        for app in apps {
            guard let value = data.apps[app.id] else { continue }
            result[app.category, default: 0] += value
            count += 1
        }
        categories = result
        applications = count
        seconds = result.values.reduce(0, +)
    }
}

extension Store {
    public func localRecap() throws -> LocalRecap? {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try get("ruleRecap", nil as LocalRecap?)
    }
    public func saveRecap(_ report: LocalRecap?) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        if let report {
            try set("ruleRecap", report)
        } else {
            try db.write { db in try db.execute(sql: "DELETE FROM settings WHERE key='ruleRecap'") }
        }
    }
}

extension RuleThreshold {
    public static func measure(
        _ goal: Goal, store: Store, now: Date, excluding: Set<String>, focus: Int, workdays: Set<Int>,
        calendar cal: Calendar = .current
    ) throws -> Self? {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        let unit: Calendar.Component
        switch goal.period {
        case "day": unit = .day
        case "week": unit = .weekOfYear
        case "month": unit = .month
        default: return nil
        }
        let records = try store.apps()
        let windows = WindowsApps(records)
        let goal = windows.resolved(goal)
        let excluding = windows.expanded(excluding)
        guard let span = cal.dateInterval(of: unit, for: now), !excluding.contains(goal.target) else { return nil }
        let range = DateInterval(start: span.start, end: now)
        let apps = windows.visible(records).filter {
            !$0.ignored && $0.id != Confidential.id && !excluding.contains($0.id)
        }
        let allowed = Set(apps.map(\.id))
        let time: Double
        let off = try store.timeOff()
        if !off.isEmpty || goal.target == "Focus" {
            let raw = try store.dashboard(range)
            let data = Archive(apps: apps, sessions: raw.sessions.filter { allowed.contains($0.app) })
            var routine = Routine()
            routine.breaks = off
            let report = Report(
                routine.eligible(data, in: range, calendar: cal), in: range, calendar: cal, focusMinutes: focus)
            time = goal.seconds(in: report, apps: Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) }))
        } else {
            let values = try store.comparison(in: range, visibleOnly: true).apps
            time = apps.reduce(0.0) { total, app in
                let selected =
                    goal.selection?.includes(app)
                    ?? (goal.target == "Total"
                        || (allowed.contains(goal.target) ? app.id == goal.target : app.category == goal.target))
                return total + (selected ? values[app.id, default: 0] : 0)
            }
        }
        let target = Double(goal.targetMinutes(on: now, workdays: workdays, calendar: cal)) * 60
        return Self(period: span.start, reached: time >= target)
    }
}
