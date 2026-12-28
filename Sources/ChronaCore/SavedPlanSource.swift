import Foundation
import GRDB

/// A read-only grant on one Mac. Old public GitHub grants retain the path and have no protected fields.
public struct SavedPlanSource: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let device: UUID
    public let path: String
    public private(set) var next: Date
    private let service: PlanImport.Source?
    private let sealed: Data?

    public var source: PlanImport.Source { service ?? .github }
    public var needsUnlock: Bool { sealed != nil || (service != nil && service != .gitlab) }

    private struct Connection: Codable {
        let grant, device: UUID
        let service: PlanImport.Source
        let token, destination: String
    }

    public init(path: String, device: UUID, now: Date = .now, source: PlanImport.Source = .github) throws {
        guard source.supportsPublicIssues else { throw HistoryError.disabled }
        _ = try PlanConnection.request(source, token: "", database: path, cursor: nil)
        self.id = UUID()
        self.device = device
        self.path = path
        next = now.addingTimeInterval(3600)
        service = source == .github ? nil : source
        sealed = nil
    }

    public static func accepts(_ password: String) -> Bool {
        password.trimmingCharacters(in: .whitespacesAndNewlines).count >= 12 && password.utf8.count <= 1024
    }

    public init(
        source: PlanImport.Source, token: String, destination: String, password: String,
        device: UUID, now: Date = .now
    ) throws {
        try Task.checkCancellation()
        guard source != .tasks, Self.accepts(password), !token.isEmpty, password != token,
            destination.utf8.count <= 512
        else { throw HistoryError.invalid }
        _ = try PlanConnection.request(source, token: token, database: destination, cursor: nil)
        id = UUID()
        self.device = device
        path = ""
        next = now.addingTimeInterval(3600)
        service = source
        let value = Connection(grant: id, device: device, service: source, token: token, destination: destination)
        sealed = try Backup.seal(JSONEncoder().encode(value), password: password)
        try Task.checkCancellation()
    }

    /// Only the watcher can read the connection. Keep its password out of published model state.
    public struct Access: Sendable {
        let grant: SavedPlanSource
        let token, destination: String
    }

    public func unlock(password: String, device: UUID) throws -> Access {
        try Task.checkCancellation()
        guard device == self.device, Self.accepts(password), let service, let sealed,
            sealed.starts(with: Backup.magic), sealed.count <= 16384
        else { throw HistoryError.disabled }
        let bytes = try Backup.open(sealed, password: password)
        let value = try JSONDecoder().decode(Connection.self, from: bytes)
        try Task.checkCancellation()
        guard value.grant == id, value.device == device, value.service == service, !value.token.isEmpty,
            path.isEmpty
        else { throw HistoryError.disabled }
        _ = try PlanConnection.request(service, token: value.token, database: value.destination, cursor: nil)
        return Access(grant: self, token: value.token, destination: value.destination)
    }

    func sameAccess(as other: SavedPlanSource) -> Bool {
        id == other.id && device == other.device && service == other.service && sealed == other.sealed
            && path == other.path
    }
    fileprivate func validate() throws {
        if needsUnlock {
            guard service != nil, service != .tasks, service != .gitlab, service != .jira, path.isEmpty, let sealed,
                sealed.starts(with: Backup.magic), sealed.count <= 16384
            else { throw HistoryError.disabled }
        } else {
            guard source.supportsPublicIssues else { throw HistoryError.disabled }
            _ = try PlanConnection.request(source, token: "", database: path, cursor: nil)
        }
    }
    fileprivate mutating func schedule(after date: Date) { next = date.addingTimeInterval(3600) }
}

extension Store {
    private static let publicRepositoryKey = "publicRepository.v1"

    public func savedPlanSource() throws -> SavedPlanSource? {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try get(Self.publicRepositoryKey, SavedPlanSource?.none)
    }

    public func configureRepository(_ grant: SavedPlanSource, device: UUID, revoke: Bool = false) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let existing = try Self.value(db, Self.publicRepositoryKey, SavedPlanSource?.none)
            if revoke {
                guard existing?.id == grant.id else { throw HistoryError.disabled }
                try db.execute(sql: "DELETE FROM settings WHERE key = ?", arguments: [Self.publicRepositoryKey])
            } else {
                guard existing == nil, grant.device == device else { throw HistoryError.disabled }
                try grant.validate()
                try Self.put(db, Self.publicRepositoryKey, JSONEncoder().encode(grant))
            }
            let (client, permission) = try grant.source.readScope()
            let action = grant.needsUnlock ? "planning" : "issues"
            try Self.recordAccess(
                db, client: client, operation: action + (revoke ? ".revoke" : ".enable"),
                permissions: [permission], now: Date())
        }
    }

    /// Advance the deadline before starting the request, including when a network failure follows.
    func claimRepository(_ id: UUID, device: UUID, at now: Date) throws -> SavedPlanSource {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.write { db in
            try Task.checkCancellation()
            guard var grant = try Self.value(db, Self.publicRepositoryKey, SavedPlanSource?.none),
                grant.id == id, grant.device == device, now >= grant.next
            else { throw HistoryError.disabled }
            try grant.validate()
            grant.schedule(after: now)
            try Self.put(db, Self.publicRepositoryKey, JSONEncoder().encode(grant))
            let (client, permission) = try grant.source.readScope()
            try Self.recordAccess(
                db, client: client, operation: grant.needsUnlock ? "planning.refresh" : "issues.refresh",
                permissions: [permission], now: now)
            return grant
        }
    }
}
