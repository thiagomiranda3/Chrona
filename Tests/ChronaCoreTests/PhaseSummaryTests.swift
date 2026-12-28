import Foundation
import Testing

@testable import ChronaCore

@Test func phaseStreamMatchesDashboardAcrossGapsGroupsMidnightAndDST() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "personal.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let start = try #require(cal.date(from: DateComponents(year: 2025, month: 11, day: 2)))
    let end = try #require(cal.date(byAdding: .day, value: 2, to: start))
    var a = AppInfo("a", "A", category: "Creation")
    var b = AppInfo("b", "B", category: "Creation")
    a.groupName = "Studio"
    b.groupName = "Studio"
    var hidden = AppInfo("hidden", "Hidden", category: "Other")
    hidden.ignored = true
    let c = AppInfo("c", "C", category: "Reading")
    for item in [a, b, c, hidden] { try db.save(item) }
    func log(_ app: AppInfo, _ from: Double, _ to: Double) throws {
        try db.save(Session(app.id, start.addingTimeInterval(from), start.addingTimeInterval(to)))
    }
    try log(a, -30, 900)
    try log(b, 900.5, 1800)
    try log(c, 1800, 2400)
    try log(hidden, 2400, 3600)
    try log(a, 3600, 90500)
    try log(c, 90501, 91000)
    try log(a, 91000, 200000)
    let phase = JournalEntry(.phase, start: start, end: end, text: "Phase")
    let now = end.addingTimeInterval(-600)
    let summary = try PhaseSummary(store: db, phase: phase, focus: 25, now: now, calendar: cal)
    let span = DateInterval(start: start, end: now)
    let visible = try db.dashboard(span).sessions.filter { $0.app != hidden.id }
    let expected = Report(Archive(apps: [a, b, c], sessions: visible), in: span, calendar: cal, focusMinutes: 25)
    #expect(summary.total == expected.total)
    #expect(summary.applications == expected.apps && summary.categories == expected.categories)
    #expect(summary.focus == expected.focusSeconds)
    #expect(summary.switches == expected.switches && summary.switches == 3)
    #expect(summary.days == expected.daily.count && summary.length == 2)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try PhaseSummary(store: db, phase: phase, focus: 25, now: now)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func phaseChangesCompareCivilDayAveragesAndIncludeNewOrMissingApps() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "personal.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "UTC"))
    let start = Date(timeIntervalSince1970: 86400)
    let mid = start.addingTimeInterval(2 * 86400)
    let end = mid.addingTimeInterval(86400)
    try db.save(AppInfo("a", "A", category: "Design"))
    try db.save(AppInfo("b", "B", category: "Design"))
    try db.save(Session("a", start, start.addingTimeInterval(1800)))
    try db.save(Session("b", mid, mid.addingTimeInterval(1200)))
    let left = try PhaseSummary(
        store: db, phase: JournalEntry(.phase, start: start, end: mid, text: "A"),
        focus: 25, now: end, calendar: cal)
    let right = try PhaseSummary(
        store: db, phase: JournalEntry(.phase, start: mid, end: end, text: "B"),
        focus: 25, now: end, calendar: cal)
    let apps = try right.changes(from: left, byApp: true)
    #expect(apps.map(\.id) == ["b", "a"])
    #expect(apps.map(\.difference) == [1200, -900])
    #expect(try right.changes(from: left, byApp: false).map(\.difference) == [300])
    #expect(try left.changes(from: right, byApp: false).map(\.difference) == [-300])
}
