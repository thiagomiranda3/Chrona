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
