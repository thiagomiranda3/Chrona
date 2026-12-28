import Darwin
import Foundation
import GRDB

/// A user-chosen bookmark on this Mac, kept outside transferable plan metadata.
public struct PlanFile: Codable, Equatable, Identifiable, Sendable {
    public enum Failure: Error { case unsupported, missing, duplicate, limit }
    public let id: UUID
    public let name: String
    private let bookmark: Data
    private let identity: String

    private static func fileIdentity(_ url: URL) throws -> String {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else {
            throw Failure.unsupported
        }
        let info = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .volumeIsLocalKey, .volumeUUIDStringKey,
        ])
        guard info.isRegularFile == true, info.isSymbolicLink == false, info.volumeIsLocal == true,
            let volume = info.volumeUUIDString,
            let inode = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber
        else { throw Failure.unsupported }
        return volume + "/" + inode.stringValue
    }

    public init(url: URL) throws {
        id = UUID()
        name = url.lastPathComponent
        identity = try Self.fileIdentity(url)
        bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        guard valid else { throw Failure.unsupported }
    }

    private var valid: Bool {
        !name.isEmpty && !name.contains("/") && name != "." && name != ".." && name.utf8.count < 1024
            && name.rangeOfCharacter(from: .controlCharacters) == nil
            && !bookmark.isEmpty && bookmark.count <= 65536 && !identity.isEmpty && identity.count <= 200
    }

    /// Called only for explicit Reveal or Copy actions. Do not mount missing disks or follow replacement files.
    public func resolve() throws -> URL {
        var stale = false
        let url = try URL(
            resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
            relativeTo: nil, bookmarkDataIsStale: &stale)
        guard try Self.fileIdentity(url) == identity else { throw Failure.missing }
        return url
    }

    public static func validate(_ files: [Self]) throws {
        guard files.count <= 12 else { throw Failure.limit }
        guard files.allSatisfy(\.valid) else { throw Failure.unsupported }
        guard Set(files.map(\.identity)).count == files.count, Set(files.map(\.id)).count == files.count
        else { throw Failure.duplicate }
    }
}

public struct PlanFileEdit: Sendable {
    let planID: String
    let old: [PlanFile]
    let files: [PlanFile]
    public init(planID: String, replacing old: [PlanFile], with files: [PlanFile]) {
        self.planID = planID
        self.old = old
        self.files = files
    }
}

extension Store {
    private static func fileKey(_ planID: String) -> String { "planFiles.v1." + planID }

    public func planFiles(for id: String) throws -> [PlanFile] {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard UUID(uuidString: id) != nil else { throw WorkError.invalid }
        let files: [PlanFile] = try get(Self.fileKey(id), [])
        try PlanFile.validate(files)
        return files
    }

    static func updatePlanFiles(_ db: Database, old: BusinessBook, new: BusinessBook, edit: PlanFileEdit?) throws {
        guard edit != nil || old.plans != new.plans else { return }
        let keep = Set(new.plans.map(\.id))
        for plan in old.plans where !keep.contains(plan.id) {
            try db.execute(sql: "DELETE FROM settings WHERE key=?", arguments: [fileKey(plan.id)])
        }
        guard let edit else { return }
        let key = fileKey(edit.planID)
        guard keep.contains(edit.planID), try value(db, key, [PlanFile]()) == edit.old else {
            throw BillingError.stale
        }
        try PlanFile.validate(edit.files)
        if edit.files.isEmpty {
            try db.execute(sql: "DELETE FROM settings WHERE key=?", arguments: [key])
        } else {
            try put(db, key, JSONEncoder().encode(edit.files))
        }
    }
}

extension PlanFile {
    /// Publish the selection as one new directory. Never replace a previous export.
    public static func exportCopies(_ files: [Self], to folder: ReportFolder) throws -> URL {
        try validate(files)
        guard !files.isEmpty else { throw Failure.unsupported }
        return try folder.withDirectory { parent in
            try Task.checkCancellation()
            let token = UUID().uuidString
            let temporary = ".chrona-" + token
            let result = "Chrona Files " + token.prefix(8)
            guard mkdirat(parent, temporary, 0o700) == 0 else { throw CocoaError(.fileWriteUnknown) }
            let directory = openat(parent, temporary, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard directory >= 0 else {
                unlinkat(parent, temporary, AT_REMOVEDIR)
                throw CocoaError(.fileWriteUnknown)
            }
            defer { close(directory) }
            var created = [String]()
            do {
                for file in files {
                    try Task.checkCancellation()
                    try file.copy(into: directory, created: &created)
                }
                try Task.checkCancellation()
                guard renameatx_np(parent, temporary, parent, String(result), UInt32(RENAME_EXCL)) == 0 else {
                    throw CocoaError(.fileWriteUnknown)
                }
                return URL(fileURLWithPath: folder.path).appendingPathComponent(String(result), isDirectory: true)
            } catch {
                for name in created { unlinkat(directory, name, 0) }
                unlinkat(parent, temporary, AT_REMOVEDIR)
                throw error
            }
        }
    }

    private func copy(into directory: Int32, created: inout [String]) throws {
        let url = try resolve()
        guard url.lastPathComponent == name else { throw Failure.missing }
        let source = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard source >= 0 else { throw Failure.missing }
        defer { close(source) }
        var before = stat()
        guard fstat(source, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
            identity.hasSuffix("/" + String(before.st_ino)), try Self.fileIdentity(url) == identity
        else { throw Failure.missing }
        for index in 1...13 {
            let output = index == 1 ? name : "\(index)-" + name
            let target = openat(directory, output, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            if target < 0 && errno == EEXIST { continue }
            guard target >= 0 else { throw CocoaError(.fileWriteUnknown) }
            created.append(output)
            defer { close(target) }
            var after = stat()
            guard fcopyfile(source, target, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_XATTR)) == 0,
                fstat(source, &after) == 0, before.st_size == after.st_size,
                before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
                before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec
            else { throw CocoaError(.fileWriteUnknown) }
            return
        }
        throw Failure.duplicate
    }
}
