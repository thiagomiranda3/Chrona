import Foundation
import Testing

@testable import ChronaCore

private func testBill(_ db: Store? = nil) throws -> Invoice {
    let project = Project("Confidential", client: "Example studio", rate: 100, workspace: "Office")
    let entry = WorkEntry(
        title: "Private", project: project.id, start: Date(timeIntervalSince1970: 1_700_000_000),
        end: Date(timeIntervalSince1970: 1_700_003_600), billable: true)
    if let db {
        try db.set("projects", [project])
        try db.saveWork(entry)
    }
    return try Invoice(entries: [entry], projects: [project], currency: "USD")
}

@Test func accountingReadsOnlyGeneratedCodes() throws {
    let bill = try testBill()
    for format in AccountingBatch.Format.allCases {
        let comparison = try InvoiceComparison(format: format, invoices: [bill])
        let account = format == .xero ? UUID().uuidString : "12345"
        let request = try comparison.request(account: account, token: "fixture")
        let url = try #require(request.url)
        #expect(url.scheme == "https" && request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        #expect(url.host == (format == .xero ? "api.xero.com" : "quickbooks.api.intuit.com"))
        #expect(request.value(forHTTPHeaderField: "xero-tenant-id") == (format == .xero ? account : nil))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let field = try #require(components.queryItems?.first)
        #expect(field.name == (format == .xero ? "InvoiceNumbers" : "query"))
        #expect(field.value?.contains(bill.accountingNumber) == true)
        for value in ["fixture", "Example", "Confidential", "Private", "Office"] {
            #expect(!url.absoluteString.contains(value))
        }
        #expect(throws: PlanConnection.Issue.invalid) {
            try comparison.request(account: account + "/else", token: "fixture")
        }
        #expect(throws: PlanConnection.Issue.invalid) {
            try comparison.request(account: account, token: "abc\r\nabc")
        }
        #expect(throws: BillingError.invalid) { try InvoiceComparison(format: format, invoices: [bill, bill]) }
        #expect(throws: BillingError.invalid) { try InvoiceComparison(format: format, invoices: []) }
        #expect(throws: PlanImport.Issue.large) { try comparison.compare(Data(count: PlanImport.limit + 1)) }
    }
}

@Test func xeroBalanceComparisonNeverConvertsCreditsToPayments() throws {
    let bill = try testBill()
    let comparison = try InvoiceComparison(format: .xero, invoices: [bill])
    func row(_ type: String = "ACCREC", _ status: String = "AUTHORISED", _ due: String = "88.25") -> String {
        """
        {"InvoiceNumber":"\(bill.accountingNumber)","Type":"\(type)","Status":"\(status)","AmountCredited":11.75,
         "Contact":{"Name":"Example studio"},"CurrencyCode":"USD","AmountDue":\(due),"Total":100}
        """
    }
    func item(_ json: String) throws -> InvoiceComparison.Item {
        let data = Data("{\"Invoices\":[\(json)]}".utf8)
        return try #require(try comparison.compare(data).first)
    }
    #expect(try item(row()).balance == Decimal(8825) / 100)
    #expect(try item(row()).status == .different)
    #expect(try item("").status == .missing)
    #expect(try item(row() + "," + row()).status == .ambiguous)
    #expect(try item(row("ACCPAY")).status == .unsupported)
    #expect(try item(row("ACCREC", "PAID", "1")).status == .unsupported)
    #expect(try item(row("ACCREC", "PAID", "0")).balance == 0)
    #expect(try item(row("ACCREC", "VOIDED")).status == .unsupported)
    #expect(try item(row("ACCREC", "AUTHORISED", "101")).balance == nil)
    #expect(try item(row().replacingOccurrences(of: "USD", with: "EUR")).status == .currency)
    #expect(try item(row().replacingOccurrences(of: "Example studio", with: "Other")).status == .client)
    #expect(try item(row().replacingOccurrences(of: "100}", with: "200}")).status == .total)
    #expect(throws: PlanConnection.Issue.response) {
        try item(row().replacingOccurrences(of: bill.accountingNumber, with: "unknown"))
    }
    #expect(bill.received == 0)
}

@Test func quickBooksComparesPartialBalancesAndRejectsStaleReads() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: root.appending(path: "home.sqlite"))
    var book = BusinessBook()
    let bill = try testBill(db)
    try book.issue(bill)
    try book.recordPayment(bill.id, amount: 23, date: .now)
    try db.saveBusiness(book, replacing: BusinessBook())
    let request = try InvoiceComparison(format: .quickBooks, invoices: book.invoices)
    let payload = """
        {"QueryResponse":{"Invoice":[{"DocNumber":"\(bill.accountingNumber)","Balance":77,"TotalAmt":100,
            "CustomerRef":{"name":"Example studio"},"CurrencyRef":{"value":"USD"}}],"maxResults":1}}
        """
    #expect(try request.compare(Data(payload.utf8)).first?.status == .equal)
    let file = root.appending(path: "selected.json")
    try Data(payload.utf8).write(to: file)
    #expect(try request.compare(file: file).first?.status == .equal)
    let link = root.appending(path: "alias.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(throws: PlanImport.Issue.malformed) { try request.compare(file: link) }
    let unknown = payload.replacingOccurrences(of: "CurrencyRef", with: "HomeCurrencyRef")
    #expect(try request.compare(Data(unknown.utf8)).first?.status == .currency)
    #expect(throws: ModeError.wrongHistory) { try home.validateComparison(request, requesting: true) }
    try db.validateComparison(request, requesting: true)
    try db.validateComparison(request, requesting: false)
    #expect(try db.business() == book)
    #expect(try db.accesses().map(\.operation) == ["accounting.request"])
    var edited = book
    try edited.recordPayment(bill.id, amount: 10, date: .now)
    try db.saveBusiness(edited, replacing: book)
    #expect(throws: BillingError.stale) { try db.validateComparison(request, requesting: false) }
}
