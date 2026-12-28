import Foundation
import Testing

@testable import ChronaCore

@Test func automaticPlanImportsSkipExistingAndStayRevocable() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: dir.appending(path: "home.sqlite"))
    let file = dir.appending(path: "inbox.json")
    func replace(_ count: Int) throws {
        let rows = (0..<count).map { ["id": "item-\($0)", "title": "Task \($0)"] }
        try JSONSerialization.data(withJSONObject: ["results": rows]).write(to: file, options: .atomic)
    }
    try replace(1)
    let device = UUID()
    let rule = try PlanFeed(file: file, source: .tasks, project: "", minutes: 45, device: device)
    #expect(throws: ModeError.wrongHistory) { try home.configureFeed(rule) }
    #expect(throws: HistoryError.disabled) { try rule.read(device: UUID()) }
    try db.configureFeed(rule)
    let first = try #require(try rule.read(device: device))
    #expect(try rule.read(device: device, ignoring: first.stamp) == nil)
    #expect(try db.applyFeed(first, device: device) == 0)
    try replace(3)
    let second = try #require(try rule.read(device: device, ignoring: first.stamp))
    #expect(throws: HistoryError.disabled) { try db.applyFeed(second, device: UUID()) }
    #expect(try db.applyFeed(second, device: device) == 2)
    #expect(try db.applyFeed(second, device: device) == 0)
    let book = try db.business()
    #expect(book.plans.map(\.title) == ["Task 1", "Task 2"])
    #expect(book.plans.allSatisfy { $0.minutes == 45 })
    #expect(try db.workEntries().isEmpty)
    try replace(55)
    let oversized = try #require(try rule.read(device: device))
    #expect(throws: PlanImport.Issue.large) { try db.applyFeed(oversized, device: device) }
    #expect(try db.business() == book)
    try db.configureFeed(rule, remove: true)
    #expect(throws: HistoryError.disabled) { try db.applyFeed(second, device: device) }
    #expect(try db.planFeed() == nil)
    #expect(try db.accesses().map(\.operation) == ["planning.revoke", "planning.append", "planning.enable"])
}

@Test func automaticPlanImportsRejectReplacedFoldersAndLinkSwaps() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    let dir = root.appending(path: "source")
    let file = dir.appending(path: "projects.json")
    let saved = root.appending(path: "saved.json")
    let bytes = Data(#"{"results":[]}"#.utf8)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    try bytes.write(to: file)
    let device = UUID()
    let grant = try PlanFeed(file: file, source: .projects, project: "", minutes: 30, device: device)
    try db.configureFeed(grant)
    try Data(#"{"results":[{"id":"A","name":"New"}]}"#.utf8).write(to: file, options: .atomic)
    let batch = try #require(try grant.read(device: device))
    #expect(try db.applyFeed(batch, device: device) == 1)
    #expect(try db.get("projects", [Project]()) == [Project("New", client: "", rate: 0)])
    try FileManager.default.moveItem(at: file, to: saved)
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: saved)
    #expect(throws: PlanImport.Issue.malformed) { try grant.read(device: device) }
    try FileManager.default.moveItem(at: dir, to: root.appending(path: "old"))
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    try bytes.write(to: file)
    #expect(throws: HistoryError.disabled) { try grant.read(device: device) }
    try db.clearHistory()
    #expect(try db.planFeed() == nil)
}

@Test func planFeedSkipsManualImportsAndRequiresCompletePages() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let file = dir.appending(path: "tasks.json")
    let device = UUID()
    try Data(#"{"results":[],"has_more":true}"#.utf8).write(to: file)
    #expect(throws: PlanImport.Issue.large) {
        try PlanFeed(file: file, source: .tasks, project: "", minutes: 30, device: device)
    }
    try Data(#"{"results":[]}"#.utf8).write(to: file)
    let rule = try PlanFeed(file: file, source: .tasks, project: "", minutes: 30, device: device)
    try db.configureFeed(rule)
    try Data(#"{"results":[{"id":"x","title":"Review"},{"id":"y","title":"Delivery"}]}"#.utf8).write(to: file)
    let update = try #require(try rule.read(device: device))
    let item = try #require(update.batch.items.first)
    try db.importPlans(
        update.batch, selection: [item.id], project: "", due: .now, minutes: 10, expectedProjects: [])
    #expect(try db.applyFeed(update, device: device) == 1)
    #expect(try db.business().plans.map(\.minutes) == [10, 30])
    #expect(try db.planFeed()?.seen.count == 2)
    let archive = try db.history()
    try db.restore(archive)
    #expect(try db.planFeed() == nil)
    #expect(try db.business().plans.count == 2)
}
