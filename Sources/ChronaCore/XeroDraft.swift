import Foundation

/// One create-only customer invoice draft. No email, payment, approval or invoice update.
public struct XeroDraft: Sendable {
    public enum Failure: Error { case invalid, contact, duplicate, uncertain }
    public let invoice: Invoice
    public let tenant: UUID
    public let contact: UUID
    public let issued: String
    public let due: String

    public init(invoice: Invoice, tenant: String, contact: String, terms: Int, zone: TimeZone = .current) throws {
        guard invoice.valid, invoice.received == 0, !invoice.paid, Invoice.accepts(invoice.total),
            invoice.currency.utf8.count == 3, invoice.currency.utf8.allSatisfy({ (65...90).contains($0) }),
            let tenant = UUID(uuidString: tenant), let contact = UUID(uuidString: contact), tenant != contact,
            (0...365).contains(terms)
        else { throw Failure.invalid }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let deadline = calendar.date(byAdding: .day, value: terms, to: invoice.date) else {
            throw Failure.invalid
        }
        self.invoice = invoice
        self.tenant = tenant
        self.contact = contact
        issued = StaffMember.dayKey(invoice.date, calendar: calendar)
        due = StaffMember.dayKey(deadline, calendar: calendar)
    }

    var payload: Data {
        get throws {
            let line: [String: Any] = [
                "Description": "Chrona " + invoice.accountingNumber, "Quantity": 1,
                "UnitAmount": NSDecimalNumber(decimal: invoice.total),
            ]
            let record: [String: Any] = [
                "Type": "ACCREC", "Status": "DRAFT", "Contact": ["ContactID": contact.uuidString],
                "InvoiceNumber": invoice.accountingNumber, "Date": issued, "DueDate": due,
                "LineAmountTypes": "Inclusive", "CurrencyCode": invoice.currency, "LineItems": [line],
            ]
            return try JSONSerialization.data(withJSONObject: ["Invoices": [record]], options: .sortedKeys)
        }
    }

    private struct Customer: Decodable {
        let ContactID: UUID
        let ContactStatus: String?
        let Name: String?
    }
    private struct Contacts: Decodable { let Contacts: [Customer] }
    private struct Result: Decodable {
        struct Row: Decodable {
            let InvoiceID: UUID
            let InvoiceNumber: String
            let Contact: Customer
            let Status: String
            let `Type`: String
            let CurrencyCode: String
            let Total: Decimal
            let HasErrors: Bool?
        }
        let Invoices: [Row]
    }

    public func create(in store: Store, token: String) async throws -> UUID {
        try await create(in: store, token: token) { request in try await PlanConnection.readOnce(request) }
    }

    func create(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws -> UUID {
        try Task.checkCancellation()
        let check = try InvoiceComparison(format: .xero, invoices: [invoice])
        let lookup = try check.request(account: tenant.uuidString, token: token)
        var customer = lookup
        customer.url = URL(string: "https://api.xero.com/api.xro/2.0/Contacts/" + contact.uuidString)
        var draft = lookup
        draft.url = URL(string: "https://api.xero.com/api.xro/2.0/Invoices")
        draft.httpMethod = "PUT"
        draft.setValue("application/json", forHTTPHeaderField: "Content-Type")
        draft.setValue("chrona-" + invoice.accountingNumber, forHTTPHeaderField: "Idempotency-Key")
        draft.httpBody = try payload

        try store.validateDraft(invoice, writing: false)
        let contacts = try JSONDecoder().decode(Contacts.self, from: try await send(customer)).Contacts
        guard contacts.count == 1, let match = contacts.first, match.ContactID == contact,
            match.ContactStatus == "ACTIVE", match.Name == invoice.client
        else { throw Failure.contact }
        try Task.checkCancellation()
        let result = try check.compare(await send(lookup))
        guard result.count == 1, result.first?.status == .missing else { throw Failure.duplicate }
        try Task.checkCancellation()
        try store.validateDraft(invoice, writing: true)
        try Task.checkCancellation()
        // Once submitted, even a network error may mean the provider created a draft.
        do {
            let response = try JSONDecoder().decode(Result.self, from: try await send(draft))
            guard response.Invoices.count == 1, let row = response.Invoices.first, row.HasErrors != true,
                row.InvoiceNumber == invoice.accountingNumber, row.Contact.ContactID == contact,
                row.Status == "DRAFT", row.Type == "ACCREC", row.CurrencyCode == invoice.currency,
                row.Total == invoice.total
            else { throw Failure.uncertain }
            return row.InvoiceID
        } catch { throw Failure.uncertain }
    }
}

extension Store {
    fileprivate func validateDraft(_ invoice: Invoice, writing: Bool) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let book = try Self.value(db, "business", BusinessBook())
            let matches = book.invoices.filter { $0.accountingNumber == invoice.accountingNumber }
            guard matches == [invoice] else { throw BillingError.stale }
            try Self.recordAccess(
                db, client: "Xero", operation: writing ? "accounting.draft" : "accounting.check",
                permissions: writing ? ["invoices.draft"] : ["contacts.read", "invoices.read"], now: Date())
        }
    }
}
