import Foundation
import GRDB

public enum ProtectionError: LocalizedError {
    case empty, shortPassword, changed, untrusted, overlap
    public var errorDescription: String? {
        switch self {
        case .empty: "No completed sessions in that range."
        case .shortPassword: "Use at least 12 characters."
        case .changed: "History changed. Your active history has been kept."
        case .untrusted: "Cannot verify this encrypted file."
        case .overlap: "The archive overlaps existing history. Nothing was imported."
        }
    }
}
extension Backup {
    public static func openEncrypted(_ file: URL, password: String) throws -> Archive {
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, !password.isEmpty else {
            throw ProtectionError.untrusted
        }
        let data = try Data(contentsOf: file)
        guard data.starts(with: magic) else { throw ProtectionError.untrusted }
        return try decode(data, password: password)
    }

    /// Write to a private sibling and verify the actual bytes before publishing them.
    public static func writeVerified(_ data: Archive, to file: URL, password: String, replace: Bool = false) throws
    {
        guard password.count >= 12 else { throw ProtectionError.shortPassword }
        let manager = FileManager.default
        let tmp = file.deletingLastPathComponent().appending(path: ".chrona-" + UUID().uuidString)
        defer { try? manager.removeItem(at: tmp) }
        try encode(data, password: password).write(to: tmp, options: .withoutOverwriting)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
        let verified = try openEncrypted(tmp, password: password)
        guard verified.sessions == data.sessions, verified.workEntries == data.workEntries,
            verified.business == data.business, verified.routine == data.routine, verified.journal == data.journal
        else {
            throw ProtectionError.untrusted
        }
        try Task.checkCancellation()
        if replace && manager.fileExists(atPath: file.path) {
            _ = try manager.replaceItemAt(file, withItemAt: tmp)
        } else {
            try manager.moveItem(at: tmp, to: file)
        }
    }
}

extension Store {
    /// Only move completed days. Archival and retention share no deletion path.
    @discardableResult public func seal(
        before cutoff: Date, to file: URL, password: String, excluding active: String? = nil, app: String? = nil
    ) throws -> Int {
        guard cutoff <= Calendar.current.startOfDay(for: Date()) else { throw HistoryError.invalid }
        let rows = try db.read { db in
            try Session.filter(Column("end") <= cutoff).order(Column("start")).fetchAll(db).filter {
                $0.id != active && (app == nil || $0.app == app)
            }
        }
        guard !rows.isEmpty else { throw ProtectionError.empty }
        let ids = Set(rows.map(\.app))
        let archive = Archive(apps: try apps().filter { ids.contains($0.id) }, sessions: rows, mode: mode)
        try Backup.writeVerified(archive, to: file, password: password)
        let verified = try Backup.openEncrypted(file, password: password)
        guard verified.sessions == rows else { throw ProtectionError.untrusted }
        try db.write { db in
            try db.execute(sql: "PRAGMA secure_delete = ON")
            for row in rows {
                guard try Session.fetchOne(db, key: row.id) == row else { throw ProtectionError.changed }
                _ = try row.delete(db)
            }
        }
        return rows.count
    }
    /// Restore missing sessions as one transaction. Never replace a correction or live row.
    @discardableResult public func unseal(_ file: URL, password: String) throws -> Int {
        let data = try Backup.openEncrypted(file, password: password)
        try mode.validate(data)
        return try db.write { db in
            for app in data.apps where try !AppInfo.exists(db, key: app.id) { try app.insert(db) }
            var added = 0
            for row in data.sessions {
                guard row.seconds >= 0.001, row.start >= Date(timeIntervalSince1970: 0), row.end <= Date.now else {
                    throw HistoryError.invalid
                }
                if let current = try Session.fetchOne(db, key: row.id) {
                    guard current == row else { throw ProtectionError.overlap }
                    continue
                }
                guard
                    try Session.filter(Column("end") > row.start && Column("start") < row.end).fetchCount(db) == 0
                else { throw ProtectionError.overlap }
                try row.insert(db)
                added += 1
            }
            return added
        }
    }
}

public struct DeviceSummary: Sendable {
    public struct Device: Sendable, Identifiable {
        public let id: String
        public let total: Double
        public let updated: Date
    }
    public let devices: [Device]
    public let unreadable: Int
    public let total: Double
    public let overlap: Double
    public let top: [String: Double]
    public let names: [String: String]

    /// Sweep start/end events. Local activity wins ties, then stable device identifier.
    /// One second of wall time contributes at most one second to the combined ranking.
    public init(_ sources: [(String, Date, Archive)], in range: DateInterval, unreadable: Int = 0) {
        var events: [(Date, Int, String?)] = []
        var labels: [String: String] = [:]
        var list: [Device] = []
        var seen = Set<String>()
        for (id, date, data) in sources where seen.insert(id).inserted {
            var seconds = 0.0
            for app in data.apps where labels[app.id] == nil { labels[app.id] = app.name }
            for row in data.sessions {
                guard let s = row.clipped(to: range) else { continue }
                events.append((s.start, list.count, s.app))
                events.append((s.end, list.count, nil))
                seconds += s.seconds
            }
            list.append(Device(id: id, total: seconds, updated: date))
        }
        events.sort { $0.0 == $1.0 ? ($0.2 == nil && $1.2 != nil) : $0.0 < $1.0 }
        var active: [Int: String] = [:]
        var counts: [String: Double] = [:]
        var cursor = range.start
        for (date, device, app) in events {
            if let index = active.keys.min(), let winner = active[index] {
                counts[winner, default: 0] += date.timeIntervalSince(cursor)
            }
            active[device] = app
            cursor = date
        }
        devices = list
        names = labels
        top = counts
        total = counts.values.reduce(0, +)
        overlap = max(0, list.reduce(0) { $0 + $1.total } - total)
        self.unreadable = unreadable
    }
}
public enum SyncIssue: Error { case conflictingVersion, downloading, unverified }

public enum PrivateSync {
    private static func check(_ file: URL) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let info = try file.resourceValues(forKeys: [
            .isSymbolicLinkKey, .isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
            .ubiquitousItemHasUnresolvedConflictsKey,
        ])
        guard info.isSymbolicLink != true, info.isRegularFile == true else { throw SyncIssue.unverified }
        if info.ubiquitousItemHasUnresolvedConflicts == true { throw SyncIssue.conflictingVersion }
        if info.isUbiquitousItem == true, let status = info.ubiquitousItemDownloadingStatus, status != .current {
            try FileManager.default.startDownloadingUbiquitousItem(at: file)
            throw SyncIssue.downloading
        }
    }

    private static func change(_ file: URL, mode: TrackingMode, password: String, data: Archive?) throws {
        try check(file)
        var error: NSError?
        var result: Result<Void, Error>?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(
            writingItemAt: file, options: data == nil ? .forDeleting : .forReplacing, error: &error
        ) { target in
            result = Result {
                try Task.checkCancellation()
                guard target.standardizedFileURL == file.standardizedFileURL else { throw SyncIssue.unverified }
                if FileManager.default.fileExists(atPath: target.path) {
                    try check(target)
                    do { try mode.validate(Backup.openEncrypted(target, password: password)) } catch {
                        throw SyncIssue.unverified
                    }
                } else if data == nil {
                    return
                }
                if let data {
                    try Backup.writeVerified(data, to: target, password: password, replace: true)
                } else {
                    try Task.checkCancellation()
                    try FileManager.default.removeItem(at: target)
                }
            }
        }
        if let error { throw error }
        guard let result else { throw SyncIssue.unverified }
        try result.get()
    }

    public static func withdraw(folder: URL, device: UUID, mode: TrackingMode, password: String) throws {
        let own = folder.appending(path: device.uuidString + "." + mode.syncExtension)
        try change(own, mode: mode, password: password, data: nil)
    }

    public static func share(_ local: Archive, folder: URL, device: UUID, password: String, range: DateInterval)
        throws -> DeviceSummary
    {
        let id = device.uuidString
        let mode = local.mode ?? .personal
        let own = folder.appending(path: id + "." + mode.syncExtension)
        let rows = local.sessions.compactMap { $0.clipped(to: range) }.map { row in
            var copy = row
            copy.project = ""
            copy.domain = ""
            copy.context = nil
            copy.purpose = nil
            copy.reason = "sync"
            return copy
        }
        let used = Set(rows.map(\.app))
        let data = Archive(
            apps: local.apps.filter { used.contains($0.id) }.map { AppInfo($0.id, $0.name) }, sessions: rows,
            mode: mode)
        try change(own, mode: mode, password: password, data: data)
        var sources = [(id, Date.now, data)]
        var failures = 0
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where file.pathExtension == mode.syncExtension {
            try Task.checkCancellation()
            guard let other = UUID(uuidString: file.deletingPathExtension().lastPathComponent)?.uuidString,
                other != id
            else { continue }
            do {
                try check(file)
                let archive = try Backup.openEncrypted(file, password: password)
                try mode.validate(archive)
                let updated =
                    try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                    ?? .distantPast
                sources.append((other, updated, archive))
            } catch { failures += 1 }
        }
        return DeviceSummary(sources, in: range, unreadable: failures)
    }
}
