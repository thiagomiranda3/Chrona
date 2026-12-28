import Foundation

/// Optional revenue assumption for profit reports only. Day keys are civil Gregorian dates.
public struct FixedFee: Codable, Sendable, Equatable, Identifiable {
    public let project, currency, first, last: String
    public let amount: Decimal
    public var id: String { project }

    public init(
        project: String, currency: String, amount: Decimal, start: Date, end: Date,
        calendar: Calendar = .current
    ) {
        self.project = project
        self.currency = currency
        self.amount = amount
        first = StaffMember.dayKey(start, calendar: calendar)
        last = StaffMember.dayKey(end, calendar: calendar)
    }

    static func date(_ key: String, calendar: Calendar) -> Date? {
        guard key.utf8.count == 10 else { return nil }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        guard let date = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
            StaffMember.dayKey(date, calendar: cal) == key
        else { return nil }
        return date
    }

    public var start: Date? { Self.date(first, calendar: .current) }
    public var end: Date? { Self.date(last, calendar: .current) }
    private static var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }
    var valid: Bool {
        !project.isEmpty && currency.utf8.count == 3 && currency.utf8.allSatisfy { (65...90).contains($0) }
            && Invoice.accepts(amount) && amount <= 1_000_000_000_000 && first <= last
            && Self.date(first, calendar: Self.utc) != nil && Self.date(last, calendar: Self.utc) != nil
    }

    static func rounded(_ value: Decimal) -> Decimal {
        var raw = value
        var result = Decimal()
        NSDecimalRound(&result, &raw, 2, .plain)
        return result
    }

    func revenue(_ range: DateInterval?, invoiced: Decimal, calendar: Calendar) -> Decimal {
        let total = max(amount, invoiced)
        guard let range else { return total }
        let utc = Self.utc
        guard range.duration > 0, let a = Self.date(first, calendar: utc), let b = Self.date(last, calendar: utc),
            let days = utc.dateComponents([.day], from: a, to: b).day
        else { return 0 }
        func cumulative(_ date: Date, inclusive: Bool) -> Decimal {
            let key = StaffMember.dayKey(date, calendar: calendar)
            if key < first { return 0 }
            if key > last { return total }
            guard let point = Self.date(key, calendar: utc),
                let offset = utc.dateComponents([.day], from: a, to: point).day
            else { return 0 }
            return Self.rounded(total * Decimal(offset + (inclusive ? 1 : 0)) / Decimal(days + 1))
        }
        return cumulative(range.displayEnd, inclusive: true) - cumulative(range.start, inclusive: false)
    }

    struct Share: Sendable {
        let client, currency: String
        let amount: Decimal
        let raised: Bool
    }
}

extension BusinessBook {
    public mutating func setFee(_ fee: FixedFee) throws {
        guard fee.valid else { throw BillingError.invalid }
        clearFee(fee.project)
        fixedFees = (fixedFees ?? []) + [fee]
    }
    public mutating func clearFee(_ project: String) {
        fixedFees?.removeAll { $0.project == project }
        if fixedFees?.isEmpty == true { fixedFees = nil }
    }

    var feesValid: Bool {
        guard let fixedFees else { return true }
        return Set(fixedFees.map(\.project)).count == fixedFees.count && fixedFees.allSatisfy(\.valid)
    }
}
