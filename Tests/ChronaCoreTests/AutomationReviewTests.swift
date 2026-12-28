import Foundation
import Testing

@testable import ChronaCore

@Test func repeatedTaskScenariosRespectSelectionBoundariesAndSeparateTeams() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let start = try #require(cal.date(from: DateComponents(year: 2025, month: 3, day: 8)))
    var rows = [WorkEntry]()
    for i in 0..<4 {
        let day = try #require(cal.date(byAdding: .day, value: i, to: start))
        let name = i == 0 ? "Relatório   mensal" : "relatório mensal"
        for (index, title) in [name, "Sync", "Review", "Untitled task", "Tarefa sem título", "Meeting"]
            .enumerated()
        {
            let begin = day.addingTimeInterval(Double(index) * 3600)
            rows.append(
                WorkEntry(
                    title: title, project: "Lab", start: begin,
                    end: begin.addingTimeInterval(index == 0 ? 1200 : 300), timed: index == 1, tags: "Design",
                    team: i == 1 ? "core" : "Core"))
        }
        let other = day.addingTimeInterval(25000)
        rows.append(
            WorkEntry(
                title: name, project: i % 2 == 0 ? "Other" : "Lab", start: other,
                end: other.addingTimeInterval(1200), team: "Other"))
    }
    func selected(_ days: Int, tag: String? = nil) throws -> [AutomationReview.Candidate] {
        let end = try #require(cal.date(byAdding: .day, value: days, to: start))
        let sheet = Timesheet(
            entries: rows, projects: [], book: BusinessBook(),
            range: DateInterval(start: start.addingTimeInterval(600), end: end), tag: tag, calendar: cal)
        return try AutomationReview(sheet: sheet, calendar: cal).candidates
    }
    #expect(try selected(2).isEmpty)
    #expect(try selected(4, tag: "missing").isEmpty)
    let items = try selected(3)
    #expect(items.count == 4)
    let top = try #require(items.first)
    #expect(top.id.title == "relatório mensal")
    #expect(top.entries == 3 && top.dates.count == 3)
    #expect(top.seconds == 3000)
    #expect(top.netSeconds(percent: 25, setupMinutes: 15) == -150)
    #expect(top.netSeconds(percent: 50, setupMinutes: 5) == 1200)
    #expect(top.netSeconds(percent: 150, setupMinutes: -3) == 3000)
    #expect(items.map(\.suggestion) == [.reports, .schedule, .recurrence, .shortcut])
}

@Test func multipleEntriesInADayDoNotCountAsRecurringDays() throws {
    let entries = (0..<12).map { index in
        let start = Date(timeIntervalSince1970: Double(index * 120))
        return WorkEntry(title: "Check", project: "Design", start: start, end: start.addingTimeInterval(60))
    }
    let sheet = Timesheet(entries: entries, projects: [], book: BusinessBook(), range: nil)
    #expect(try AutomationReview(sheet: sheet).candidates.isEmpty)
}
