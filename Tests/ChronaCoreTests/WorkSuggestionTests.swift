import Foundation
import GRDB
import Testing

@testable import ChronaCore

private let midnight = Date(timeIntervalSince1970: 1_735_689_600)
private func at(_ seconds: Double) -> Date { midnight.addingTimeInterval(seconds) }

@Test func workSuggestionsUnifyWindowsEvidenceAndFilterBeforeSelection() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    var direct = AppInfo("Draft.exe", "Draft.exe", category: "Design")
    direct.automaticCategory = true
    var loader = direct
    loader.id = "wine"
    let extra = AppInfo("demo.other", "Other")
    let projects = [
        Project("A", client: "Client", rate: 1, workspace: "Studio"),
        Project("B", client: "Client", rate: 1),
    ]
    let sessions = [
        Session(direct.id, at(-500), at(-450), project: "A"),
        Session(loader.id, at(-400), at(-350), project: "A"),
        Session(loader.id, at(-300), at(-250), project: "A"),
        Session(direct.id, at(-70), at(10), domain: "sample.invalid"),
        Session(loader.id, at(10), at(70)),
        Session(extra.id, at(70), at(80), project: "B"),
        Session(extra.id, at(80), at(90)),
    ]
    try db.restore(
        Archive(apps: [direct, loader, extra], sessions: sessions, projects: projects, mode: .professional))
    let range = DateInterval(start: at(-60), end: at(90))
    let sheet = try db.suggestions(in: range, calendar: cal)
    #expect(sheet.rows.map(\.seconds) == [60, 70, 10, 10])
    #expect(sheet.rows.map(\.evidence) == [.history, .history, .recorded, .unknown])
    #expect(sheet.rows.prefix(2).allSatisfy { $0.app == direct.id })
    #expect(try sheet.visibleRows(workspace: nil, client: nil, project: nil) == Array(sheet.rows.reversed()))
    #expect(
        try sheet.visibleRows(workspace: "Studio", client: "Client", project: nil).map(\.start) == [
            at(0), at(-60),
        ])
    #expect(try sheet.visibleRows(workspace: nil, client: "Client", project: "B").map(\.start) == [at(70)])
    #expect(try sheet.visibleRows(workspace: "Studio", client: nil, project: "B").isEmpty)
    loader.ignored = true
    try db.save(loader)
    #expect(throws: WorkError.stale) { try db.accept([at(0)], from: sheet) }
    #expect(try db.workEntries().isEmpty)
    #expect(try db.suggestions(in: range, calendar: cal).rows.count == 2)
}

@Test func workSuggestionsCancelReadAndFiltering() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let range = DateInterval(start: midnight, duration: 3600)
    let sheet = try db.suggestions(in: range)
    let read = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try db.suggestions(in: range)
    }
    let filter = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try sheet.visibleRows(workspace: nil, client: nil, project: nil)
    }
    await #expect(throws: CancellationError.self) { try await read.value }
    await #expect(throws: CancellationError.self) { try await filter.value }
}

@Test func workSuggestionsSkipUnrelatedMetadataAndFailSafelyOnInvalidDates() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    try db.save(AppInfo("demo", "Demo"))
    try db.save(Session("demo", at(0), at(60)))
    let range = DateInterval(start: midnight, duration: 3600)
    try db.db.write { db in
        try db.execute(sql: "UPDATE sessions SET context = 'invalid'")
    }
    #expect(try db.suggestions(in: range).rows.map(\.seconds) == [60])
    try db.db.write { db in
        try db.execute(sql: "UPDATE sessions SET start = ''")
    }
    #expect(throws: RowDecodingError.self) { try db.suggestions(in: range) }
}
