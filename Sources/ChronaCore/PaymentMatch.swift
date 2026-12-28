import CryptoKit
import Darwin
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

/// One read through a separately installed and authenticated Stripe CLI.
/// Never invoke a shell or forward the desktop process's environment.
public enum StripeEventRead {
    public enum Failure: Error { case unavailable, invalid, timeout, rejected, response }

    public static func valid(_ event: String) -> Bool {
        event.utf8.count <= 104
            && event.range(of: #"\Aevt_[a-zA-Z0-9]{8,100}\z"#, options: .regularExpression) != nil
    }

    public static var executable: URL? {
        for path in ["/opt/homebrew/bin/stripe", "/usr/local/bin/stripe"] {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard FileManager.default.isExecutableFile(atPath: url.path),
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .nameKey]),
                values.isRegularFile == true, values.name == "stripe"
            else { continue }
            return url
        }
        return nil
    }

    public static func fetch(
        _ event: String, approved: URL, book: BusinessBook, scope: Set<UUID>
    ) async throws -> PaymentMatch {
        guard approved == executable else { throw Failure.unavailable }
        return try await read(event, from: approved, book: book, scope: scope)
    }

    static func read(
        _ event: String, from tool: URL, book: BusinessBook, scope: Set<UUID>, timeout: Duration = .seconds(25)
    ) async throws -> PaymentMatch {
        guard valid(event) else { throw Failure.invalid }
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = tool
        process.arguments = ["events", "retrieve", event, "--live", "--color", "off"]
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        let handle = pipe.fileHandleForReading
        let fd = handle.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags != -1, fcntl(fd, F_SETFL, flags | O_NONBLOCK) != -1 else { throw Failure.unavailable }
        do { try process.run() } catch { throw Failure.unavailable }
        defer {
            if process.isRunning { process.terminate() }
            try? handle.close()
        }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        var buffer = [UInt8](repeating: 0, count: 16384)
        var data = Data()
        while true {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                guard data.count + count <= PaymentMatch.limit else { throw Failure.response }
                data.append(contentsOf: buffer.prefix(count))
            } else if count == 0 && !process.isRunning {
                break
            } else if count < 0 && errno != EAGAIN && errno != EINTR {
                throw Failure.response
            } else {
                try await Task.sleep(for: .milliseconds(40))
            }
        }
        guard process.terminationStatus == 0 else { throw Failure.rejected }
        struct Identity: Decodable { let id: String }
        guard (try? JSONDecoder().decode(Identity.self, from: data).id) == event else { throw Failure.response }
        return try PaymentMatch(data: data, book: book, scope: scope)
    }
}
