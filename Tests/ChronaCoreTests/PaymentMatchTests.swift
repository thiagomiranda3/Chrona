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
