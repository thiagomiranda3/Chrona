import Foundation
import Testing

@testable import ChronaCore

private struct BooksFixture {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let db: Store
    let draft: QuickBooksInvoice
    init() throws {
        let store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
        let project = Project("Private", client: "Studio", rate: 49.50)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        try store.set("projects", [project])
        let row = try store.saveWork(
            WorkEntry(
                title: "Secret", project: project.id, start: start, end: start.addingTimeInterval(3600),
                billable: true))
        let invoice = try Invoice(entries: [row], projects: [project], currency: "USD")
        var book = BusinessBook()
        try book.issue(invoice)
        try store.saveBusiness(book, replacing: BusinessBook())
        db = store
        draft = try QuickBooksInvoice(
            invoice, environment: .sandbox, account: "100", customer: "2", item: "3", terms: 30)
    }
    func finish() { try? FileManager.default.removeItem(at: dir) }

    func response(_ request: URLRequest) throws -> Data {
        let url = try #require(request.url)
        #expect(url.host == "sandbox-quickbooks.api.intuit.com")
        #expect(url.scheme == "https")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer example")
        if request.httpMethod == "POST" {
            let body = try #require(request.httpBody)
            let text = String(decoding: body, as: UTF8.self)
            #expect(!text.contains("Studio") && !text.contains("Private") && !text.contains("Secret"))
            #expect(url.path == "/v3/company/100/invoice")
            #expect(url.query == "requestid=chrona-" + draft.invoice.id.uuidString.lowercased())
            let fields = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(Set(fields.keys) == ["DocNumber", "TxnDate", "DueDate", "CustomerRef", "CurrencyRef", "Line"])
            let line = try #require((fields["Line"] as? [[String: Any]])?.first)
            #expect(line["Amount"] as? Double == 49.5)
            let details = try #require(line["SalesItemLineDetail"] as? [String: Any])
            #expect((details["ItemRef"] as? [String: String])?["value"] == "3")
            var result = fields
            result["Id"] = "123"
            result["TotalAmt"] = 49.50
            result["Balance"] = 49.50
            return try JSONSerialization.data(withJSONObject: ["Invoice": result])
        }
        #expect(request.httpMethod == "GET")
        let text: String
        switch url.path {
        case "/v3/company/100/companyinfo/100":
            text = #"{"CompanyInfo":{"CompanyName":"Demo","Country":"US"}}"#
        case "/v3/company/100/preferences":
            text =
                #"{"Preferences":{"CurrencyPrefs":{"HomeCurrency":{"value":"USD"}},"SalesFormsPrefs":{"CustomTxnNumbers":true},"TaxPrefs":{"UsingSalesTax":false}}}"#
        case "/v3/company/100/customer/2":
            text = #"{"Customer":{"Id":"2","DisplayName":"Studio","Active":true,"CurrencyRef":{"value":"USD"}}}"#
        case "/v3/company/100/item/3":
            text = #"{"Item":{"Id":"3","Name":"Consulting","Type":"Service","Active":true,"Taxable":false}}"#
        case "/v3/company/100/query":
            #expect(url.query?.contains(draft.invoice.accountingNumber) == true)
            text = #"{"QueryResponse":{}}"#
        default: throw QuickBooksInvoice.Failure.invalid
        }
        return Data(text.utf8)
    }
}

@Test func quickBooksChecksDestinationAndRevalidatesBeforeOnePost() async throws {
    let f = try BooksFixture()
    defer { f.finish() }
    let review = try await f.draft.review(in: f.db, token: "example", send: f.response)
    #expect(review.company == "Demo" && review.service == "Consulting")
    var calls = [String]()
    let result = try await f.draft.create(in: f.db, token: "example", confirmed: review) { request in
        calls.append(request.httpMethod ?? "")
        return try f.response(request)
    }
    #expect(result == "123" && calls == ["GET", "GET", "GET", "GET", "GET", "POST"])
    #expect(try f.db.accesses().map(\.operation) == ["invoice.create", "invoice.check", "invoice.check"])
    #expect(try f.db.business().invoices == [f.draft.invoice])
    let production = try QuickBooksInvoice(
        f.draft.invoice, environment: .production, account: "100", customer: "2", item: "3", terms: 30)
    await #expect(throws: QuickBooksInvoice.Failure.destination) {
        try await production.create(in: f.db, token: "example", confirmed: review) { _ in
            Issue.record("Sandbox approval cannot cross environments")
            return Data()
        }
    }
}

@Test func quickBooksRefusesChangedAccountsTaxableServicesAndDuplicateNumbers() async throws {
    let f = try BooksFixture()
    defer { f.finish() }
    let review = try await f.draft.review(in: f.db, token: "example", send: f.response)
    for (original, replacement) in [
        ("Demo", "Second company"), ("\"US\"", "\"CA\""), ("USD", "CAD"), ("Studio", "Other"),
        ("Consulting", "Other"), ("Service", "Inventory"), ("\"Active\":true", "\"Active\":false"),
        ("\"Taxable\":false", "\"Taxable\":true"), ("\"UsingSalesTax\":false", "\"UsingSalesTax\":true"),
        ("\"CustomTxnNumbers\":true", "\"CustomTxnNumbers\":false"),
    ] {
        do {
            _ = try await f.draft.create(in: f.db, token: "example", confirmed: review) { request in
                #expect(request.httpMethod == "GET")
                let body = String(decoding: try f.response(request), as: UTF8.self)
                return Data(body.replacingOccurrences(of: original, with: replacement).utf8)
            }
            Issue.record("Changed accounting details accepted")
        } catch QuickBooksInvoice.Failure.settings {} catch QuickBooksInvoice.Failure.destination {}
    }
    await #expect(throws: QuickBooksInvoice.Failure.duplicate) {
        try await f.draft.create(in: f.db, token: "example", confirmed: review) { request in
            #expect(request.httpMethod == "GET")
            if request.url?.lastPathComponent == "query" {
                return Data(
                    #"{"QueryResponse":{"Invoice":[{"DocNumber":"\#(f.draft.invoice.accountingNumber)","TotalAmt":40,"Balance":1}]}}"#
                        .utf8)
            }
            return try f.response(request)
        }
    }
    #expect(try f.db.accesses().allSatisfy { $0.operation == "invoice.check" })
}

@Test func quickBooksStopsBeforeSendingStaleOrInvalidInvoices() async throws {
    let f = try BooksFixture()
    defer { f.finish() }
    let personal = try Store(url: f.dir.appending(path: "personal.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await f.draft.review(in: personal, token: "example") { _ in
            Issue.record("Personal read")
            return Data()
        }
    }
    for id in ["", "../", "0", "2?account"] {
        #expect(throws: QuickBooksInvoice.Failure.invalid) {
            try QuickBooksInvoice(
                f.draft.invoice, environment: .sandbox, account: "100", customer: id, item: "3", terms: 30)
        }
    }
    let review = try await f.draft.review(in: f.db, token: "example", send: f.response)
    await #expect(throws: QuickBooksInvoice.Failure.uncertain) {
        try await f.draft.create(in: f.db, token: "example", confirmed: review) { request in
            if request.httpMethod == "POST" { throw URLError(.timedOut) }
            return try f.response(request)
        }
    }
    await #expect(throws: BillingError.stale) {
        try await f.draft.create(in: f.db, token: "example", confirmed: review) { request in
            #expect(request.httpMethod == "GET")
            if request.url?.lastPathComponent == "query" {
                let old = try f.db.business()
                var next = old
                next.markPaid(f.draft.invoice.id)
                try f.db.saveBusiness(next, replacing: old)
            }
            return try f.response(request)
        }
    }
    #expect(throws: QuickBooksInvoice.Failure.invalid) {
        try QuickBooksInvoice(
            try f.db.business().invoices[0], environment: .sandbox, account: "100", customer: "2", item: "3",
            terms: 30)
    }
}

@Test func quickBooksRejectsMixedFaultsAndReceiptChanges() async throws {
    let f = try BooksFixture()
    defer { f.finish() }
    let review = try await f.draft.review(in: f.db, token: "example", send: f.response)
    await #expect(throws: QuickBooksInvoice.Failure.invalid) {
        try await f.draft.create(in: f.db, token: "example", confirmed: review) { request in
            #expect(request.httpMethod == "GET")
            if request.url?.lastPathComponent == "query" {
                return Data(#"{"Fault":{},"QueryResponse":{}}"#.utf8)
            }
            return try f.response(request)
        }
    }
    var writes = 0
    await #expect(throws: QuickBooksInvoice.Failure.uncertain) {
        try await f.draft.create(in: f.db, token: "example", confirmed: review) { request in
            let body = try f.response(request)
            guard request.httpMethod == "POST" else { return body }
            writes += 1
            var result = try #require(JSONSerialization.jsonObject(with: body) as? [String: [String: Any]])
            result["Invoice"]?["Balance"] = 0
            return try JSONSerialization.data(withJSONObject: result)
        }
    }
    #expect(writes == 1)
}
