import Darwin
import Foundation
import GRDB

/// A single exact JSON filename in a user-selected local directory. Producers may replace
/// this file atomically. No other filenames are read or enumerated.
public struct PlanFeed: Codable, Sendable, Equatable, Identifiable {
    public struct Stamp: Equatable, Sendable {
        let inode: ino_t
        let bytes: off_t
        let seconds: Int
        let nanos: Int
        init(_ file: stat) {
            inode = file.st_ino
            bytes = file.st_size
            seconds = file.st_mtimespec.tv_sec
            nanos = file.st_mtimespec.tv_nsec
        }
    }
    public struct Update: Sendable {
        let id: UUID
        let batch: PlanImport
        public let stamp: Stamp
    }
    public let id: UUID
    public let device: UUID
    public let folder: ReportFolder
    public let filename: String
    public let source: PlanImport.Source
    public let project: String
    public let minutes: Int
    public private(set) var seen = Set<String>()
    public private(set) var imported = 0
    public private(set) var updated: Date?

    public init(file: URL, source: PlanImport.Source, project: String, minutes: Int, device: UUID) throws {
        id = UUID()
        guard file.isFileURL else { throw HistoryError.invalid }
        self.device = device
        self.folder = try ReportFolder(file.deletingLastPathComponent())
        self.filename = file.lastPathComponent
        self.source = source
        self.project = source.importsProjects ? "" : project
        self.minutes = minutes
        guard valid, let baseline = try read(device: device) else { throw HistoryError.invalid }
        seen = Set(baseline.batch.items.map(\.id))
    }

    private var valid: Bool {
        !filename.contains("/") && !filename.hasPrefix(".") && !filename.contains("\0")
            && filename.lowercased().hasSuffix(".json") && (1...1440).contains(minutes)
            && seen.count <= 5000 && (!source.importsProjects || project.isEmpty)
    }

    public func read(device: UUID, ignoring prior: Stamp? = nil) throws -> Update? {
        guard device == self.device, valid else { throw HistoryError.disabled }
        try Task.checkCancellation()
        return try folder.withDirectory { root in
            let fd = openat(root, filename, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw PlanImport.Issue.malformed }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
                info.st_size >= 0
            else { throw PlanImport.Issue.malformed }
            guard info.st_size <= PlanImport.limit else { throw PlanImport.Issue.large }
            let stamp = Stamp(info)
            if stamp == prior { return nil }
            guard let bytes = try handle.read(upToCount: PlanImport.limit + 1),
                bytes.count == stamp.bytes, fstat(fd, &info) == 0, Stamp(info) == stamp
            else { throw PlanImport.Issue.stale }
            try Task.checkCancellation()
            let batch = try PlanImport(data: bytes, source: source)
            guard !batch.more else { throw PlanImport.Issue.large }
            return Update(id: id, batch: batch, stamp: stamp)
        }
    }

    mutating func consume(_ update: Update, at now: Date, db: Database) throws -> Int {
        guard valid, update.id == id, update.batch.source == source else { throw HistoryError.disabled }
        let ids = Set(update.batch.items.map(\.id)).subtracting(seen)
        guard !ids.isEmpty else { return 0 }
        guard ids.count <= 50, seen.count + ids.count <= 5000 else { throw PlanImport.Issue.large }
        let count = try Store.appendPlans(
            update.batch, selection: ids, project: project, due: now,
            minutes: minutes, expectedProjects: nil, db: db)
        seen.formUnion(ids)
        imported += count
        updated = now
        return count
    }
}

extension Store {
    private static let feedKey = "planFeed.v1"

    public func planFeed() throws -> PlanFeed? {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try get(Self.feedKey, PlanFeed?.none)
    }

    public func configureFeed(_ feed: PlanFeed, remove: Bool = false) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let current = try Self.value(db, Self.feedKey, PlanFeed?.none)
            if remove {
                guard current?.id == feed.id else { throw HistoryError.disabled }
                try db.execute(sql: "DELETE FROM settings WHERE key = ?", arguments: [Self.feedKey])
            } else {
                let projects = try Self.value(db, "projects", [Project]())
                guard current == nil, feed.project.isEmpty || projects.contains(where: { $0.id == feed.project })
                else { throw PlanImport.Issue.stale }
                try Self.put(db, Self.feedKey, JSONEncoder().encode(feed))
            }
            try Self.recordAccess(
                db, client: "JSON", operation: remove ? "planning.revoke" : "planning.enable",
                permissions: [feed.source.importsProjects ? "projects.add" : "tasks.add"], now: Date())
        }
    }

    public func applyFeed(_ update: PlanFeed.Update, device: UUID, at now: Date = .now) throws -> Int {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.write { db in
            try Task.checkCancellation()
            guard var feed = try Self.value(db, Self.feedKey, PlanFeed?.none), feed.device == device else {
                throw HistoryError.disabled
            }
            let old = feed
            let count = try feed.consume(update, at: now, db: db)
            if old != feed {
                try Self.put(db, Self.feedKey, JSONEncoder().encode(feed))
                try Self.recordAccess(
                    db, client: "JSON", operation: "planning.append",
                    permissions: [feed.source.importsProjects ? "projects.add" : "tasks.add"], now: now)
            }
            try Task.checkCancellation()
            return count
        }
    }
}
