import Foundation

/// One row per invoice. No customer address, project, task or tax assumptions.
public struct AccountingBatch: Sendable {
    public enum Format: String, CaseIterable, Sendable {
        case quickBooks = "QuickBooks Online"
        case xero = "Xero"
    }
    public enum Failure: Error { case template, unsafeName, count, terms }
    public let invoices: [Invoice]
    public let csv: String
    public let total: Decimal
    public let header: [String]

    public static func columns(_ data: Data) throws -> [String] {
        guard let source = String(data: data.prefix(8192), encoding: .utf8),
            let first = source.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).first
        else { throw Failure.template }
        let row = first.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
        let labels = row.components(separatedBy: ",").map { text in
            text.hasPrefix("\"") && text.hasSuffix("\"") ? String(text.dropFirst().dropLast()) : text
        }
        guard (8...80).contains(labels.count),
            labels.allSatisfy({
                $0.range(of: "^\\*?[a-zA-Z][a-zA-Z0-9]{0,63}$", options: .regularExpression) != nil
            })
        else { throw Failure.template }
        let names = Set(labels.map(normalize))
        let required: Set<String> = [
            "contactname", "invoicenumber", "invoicedate", "duedate", "description", "quantity", "unitamount",
            "currency",
        ]
        guard names.count == labels.count, required.isSubset(of: names) else { throw Failure.template }
        return labels
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "*", with: "").lowercased()
    }
    private static func safe(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed == text && trimmed.rangeOfCharacter(from: .controlCharacters) == nil
            && trimmed.first.map { !"=+-@＝＋－＠".contains($0) } == true
    }
    public init(
        statement: ClientStatement, selection: Set<UUID>, format: Format,
        template: Data? = nil, dueDays: Int, monthFirst: Bool, zone: TimeZone = .current
    ) throws {
        let chosen = statement.invoices.filter { selection.contains($0.id) }
        guard selection.count == chosen.count, (1...100).contains(chosen.count) else { throw Failure.count }
        guard (0...365).contains(dueDays) else { throw Failure.terms }
        guard Self.safe(statement.id.client),
            statement.id.currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil
        else { throw Failure.unsafeName }
        let labels: [String]
        switch format {
        case .quickBooks: labels = ["Invoice number", "Customer", "Invoice date", "Due date", "Item amount"]
        case .xero: labels = try Self.columns(template ?? Data())
        }
        var lines = [labels.joined(separator: ",")]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        formatter.calendar = cal
        formatter.timeZone = zone
        formatter.dateFormat = monthFirst ? "MM/dd/yyyy" : "dd/MM/yyyy"
        for item in chosen {
            guard
                item.valid && item.client == statement.id.client && item.workspace == statement.id.workspace
                    && item.currency == statement.id.currency,
                let due = cal.date(byAdding: .day, value: dueDays, to: item.date)
            else { throw BillingError.invalid }
            let number = "CH-" + item.id.uuidString.replacingOccurrences(of: "-", with: "").prefix(16)
            let date = formatter.string(from: item.date)
            let deadline = formatter.string(from: due)
            let amount = NSDecimalNumber(decimal: item.total).stringValue
            let fields: [String]
            switch format {
            case .quickBooks: fields = [number, item.client, date, deadline, amount]
            case .xero:
                let mapping = [
                    "contactname": item.client, "invoicenumber": number, "invoicedate": date,
                    "duedate": deadline, "description": "Chrona " + number, "quantity": "1",
                    "unitamount": amount, "currency": item.currency,
                ]
                fields = labels.map { mapping[Self.normalize($0)] ?? "" }
            }
            let line = fields.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(
                separator: ",")
            lines.append(line)
        }
        self.invoices = chosen
        total = chosen.reduce(Decimal.zero) { $0 + $1.total }
        header = labels
        csv = lines.joined(separator: "\r\n") + "\r\n"
    }
}
