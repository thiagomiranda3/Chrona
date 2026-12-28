import Foundation
import GRDB

/// Project budgets here span the local ledger, independent of the timesheet's period.
public struct BudgetOutlook: Identifiable, Sendable {
    public enum Status: Int, Sendable { case exceeded, risk, close, within, missingRate }
    public let id: String
    public let budget: Decimal
    public let rate: Decimal
    public let logged: Double
    public let planned: Double
    public let crossing: Date?
    public var actual: Decimal { Timesheet.value(seconds: logged, rate: rate) }
    public var projected: Decimal { Timesheet.value(seconds: logged + planned, rate: rate) }
    public var availableHours: Decimal? {
        guard rate > 0 else { return nil }
        return max(0, budget - actual) / rate
    }
    public var status: Status {
        if rate <= 0 { return .missingRate }
        if actual >= budget { return .exceeded }
        if projected >= budget { return .risk }
        return projected * 10 >= budget * 9 ? .close : .within
    }
    public static func estimate(
        _ projects: [Project], totals: [String: Double], plans: [WorkPlan],
        now: Date, calendar: Calendar = .current
    ) throws -> [Self] {
        try Task.checkCancellation()
        let end = calendar.date(byAdding: .day, value: 30, to: now) ?? now
        let local = plans.filter { !$0.done && $0.member == nil }
        let groups = Dictionary(grouping: local, by: \.project)
        var result = [Self]()
        for project in projects {
            try Task.checkCancellation()
            guard let raw = project.budget, raw.isFinite, raw > 0, project.rate.isFinite, project.rate >= 0 else {
                continue
            }
            let limit = Decimal(raw)
            let rate = Decimal(project.rate)
            guard !limit.isNaN, !rate.isNaN else { continue }
            let used = totals[project.id] ?? 0
            let blocks = (groups[project.id] ?? []).flatMap { $0.blocks ?? [] }.sorted { $0.start < $1.start }
            var upcoming = 0.0
            var crossing: Date?
            for block in blocks {
                try Task.checkCancellation()
                let start = max(now, block.start)
                let stop = min(end, block.end)
                guard start < stop else { continue }
                let old = Timesheet.value(seconds: used + upcoming, rate: rate)
                upcoming += stop.timeIntervalSince(start)
                if crossing == nil && old < limit && Timesheet.value(seconds: used + upcoming, rate: rate) >= limit
                {
                    crossing = start
                }
            }
            result.append(
                Self(
                    id: project.id, budget: limit, rate: rate, logged: used,
                    planned: upcoming, crossing: crossing))
        }
        return result.sorted {
            if $0.status != $1.status { return $0.status.rawValue < $1.status.rawValue }
            return $0.id.localizedStandardCompare($1.id) == .orderedAscending
        }
    }
}

extension Store {
    public func budgetOutlook(
        projects: [Project], excluding running: String?, at now: Date = .now,
        calendar: Calendar = .current
    ) async throws -> [BudgetOutlook] {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard projects.contains(where: { ($0.budget ?? 0) > 0 }) else { return [] }
        try Task.checkCancellation()
        let (seconds, plans) = try await db.read { db in
            let book = try Self.value(db, "business", BusinessBook())
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT project, SUM(ROUND((julianday(end) - julianday(start))*86400000))/1000.0 AS seconds
                    FROM workEntries WHERE billable = 1 AND id IS NOT ? GROUP BY project
                    """, arguments: [running])
            let seconds = Dictionary(
                rows.map { row -> (String, Double) in
                    (row["project"], row["seconds"])
                }, uniquingKeysWith: +)
            return (seconds, book.plans)
        }
        // Release the database queue before projecting planned blocks.
        return try BudgetOutlook.estimate(
            projects, totals: seconds, plans: plans, now: now, calendar: calendar)
    }
}
