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

@Test func repeatedTaskChangeComparesEqualVolumeWithinFilteredRows() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7)))
    var entries = [WorkEntry]()
    for day in 0..<5 {
        let date = try #require(calendar.date(byAdding: .day, value: day, to: start))
        for i in 0..<(day < 2 ? 1 : 2) {
            let begin = date.addingTimeInterval(Double(i) * 2000)
            entries.append(
                WorkEntry(
                    title: "Monthly report", project: "Studio", start: begin,
                    end: begin.addingTimeInterval(day < 2 ? 1200 : 600), tags: "Work"))
        }
        let other = date.addingTimeInterval(4000)
        entries.append(
            WorkEntry(
                title: "Monthly report", project: "Studio", start: other,
                end: other.addingTimeInterval(1000), tags: "Other"))
    }
    let sheet = Timesheet(
        entries: entries.reversed(), projects: [], book: BusinessBook(), range: nil,
        tag: "Work", calendar: calendar)
    let review = try AutomationReview(sheet: sheet, calendar: calendar)
    let candidate = try #require(review.candidates.first)
    #expect(candidate.compare(firstAfter: 1) == nil && candidate.compare(firstAfter: 4) == nil)
    let result = try #require(candidate.compare(firstAfter: 2))
    #expect(result.before.seconds == 2400 && result.after.seconds == 3600)
    #expect(result.before.entries == 2 && result.after.entries == 6)
    #expect(result.before.days == 2 && result.after.days == 3)
    #expect(result.reduction == 0.5)
    #expect(result.difference(setupMinutes: 10) == 3000)
    #expect(result.difference(setupMinutes: 90) == -1800)
    #expect(candidate.compare(firstAfter: 3)?.before.perEntry == 900)
}
