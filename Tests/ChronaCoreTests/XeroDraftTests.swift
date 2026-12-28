import Foundation
import Testing

@testable import ChronaCore

private struct SyntheticXero {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store: Store
    let draft: XeroDraft
    let result = UUID()
    init() throws {
        let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
        let project = Project("Private project", client: "Studio", rate: 49.50, workspace: "Private workspace")
        let row = WorkEntry(
            title: "Private work", project: project.id, start: Date(timeIntervalSince1970: 1_700_000_000),
            end: Date(timeIntervalSince1970: 1_700_003_600), billable: true)
        try db.set("projects", [project])
        try db.saveWork(row)
        let invoice = try Invoice(entries: [row], projects: [project], currency: "USD")
        var book = BusinessBook()
        try book.issue(invoice)
        try db.saveBusiness(book, replacing: BusinessBook())
        store = db
        draft = try XeroDraft(invoice: invoice, tenant: UUID().uuidString, contact: UUID().uuidString, terms: 30)
    }
    func customer(_ name: String = "Studio") -> Data {
        Data(
            """
            {"Contacts":[{"Name":"\(name)","ContactID":"\(draft.contact)","ContactStatus":"ACTIVE"}]}
            """.utf8)
    }
    var empty: Data { Data(#"{"Invoices":[]}"#.utf8) }
    func answer(_ status: String = "DRAFT") -> Data {
        Data(
            """
            {"Invoices":[{"InvoiceID":"\(result)","InvoiceNumber":"\(draft.invoice.accountingNumber)",
            "Contact":{"ContactID":"\(draft.contact)","Name":"Studio"},"Status":"\(status)",
            "Type":"ACCREC","CurrencyCode":"USD","Total":49.5,"AmountDue":49.5}]}
            """.utf8)
    }
}

@Test func xeroDraftChecksContactAndNumberBeforeCreatingOneUnsentDraft() async throws {
    let api = try SyntheticXero()
    defer { try? FileManager.default.removeItem(at: api.dir) }
    var calls = [URLRequest]()
    let book = try api.store.business()
    let id = try await api.draft.create(in: api.store, token: "fixture") { request in
        calls.append(request)
        #expect(request.url?.host == "api.xero.com" && request.url?.scheme == "https")
        #expect(request.value(forHTTPHeaderField: "xero-tenant-id") == api.draft.tenant.uuidString)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        switch calls.count {
        case 1:
            #expect(request.url?.path.hasSuffix("/Contacts/" + api.draft.contact.uuidString) == true)
            return api.customer()
        case 2:
            #expect(request.url?.query == "InvoiceNumbers=" + api.draft.invoice.accountingNumber)
            return api.empty
        default:
            #expect(request.url?.query == nil && request.url?.path == "/api.xro/2.0/Invoices")
            #expect(request.value(forHTTPHeaderField: "Idempotency-Key") != nil)
            let payload = try #require(request.httpBody)
            let string = String(decoding: payload, as: UTF8.self)
            #expect(!string.contains("Private") && !string.contains("Studio") && !string.contains("fixture"))
            let data = try #require(JSONSerialization.jsonObject(with: payload) as? [String: [[String: Any]]])
            let rows = try #require(data["Invoices"])
            #expect(rows.count == 1 && rows.first?["Status"] as? String == "DRAFT")
            let lines = try #require(rows.first?["LineItems"] as? [[String: Any]])
            #expect(lines.count == 1 && lines.first?["UnitAmount"] as? Double == 49.5)
            return api.answer()
        }
    }
    #expect(id == api.result && calls.map(\.httpMethod) == ["GET", "GET", "PUT"])
    #expect(try api.store.business() == book)
    let log = try api.store.accesses()
    #expect(log.map(\.operation) == ["accounting.draft", "accounting.check"])
    #expect(
        try !String(decoding: JSONEncoder().encode(log), as: UTF8.self).contains(
            api.draft.invoice.accountingNumber))
}

@Test func xeroBlocksPersonalModeMismatchedContactsDuplicateNumbersAndChangedPayments() async throws {
    let api = try SyntheticXero()
    defer { try? FileManager.default.removeItem(at: api.dir) }
    let home = try Store(url: api.dir.appending(path: "home.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await api.draft.create(in: home, token: "fixture") { _ in
            Issue.record("Unexpected read")
            return api.empty
        }
    }
    await #expect(throws: XeroDraft.Failure.contact) {
        try await api.draft.create(in: api.store, token: "fixture") { request in
            #expect(request.httpMethod == "GET")
            return api.customer("Someone else")
        }
    }
    await #expect(throws: XeroDraft.Failure.duplicate) {
        try await api.draft.create(in: api.store, token: "fixture") { request in
            #expect(request.httpMethod == "GET")
            return request.url?.query == nil ? api.customer() : api.answer()
        }
    }
    await #expect(throws: BillingError.stale) {
        try await api.draft.create(in: api.store, token: "fixture") { request in
            #expect(request.httpMethod == "GET")
            if request.url?.query == nil { return api.customer() }
            let old = try api.store.business()
            var updated = old
            try updated.recordPayment(api.draft.invoice.id, amount: 5)
            try api.store.saveBusiness(updated, replacing: old)
            return api.empty
        }
    }
    #expect(throws: XeroDraft.Failure.invalid) {
        try XeroDraft(
            invoice: api.store.business().invoices[0], tenant: UUID().uuidString, contact: UUID().uuidString,
            terms: 10)
    }
}

@Test func xeroDoesNotRetryIfTheDraftCannotBeConfirmed() async throws {
    let api = try SyntheticXero()
    defer { try? FileManager.default.removeItem(at: api.dir) }
    var writes = 0
    await #expect(throws: XeroDraft.Failure.uncertain) {
        try await api.draft.create(in: api.store, token: "fixture") { request in
            if request.httpMethod == "PUT" {
                writes += 1
                return api.answer("AUTHORISED")
            }
            return request.url?.query == nil ? api.customer() : api.empty
        }
    }
    #expect(writes == 1)
}
