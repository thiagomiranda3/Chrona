import Foundation
import Testing

@testable import ChronaCore

private func exampleInvoice() throws -> Invoice {
    let project = Project("Design", client: "Studio", rate: 100, workspace: "Desk")
    let end = Date.now.addingTimeInterval(-3600)
    let row = WorkEntry(
        title: "Review", project: project.id, start: end.addingTimeInterval(-3600), end: end, billable: true)
    return try Invoice(entries: [row], projects: [project], currency: "BRL")
}

private func checkout(_ invoice: Invoice, replacing: [String: String] = [:]) -> Data {
    var event = """
        {"type":"checkout.session.completed","object":"event","created":\(Int(invoice.date.timeIntervalSince1970)),
        "livemode":true,"data":{"object":{"object":"checkout.session","livemode":true,
        "mode":"payment","currency":"brl","payment_intent":"pi_SamplePayment123",
        "client_reference_id":"\(invoice.checkoutReference)","payment_status":"paid",
        "amount_total":1425,"customer_details":{"name":"Example only"}}}}
        """
    for (old, new) in replacing { event = event.replacingOccurrences(of: old, with: new) }
    return Data(event.utf8)
}

@Test func stripeMatchRequiresExplicitReferenceAndConfirmationAndPreservesPrivacy() throws {
    let invoice = try exampleInvoice()
    let url = "https://buy.stripe.com/Example123"
    let plain = try InvoiceCheckout(url, for: invoice)
    let enabled = try InvoiceCheckout(url, for: invoice, includeReference: true)
    let square = try InvoiceCheckout("https://square.link/u/Example123", for: invoice, includeReference: true)
    #expect(plain.destination == url)
    #expect(square.destination == square.url)
    let statement = try #require(ClientStatement.groups([invoice]).first)
    let page = try statement.portal(portuguese: true, checkouts: [enabled])
    #expect(page.contains(url + "?client_reference_id=" + invoice.checkoutReference))
    #expect(!page.contains(invoice.id.uuidString))
    let preview = try statement.portal(portuguese: false, checkouts: [enabled], preview: true)
    #expect(!preview.contains(invoice.checkoutReference))
    var book = BusinessBook()
    try book.issue(invoice)
    let scope: Set<UUID> = [invoice.id]
    let match = try PaymentMatch(data: checkout(invoice), book: book, scope: scope)
    #expect(book.invoices == [invoice])
    #expect(match.amount == Decimal(1425) / 100)
    var stale = book
    try stale.recordPayment(invoice.id, amount: 10)
    #expect(throws: BillingError.stale) { try stale.confirm(match) }
    try book.confirm(match)
    #expect(book.invoices[0].outstanding == Decimal(8575) / 100)
    #expect(book.invoices[0].payments?.first?.imported == true)
    let data = try JSONEncoder().encode(book)
    let text = String(decoding: data, as: UTF8.self)
    #expect(!text.contains("SamplePayment") && !text.contains("Example only"))
    var restored = try JSONDecoder().decode(BusinessBook.self, from: data)
    #expect(restored.valid)
    #expect(throws: PaymentMatch.Issue.duplicate) { try restored.confirm(match) }
    let repeated = checkout(invoice, replacing: ["session.completed": "session.async_payment_succeeded"])
    #expect(throws: PaymentMatch.Issue.duplicate) {
        try PaymentMatch(data: repeated, book: restored, scope: scope)
    }
    let balance = checkout(
        invoice,
        replacing: [
            "session.completed": "session.async_payment_succeeded",
            "1425": "8575", "Payment123": "Payment567",
        ])
    let other = try PaymentMatch(data: balance, book: restored, scope: scope)
    try restored.confirm(other)
    #expect(restored.invoices[0].paid)
}

@Test func stripeRejectsUnsupportedEventsAndOutOfScopePayments() throws {
    let invoice = try exampleInvoice()
    var book = BusinessBook()
    try book.issue(invoice)
    #expect(throws: PaymentMatch.Issue.noMatch) {
        try PaymentMatch(data: checkout(invoice), book: book, scope: [])
    }
    for (key, value) in [
        ("paid", "unpaid"), ("true", "false"), ("brl", "usd"), ("brl", "jpy"),
        ("1425", "10001"), ("1425", "0"), ("1425", "150.5"), ("chrona_", "other_"),
        ("pi_SamplePayment123", "pi_bad"), ("session.completed", "session.expired"),
        ("\"payment\"", "\"subscription\""),
    ] {
        let data = checkout(invoice, replacing: [key: value])
        #expect(throws: PaymentMatch.Issue.self) { try PaymentMatch(data: data, book: book, scope: [invoice.id]) }
    }
    let large = Data(repeating: 32, count: PaymentMatch.limit + 1)
    #expect(throws: PaymentMatch.Issue.unsupported) {
        try PaymentMatch(data: large, book: book, scope: [invoice.id])
    }
    #expect(book.invoices == [invoice])
}

private func mockStripe(_ root: URL, _ body: String) throws -> URL {
    let tool = root.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let script = "#!/bin/sh\nset -eu\n" + body + "\n"
    try Data(script.utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    return tool
}

@Test func stripeCommandReadsOnlyTheRequestedEventAndLeavesPaymentsUnchanged() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let invoice = try exampleInvoice()
    var book = BusinessBook()
    try book.issue(invoice)
    let event = "evt_Demo123456"
    let payload = checkout(invoice, replacing: [#""type":"#: #""id":"evt_Demo123456","type":"#])
    let command = try mockStripe(
        root,
        """
        [ "$#" = 6 ]
        [ "$1" = events ] && [ "$2" = retrieve ] && [ "$3" = evt_Demo123456 ] || exit 1
        [ "$4" = --live ] && [ "$5" = --color ] && [ "$6" = off ] || exit 1
        printf '%s' '\(String(decoding: payload, as: UTF8.self))'
        """)
    let candidate = try await StripeEventRead.read(event, from: command, book: book, scope: [invoice.id])
    #expect(candidate.amount == Decimal(1425) / 100 && book.invoices == [invoice])
    #expect(candidate.suffix == "ent123")
    let wrong = try mockStripe(root, "printf '%s' '\(String(decoding:payload,as:UTF8.self))'")
    await #expect(throws: StripeEventRead.Failure.response) {
        try await StripeEventRead.read("evt_Other12345", from: wrong, book: book, scope: [invoice.id])
    }
    for value in [
        "", "evt_", "evt_a b", "pi_0123456789", "evt_Demo123456\n", "evt_Demo123456 --live",
        "evt_" + String(repeating: "a", count: 101),
    ] {
        #expect(!StripeEventRead.valid(value))
    }
}

@Test func stripeReadStopsOnOversizedOutputTimeoutCancellationOrToolFailure() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let event = "evt_Demo123456"
    let large = try mockStripe(root, "exec /bin/dd if=/dev/zero bs=65536 count=17")
    await #expect(throws: StripeEventRead.Failure.response) {
        try await StripeEventRead.read(event, from: large, book: BusinessBook(), scope: [])
    }
    let failure = try mockStripe(root, "exit 1")
    await #expect(throws: StripeEventRead.Failure.rejected) {
        try await StripeEventRead.read(event, from: failure, book: BusinessBook(), scope: [])
    }
    let slow = try mockStripe(root, "exec /bin/sleep 3")
    await #expect(throws: StripeEventRead.Failure.timeout) {
        try await StripeEventRead.read(
            event, from: slow, book: BusinessBook(), scope: [], timeout: .milliseconds(70))
    }
    let reader = Task { try await StripeEventRead.read(event, from: slow, book: BusinessBook(), scope: []) }
    try await Task.sleep(for: .milliseconds(80))
    reader.cancel()
    await #expect(throws: CancellationError.self) { try await reader.value }
}
