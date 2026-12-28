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
        self.init(
            sheet: sheet, roster: roster, group: group, calendar: calendar,
            currency: currency, even: even, checking: {})
    }

    public static func load(
        sheet: Timesheet, roster: [StaffMember], group: Group, calendar: Calendar = .current,
        currency: String = Locale.current.currency?.identifier ?? "USD", even: Bool = false
    ) async throws -> Self {
        try await calculate {
            try Self(
                sheet: sheet, roster: roster, group: group, calendar: calendar, currency: currency,
                even: even, checking: Task.checkCancellation)
        }
    }

    public enum Order: String, CaseIterable, Sendable {
        case time, profit, losses, margin, lowMargin, revenue
    }

    /// Reuse the existing breakdown so switching metrics never reallocates fixed fees.
    public func ranked(by order: Order) async throws -> [Row] {
        try Task.checkCancellation()
        if order == .time { return rows }
        return try await Self.calculate { try ranked(by: order, checking: Task.checkCancellation) }
    }

    func ranked(by order: Order, checking check: () throws -> Void) rethrows -> [Row] {
        let ascending = order == .losses || order == .lowMargin
        var items = [(row: Row, value: Decimal?)]()
        items.reserveCapacity(rows.count)
        for (index, row) in rows.enumerated() {
            if index.isMultiple(of: 128) { try check() }
            let value: Decimal?
            switch order {
            case .time: return rows
            case .profit, .losses: value = row.profit
            case .margin, .lowMargin: value = row.margin
            case .revenue: value = row.revenue
            }
            items.append((row, value))
        }
        var comparisons = 0
        try items.sort { lhs, rhs in
            comparisons += 1
            if comparisons.isMultiple(of: 256) { try check() }
            guard let a = lhs.value else { return false }
            guard let b = rhs.value else { return true }
            return ascending ? a < b : a > b
        }
        try check()
        return items.map(\.row)
    }

    private static func calculate<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try Task.checkCancellation()
        let worker = Task.detached(priority: .userInitiated, operation: operation)
        let result = try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
        try Task.checkCancellation()
        return result
    }

    init(
        sheet: Timesheet, roster: [StaffMember], group: Group, calendar: Calendar = .current,
        currency: String = Locale.current.currency?.identifier ?? "USD", even: Bool = false,
        checking check: () throws -> Void
    ) rethrows {
        try check()
        feeCount = sheet.fees.count
        raisedFee = sheet.fees.values.contains(where: \.raised)
        currencyMismatch = sheet.fees.values.contains { $0.currency != currency }
        var known = [String: Timesheet.Balance]()
        var expenses = Decimal.zero
        for (index, balance) in sheet.balances.enumerated() {
            if index.isMultiple(of: 128) { try check() }
            known[balance.id] = balance
            expenses += balance.cost
        }
        let cost = roster.first(where: \.isLocal)?.hourlyCost
        var grouped = [Key: Row]()
        let dimension = group == .task || group == .tag || group == .team
        if dimension {
            // Round once per project and group, even when many entries last only seconds.
            var parts = [String: [String: Row]]()
            for (index, entry) in sheet.rows.enumerated() {
                if index.isMultiple(of: 128) { try check() }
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
                try check()
                let rate = known[project]?.rate ?? 0
                let fee = sheet.fees[project]
                let split = try Self.split(
                    labels, rate: rate, fee: fee, currency: currency, even: even, checking: check)
                for (index, row) in split.enumerated() {
                    if index.isMultiple(of: 128) { try check() }
                    grouped[row.id, default: Row(id: row.id, label: row.label)].merge(row)
                }
            }
            if expenses > 0 {
                var unallocated = Row(id: .expenses, label: "")
                unallocated.expenses = expenses
                grouped[.expenses] = unallocated
            }
        } else {
            for (index, balance) in sheet.balances.enumerated() {
                if index.isMultiple(of: 128) { try check() }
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
        for (id, fee) in sheet.fees {
            try check()
            guard (known[id]?.seconds ?? 0) == 0 else { continue }
            if !dimension && known[id] != nil && group != .person { continue }
            let label = group == .project ? id : fee.client
            let key: Key = dimension || group == .person ? .unattributed : .local(label)
            var row = Row(id: key, label: label)
            row.revenue = fee.currency == currency ? fee.amount : nil
            grouped[key, default: Row(id: key, label: label)].merge(row)
        }
        for (index, key) in Array(grouped.keys).enumerated() {
            if index.isMultiple(of: 128) { try check() }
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
                try check()
                var row = Row(id: .member(member.id), label: member.name)
                for (index, day) in member.reported.enumerated() {
                    if index.isMultiple(of: 128) { try check() }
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
        try check()
        var comparisons = 0
        rows = try grouped.values.sorted {
            comparisons += 1
            if comparisons.isMultiple(of: 256) { try check() }
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return $0.label.localizedStandardCompare($1.label) == .orderedAscending
        }
        var summary = Row(id: .local(""), label: "")
        for (index, row) in rows.enumerated() {
            if index.isMultiple(of: 128) { try check() }
            summary.merge(row)
        }
        try check()
        total = summary
    }

    private static func split(
        _ labels: [String: Row], rate: Double, fee: FixedFee.Share?,
        currency: String, even: Bool, checking check: () throws -> Void
    ) rethrows -> [Row] {
        var comparisons = 0
        let ordered = try labels.sorted {
            comparisons += 1
            if comparisons.isMultiple(of: 256) { try check() }
            return $0.key < $1.key
        }
        var total = Decimal.zero
        if fee != nil {
            if even {
                total = Decimal(ordered.count)
            } else {
                for (index, item) in ordered.enumerated() {
                    if index.isMultiple(of: 128) { try check() }
                    total += Decimal(item.value.seconds)
                }
            }
        }
        var cumulative = Decimal.zero
        var assigned = Decimal.zero
        return try ordered.enumerated().map { index, item in
            if index.isMultiple(of: 128) { try check() }
            var row = item.value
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
