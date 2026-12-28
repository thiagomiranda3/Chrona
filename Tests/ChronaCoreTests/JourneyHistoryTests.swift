import Foundation
import Testing

@testable import ChronaCore

@Test func journeySearchFindsTagsAndLocalCategoriesAndSortsReturns() {
    var first = AppInfo("sample.edit", "Editor", category: "Development")
    first.tags = "Trabalho, Revisão"
    let second = AppInfo("sample.read", "Reader", category: "Books")
    let apps = [first, second]
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    func at(_ day: Int) -> Date { start.addingTimeInterval(86400 * Double(day)) }
    let rows = [
        Session(first.id, at(0), at(0).addingTimeInterval(10)),
        Session(second.id, at(1), at(1).addingTimeInterval(120)),
        Session(first.id, at(4), at(4).addingTimeInterval(10)),
    ]
    let report = Report(Archive(apps: apps, sessions: rows))
    func ids(_ order: Report.JourneyOrder, _ query: String = "") -> [String] {
        report.journeyIDs(
            order: order, query: query, apps: Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        ) {
            $0 == "Development" ? "Desenvolvimento" : "Livros"
        }
    }
    #expect(ids(.duration) == [second.id, first.id])
    for order in [Report.JourneyOrder.first, .recent, .returns, .activeDays, .absence] {
        #expect(ids(order) == [first.id, second.id])
    }
    #expect(ids(.first, "revisao desenvol") == [first.id])
    #expect(ids(.first, "sample.read livros") == [second.id])
    #expect(ids(.first, "missing").isEmpty)
    #expect(report.journeys[first.id]?.longestAbsence == 3)
}

@Test func journeyAxisPreservesGapsMidnightAndClippingForEachApp() throws {
    let cal = Calendar(identifier: .gregorian)
    let start = cal.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
    let tomorrow = try #require(cal.date(byAdding: .day, value: 1, to: start))
    let later = try #require(cal.date(byAdding: .day, value: 3, to: start))
    let interval = DateInterval(start: start, end: later.addingTimeInterval(30))
    let rows = [
        Session("a", tomorrow.addingTimeInterval(-60), tomorrow.addingTimeInterval(30)),
        Session("b", later, later.addingTimeInterval(90)),
    ]
    let report = Report(
        Archive(apps: [AppInfo("a", "A"), AppInfo("b", "B")], sessions: rows),
        in: interval, calendar: cal)
    let axis = TimeBin.journey(report, interval: interval, calendar: cal)
    let app = axis.map { $0.journeyValue(for: "a", category: "Tools") }
    #expect(app.map(\.total) == [60, 30, 0, 0])
    #expect(app.first?.values == ["Tools": 60])
    #expect(axis.map { $0.journeyValue(for: "b", category: "Tools").total } == [0, 0, 0, 30])
    #expect(axis.map(\.start) == app.map(\.start))
    #expect(axis.reduce(0) { $0 + $1.total } == report.total)
    #expect(TimeBin.selection(in: app, from: 3, through: 0) == interval)
}

@Test func journeyPatternsPreserveEarliestTieAndCountMissedLocalDaysAcrossDST() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let start = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 7)))
    func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: start)! }
    let apps = [AppInfo("a", "A"), AppInfo("b", "B")]
    let rows = [
        Session("a", start, day(2)),
        Session("b", day(2), day(2).addingTimeInterval(60)),
        Session("a", day(5).addingTimeInterval(20), day(5).addingTimeInterval(90)),
        Session("a", day(5).addingTimeInterval(105), day(6).addingTimeInterval(10)),
        Session("a", day(8), day(8).addingTimeInterval(5)),
    ]
    let archive = Archive(apps: apps, sessions: rows)
    let report = Report(archive, calendar: cal)
    let pattern = try #require(report.journeyPatterns["a"])
    #expect(pattern.best.days == 2)
    #expect(pattern.best.start == start)
    let longest = try #require(pattern.best.interval(calendar: cal))
    #expect(longest.start == start)
    #expect(longest.end == day(2))
    #expect(longest.duration == 47.0 * 3600)
    #expect(pattern.latest.start == day(8))
    #expect(pattern.latest.days == 1)
    #expect(pattern.skipped == [rows[2].start: 3, rows[4].start: 1])
    #expect(report.journeys["a"]?.days == 5)
    #expect(report.journeys["a"]?.gaps == [rows[2].start, rows[4].start])
    let filtered = Report(archive, in: DateInterval(start: day(1), end: day(7)), calendar: cal)
    #expect(filtered.journeyPatterns["a"]?.best.start == day(5))
    #expect(filtered.journeyPatterns["a"]?.skipped == [rows[2].start: 3])
}

@Test func journeySortByStreakRanksConsecutiveDays() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let first = try #require(cal.date(from: DateComponents(year: 2026, month: 10, day: 31)))
    let next = try #require(cal.date(byAdding: .day, value: 1, to: first))
    let apps = [AppInfo("one", "One"), AppInfo("two", "Two")]
    let rows = [
        Session("one", first, first.addingTimeInterval(1000)),
        Session("two", next.addingTimeInterval(-1), next.addingTimeInterval(1)),
    ]
    let report = Report(Archive(apps: apps, sessions: rows), calendar: cal)
    let longest = try #require(report.journeyPatterns["two"]?.best.interval(calendar: cal))
    #expect(longest.start == first)
    #expect(longest.end == cal.date(byAdding: .day, value: 2, to: first))
    #expect(longest.duration == 49.0 * 3600)
    #expect(report.journeyIDs(order: .streak, query: "", apps: [:]) == ["two", "one"])
    #expect(report.journeyIDs(order: .duration, query: "", apps: [:]) == ["one", "two"])
}
