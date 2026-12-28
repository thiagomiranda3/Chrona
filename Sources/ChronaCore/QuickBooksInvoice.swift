import Foundation

/// One US service invoice. No payment, delivery request or customer creation.
public struct QuickBooksInvoice: Sendable, Equatable {
    public enum Environment: Sendable {
        case sandbox, production
        public var host: String {
            self == .sandbox ? "sandbox-quickbooks.api.intuit.com" : "quickbooks.api.intuit.com"
        }
    }
    public enum Failure: Error { case invalid, settings, destination, duplicate, uncertain }
    public struct Review: Sendable, Equatable {
        public let company: String
        public let service: String
        fileprivate let document: QuickBooksInvoice
    }
    public let invoice: Invoice
    public let environment: Environment
    public let account, customer, item, issued, due: String

    public init(
        _ invoice: Invoice, environment: Environment, account: String, customer: String,
        item: String, terms: Int, zone: TimeZone = .current
    ) throws {
        guard invoice.valid, !invoice.paid, invoice.received == 0, invoice.currency == "USD",
            Invoice.accepts(invoice.total), (0...365).contains(terms),
            [account, customer, item].allSatisfy(Self.validID)
        else { throw Failure.invalid }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let deadline = calendar.date(byAdding: .day, value: terms, to: invoice.date) else {
            throw Failure.invalid
        }
        self.invoice = invoice
        self.environment = environment
        self.account = account
        self.customer = customer
        self.item = item
        issued = StaffMember.dayKey(invoice.date, calendar: calendar)
        due = StaffMember.dayKey(deadline, calendar: calendar)
    }

    private static func validID(_ value: String) -> Bool {
        (1...32).contains(value.utf8.count) && value.first != "0"
            && value.utf8.allSatisfy { (48...57).contains($0) }
    }

    private struct Ref: Decodable { let value: String }
    private struct Company: Decodable {
        struct Info: Decodable { let CompanyName, Country: String }
        let CompanyInfo: Info
    }
    private struct Settings: Decodable {
        struct Details: Decodable {
            struct Taxes: Decodable { let UsingSalesTax: Bool }
            struct Sales: Decodable { let CustomTxnNumbers: Bool }
            struct Currency: Decodable { let HomeCurrency: Ref }
            let TaxPrefs: Taxes
            let SalesFormsPrefs: Sales
            let CurrencyPrefs: Currency
        }
        let Preferences: Details
    }
    private struct CustomerResult: Decodable {
        struct Client: Decodable {
            let Id, DisplayName: String
            let Active: Bool
            let CurrencyRef: Ref?
        }
        let Customer: Client
    }
    private struct ItemResult: Decodable {
        struct Product: Decodable {
            let Id, Name, `Type`: String
            let Active: Bool
            let Taxable: Bool?
        }
        let Item: Product
    }
    private struct Result: Decodable {
        struct Bill: Decodable {
            let Id, DocNumber, TxnDate, DueDate: String
            let CustomerRef, CurrencyRef: Ref
            struct Row: Decodable {
                struct Detail: Decodable { let ItemRef: Ref }
                let DetailType: String
                let Amount: Decimal?
                let SalesItemLineDetail: Detail?
            }
            let Line: [Row]
            let TotalAmt, Balance: Decimal
        }
        let Invoice: Bill
    }

    private func validated(_ data: Data) throws -> Data {
        guard data.count <= PlanImport.limit,
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            object["Fault"] == nil && object["fault"] == nil
        else { throw Failure.invalid }
        return data
    }

    private var base: String { "https://\(environment.host)/v3/company/\(account)" }

    private func lookup(token: String) throws -> URLRequest {
        let check = try InvoiceComparison(format: .quickBooks, invoices: [invoice])
        var request = try check.request(account: account, token: token)
        guard let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Failure.invalid
        }
        parts.host = environment.host
        guard let destination = parts.url else { throw Failure.invalid }
        request.url = destination
        return request
    }

    public func review(in store: Store, token: String) async throws -> Review {
        try await review(in: store, token: token) { try await PlanConnection.readOnce($0) }
    }

    func review(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws -> Review {
        try Task.checkCancellation()
        let duplicateCheck = try lookup(token: token)
        try store.validateBooks(self, writing: false)
        func read<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
            try Task.checkCancellation()
            var request = duplicateCheck
            guard let url = URL(string: base + "/" + path) else { throw Failure.invalid }
            request.url = url
            return try JSONDecoder().decode(type, from: try validated(await send(request)))
        }
        let company = try await read("companyinfo/" + account, as: Company.self).CompanyInfo
        guard company.Country == "US", company.CompanyName.isWorkLabel,
            company.CompanyName.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.settings }
        let preferences = try await read("preferences", as: Settings.self).Preferences
        guard preferences.CurrencyPrefs.HomeCurrency.value == "USD",
            !preferences.TaxPrefs.UsingSalesTax, preferences.SalesFormsPrefs.CustomTxnNumbers
        else { throw Failure.settings }
        let client = try await read("customer/" + customer, as: CustomerResult.self).Customer
        guard client.Active, client.Id == customer, client.DisplayName == invoice.client,
            client.CurrencyRef == nil || client.CurrencyRef?.value == "USD"
        else { throw Failure.destination }
        let service = try await read("item/" + item, as: ItemResult.self).Item
        guard service.Active, service.Id == item, service.Type == "Service", service.Taxable != true,
            service.Name.isWorkLabel, service.Name.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.destination }
        try Task.checkCancellation()
        let comparison = try InvoiceComparison(format: .quickBooks, invoices: [invoice])
        let result = try comparison.compare(validated(await send(duplicateCheck)))
        guard result.count == 1 && result[0].status == .missing else { throw Failure.duplicate }
        try Task.checkCancellation()
        return Review(company: company.CompanyName, service: service.Name, document: self)
    }

    private func submission(token: String) throws -> URLRequest {
        var request = try lookup(token: token)
        let requestID = "chrona-" + invoice.id.uuidString.lowercased()
        guard let url = URL(string: base + "/invoice?requestid=" + requestID) else { throw Failure.invalid }
        request.url = url
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let amount = NSDecimalNumber(decimal: invoice.total)
        let detail: [String: Any] = ["ItemRef": ["value": item], "Qty": 1, "UnitPrice": amount]
        let line: [String: Any] = [
            "Amount": amount, "DetailType": "SalesItemLineDetail", "SalesItemLineDetail": detail,
        ]
        let fields: [String: Any] = [
            "DocNumber": invoice.accountingNumber, "TxnDate": issued, "DueDate": due,
            "CustomerRef": ["value": customer], "CurrencyRef": ["value": "USD"], "Line": [line],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
        return request
    }

    public func create(in store: Store, token: String, confirmed: Review) async throws -> String {
        try await create(in: store, token: token, confirmed: confirmed) { try await PlanConnection.readOnce($0) }
    }

    func create(in store: Store, token: String, confirmed: Review, send: (URLRequest) async throws -> Data)
        async throws -> String
    {
        guard self == confirmed.document else { throw Failure.destination }
        guard try await review(in: store, token: token, send: send) == confirmed else { throw Failure.destination }
        let post = try submission(token: token)
        try Task.checkCancellation()
        try store.validateBooks(self, writing: true)
        try Task.checkCancellation()
        do {
            let bill = try JSONDecoder().decode(Result.self, from: try validated(await send(post))).Invoice
            let items = bill.Line.filter { $0.DetailType != "SubTotalLineDetail" }
            guard Self.validID(bill.Id), bill.DocNumber == invoice.accountingNumber,
                bill.TxnDate == issued, bill.DueDate == due, bill.CustomerRef.value == customer,
                bill.CurrencyRef.value == invoice.currency, bill.TotalAmt == invoice.total,
                bill.Balance == invoice.total, items.count == 1,
                items.first?.DetailType == "SalesItemLineDetail", items.first?.Amount == invoice.total,
                items.first?.SalesItemLineDetail?.ItemRef.value == item
            else { throw Failure.uncertain }
            return bill.Id
        } catch { throw Failure.uncertain }
    }
}

extension Store {
    fileprivate func validateBooks(_ draft: QuickBooksInvoice, writing: Bool) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let book = try Self.value(db, "business", BusinessBook())
            let matches = book.invoices.filter { $0.accountingNumber == draft.invoice.accountingNumber }
            guard matches == [draft.invoice] else { throw BillingError.stale }
            try Self.recordAccess(
                db, client: draft.environment == .sandbox ? "QuickBooks Sandbox" : "QuickBooks",
                operation: writing ? "invoice.create" : "invoice.check",
                permissions: writing
                    ? ["invoices.create"] : ["settings.read", "customers.read", "items.read", "invoices.read"],
                now: Date())
        }
    }
}
