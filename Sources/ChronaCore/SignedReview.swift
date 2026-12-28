import CryptoKit
import Foundation
import GRDB

public struct ReviewContact: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable { case contributor, approver }
    public let id: UUID
    public let workspace: String
    public let name: String
    public let role: Role
    public let key: Data

    public init(workspace: String, name: String, role: Role, code: String) throws {
        guard let data = Data(base64Encoded: code), data.count == 32,
            (try? Curve25519.Signing.PublicKey(rawRepresentation: data)) != nil,
            workspace.isEmpty || workspace.isWorkLabel, name.isWorkLabel,
            (workspace + name).rangeOfCharacter(from: .controlCharacters) == nil
        else { throw BillingError.invalid }
        id = UUID()
        self.name = name
        self.workspace = workspace
        self.role = role
        key = data
    }
}

public struct SignedReview: Sendable {
    private struct Envelope: Codable {
        let body: Data
        let authorSignature: Data
        var reply: Data?
        var responseSignature: Data?
    }
    private struct Request: Codable {
        let version: Int
        let id: UUID
        let workspace: String
        let created: Date
        let author: Data
        let approver: Data
        let sheet: SheetReview
    }
    private struct Response: Codable {
        let requestDigest: Data
        let decision: SheetReview.Decision
    }
    private let envelope: Envelope
    private let request: Request
    public let decision: SheetReview.Decision
    public var sheet: SheetReview { request.sheet }
    public var created: Date { request.created }
    public var workspace: String { request.workspace }
    public var id: UUID { request.id }
    public var data: Data { get throws { try JSONEncoder().encode(envelope) } }
    fileprivate var digest: Data { Data(SHA256.hash(data: envelope.body)) }
    fileprivate var author: Data { request.author }
    fileprivate var approver: Data { request.approver }
    private static let requestPrefix = Data("Chrona.timesheet.request.v1\n".utf8)
    private static let replyPrefix = Data("Chrona.timesheet.response.v1\n".utf8)

    public static func read(_ data: Data, now: Date = .now) throws -> Self {
        guard data.count <= 1_500_000 else { throw BillingError.invalid }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        let request = try JSONDecoder().decode(Request.self, from: envelope.body)
        let age = now.timeIntervalSince(request.created)
        guard request.version == 1, request.sheet.decision == .pending, request.approver != request.author,
            request.workspace.isEmpty || request.workspace.isWorkLabel,
            request.workspace.rangeOfCharacter(from: .controlCharacters) == nil,
            age >= -300, age <= 30 * 86400,
            (try Curve25519.Signing.PublicKey(rawRepresentation: request.author))
                .isValidSignature(envelope.authorSignature, for: requestPrefix + envelope.body)
        else { throw BillingError.invalid }
        try request.sheet.validate()
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: request.approver)
        let decision: SheetReview.Decision
        switch (envelope.reply, envelope.responseSignature) {
        case (.some(let bytes), .some(let signature)):
            guard key.isValidSignature(signature, for: replyPrefix + bytes) else { throw BillingError.invalid }
            let response = try JSONDecoder().decode(Response.self, from: bytes)
            guard response.decision != .pending, response.requestDigest == Data(SHA256.hash(data: envelope.body))
            else { throw BillingError.invalid }
            decision = response.decision
        case (.none, .none): decision = .pending
        default: throw BillingError.invalid
        }
        return Self(envelope: envelope, request: request, decision: decision)
    }

    fileprivate static func request(
        _ sheet: SheetReview, to contact: ReviewContact, key: Curve25519.Signing.PrivateKey,
        now: Date
    ) throws -> Self {
        guard contact.role == .approver else { throw HistoryError.disabled }
        let message = Request(
            version: 1, id: UUID(), workspace: contact.workspace, created: now,
            author: key.publicKey.rawRepresentation,
            approver: contact.key, sheet: sheet)
        let body = try JSONEncoder().encode(message)
        let out = Envelope(body: body, authorSignature: try key.signature(for: requestPrefix + body))
        return try read(JSONEncoder().encode(out), now: now)
    }
    fileprivate func respond(_ value: SheetReview.Decision, key: Curve25519.Signing.PrivateKey, now: Date) throws
        -> Self
    {
        guard decision == .pending, key.publicKey.rawRepresentation == approver, value != .pending else {
            throw BillingError.invalid
        }
        var copy = envelope
        let bytes = try JSONEncoder().encode(Response(requestDigest: digest, decision: value))
        copy.reply = bytes
        copy.responseSignature = try key.signature(for: Self.replyPrefix + bytes)
        return try Self.read(JSONEncoder().encode(copy), now: now)
    }
}

private struct ReviewReceipt: Codable, Sendable {
    let contact: UUID
    let digest: Data
    let created: Date
}

extension Store {
    public func reviewContacts() throws -> [ReviewContact] {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try get("reviewContacts.v1", [ReviewContact]())
    }
    public func authorizeReview(_ contact: ReviewContact, removing: Bool = false) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            var people = try Self.value(db, "reviewContacts.v1", [ReviewContact]())
            if removing {
                guard people.contains(contact) else { throw WorkError.stale }
                people.removeAll { $0 == contact }
                var receipts = try Self.value(db, "reviewReceipts.v1", [ReviewReceipt]())
                receipts.removeAll { $0.contact == contact.id }
                try Self.put(db, "reviewReceipts.v1", JSONEncoder().encode(receipts))
            } else {
                guard people.count < 100,
                    !people.contains(where: {
                        $0.id == contact.id
                            || ($0.workspace == contact.workspace
                                && ($0.name.caseInsensitiveCompare(contact.name) == .orderedSame
                                    || $0.key == contact.key))
                    })
                else { throw BillingError.invalid }
                people.append(contact)
            }
            try Self.put(db, "reviewContacts.v1", JSONEncoder().encode(people))
        }
    }
    public func requestReview(
        _ sheet: SheetReview, from contact: ReviewContact, key: Curve25519.Signing.PrivateKey, now: Date = .now
    ) throws -> SignedReview {
        guard mode == .professional else { throw ModeError.wrongHistory }
        let request = try SignedReview.request(sheet, to: contact, key: key, now: now)
        try db.write { db in
            guard try Self.value(db, "reviewContacts.v1", [ReviewContact]()).contains(contact) else {
                throw HistoryError.disabled
            }
            var receipts = try Self.value(db, "reviewReceipts.v1", [ReviewReceipt]())
            receipts.removeAll { now.timeIntervalSince($0.created) > 30 * 86400 }
            receipts.append(ReviewReceipt(contact: contact.id, digest: request.digest, created: now))
            try Self.put(db, "reviewReceipts.v1", JSONEncoder().encode(Array(receipts.suffix(500))))
        }
        return request
    }
    public func reviewSource(_ review: SignedReview, own: Data, now: Date = .now) throws -> ReviewContact {
        guard mode == .professional else { throw ModeError.wrongHistory }
        let pending = review.decision == .pending
        guard (pending ? review.approver : review.author) == own,
            now.timeIntervalSince(review.created) <= 30 * 86400,
            now.timeIntervalSince(review.created) >= -300
        else { throw HistoryError.disabled }
        return try db.read { db in
            let contacts = try Self.value(db, "reviewContacts.v1", [ReviewContact]())
            guard
                let signer = contacts.first(where: {
                    $0.workspace == review.workspace && $0.key == (pending ? review.author : review.approver)
                })
            else { throw HistoryError.disabled }
            if !pending {
                guard signer.role == .approver,
                    try Self.value(db, "reviewReceipts.v1", [ReviewReceipt]()).contains(where: {
                        $0.digest == review.digest && $0.contact == signer.id
                    })
                else { throw HistoryError.disabled }
            }
            return signer
        }
    }
    public func signReview(
        _ review: SignedReview, as decision: SheetReview.Decision, key: Curve25519.Signing.PrivateKey,
        now: Date = .now
    ) throws -> SignedReview {
        _ = try reviewSource(review, own: key.publicKey.rawRepresentation, now: now)
        return try review.respond(decision, key: key, now: now)
    }
}

extension Store {
    /// A signed import is only available to the original approver. An unsigned
    /// review requires its own explicit UI action and is never a fallback.
    public func staffReview(file: URL, person: StaffMember, approver: Data?, now: Date = .now) throws
        -> StaffReview
    {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try staffReview(data: PlanImport.readJSON(file), person: person, approver: approver, now: now)
    }

    public func staffReview(data: Data, person: StaffMember, approver: Data?, now: Date = .now) throws
        -> StaffReview
    {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard let approver else {
            return try StaffReview(person: person, sheet: SheetReview.read(data), signature: nil, contributor: nil)
        }
        let review = try SignedReview.read(data, now: now)
        guard review.decision == .approved, review.approver == approver else { throw HistoryError.disabled }
        let people = try reviewContacts()
        guard let sender = people.first(where: { $0.workspace == review.workspace && $0.key == review.author }),
            sender.role == .contributor, sender.name == person.name
        else { throw HistoryError.disabled }
        var totals = review.sheet
        totals.decision = .approved
        return try StaffReview(person: person, sheet: totals, signature: review, contributor: sender)
    }

    public func applyStaffReview(
        _ review: StaffReview, policy: StaffReview.Policy, approver: Data?,
        replacing original: BusinessBook, now: Date = .now
    ) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        let member = try review.merged(policy)
        try db.write { db in
            var book = try Self.value(db, "business", BusinessBook())
            guard book == original, member.id != StaffMember.local,
                (book.roster.first(where: { $0.id == member.id })?.reported ?? []) == review.person.reported
            else { throw WorkError.stale }
            if let proof = review.signature, let sender = review.contributor {
                let age = now.timeIntervalSince(proof.created)
                guard approver == proof.approver, proof.author == sender.key, sender.name == member.name,
                    sender.workspace == proof.workspace, sender.role == .contributor,
                    proof.decision == .approved, proof.sheet.matches(review.sheet),
                    age >= -300, age <= 30 * 86400,
                    try Self.value(db, "reviewContacts.v1", [ReviewContact]()).contains(sender),
                    !book.roster.contains(where: {
                        $0.id != member.id && $0.name.caseInsensitiveCompare(member.name) == .orderedSame
                    })
                else { throw HistoryError.disabled }
            } else {
                guard review.signature == nil, review.contributor == nil, approver == nil else {
                    throw HistoryError.disabled
                }
            }
            try book.configure(member)
            try Self.put(db, "business", JSONEncoder().encode(book))
            try Self.recordAccess(
                db, client: review.signature == nil ? "JSON" : "Signed review",
                operation: "staffing.import", permissions: ["staffing.days"], now: now)
        }
    }
}
