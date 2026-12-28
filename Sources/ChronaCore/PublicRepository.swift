import Foundation
import GRDB

/// An explicit read-only grant on one Mac. It cannot hold credentials or issue contents.
public struct PublicRepository: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let device: UUID
    public let path: String
    public private(set) var next: Date

    public init(path: String, device: UUID, now: Date = .now) throws {
        _ = try PlanConnection.request(.github, token: "", database: path, cursor: nil)
        self.id = UUID()
        self.device = device
        self.path = path
        next = now.addingTimeInterval(3600)
    }

    fileprivate mutating func schedule(after date: Date) { next = date.addingTimeInterval(3600) }
}

extension Store {
    private static let publicRepositoryKey = "publicRepository.v1"

    public func publicRepository() throws -> PublicRepository? {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try get(Self.publicRepositoryKey, PublicRepository?.none)
    }

    public func configureRepository(_ grant: PublicRepository, device: UUID, revoke: Bool = false) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let existing = try Self.value(db, Self.publicRepositoryKey, PublicRepository?.none)
            if revoke {
                guard existing?.id == grant.id else { throw HistoryError.disabled }
                try db.execute(sql: "DELETE FROM settings WHERE key = ?", arguments: [Self.publicRepositoryKey])
            } else {
                guard existing == nil, grant.device == device else { throw HistoryError.disabled }
                _ = try PlanConnection.request(.github, token: "", database: grant.path, cursor: nil)
                try Self.put(db, Self.publicRepositoryKey, JSONEncoder().encode(grant))
            }
            try Self.recordAccess(
                db, client: "GitHub", operation: revoke ? "issues.revoke" : "issues.enable",
                permissions: ["issues.read"], now: Date())
        }
    }

    /// Advance the deadline before starting the request, including when a network failure follows.
    func claimRepository(_ id: UUID, device: UUID, at now: Date) throws -> PublicRepository {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.write { db in
            try Task.checkCancellation()
            guard var grant = try Self.value(db, Self.publicRepositoryKey, PublicRepository?.none),
                grant.id == id, grant.device == device, now >= grant.next
            else { throw HistoryError.disabled }
            _ = try PlanConnection.request(.github, token: "", database: grant.path, cursor: nil)
            grant.schedule(after: now)
            try Self.put(db, Self.publicRepositoryKey, JSONEncoder().encode(grant))
            try Self.recordAccess(
                db, client: "GitHub", operation: "issues.refresh",
                permissions: ["issues.read"], now: now)
            return grant
        }
    }
}
