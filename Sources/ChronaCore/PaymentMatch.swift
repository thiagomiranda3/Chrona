import CryptoKit
import Foundation

/// A file is an unverified suggestion. Only explicit confirmation updates the ledger.
public struct PaymentMatch: Sendable, Identifiable {
    public enum Issue: Error { case unsupported, noMatch, duplicate, balance, currency }
    public static let limit = 1_048_576
    public let invoice: Invoice
    public let amount: Decimal
    public let date: Date
    public let suffix: String
    public var id: UUID { invoice.id }
    let fingerprint: String

    private struct Event: Decodable {
        struct Payload: Decodable {
            struct Session: Decodable {
                let object, mode, payment_status, currency, client_reference_id, payment_intent: String
                let amount_total: Int
                let livemode: Bool
            }
            let object: Session
        }
        let data: Payload
        let type, object: String
        let livemode: Bool
        let created: Int
    }
    public init(data: Data, book: BusinessBook, scope: Set<UUID>, now: Date = .now) throws {
        guard data.count <= Self.limit, let event = try? JSONDecoder().decode(Event.self, from: data),
            event.object == "event", event.livemode,
            ["checkout.session.completed", "checkout.session.async_payment_succeeded"].contains(event.type)
        else { throw Issue.unsupported }
        let row = event.data.object
        guard row.object == "checkout.session", row.livemode, row.mode == "payment", row.payment_status == "paid",
            (1...99_999_999).contains(row.amount_total),
            row.payment_intent.range(of: #"\Api_[a-zA-Z0-9]{8,100}\z"#, options: .regularExpression) != nil
        else { throw Issue.unsupported }
        let fingerprint = Data(SHA256.hash(data: Data(row.payment_intent.utf8))).base64EncodedString()
        guard !book.hasPayment(fingerprint) else { throw Issue.duplicate }
        let matching = book.invoices.filter { $0.checkoutReference == row.client_reference_id }
        guard matching.count == 1, let invoice = matching.first, scope.contains(invoice.id) else {
            throw Issue.noMatch
        }
        let supported = ["brl", "usd", "eur", "gbp", "cad", "aud", "chf", "nzd", "mxn", "inr"]
        guard supported.contains(row.currency), invoice.currency == row.currency.uppercased() else {
            throw Issue.currency
        }
        let stamp = Date(timeIntervalSince1970: Double(event.created))
        guard stamp <= now, Double(event.created) >= invoice.date.timeIntervalSince1970.rounded(.down) else {
            throw Issue.unsupported
        }
        let value = Decimal(row.amount_total) / 100
        guard !invoice.paid, invoice.outstanding >= value else { throw Issue.balance }
        self.invoice = invoice
        amount = value
        date = stamp
        suffix = String(row.payment_intent.suffix(6))
        self.fingerprint = fingerprint
    }
}

extension Invoice {
    public var checkoutReference: String { "chrona_" + id.uuidString.prefix(8) }
}

extension BusinessBook {
    fileprivate func hasPayment(_ reference: String) -> Bool {
        invoices.contains { invoice in invoice.payments?.contains { $0.match == reference } == true }
    }

    var uniqueMatches: Bool {
        let values = invoices.flatMap { $0.payments ?? [] }.compactMap(\.match)
        return values.count == Set(values).count
            && values.allSatisfy {
                $0.utf8.count == 44 && Data(base64Encoded: $0)?.count == 32
            }
    }

    public mutating func confirm(_ match: PaymentMatch) throws {
        guard !hasPayment(match.fingerprint) else { throw PaymentMatch.Issue.duplicate }
        guard invoices.contains(match.invoice),
            invoices.filter({ $0.checkoutReference == match.invoice.checkoutReference }).count == 1
        else { throw BillingError.stale }
        try appendPayment(match.id, amount: match.amount, date: match.date, match: match.fingerprint)
    }
}
