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
