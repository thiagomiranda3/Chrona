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
        !name.isEmpty && name.utf8.count < 1024 && name.rangeOfCharacter(from: .controlCharacters) == nil
            && !bookmark.isEmpty && bookmark.count <= 65536 && !identity.isEmpty && identity.count <= 200
    }

    /// Only called by the explicit Reveal action. Do not mount missing disks or follow replacement files.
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
