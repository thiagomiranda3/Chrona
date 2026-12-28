import Foundation
import GRDB

/// The open document contains records, never a credential, device path or active permission.
public struct TransferDocument: Codable, Sendable {
    public let version: Int
    public let created: Date
    public let archive: Archive
    public let reviewed: [String]
    public let timeOff: [TimeOff]
    public let categoryTrend: [CategoryCheckpoint]
    public let storageTrend: [StorageReading]
    public let access: [AccessEvent]
    public let inventory: InventoryLog?
    public let recap: LocalRecap?
    public let smartReminders: [SmartReminder]?
    private var inactiveReminders: [SmartReminder]? {
        smartReminders?.map { value in
            var rule = value
            rule.enabled = false
            rule.reveal = false
            return rule
        }
    }
    public let counts: [String: Int]
    private static let header = Data("ChronaTransfer1".utf8)
    public var mode: TrackingMode { archive.mode ?? .personal }

    fileprivate init(store: Store, db: Database) throws {
        version = 1
        created = .now
        archive = try store.records(db)
        reviewed = try String.fetchAll(db, sql: "SELECT id FROM reviewedSessions ORDER BY id")
        timeOff = try Store.value(db, "timeOff", [])
        categoryTrend = try Store.value(db, "categoryCheckpoints", [])
        storageTrend = try Store.value(db, "storageTrend", [])
        access = try Store.value(db, "access.v1", [])
        inventory = try Store.value(db, "inventory", nil)
        recap = try Store.value(db, "ruleRecap", nil)
        let rules = try Store.value(db, "reminders.v1", [SmartReminder]())
        smartReminders = rules.isEmpty ? nil : rules
        var totals = [String: Int]()
        if let smartReminders { totals["smartReminders"] = smartReminders.count }
        let tables: [String] =
            ["apps", "sessions", "reviewedSessions"] + (store.mode == .personal ? ["journal"] : ["workEntries"])
        for table in tables { totals[table] = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") }
        counts = totals
        try validate()
    }
    private func validate() throws {
        var expected = [
            "apps": archive.apps.count, "sessions": archive.sessions.count, "reviewedSessions": reviewed.count,
        ]
        if mode == .personal {
            expected["journal"] = archive.journal?.count
            if let smartReminders { expected["smartReminders"] = smartReminders.count }
        } else {
            expected["workEntries"] = archive.workEntries?.count
        }
        guard version == 1, archive.mode != nil, counts == expected,
            Set(reviewed).count == reviewed.count, Set(reviewed).isSubset(of: Set(archive.sessions.map(\.id))),
            access.count <= 100, storageTrend.count <= 30, categoryTrend.count <= 2,
            Store.validReminders(smartReminders ?? []), smartReminders?.isEmpty != true,
            mode == .personal || (inventory == nil && recap == nil && timeOff.isEmpty && smartReminders == nil)
        else { throw StorageIssue.failedVerification }
    }
    public func write(to file: URL, password: String?) throws {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let json = try encoder.encode(self)
        let data: Data
        if let password {
            guard password.count >= 12 else { throw ProtectionError.shortPassword }
            data = try Self.header + Backup.seal(json, password: password)
        } else {
            data = json
        }
        let temporary = file.deletingLastPathComponent().appending(path: ".chrona-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try data.write(to: temporary, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        let reread = try Data(contentsOf: temporary)
        guard reread == data else { throw StorageIssue.failedVerification }
        if let password {
            let decoded = try Self.decode(reread, password: password)
            guard decoded.counts == counts, decoded.mode == mode else { throw StorageIssue.failedVerification }
        } else {
            try JSONDecoder().decode(Self.self, from: reread).validate()
        }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: temporary, to: file)
    }
    public static func decode(_ data: Data, password: String) throws -> Self {
        guard data.starts(with: header + Backup.magic), password.count >= 12 else {
            throw ProtectionError.untrusted
        }
        let json = try Backup.open(Data(data.dropFirst(header.count)), password: password)
        let document = try JSONDecoder().decode(Self.self, from: json)
        try document.validate()
        return document
    }

    /// Restore only into a new, private staging store. Inventory is historical and requires new opt-in.
    func populate(_ target: Store, id: UUID) throws {
        try validate()
        try target.mode.validate(archive)
        try target.restore(archive)
        try target.db.write { db in
            try db.execute(sql: "CREATE TABLE chronaLocation(id TEXT PRIMARY KEY)")
            try db.execute(sql: "INSERT INTO chronaLocation VALUES (?)", arguments: [id.uuidString])
            for value in reviewed {
                try db.execute(sql: "INSERT INTO reviewedSessions VALUES (?)", arguments: [value])
            }
            let encoder = JSONEncoder()
            try Store.put(db, "transferArrival", encoder.encode(true))
            try Store.put(db, "categoryCheckpoints", encoder.encode(categoryTrend))
            try Store.put(db, "storageTrend", encoder.encode(storageTrend))
            try Store.put(db, "access.v1", encoder.encode(access))
            if target.mode == .personal {
                try Store.put(db, "timeOff", encoder.encode(timeOff))
                if let inactiveReminders { try Store.put(db, "reminders.v1", encoder.encode(inactiveReminders)) }
                if let recap { try Store.put(db, "ruleRecap", encoder.encode(recap)) }
                if let inventory {
                    try Store.put(db, "inventory", encoder.encode(inventory))
                    try Store.put(db, "inventoryPaused", encoder.encode(true))
                }
            }
        }
        let checked = try target.document()
        guard checked.counts == counts, checked.reviewed == reviewed, checked.mode == mode,
            checked.archive.sessions == archive.sessions, checked.smartReminders == inactiveReminders,
            checked.archive.workEntries == archive.workEntries, checked.archive.journal == archive.journal
        else { throw StorageIssue.failedVerification }
    }
}

extension Store {
    public func document() throws -> TransferDocument {
        try db.read { try TransferDocument(store: self, db: $0) }
    }
}
