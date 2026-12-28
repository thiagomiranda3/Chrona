import Foundation

public struct Invoice: Codable, Sendable, Equatable, Identifiable {
    public struct Line: Codable, Sendable, Equatable {
        public let project: String
        public let entries: [String]
        public let milliseconds: Int64
        public let rate: Decimal
        public var seconds: Double { Double(milliseconds) / 1000 }
        public var amount: Decimal { Timesheet.value(seconds: seconds, rate: rate) }
    }
    public let id: UUID
    public let date: Date
    public let client: String
    public let currency: String
    public let workspace: String
    public let lines: [Line]
    public struct Payment: Codable, Sendable, Equatable, Identifiable {
        public let id: UUID
        public let date: Date
        public let amount: Decimal
        var match: String? = nil
        public var imported: Bool { match != nil }
    }
    public internal(set) var paid = false
    // A paid 2.4 invoice has no dated payment records. Preserve that distinction.
    public internal(set) var payments: [Payment]?
    public var received: Decimal { payments?.reduce(Decimal.zero) { $0 + $1.amount } ?? (paid ? total : 0) }
    public var outstanding: Decimal { total - received }
    public static func paymentAmount(_ amount: String, locale: Locale) -> Decimal? {
        let raw = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = locale.decimalSeparator ?? "."
        let parts = raw.components(separatedBy: separator)
        guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
            parts.count == 1 || parts[1].count <= 2, parts[0].count <= 20
        else { return nil }
        return Decimal(string: parts.joined(separator: "."), locale: Locale(identifier: "en_US_POSIX"))
    }
    static func accepts(_ value: Decimal) -> Bool {
        guard !value.isNaN, value > 0 else { return false }
        var amount = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 2, .plain)
        return amount == rounded
    }
    private var ledgerValid: Bool {
        guard let payments else { return true }
        guard !payments.isEmpty, Set(payments.map(\.id)).count == payments.count else { return false }
        var remaining = total
        for row in payments {
            guard Self.accepts(row.amount), row.amount <= remaining, row.date.timeIntervalSince1970.isFinite else {
                return false
            }
            remaining -= row.amount
        }
        return paid == (remaining == 0)
    }
    public var total: Decimal { lines.reduce(0) { $0 + $1.amount } }
    var valid: Bool {
        !lines.isEmpty && Set(lines.map(\.project)).count == lines.count && !client.isEmpty && currency.count == 3
            && lines.allSatisfy {
                !$0.project.isEmpty && !$0.entries.isEmpty && $0.rate > 0 && $0.rate <= 1_000_000_000
                    && (1...253_402_300_799_999).contains($0.milliseconds)
            } && total > 0 && ledgerValid
    }
    public init(entries: [WorkEntry], projects: [Project], currency: String) throws {
        let groups = Dictionary(grouping: entries, by: \.project)
        guard let first = projects.first(where: { groups[$0.id] != nil }),
            entries.allSatisfy({ $0.billable == true && $0.seconds > 0 })
        else { throw BillingError.invalid }
        id = UUID()
        date = Date()
        client = first.client
        workspace = first.workspace ?? ""
        self.currency = currency
        lines = try groups.keys.sorted().map { key in
            guard let project = projects.first(where: { $0.id == key }), project.client == first.client,
                project.workspace ?? "" == first.workspace ?? "", let rows = groups[key],
                project.rate > 0, project.rate <= 1_000_000_000
            else { throw BillingError.invalid }
            return Line(
                project: key, entries: rows.map(\.id).sorted(),
                milliseconds: rows.reduce(0) { $0 + Int64(($1.seconds * 1000).rounded()) },
                rate: Decimal(project.rate))
        }
        guard valid else { throw BillingError.invalid }
    }
}

public struct Timesheet: Sendable {
    public struct Day: Identifiable, Sendable {
        public let id: Date
        let end: Date
        public var seconds = 0.0
        public var billable = 0.0
    }
    public struct Balance: Sendable, Identifiable {
        public let id: String
        public let client: String
        public let budget: Double?
        public let rate: Double
        public var seconds = 0.0
        public var billable = 0.0
        public var cost: Decimal = 0
        public var value: Decimal { Timesheet.value(seconds: billable, rate: Decimal(rate)) }
        public var margin: Decimal { value - cost }
    }
    public let range: DateInterval?
    public let fullScope: Bool
    public let days: [Day]
    public let balances: [Balance]
    let fees: [String: FixedFee.Share]
    public let rows: [WorkEntry]
    public let expenses: [Expense]
    public let pending: [WorkEntry]
    public let teams: [String]
    public let tags: [String]
    public let partial: Bool
    public var seconds: Double { days.reduce(0) { $0 + $1.seconds } }
    public var billable: Double { days.reduce(0) { $0 + $1.billable } }
    public var value: Decimal { balances.reduce(0) { $0 + $1.value } }
    public var cost: Decimal { balances.reduce(0) { $0 + $1.cost } }

    static func value(seconds: Double, rate: Decimal) -> Decimal {
        var amount = Decimal((seconds * 1000).rounded()) * rate / 3_600_000
        var rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 2, .plain)
        return rounded
    }

    public init(
        entries: [WorkEntry], projects: [Project], book: BusinessBook, range: DateInterval?,
        workspace: String? = nil, client: String? = nil, project: String? = nil, team: String? = nil,
        tag: String? = nil, calendar: Calendar = .current
    ) {
        self.init(
            entries: entries, projects: projects, book: book, range: range,
            workspace: workspace, client: client, project: project, team: team, tag: tag,
            calendar: calendar, check: {})
    }

    init(
        entries: [WorkEntry], projects: [Project], book: BusinessBook, range: DateInterval?,
        workspace: String? = nil, client: String? = nil, project: String? = nil, team: String? = nil,
        tag: String? = nil, calendar: Calendar = .current,
        check: () throws -> Void
    ) rethrows {
        try check()
        self.range = range
        fullScope = workspace == nil && client == nil && project == nil && team == nil && tag == nil
        var totals = [String: Balance]()
        let known = Dictionary(projects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func includes(_ id: String) -> Bool {
            (project == nil || project == id) && (client == nil || client == (known[id]?.client ?? ""))
                && (workspace == nil || workspace == (known[id]?.workspace ?? ""))
        }
        func balance(_ id: String) -> Balance {
            Balance(id: id, client: known[id]?.client ?? "", budget: known[id]?.budget, rate: known[id]?.rate ?? 0)
        }
        var grouped = [Date: Day]()
        var clipped = [WorkEntry]()
        var ready = [WorkEntry]()
        var crossing = false
        let billed = book.billed
        var allTeams = [String: String]()
        var allTags = [String: String]()
        for (index, entry) in entries.enumerated() {
            if index.isMultiple(of: 128) { try check() }
            guard includes(entry.project), let row = entry.clipped(to: range) else { continue }
            if let name = row.team, !name.isEmpty { allTeams[name.lowercased()] = name }
            for label in row.labels { allTags[label.lowercased()] = label }
            guard row.matches(team: team, tag: tag) else { continue }
            clipped.append(row)
            totals[row.project, default: balance(row.project)].seconds += row.seconds
            if row.billable == true {
                totals[row.project, default: balance(row.project)].billable += row.seconds
                if !billed.contains(row.id) {
                    if entry == row { ready.append(entry) } else { crossing = true }
                }
            }
            var cursor = row.start
            while cursor < row.end, let day = calendar.dateInterval(of: .day, for: cursor), day.end > cursor {
                if cursor != row.start { try check() }
                let stop = min(day.end, row.end)
                let length = stop.timeIntervalSince(cursor)
                grouped[day.start, default: Day(id: day.start, end: day.end)].seconds += length
                if row.billable == true { grouped[day.start]?.billable += length }
                cursor = stop
            }
        }
        try check()
        teams = allTeams.values.sorted()
        tags = allTags.values.sorted()
        expenses =
            team != nil || tag != nil
            ? []
            : book.expenses.filter { expense in
                includes(expense.project)
                    && (range.map { expense.date >= $0.start && expense.date < $0.end } ?? true)
            }
        for expense in expenses {
            totals[expense.project, default: balance(expense.project)].cost += expense.amount
        }
        var shares = [String: FixedFee.Share]()
        if let fees = book.fixedFees, team == nil, tag == nil {
            var invoiced = [String: Decimal]()
            let contracts = Dictionary(fees.map { ($0.project, $0) }, uniquingKeysWith: { a, _ in a })
            for invoice in book.invoices {
                try check()
                for line in invoice.lines {
                    guard let item = known[line.project], invoice.client == item.client,
                        invoice.workspace == (item.workspace ?? ""),
                        invoice.currency == contracts[line.project]?.currency
                    else { continue }
                    invoiced[line.project, default: 0] += line.amount
                }
            }
            for fee in fees where includes(fee.project) {
                guard let item = known[fee.project] else { continue }
                let billed = invoiced[fee.project, default: 0]
                let value = fee.revenue(range, invoiced: billed, calendar: calendar)
                if value > 0 || totals[fee.project] != nil {
                    shares[item.id] = FixedFee.Share(
                        client: item.client, currency: fee.currency,
                        amount: value, raised: billed > fee.amount)
                }
            }
        }
        try check()
        fees = shares
        rows = clipped
        pending = ready
        partial = crossing
        balances = totals.values.sorted { $0.id < $1.id }
        days = grouped.values.sorted { $0.id < $1.id }
    }

    public enum Source: Sendable {
        case day(Day)
        case project(String)
    }

    public enum Billing: Sendable { case all, billable, nonbillable }

    public struct Breakdown: Sendable {
        public fileprivate(set) var entries: [WorkEntry] = []
        public fileprivate(set) var seconds = 0.0
    }

    /// Reuse the filtered, period-clipped rows and the original aggregation calendar's day boundaries.
    public func breakdown(_ source: Source, billing: Billing = .all) throws -> Breakdown {
        var result = Breakdown()
        for index in rows.indices.reversed() {
            let entry = rows[index]
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            if billing == .billable && entry.billable != true { continue }
            if billing == .nonbillable && entry.billable == true { continue }
            let row: WorkEntry
            switch source {
            case .project(let id):
                guard entry.project == id else { continue }
                row = entry
            case .day(let day):
                guard entry.start < day.end, entry.end > day.id,
                    let part = entry.clipped(to: DateInterval(start: day.id, end: day.end))
                else { continue }
                row = part
            }
            result.entries.append(row)
            result.seconds += row.seconds
        }
        try Task.checkCancellation()
        return result
    }

    public func csv(includeTitles: Bool, includeLabels: Bool = false) -> String {
        func cell(_ text: String) -> String {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = clean.first.map { "=+-@".contains($0) } == true ? "'" : ""
            return "\"" + prefix + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        var lines = ["project,task,start_utc,end_utc,seconds,billable,timed" + (includeLabels ? ",team,tags" : "")]
        for row in rows {
            var fields = [
                cell(row.project), cell(includeTitles ? row.title : ""), formatter.string(from: row.start),
                formatter.string(from: row.end), String((row.seconds * 1000).rounded() / 1000),
                String(row.billable == true), String(row.timed),
            ]
            if includeLabels { fields += [cell(row.team ?? ""), cell(row.tags ?? "")] }
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

/// Subtract already logged work and future time before the user chooses a Calendar suggestion.
public func availableWork(event: DateInterval, day: DateInterval, entries: [WorkEntry], until: Date)
    -> [DateInterval]
{
    var cursor = max(day.start, event.start)
    let stop = min(day.end, event.end, until)
    var gaps = [DateInterval]()
    for row in entries.sorted(by: { $0.start < $1.start }) where row.end > cursor && row.start < stop {
        if row.start > cursor { gaps.append(DateInterval(start: cursor, end: row.start)) }
        cursor = max(cursor, row.end)
    }
    if stop > cursor { gaps.append(DateInterval(start: cursor, end: stop)) }
    return gaps
}

/// Deliberately small interchange format. Files express a reviewer's decision, without identity verification.
public struct SheetReview: Codable, Equatable, Sendable {
    public enum Decision: String, Codable, Sendable { case pending, approved, changes }
    public struct Day: Equatable, Codable, Sendable {
        public let date: String
        public let milliseconds: Int64
        public let billable: Int64
    }
    public let version: Int
    public let title: String
    public let days: [Day]
    public var decision: Decision
    public init(_ sheet: Timesheet, title: String, zone: TimeZone = .current) throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd"
        version = 1
        decision = .pending
        self.title = title
        days = sheet.days.map {
            Day(
                date: formatter.string(from: $0.id), milliseconds: Int64(($0.seconds * 1000).rounded()),
                billable: Int64(($0.billable * 1000).rounded()))
        }
        try validate()
    }
    public static func read(_ data: Data) throws -> SheetReview {
        guard data.count <= 1_000_000 else { throw BillingError.invalid }
        let review = try JSONDecoder().decode(Self.self, from: data)
        try review.validate()
        return review
    }
    func validate() throws {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard version == 1, title.isWorkLabel,
            !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
            (1...3660).contains(days.count), zip(days, days.dropFirst()).allSatisfy({ $0.date < $1.date }),
            days.allSatisfy({ day in
                day.date.count == 10
                    && formatter.date(from: day.date).map { formatter.string(from: $0) == day.date } == true
                    && (1...172_800_000).contains(day.milliseconds)
                    && (0...day.milliseconds).contains(day.billable)
            })
        else { throw BillingError.invalid }
    }
    public func matches(_ other: SheetReview) -> Bool { days == other.days && title == other.title }
}

/// Statements use invoice snapshots. Later changes to project rates and clients
/// do not rewrite existing payments or move them between workspaces.
public struct ClientStatement: Sendable, Identifiable {
    public struct Key: Hashable, Sendable {
        public let client, workspace, currency: String
    }
    public let id: Key
    public let invoices: [Invoice]
    public var billed: Decimal { invoices.reduce(0) { $0 + $1.total } }
    public var received: Decimal { invoices.reduce(0) { $0 + $1.received } }
    public var outstanding: Decimal { billed - received }
    public static func groups(_ invoices: [Invoice]) -> [Self] {
        let grouped = Dictionary(grouping: invoices) {
            Key(client: $0.client, workspace: $0.workspace, currency: $0.currency)
        }
        return grouped.map { pair in
            Self(
                id: pair.key,
                invoices: pair.value.sorted {
                    $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date
                })
        }.sorted {
            if $0.id.client != $1.id.client { return $0.id.client < $1.id.client }
            if $0.id.workspace != $1.id.workspace { return $0.id.workspace < $1.id.workspace }
            return $0.id.currency < $1.id.currency
        }
    }
}

/// An in-memory, one-day comparison. Only an explicit save creates work time.
public struct CalendarReview: Sendable {
    public let upcoming: [WorkEntry]
    public let drafts: [WorkEntry]

    public init(events: [WorkEntry], day: DateInterval, saved: [WorkEntry], running: Date?, now: Date = .now) {
        var future = [WorkEntry]()
        var missing = [WorkEntry]()
        let cutoff = min(now, running ?? now)
        for event in events.sorted(by: { $0.start < $1.start }) {
            guard event.start < day.end, event.end > day.start, event.end > event.start else { continue }
            if event.end > now { future.append(event) }
            let span = DateInterval(start: event.start, end: event.end)
            for gap in availableWork(event: span, day: day, entries: saved, until: cutoff)
            where gap.duration >= 0.001 {
                missing.append(
                    WorkEntry(title: event.title, project: event.project, start: gap.start, end: gap.end))
            }
        }
        upcoming = future
        drafts = missing
    }
}
