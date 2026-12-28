import Foundation

extension Invoice {
    public var accountingNumber: String {
        "CH-" + id.uuidString.replacingOccurrences(of: "-", with: "").prefix(16)
    }
}

/// A read-only comparison with the exact numbers exported by AccountingBatch.
/// A remote balance can reflect credits, discounts or refunds. It never creates a payment.
public struct InvoiceComparison: Sendable {
    public enum Status: Equatable, Sendable {
        case equal, different, missing, ambiguous, client, currency, total, unsupported
    }
    public struct Item: Identifiable, Equatable, Sendable {
        public let invoice: Invoice
        public let status: Status
        public let balance: Decimal?
        public var id: UUID { invoice.id }
    }

    public let format: AccountingBatch.Format
    public let invoices: [Invoice]
    public init(format: AccountingBatch.Format, invoices: [Invoice]) throws {
        guard (1...20).contains(invoices.count), let first = invoices.first,
            Set(invoices.map(\.accountingNumber)).count == invoices.count,
            invoices.allSatisfy({
                $0.valid && $0.currency == first.currency && $0.client == first.client
                    && $0.workspace == first.workspace
            })
        else { throw BillingError.invalid }
        self.format = format
        self.invoices = invoices
    }

    func request(account: String, token: String) throws -> URLRequest {
        guard !token.isEmpty, token.utf8.count <= 8192, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw PlanConnection.Issue.invalid
        }
        let codes = invoices.map(\.accountingNumber)
        var components = URLComponents()
        components.scheme = "https"
        switch format {
        case .xero:
            guard account.utf8.count == 36, UUID(uuidString: account) != nil else {
                throw PlanConnection.Issue.invalid
            }
            components.host = "api.xero.com"
            components.path = "/api.xro/2.0/Invoices"
            components.queryItems = [URLQueryItem(name: "InvoiceNumbers", value: codes.joined(separator: ","))]
        case .quickBooks:
            guard (1...32).contains(account.utf8.count), account.utf8.allSatisfy({ (48...57).contains($0) })
            else { throw PlanConnection.Issue.invalid }
            components.host = "quickbooks.api.intuit.com"
            components.path = "/v3/company/\(account)/query"
            let numbers = codes.map { "'\($0)'" }.joined(separator: ",")
            components.queryItems = [
                URLQueryItem(
                    name: "query", value: "SELECT * FROM Invoice WHERE DocNumber IN (\(numbers)) MAXRESULTS 101")
            ]
        }
        guard let url = components.url else { throw PlanConnection.Issue.invalid }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if format == .xero { request.setValue(account, forHTTPHeaderField: "xero-tenant-id") }
        return request
    }

    public func read(account: String, token: String) async throws -> [Item] {
        let request = try request(account: account, token: token)
        return try compare(await PlanConnection.readOnce(request))
    }

    private struct Entry {
        let code: String
        let client: String?
        let currency: String?
        let total: Decimal
        let due: Decimal
        let supported: Bool
    }
    private struct Xero: Decodable {
        struct Customer: Decodable { let Name: String? }
        struct Bill: Decodable {
            let InvoiceNumber, `Type`, Status: String
            let Contact: Customer?
            let CurrencyCode: String?
            let Total, AmountDue: Decimal
        }
        let Invoices: [Bill]
    }
    private struct QuickBooks: Decodable {
        struct Customer: Decodable { let name: String? }
        struct Currency: Decodable { let value: String? }
        struct Bill: Decodable {
            let DocNumber: String
            let CustomerRef: Customer?
            let CurrencyRef: Currency?
            let TotalAmt, Balance: Decimal
        }
        struct Response: Decodable {
            let Invoice: [Bill]?
            let maxResults: Int?
        }
        let QueryResponse: Response
    }

    public func compare(file: URL) throws -> [Item] {
        try Task.checkCancellation()
        return try compare(PlanImport.readJSON(file))
    }

    public func compare(_ data: Data) throws -> [Item] {
        guard data.count <= PlanImport.limit else { throw PlanImport.Issue.large }
        let incoming: [Entry]
        switch format {
        case .xero:
            let result = try JSONDecoder().decode(Xero.self, from: data)
            incoming = result.Invoices.map { row in
                Entry(
                    code: row.InvoiceNumber, client: row.Contact?.Name, currency: row.CurrencyCode,
                    total: row.Total, due: row.AmountDue,
                    supported: row.Type == "ACCREC"
                        && (row.Status == "AUTHORISED" || (row.Status == "PAID" && row.AmountDue == 0)))
            }
        case .quickBooks:
            let result = try JSONDecoder().decode(QuickBooks.self, from: data).QueryResponse
            let rows = result.Invoice ?? []
            guard result.maxResults == nil || result.maxResults == rows.count else {
                throw PlanConnection.Issue.response
            }
            incoming = rows.map { row in
                Entry(
                    code: row.DocNumber, client: row.CustomerRef?.name, currency: row.CurrencyRef?.value,
                    total: row.TotalAmt, due: row.Balance, supported: true)
            }
        }
        let scope = Set(invoices.map(\.accountingNumber))
        guard incoming.count <= 100, incoming.allSatisfy({ scope.contains($0.code) }) else {
            throw PlanConnection.Issue.response
        }
        let groups = Dictionary(grouping: incoming, by: \.code)
        return invoices.map { invoice -> Item in
            func issue(_ value: Status) -> Item { Item(invoice: invoice, status: value, balance: nil) }
            guard let matches = groups[invoice.accountingNumber], let row = matches.first else {
                return issue(.missing)
            }
            guard matches.count == 1 else { return issue(.ambiguous) }
            guard row.supported else { return issue(.unsupported) }
            guard row.client == invoice.client else { return issue(.client) }
            guard row.currency == invoice.currency else { return issue(.currency) }
            guard row.total == invoice.total else { return issue(.total) }
            guard row.due <= row.total, row.due == 0 || Invoice.accepts(row.due) else {
                return issue(.unsupported)
            }
            return Item(
                invoice: invoice, status: row.due == invoice.outstanding ? .equal : .different, balance: row.due)
        }
    }
}

extension Store {
    public func validateComparison(_ comparison: InvoiceComparison, requesting: Bool) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let book = try Self.value(db, "business", BusinessBook())
            let codes = Set(comparison.invoices.map(\.accountingNumber))
            let matches = book.invoices.filter { codes.contains($0.accountingNumber) }
            guard matches.count == comparison.invoices.count, comparison.invoices.allSatisfy(matches.contains)
            else { throw BillingError.stale }
            if requesting {
                try Self.recordAccess(
                    db, client: comparison.format.rawValue, operation: "accounting.request",
                    permissions: ["invoices.read"], now: Date())
            }
        }
    }
}
