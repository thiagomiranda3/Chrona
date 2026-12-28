import Foundation
import Testing

@testable import ChronaCore

@Test func timesheetSnapshotExcludesRunningRowsAndClipsSelectedLabels() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: dir.appending(path: "personal.sqlite"))
    let project = Project("Design", client: "Client", rate: 120)
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let span = DateInterval(start: start, duration: 3600)
    func entry(_ offset: Double, team: String) throws -> WorkEntry {
        let begin = start.addingTimeInterval(offset)
        return try db.saveWork(
            WorkEntry(
                title: "Test", project: project.id, start: begin,
                end: begin.addingTimeInterval(600), billable: true, tags: "Test", team: team))
    }
    let first = try entry(-300, team: "Blue")
    _ = try entry(600, team: "Green")
    let running = try entry(1200, team: "Running")
    _ = try entry(3600, team: "Outside")
    let (book, sheet) = try await db.timesheetSnapshot(
        projects: [project], range: span, running: running.id, team: "Blue", tag: "Test")
    #expect(sheet.rows.map(\.id) == [first.id] && sheet.seconds == 300)
    #expect(sheet.billable == 300 && sheet.partial && sheet.pending.isEmpty)
    #expect(sheet.teams == ["Blue", "Green"])
    #expect(try db.business() == book)
    let (_, all) = try await db.timesheetSnapshot(projects: [project], range: nil, running: nil)
    #expect(all.seconds == 2400 && all.rows.count == 4)
    await #expect(throws: ModeError.wrongHistory) {
        try await personal.timesheetSnapshot(projects: [], range: nil, running: nil)
    }
    let stopped = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await db.timesheetSnapshot(projects: [], range: nil, running: nil)
    }
    await #expect(throws: CancellationError.self) { try await stopped.value }
}

@Test func timesheetCanCancelDuringDaySplittingAndBeforeExcludedRowsFinish() throws {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let row = WorkEntry(title: "Long", project: "A", start: start, end: start.addingTimeInterval(86400 * 7))
    for sample in [[row], Array(repeating: row, count: 1024)] {
        var calls = 0
        #expect(throws: CancellationError.self) {
            try Timesheet(
                entries: sample, projects: [], book: BusinessBook(), range: nil,
                project: sample.count == 1 ? "A" : "B",
                check: {
                    calls += 1
                    if calls == 4 { throw CancellationError() }
                })
        }
        #expect(calls == 4)
    }
}
