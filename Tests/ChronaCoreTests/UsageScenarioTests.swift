import Foundation
import Testing

@testable import ChronaCore

@Test func scenariosUseFilteredHistoryAndDoNotTreatIdleDaysAsObservations() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "personal.sqlite"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let date = try #require(calendar.date(from: DateComponents(year: 2024, month: 3, day: 10)))
    let now = try #require(calendar.date(byAdding: .day, value: 3, to: date))
    let cutoff = try #require(calendar.date(byAdding: .month, value: -6, to: now))
    var a = AppInfo("a", "Editor", category: "Media")
    a.tags = "Studio, Studio"
    let b = AppInfo("b", "Browser", category: "Media")
    var c = AppInfo("c", "Chat", category: "Social")
    c.tags = "Studio"
    var hidden = AppInfo("hidden", "Ignored", category: "Media")
    hidden.ignored = true
    let apps = [a, b, c, hidden, AppInfo(Confidential.id, "Private", category: "Media")]
    for app in apps { try store.save(app) }
    func log(_ id: String, _ start: Date, _ seconds: Double) throws {
        try store.save(Session(id, start, start.addingTimeInterval(seconds)))
    }
    try log(a.id, cutoff.addingTimeInterval(-10), 15)
    try log(a.id, date.addingTimeInterval(-900), 4500)
    try log(b.id, date.addingTimeInterval(23 * 3600), 1200)
    try log(c.id, date.addingTimeInterval(24 * 3600), 2100)
    try log(hidden.id, date.addingTimeInterval(25 * 3600), 120)
    try log(Confidential.id, date.addingTimeInterval(26 * 3600), 360)
    let range = DateInterval(start: date.addingTimeInterval(-3600), end: now)
    let report = Report(try store.dashboard(range), in: range, calendar: calendar)
    let study = try await store.usageStudy(report: report, scope: .category("Media"), now: now, calendar: calendar)
    #expect(Set(study.choices.map(\.id)) == ["a", "b"])
    let all = try await study.scenario(target: nil)
    #expect(all.lifetime == 5715 && all.year == 5700 && all.past == 10)
    #expect(all.baseline.samples == 3 && all.baseline.mean == 1900)
    #expect(all.comparison.end == cutoff)
    let tag = try await study.scenario(target: .tag("Studio"))
    #expect(tag.lifetime == 4515 && tag.year == 4500 && tag.baseline.mean == 1500)
    let app = try await study.scenario(target: .app(a.id))
    let following = try #require(calendar.date(byAdding: .day, value: 1, to: date))
    let previous = try #require(calendar.date(byAdding: .day, value: -1, to: date))
    #expect(app.days.map(\.id) == [following, date, previous])
    #expect(app.days.map(\.seconds) == [0, 3600, 900])
    #expect(app.days.map { $0.excess(minutes: 15) } == [0, 2700, 0])
    #expect(app.days.map { $0.saving(reduction: 0.2) } == [0, 720, 180])
    #expect(try await study.breakdown(on: following, target: .tag("Studio")).isEmpty)
    #expect(try await study.breakdown(on: following, target: nil) == [b.id: 1200])
    #expect(try await study.breakdown(on: date, target: .tag("Studio")) == [a.id: 3600])
    #expect(try await study.breakdown(on: previous, target: .app(a.id)) == [a.id: 900])
    let scenario = app.savings(days: 6, reduction: 0.2, minutes: 30)
    #expect(scenario.reduced == 1800 && scenario.capped == 3600 && scenario.daysAbove == 1)
    #expect(app.savings(days: 6, reduction: 1.5, minutes: 0).reduced == 9000)
    #expect(app.savings(days: 0, reduction: -1, minutes: 0).capped == 0)
    let work = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let empty = try await work.usageStudy(report: report, now: now, calendar: calendar)
    #expect(empty.choices.isEmpty)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await study.scenario(target: nil)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func scenarioDayDetailsUseRealSecondsOnFallBackAndAllowCancellation() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let start = try #require(calendar.date(from: DateComponents(year: 2024, month: 11, day: 3)))
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "personal.sqlite"))
    let range = DateInterval(start: start, duration: 26 * 3600)
    let app = AppInfo("editor", "Editor")
    try db.save(app)
    let report = Report(
        Archive(apps: [app], sessions: [Session(app.id, range.start, range.end)]),
        in: range, calendar: calendar)
    let study = try await db.usageStudy(report: report, now: range.end, calendar: calendar)
    let scenario = try await study.scenario(target: nil)
    #expect(scenario.days.map(\.seconds) == [3600, 90000])
    #expect(scenario.days.map { $0.excess(minutes: 1440) } == [0, 3600])
    #expect(scenario.savings(days: 2, reduction: 0, minutes: 1440).capped == 3600)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await study.breakdown(on: start, target: nil)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}
