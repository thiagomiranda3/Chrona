import Foundation
import GRDB
import Testing

@testable import ChronaCore

private func routingFixture(_ body: (URL, URL) throws -> Void) throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(root, root.appending(path: "source/history.sqlite"))
}

@Test func portableSwitchReadsLatestSnapshotValidatesAndCanRollBack() throws {
    try routingFixture { folder, file in
        for mode in TrackingMode.allCases {
            let route = StorageRoute(mode: mode, root: file)
            let source = try route.open()
            let original = try route.active()
            try source.save(AppInfo("one", "Sample"))
            try source.set("mcp", true)
            _ = try source.grant("Reader", scopes: [.totals], days: 7, lifetime: 1)
            let unused = try route.schedule(in: folder)
            try route.cancel()
            #expect(!FileManager.default.fileExists(atPath: unused.database.path))
            let target = try route.schedule(in: folder)
            #expect(try route.active() == original)
            let sample = Session("one", Date(timeIntervalSince1970: 10), Date(timeIntervalSince1970: 70))
            try source.save(sample)
            try source.db.close()
            let migrated = try route.open()
            #expect(try route.active() == target.database)
            #expect(try migrated.history().sessions == [sample])
            #expect(try migrated.clients().isEmpty)
            #expect(try !migrated.get("mcp", false))
            try migrated.save(AppInfo("two", "Later"))
            try migrated.db.close()
            let off = folder.appending(path: "missing")
            try FileManager.default.moveItem(at: target.folder, to: off)
            #expect(throws: StorageIssue.self) { try route.open() }
            #expect(!FileManager.default.fileExists(atPath: target.folder.path))
            try route.recover()
            #expect(try route.active() == original)
            #expect(try route.open().apps().count == 1)
            try FileManager.default.moveItem(at: off, to: target.folder)
            try route.recover()
            #expect(try route.open().apps().count == 2)
            try FileManager.default.removeItem(at: target.database)
            _ = try Store(url: target.database, mode: mode)
            #expect(throws: (any Error).self) { try route.active() }
        }
    }
}

@Test func migrationRefusesOccupiedTargetsWithoutReplacingTheSource() throws {
    try routingFixture { folder, file in
        let route = StorageRoute(mode: .personal, root: file)
        let source = try route.open()
        try source.save(AppInfo("sample", "Example"))
        let destination = try route.schedule(in: folder)
        let data = Data("other content".utf8)
        try data.write(to: destination.database)
        #expect(throws: StorageIssue.self) { try route.open() }
        #expect(try Data(contentsOf: destination.database) == data)
        #expect(try route.active() == file)
        try route.cancel()
        #expect(try route.open().apps().count == 1)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_TEST_IMAGE"] == "1"))
func encryptedImageEjectUnlockAndRecover() throws {
    try routingFixture { folder, file in
        let password = UUID().uuidString
        let route = StorageRoute(mode: .personal, root: file)
        let source = try route.open()
        try source.save(AppInfo("sample", "Example"))
        try source.db.close()
        let image = try EncryptedImage.create(in: folder, password: password)
        var mounted: URL?
        defer { if let mounted { try? EncryptedImage.unmount(mounted) } }
        let first = try EncryptedImage.mount(image, password: password)
        mounted = first
        try route.schedule(in: first, image: image)
        let copy = try route.open()
        #expect(try copy.apps().first?.id == "sample")
        try copy.db.close()
        try EncryptedImage.unmount(first)
        mounted = nil
        #expect(throws: StorageIssue.self) { try route.open() }
        #expect(throws: StorageIssue.self) { try EncryptedImage.mount(image, password: UUID().uuidString) }
        let second = try EncryptedImage.mount(image, password: password)
        mounted = second
        let reopened = try route.open()
        #expect(try reopened.apps().first?.id == "sample")
        try reopened.db.close()
        try EncryptedImage.unmount(second)
        mounted = nil
        try route.recover()
        #expect(try route.active() == file)
    }
}

@Test func openRecordsAndEncryptedTransferVerifyWithoutReplacingCurrentMac() throws {
    try routingFixture { folder, file in
        let source = try Store(url: file)
        try source.save(AppInfo("one", "Notes"))
        let row = Session("one", Date(timeIntervalSince1970: 100), Date(timeIntervalSince1970: 110))
        try source.save(row)
        try source.db.write { try $0.execute(sql: "INSERT INTO reviewedSessions VALUES (?)", arguments: [row.id]) }
        try source.setInventory(["one": "1"])
        var reminder = SmartReminder("Test reminder")
        reminder.reveal = true
        try source.saveReminders([reminder], replacing: [])
        try source.set("mcp", true)
        let key = try source.grant("Example", scopes: [.totals], days: 1, lifetime: 1)
        _ = try source.dataset(LocalQuery(.total), key: key)
        let raw = folder.appending(path: "all.json")
        let encrypted = folder.appending(path: "mac.chronamove")
        let password = UUID().uuidString
        let doc = try source.document()
        try doc.write(to: raw, password: nil)
        try doc.write(to: encrypted, password: password)
        let json = try String(contentsOf: raw, encoding: .utf8)
        #expect(json.contains("Notes") && !json.contains(key) && !json.contains("digest") && !json.contains("mcp"))
        #expect(throws: (any Error).self) { try doc.write(to: raw, password: nil) }
        let bytes = try Data(contentsOf: encrypted)
        #expect(bytes.range(of: Data("Notes".utf8)) == nil)
        #expect(throws: (any Error).self) { try TransferDocument.decode(bytes.dropLast(), password: password) }
        let verified = try TransferDocument.decode(bytes, password: password)
        #expect(verified.access.count == 1 && verified.reviewed == [row.id])
        #expect(verified.smartReminders == [reminder])
        #expect(verified.counts["smartReminders"] == 1)
        let target = folder.appending(path: "new/history.sqlite")
        let route = StorageRoute(mode: .personal, root: target)
        let other = StorageRoute(mode: .professional, root: target)
        #expect(throws: ModeError.self) { try other.scheduleTransfer(verified) }
        let before = try route.open()
        try before.save(AppInfo("previous", "Previous"))
        try before.db.close()
        let staged = try route.scheduleTransfer(verified)
        #expect(try route.active() == target)
        try Data("changed".utf8).write(to: staged.database)
        #expect(throws: StorageIssue.failedVerification) { try route.open() }
        #expect(try route.active() == target)
        try route.cancel()
        try route.scheduleTransfer(verified)
        let ready = try route.open()
        #expect(try ready.document().counts == verified.counts)
        #expect(try ready.document().inventory != nil)
        #expect(try ready.inventoryLog() == nil)
        reminder.enabled = false
        reminder.reveal = false
        #expect(try ready.smartReminders() == [reminder])
        #expect(try !ready.get("mcp", false))
        #expect(try ready.clients().isEmpty)
        #expect(try ready.history().sessions == [row])
        try ready.db.close()
        try route.recover()
        #expect(try route.open().apps().first?.id == "previous")
    }
}

@Test func professionalTransferKeepsTaskLedgerSeparateFromTheDestination() throws {
    try routingFixture { folder, file in
        let original = try StorageRoute(mode: .professional, root: file).open()
        let row = try original.saveWork(
            WorkEntry(
                title: "Plan", project: "", start: Date(timeIntervalSince1970: 120),
                end: Date(timeIntervalSince1970: 170), timed: true))
        let doc = try original.document()
        let root = folder.appending(path: "target/history.sqlite")
        let route = StorageRoute(mode: .professional, root: root)
        let empty = try route.open()
        try empty.db.close()
        try route.scheduleTransfer(doc)
        let imported = try route.open()
        #expect(try imported.workEntries() == [row])
        #expect(try imported.history().sessions.isEmpty)
        #expect(try imported.get("transferArrival", false))
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}
