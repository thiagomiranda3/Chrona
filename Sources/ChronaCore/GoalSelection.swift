import Foundation
import GRDB

/// Match both the dashboard filter and simulation target against current, eligible app metadata.
public struct GoalSelection: Codable, Sendable, Equatable {
    public let scope: UsageFilter?
    public let subject: UsageFilter?

    public init(scope: UsageFilter?, subject: UsageFilter?) {
        self.scope = scope
        self.subject = scope == subject ? nil : subject
    }

    public var filters: [UsageFilter] { [scope, subject].compactMap { $0 } }

    public func includes(_ app: AppInfo) -> Bool {
        !app.ignored && app.id != Confidential.id && (scope?.matches(app) ?? true)
            && (subject?.matches(app) ?? true)
    }

    public func conflicts(with goal: Goal) -> Bool {
        guard goal.isLimit, goal.period == "day" else { return false }
        if let other = goal.selection { return Set(filters) == Set(other.filters) }
        if filters.isEmpty { return goal.target == "Total" }
        guard filters.count == 1 else { return false }
        switch filters[0] {
        case .app(let id), .category(let id): return goal.target == id
        case .tag: return false
        }
    }
}

extension Goal {
    public func seconds(in report: Report, apps: [String: AppInfo]) -> Double {
        if let selection {
            return report.apps.reduce(0) { total, pair in
                guard let app = apps[pair.key], selection.includes(app) else { return total }
                return total + pair.value
            }
        }
        switch target {
        case "Total": return report.total
        case "Focus": return report.focusSeconds
        default: return report.apps[target] ?? report.categories[target] ?? 0
        }
    }

    var validSelection: Bool {
        guard let selection else { return true }
        return period == "day" && isLimit && target == "selection." + id.uuidString
            && (1...1440).contains(minutes)
            && selection.filters.allSatisfy {
                switch $0 {
                case .app(let value), .category(let value), .tag(let value):
                    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            }
    }
}

extension Store {
    public enum LimitError: Error { case duplicate, unavailable }

    /// Append without replacing goals another window may have added while the review was open.
    public func saveDailyLimit(
        selection: GoalSelection, minutes: Int, rest: Int?, mode expected: TrackingMode
    ) throws -> [Goal] {
        guard mode == expected else { throw ModeError.wrongHistory }
        guard (1...1440).contains(minutes), rest.map({ (1...1440).contains($0) }) ?? true else {
            throw LimitError.unavailable
        }
        var draft = Goal("", minutes: minutes, period: "day", isLimit: true)
        draft.target = "selection." + draft.id.uuidString
        draft.selection = selection
        draft.restDayMinutes = rest
        guard draft.validSelection else { throw LimitError.unavailable }
        let limit = draft
        return try db.write { db in
            var current = try Self.value(db, "goals", [Goal]())
            let records = try AppInfo.fetchAll(db)
            let windows = WindowsApps(records)
            let canonical = windows.resolved(selection)
            guard !current.contains(where: { canonical.conflicts(with: windows.resolved($0)) }) else {
                throw LimitError.duplicate
            }
            guard windows.visible(records).contains(where: canonical.includes) else {
                throw LimitError.unavailable
            }
            current.append(limit)
            try Self.put(db, "goals", JSONEncoder().encode(current))
            return current
        }
    }
}

extension Store {
    public enum GoalChangeError: Error { case invalid, stale, duplicate }

    /// Compare the exact row the editor opened, keeping unrelated changes to the current history.
    public func changeGoal(
        original: Goal?, replacement: Goal?, mode expected: TrackingMode
    ) throws -> [Goal] {
        guard mode == expected else { throw ModeError.wrongHistory }
        guard original != nil || replacement != nil else { throw GoalChangeError.invalid }
        return try db.write { db in
            var goals = try Self.value(db, "goals", [Goal]())
            let position: Int
            if let original {
                guard let index = goals.firstIndex(of: original) else { throw GoalChangeError.stale }
                position = index
                goals.remove(at: index)
            } else {
                position = goals.count
            }
            if let next = replacement {
                let maximum = ["day": 1440, "week": 10080, "month": 44640]
                guard let bound = maximum[next.period], (1...bound).contains(next.minutes),
                    next.validSelection, !next.target.isEmpty,
                    !goals.contains(where: { $0.id == next.id }),
                    next.restDayMinutes.map({ next.period == "day" && (1...1440).contains($0) }) ?? true
                else { throw GoalChangeError.invalid }
                if let original {
                    guard next.id == original.id, next.target == original.target,
                        next.selection == original.selection, next.period == original.period,
                        next.isLimit == original.isLimit
                    else { throw GoalChangeError.invalid }
                } else {
                    guard next.selection == nil else { throw GoalChangeError.invalid }
                    let records = try AppInfo.fetchAll(db)
                    let windows = WindowsApps(records)
                    let canonical = windows.resolved(next)
                    if !["Total", "Focus"].contains(canonical.target) {
                        guard windows.visible(records).contains(where: {
                            !$0.ignored && $0.id != Confidential.id
                                && ($0.id == canonical.target || $0.category == canonical.target)
                        }) else { throw GoalChangeError.invalid }
                    }
                    guard
                        !goals.contains(where: {
                            let existing = windows.resolved($0)
                            return existing.selection?.conflicts(with: canonical) == true
                                || (existing.target == canonical.target && existing.period == canonical.period
                                    && existing.isLimit == canonical.isLimit)
                        })
                    else { throw GoalChangeError.duplicate }
                }
                goals.insert(next, at: position)
            }
            try Self.put(db, "goals", JSONEncoder().encode(goals))
            return goals
        }
    }
}
