import CryptoKit
import Foundation
import GRDB

public enum StorageIssue: Error {
    case invalidLocation, missingVolume, wrongCopy, failedVerification, imageFailed
}

/// The routing file belongs to this Mac. Databases on other volumes must already exist and match their marker.
public struct StorageRoute: Sendable {
    public struct Copy: Codable, Equatable, Sendable {
        public let folder: URL
        public let id: UUID
        public let mode: TrackingMode
        public let image: URL?
        public var database: URL { folder.appending(path: "history.sqlite") }
        fileprivate var marker: URL { folder.appending(path: "identity.json") }
        fileprivate func verify(_ expected: TrackingMode) throws {
            guard mode == expected, folder.isFileURL,
                FileManager.default.fileExists(atPath: marker.path)
            else { throw StorageIssue.missingVolume }
            let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true,
                try JSONDecoder().decode(UUID.self, from: Data(contentsOf: marker)) == id
            else { throw StorageIssue.wrongCopy }
        }
    }
    public struct Plan: Codable, Sendable {
        public fileprivate(set) var current: Copy?
        public fileprivate(set) var pending: Copy?
        public fileprivate(set) var transferDigest: Data?
        public fileprivate(set) var previous: Copy?
        public fileprivate(set) var hasPrevious = false
        public init() {}
    }
    private let standard: URL
    public let mode: TrackingMode
    public init(mode: TrackingMode, root: URL = Store.location) {
        self.mode = mode
        standard = mode.location(relativeTo: root)
    }
    private var path: URL { standard.deletingLastPathComponent().appending(path: "storage-route.json") }
    public func read() throws -> Plan {
        guard FileManager.default.fileExists(atPath: path.path) else { return Plan() }
        return try JSONDecoder().decode(Plan.self, from: Data(contentsOf: path))
    }
    private func save(_ plan: Plan) throws {
        try JSONEncoder().encode(plan).write(to: path, options: .atomic)
    }
    private func location(_ target: Copy?) throws -> URL {
        guard let target else { return standard }
        try target.verify(mode)
        let file = target.database
        guard FileManager.default.fileExists(atPath: file.path) else { throw StorageIssue.missingVolume }
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw StorageIssue.invalidLocation
        }
        let check = try Store(url: file, readOnly: true, mode: mode)
        try check.db.read { db in
            guard try String.fetchOne(db, sql: "SELECT id FROM chronaLocation") == target.id.uuidString else {
                throw StorageIssue.wrongCopy
            }
        }
        return file
    }
    public func active() throws -> URL { try location(read().current) }
    @discardableResult
    public func schedule(in folder: URL, image: URL? = nil) throws -> Copy {
        try prepare(in: folder, image: image, document: nil)
    }
    @discardableResult
    public func scheduleTransfer(_ document: TransferDocument) throws -> Copy {
        let plan = try read()
        try mode.validate(document.archive)
        let folder = try location(plan.current).deletingLastPathComponent()
        return try prepare(in: folder, image: plan.current?.image, document: document)
    }
    private static func digest(_ file: URL) throws -> Data {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hash = SHA256()
        while let data = try input.read(upToCount: 1 << 20), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        return Data(hash.finalize())
    }
    private func prepare(in folder: URL, image: URL?, document: TransferDocument?) throws -> Copy {
        var plan = try read()
        guard folder.isFileURL, plan.pending == nil,
            FileManager.default.fileExists(atPath: try location(plan.current).path)
        else { throw StorageIssue.invalidLocation }
        let info = try folder.resourceValues(forKeys: [.volumeIsLocalKey, .isDirectoryKey, .isUbiquitousItemKey])
        guard info.isDirectory == true, info.volumeIsLocal == true, info.isUbiquitousItem != true else {
            throw StorageIssue.invalidLocation
        }
        let id = UUID()
        let name = "Chrona-" + mode.rawValue + "-" + id.uuidString.prefix(8)
        let copy = Copy(
            folder: folder.appending(path: name, directoryHint: .isDirectory), id: id, mode: mode, image: image)
        try FileManager.default.createDirectory(
            at: copy.folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(id).write(to: copy.marker, options: .withoutOverwriting)
        if let document {
            var ready = false
            defer { if !ready { try? FileManager.default.removeItem(at: copy.folder) } }
            let destination = try Store(url: copy.database, mode: mode)
            try document.populate(destination, id: id)
            try destination.verifyDatabase()
            try destination.db.close()
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.database.path)
            plan.transferDigest = try Self.digest(copy.database)
            ready = true
        }
        plan.pending = copy
        try save(plan)
        return copy
    }
    public func cancel() throws {
        var plan = try read()
        plan.pending = nil
        plan.transferDigest = nil
        try save(plan)
    }
    /// Called before enabling collection. The previous file remains available for manual rollback.
    public func open() throws -> Store {
        var plan = try read()
        let file = try location(plan.current)
        guard let next = plan.pending else { return try Store(url: file, mode: mode) }
        try next.verify(mode)
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { throw StorageIssue.invalidLocation }
        let source = try Store(url: file, mode: mode)
        if let expected = plan.transferDigest {
            guard try Self.digest(next.database) == expected,
                !["-wal", "-journal"].contains(where: { manager.fileExists(atPath: next.database.path + $0) })
            else { throw StorageIssue.failedVerification }
        } else {
            guard !manager.fileExists(atPath: next.database.path) else { throw StorageIssue.invalidLocation }
            let temporary = next.folder.appending(path: UUID().uuidString + ".sqlite")
            defer { try? manager.removeItem(at: temporary) }
            try source.snapshot(to: temporary, id: next.id)
            try manager.moveItem(at: temporary, to: next.database)
        }
        let newFile = try location(next)
        let ready = try Store(url: newFile, mode: mode)
        try ready.verifyDatabase()
        try source.revoke(nil)
        try source.set("mcp", false)
        plan.previous = plan.current
        plan.hasPrevious = true
        plan.current = next
        plan.pending = nil
        plan.transferDigest = nil
        try save(plan)
        return ready
    }
    /// Use only before starting this mode, after explicit recovery confirmation.
    public func recover() throws {
        var plan = try read()
        guard plan.hasPrevious, plan.pending == nil else { throw StorageIssue.invalidLocation }
        let file = try location(plan.previous)
        guard FileManager.default.fileExists(atPath: file.path) else { throw StorageIssue.missingVolume }
        let check = try Store(url: file, readOnly: true, mode: mode)
        try check.verifyDatabase()
        let target = try Store(url: file, mode: mode)
        try target.revoke(nil)
        try target.set("mcp", false)
        let old = plan.current
        plan.current = plan.previous
        plan.previous = old
        try save(plan)
    }
}

extension Store {
    public var databaseFile: URL { URL(fileURLWithPath: db.path) }
    fileprivate func verifyDatabase() throws {
        try db.read { db in
            guard try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok",
                try Row.fetchOne(db, sql: "PRAGMA foreign_key_check") == nil,
                try db.tableExists("sessions"), try db.tableExists("settings"),
                try db.tableExists("apps")
            else { throw StorageIssue.failedVerification }
        }
    }
    private func counts() throws -> [Int] {
        let tables: [String] =
            ["apps", "sessions", "reviewedSessions"] + (mode == .personal ? ["journal"] : ["workEntries"])
        return try db.read { db in
            try tables.map { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)") ?? -1 }
        }
    }
    fileprivate func snapshot(to file: URL, id: UUID) throws {
        let copy = try Store(url: file, mode: mode)
        try db.backup(to: copy.db, pagesPerStep: 512)
        try copy.db.write { db in
            try db.execute(sql: "DELETE FROM settings WHERE key IN ('mcp','clients.v1','publicRepository.v1')")
            try db.execute(
                sql: "CREATE TABLE IF NOT EXISTS chronaLocation(id TEXT PRIMARY KEY); DELETE FROM chronaLocation")
            try db.execute(sql: "INSERT INTO chronaLocation VALUES (?)", arguments: [id.uuidString])
        }
        try copy.verifyDatabase()
        guard try counts() == copy.counts() else { throw StorageIssue.failedVerification }
        try copy.db.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

public enum EncryptedImage {
    private static func run(_ arguments: [String], password: String?) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        if let password { try input.fileHandleForWriting.write(contentsOf: Data(password.utf8) + Data([0])) }
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw StorageIssue.imageFailed }
        return data
    }
    private static func validate(_ password: String) throws {
        guard password.count >= 12, password.utf8.count <= 200,
            !password.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw ProtectionError.shortPassword }
    }
    public static func create(in folder: URL, password: String) throws -> URL {
        try validate(password)
        let info = try folder.resourceValues(forKeys: [.volumeIsLocalKey, .isUbiquitousItemKey])
        guard folder.isFileURL, info.volumeIsLocal == true, info.isUbiquitousItem != true else {
            throw StorageIssue.invalidLocation
        }
        let name = "Chrona-" + UUID().uuidString.prefix(10)
        let image = folder.appending(path: name + ".sparsebundle")
        _ = try run(
            [
                "create", "-size", "16g", "-type", "SPARSEBUNDLE", "-fs", "APFS", "-volname", name,
                "-encryption", "AES-256", "-stdinpass", image.path,
            ], password: password)
        return image
    }
    public static func mount(_ image: URL, password: String) throws -> URL {
        try validate(password)
        let data = try run(
            ["attach", "-nobrowse", "-noautoopen", "-plist", "-stdinpass", image.path], password: password)
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let items = plist["system-entities"] as? [[String: Any]],
            let path = items.compactMap({ $0["mount-point"] as? String }).first, path.hasPrefix("/Volumes/")
        else { throw StorageIssue.imageFailed }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    static func unmount(_ volume: URL) throws {
        _ = try run(["detach", volume.path], password: nil)
    }
}
