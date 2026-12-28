import Foundation

/// Estimates from approved daily totals and local task entries, never invoice settlement.
public struct ProfitReport: Sendable {
    public enum Group: String, Sendable, CaseIterable { case client, project, task, tag, team, person }
    public enum Key: Hashable, Sendable {
        case local(String)
        case member(UUID)
        case expenses, unattributed
    }
    public struct Row: Identifiable, Sendable {
        public let id: Key
        public let label: String
        public fileprivate(set) var seconds: Double = 0
        public fileprivate(set) var billable: Double = 0
        public fileprivate(set) var revenue: Decimal? = 0
        public fileprivate(set) var labor: Decimal? = 0
        public fileprivate(set) var expenses: Decimal = 0
        public var profit: Decimal? {
            guard let revenue, let labor else { return nil }
            return revenue - labor - expenses
        }
        public var margin: Decimal? {
            guard let revenue, revenue > 0, let profit else { return nil }
            return profit / revenue
        }
        fileprivate mutating func merge(_ other: Row) {
            seconds += other.seconds
            billable += other.billable
            expenses += other.expenses
            if let a = revenue, let b = other.revenue { revenue = a + b } else { revenue = nil }
            if let a = labor, let b = other.labor { labor = a + b } else { labor = nil }
        }
    }

    public let rows: [Row]
    public let total: Row
    public let hasRemote: Bool
    public let feeCount: Int
    public let raisedFee: Bool
    public let currencyMismatch: Bool

    public init(
        sheet: Timesheet, roster: [StaffMember], group: Group, calendar: Calendar = .current,
        currency: String = Locale.current.currency?.identifier ?? "USD", even: Bool = false
    ) {
        feeCount = sheet.fees.count
        raisedFee = sheet.fees.values.contains(where: \.raised)
        currencyMismatch = sheet.fees.values.contains { $0.currency != currency }
        let known = Dictionary(uniqueKeysWithValues: sheet.balances.map { ($0.id, $0) })
        let cost = roster.first(where: \.isLocal)?.hourlyCost
        var grouped = [Key: Row]()
        let dimension = group == .task || group == .tag || group == .team
        if dimension {
            // Round once per project and group, even when many entries last only seconds.
            var parts = [String: [String: Row]]()
            for entry in sheet.rows {
                let label: String
                switch group {
                case .tag: label = entry.labels.first ?? ""
                case .team: label = entry.team ?? ""
                default: label = entry.title
                }
                let key = label.lowercased()
                var row = parts[entry.project]?[key] ?? Row(id: .local(key), label: label)
                row.seconds += entry.seconds
                if entry.billable == true { row.billable += entry.seconds }
                parts[entry.project, default: [:]][key] = row
            }
            for (project, labels) in parts {
                let rate = known[project]?.rate ?? 0
                let fee = sheet.fees[project]
                for row in Self.split(labels, rate: rate, fee: fee, currency: currency, even: even) {
                    grouped[row.id, default: Row(id: row.id, label: row.label)].merge(row)
                }
            }
            if sheet.cost > 0 {
                var unallocated = Row(id: .expenses, label: "")
                unallocated.expenses = sheet.cost
                grouped[.expenses] = unallocated
            }
        } else {
            for balance in sheet.balances {
                let label = group == .client ? balance.client : balance.id
                let key: Key = group == .person ? .member(StaffMember.local) : .local(label)
                var row = Row(id: key, label: group == .person ? "" : label)
                row.seconds = balance.seconds
                row.billable = balance.billable
                row.expenses = balance.cost
                if let fee = sheet.fees[balance.id] {
                    if group == .person && balance.seconds == 0 {
                        row.revenue = 0
                    } else {
                        row.revenue = fee.currency == currency ? fee.amount : nil
                    }
                } else {
                    row.revenue = balance.billable > 0 && balance.rate <= 0 ? nil : balance.value
                }
                grouped[key, default: Row(id: key, label: row.label)].merge(row)
            }
        }
        for (id, fee) in sheet.fees where (known[id]?.seconds ?? 0) == 0 {
            if !dimension && known[id] != nil && group != .person { continue }
            let label = group == .project ? id : fee.client
            let key: Key = dimension || group == .person ? .unattributed : .local(label)
            var row = Row(id: key, label: label)
            row.revenue = fee.currency == currency ? fee.amount : nil
            grouped[key, default: Row(id: key, label: label)].merge(row)
        }
        for key in Array(grouped.keys) {
            if var row = grouped[key] {
                row.labor = Self.estimate(row.seconds, rate: cost)
                grouped[key] = row
            }
        }

        var remote = false
        if group == .person && sheet.fullScope {
            let range = sheet.range
            let first = range.map { StaffMember.dayKey($0.start, calendar: calendar) }
            let last = range.map { StaffMember.dayKey($0.displayEnd, calendar: calendar) }
            for member in roster where !member.isLocal {
                var row = Row(id: .member(member.id), label: member.name)
                for day in member.reported {
                    if let first, day.date < first { continue }
                    if let last, day.date > last { continue }
                    row.seconds += Double(day.milliseconds) / 1000
                    row.billable += Double(day.billable) / 1000
                }
                guard row.seconds > 0 else { continue }
                row.revenue = Self.estimate(row.billable, rate: member.billingRate)
                row.labor = Self.estimate(row.seconds, rate: member.hourlyCost)
                grouped[row.id] = row
                remote = true
            }
        }
        hasRemote = remote
        rows = grouped.values.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return $0.label.localizedStandardCompare($1.label) == .orderedAscending
        }
        total = rows.reduce(into: Row(id: .local(""), label: "")) { $0.merge($1) }
    }

    private static func split(
        _ labels: [String: Row], rate: Double, fee: FixedFee.Share?,
        currency: String, even: Bool
    ) -> [Row] {
        let ordered = labels.sorted { $0.key < $1.key }.map(\.value)
        let total = even ? Decimal(ordered.count) : ordered.reduce(Decimal.zero) { $0 + Decimal($1.seconds) }
        var cumulative = Decimal.zero
        var assigned = Decimal.zero
        return ordered.map { item in
            var row = item
            if let fee {
                cumulative += even ? 1 : Decimal(row.seconds)
                let share = total > 0 ? FixedFee.rounded(fee.amount * cumulative / total) : 0
                row.revenue = currency == fee.currency ? share - assigned : nil
                assigned = share
            } else {
                row.revenue = estimate(row.billable, rate: rate > 0 ? Decimal(rate) : nil)
            }
            return row
        }
    }

    private static func estimate(_ seconds: Double, rate: Decimal?) -> Decimal? {
        guard seconds > 0 else { return 0 }
        return rate.map { Timesheet.value(seconds: seconds, rate: $0) }
    }
}
