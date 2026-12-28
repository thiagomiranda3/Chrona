import Foundation
import GRDB

public struct Equipment: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable { case mac, accessory, upgrade }
    public let id: UUID
    public var name: String
    public var kind: Kind
    public var date: Date
    public var amount: Double
    public init(_ name: String, kind: Kind, date: Date, amount: Double, id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.date = date
        self.amount = amount
    }
    public func valid(at now: Date) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120
            && date.timeIntervalSince1970 >= 0 && date <= now && (0.01...1e10).contains(amount)
    }
    public func hourly(seconds: Double) -> Double? { seconds > 0 ? amount * 3600 / seconds : nil }
}

extension LicenseCost {
    public struct Change: Identifiable, Codable, Equatable, Sendable {
        public var id: Date { date }
        public var date: Date
        public var amount: Double
        public init(_ date: Date, amount: Double) {
            self.date = date
            self.amount = amount
        }
    }
    public func valid(at now: Date) -> Bool {
        let rates = changes ?? []
        return !id.isEmpty && (0.01...1e10).contains(amount) && start.timeIntervalSince1970 >= 0 && start <= now
            && (usefulness == nil || (1...5).contains(usefulness ?? 0))
            && (rates.isEmpty || cycle != .lifetime) && rates.count <= 1000
            && rates.allSatisfy { $0.date > start && $0.date <= now && (0.01...1e10).contains($0.amount) }
            && zip(rates, rates.dropFirst()).allSatisfy { $0.date < $1.date }
    }
    public func price(at date: Date) -> Double {
        (changes ?? []).last { $0.date <= date }?.amount ?? amount
    }
    public var currentRate: Double {
        let now = Date()
        return price(at: period(now: now)?.start ?? now)
    }
    public func annual(at date: Date) -> Double {
        let rate = price(at: date)
        return cycle == .monthly ? rate * 12 : cycle == .yearly ? rate : 0
    }
    /// Charges remain anchored to the original purchase date, including Jan 31 and Feb 29.
    public func cumulative(at now: Date, calendar cal: Calendar = .current) -> Double {
        guard now >= start else { return 0 }
        if cycle == .lifetime { return amount }
        let unit: Calendar.Component = cycle == .yearly ? .year : .month
        func count(_ through: Date) -> Int {
            guard through >= start else { return 0 }
            var n = max(0, cal.dateComponents([unit], from: start, to: through).value(for: unit) ?? 0)
            while let next = cal.date(byAdding: unit, value: n + 1, to: start), next <= through { n += 1 }
            while n > 0, let date = cal.date(byAdding: unit, value: n, to: start), date > through { n -= 1 }
            return n + 1
        }
        var sum = 0.0
        var billed = 0
        var rate = amount
        for item in changes ?? [] where item.date <= now {
            let earlier = count(item.date.addingTimeInterval(-0.001))
            sum += Double(earlier - billed) * rate
            billed = earlier
            rate = item.amount
        }
        return sum + Double(count(now) - billed) * rate
    }
}

public struct TechSpending: Sendable {
    public struct Year: Identifiable, Sendable {
        public let id: Int
        public var subscriptions = 0.0
        public var purchases = 0.0
        public var equipment = 0.0
        public var total: Double { subscriptions + purchases + equipment }
    }
    public struct Projection: Identifiable, Sendable {
        public let id: Int
        public let standard, adjusted: Double
        public var difference: Double { standard - adjusted }
    }
    public let years: [Year]
    public let recurring: [String: Double]
    public var annual: Double { recurring.values.reduce(0, +) }

    public init(
        licenses: [LicenseCost], equipment: [Equipment], now: Date = .now, calendar cal: Calendar = .current
    ) {
        var rows = [Int: Year]()
        var subscriptions = [String: Double]()
        for item in equipment where item.date <= now {
            let year = cal.component(.year, from: item.date)
            rows[year, default: Year(id: year)].equipment += item.amount
        }
        for plan in licenses where plan.start <= now {
            let year = cal.component(.year, from: plan.start)
            if plan.cycle == .lifetime {
                rows[year, default: Year(id: year)].purchases += plan.amount
                continue
            }
            subscriptions[plan.id] = plan.annual(at: now)
            var previous = 0.0
            var date = plan.start
            while date <= now, let interval = cal.dateInterval(of: .year, for: date), interval.end > date {
                let end = min(now, interval.end.addingTimeInterval(-0.001))
                let total = plan.cumulative(at: end, calendar: cal)
                let key = cal.component(.year, from: date)
                rows[key, default: Year(id: key)].subscriptions += total - previous
                previous = total
                date = interval.end
            }
        }
        years = rows.values.sorted { $0.id > $1.id }
        recurring = subscriptions
    }
    /// Each row covers a future twelve-month period. Annual purchases are a separate budget.
    public func project(years: Int, growth: Int, purchases: Double, selected: Set<String>, reduction: Int)
        -> [Projection]
    {
        guard (1...20).contains(years), (-50...100).contains(growth), (0...1e10).contains(purchases),
            (0...100).contains(reduction)
        else { return [] }
        let cut = selected.reduce(0.0) { $0 + recurring[$1, default: 0] } * Double(reduction) / 100
        let base = annual
        return (1...years).map { n in
            let multiplier = pow(1 + Double(growth) / 100, Double(n - 1))
            return Projection(
                id: n, standard: base * multiplier + purchases,
                adjusted: max(0, base - cut) * multiplier + purchases)
        }
    }
}

extension Store {
    public func equipment() throws -> [Equipment] {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try get("equipment", [])
    }
    public func updateSpending(
        licenses: [LicenseCost], equipment: [Equipment], previous: [LicenseCost], previousGear: [Equipment]
    ) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        let now = Date()
        guard Set(licenses.map(\.id)).count == licenses.count, licenses.allSatisfy({ $0.valid(at: now) }),
            Set(equipment.map(\.id)).count == equipment.count, equipment.allSatisfy({ $0.valid(at: now) })
        else { throw HistoryError.invalid }
        try db.write { db in
            guard try Self.value(db, "licenses", [LicenseCost]()) == previous,
                try Self.value(db, "equipment", [Equipment]()) == previousGear
            else { throw ProtectionError.changed }
            try Self.put(db, "licenses", JSONEncoder().encode(licenses))
            try Self.put(db, "equipment", JSONEncoder().encode(equipment))
        }
    }
}

/// Aggregate economic inputs without loading sessions, context or projects into the view.
public struct CostUsage: Sendable {
    public let recent: [String: Double]
    public let period: [String: Double]
    public let computers: [UUID: Double]
    public init(
        store: Store, licenses: [LicenseCost], equipment: [Equipment], excluding: Set<String>, now: Date = .now,
        calendar cal: Calendar = .current
    ) throws {
        guard store.mode == .personal, let cutoff = cal.date(byAdding: .day, value: -30, to: now) else {
            throw HistoryError.invalid
        }
        let macs = equipment.filter { $0.kind == .mac && $0.date <= now }
        var boundaries = [String: Date]()
        for license in licenses { boundaries[license.id] = license.period(now: now, calendar: cal)?.start }
        let dates = boundaries
        let earliest = min(cutoff, dates.values.min() ?? now, macs.map(\.date).min() ?? now)
        (recent, period, computers) = try store.db.read { db in
            let rows = try Row.fetchCursor(
                db,
                sql: """
                    SELECT app,start,end FROM sessions JOIN apps ON sessions.app=apps.id
                    WHERE end > ? AND start < ? AND ignored=0 AND app != ?
                    """, arguments: [earliest, now, Confidential.id])
            var month = [String: Double]()
            var bills = [String: Double]()
            var computers = [UUID: Double]()
            while let row = try rows.next() {
                try Task.checkCancellation()
                let app: String = row["app"]
                guard !excluding.contains(app) else { continue }
                let start: Date = row["start"]
                let end = min(now, row["end"] as Date)
                func seconds(_ from: Date) -> Double { max(0, end.timeIntervalSince(max(from, start))) }
                if end > cutoff { month[app, default: 0] += seconds(cutoff) }
                if let from = dates[app] { bills[app, default: 0] += seconds(from) }
                for mac in macs where end > mac.date { computers[mac.id, default: 0] += seconds(mac.date) }
            }
            return (month, bills, computers)
        }
    }
}
