import Foundation
import Testing

@testable import ChronaCore

@Test func agendaSortsBlocksAndLogsAndPreservesBothSidesOfMidnight() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    for (month, day, hours) in [(3, 10, 23), (11, 3, 25), (5, 1, 24)] {
        let start = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day)))
        let end = try #require(cal.date(byAdding: .day, value: 1, to: start))
        let early = WorkEntry(
            title: "Early", project: "A", start: start.addingTimeInterval(-240),
            end: start.addingTimeInterval(600))
        let late = WorkEntry(
            title: "Late", project: "B", start: end.addingTimeInterval(-300),
            end: end.addingTimeInterval(180))
        var plan = WorkPlan("Task", project: "C", due: end, minutes: 90)
        plan.blocks = [
            PlannedBlock(start: start.addingTimeInterval(900), minutes: 60),
            PlannedBlock(start: start.addingTimeInterval(-900), minutes: 30),
        ]
        let month = WorkCalendar(month: start, plans: [plan], entries: [late, early], calendar: cal)
        let current = try #require(month.days.first { $0.id == start })
        let items = current.agenda
        #expect(items.map(\.project) == ["C", "A", "C", "B"])
        #expect(items.map(\.interval.duration) == [900, 600, 3600, 300])
        #expect(items.last?.interval.end == start.addingTimeInterval(Double(hours * 3600)))
        #expect(current.logged == 900)
        #expect(current.planned == 4500)
        #expect(Set(items.map(\.id)).count == 4)
        #expect(current.entries.map { current.original($0) } == [late, early])
        #expect(month.days.first(where: { $0.id == end })?.logged == 180)
    }
}

@Test func agendaFiltersProjectsAndActiveTimersBeforeOpening() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: dir.appending(path: "home.sqlite"))
    let day = Date(timeIntervalSince1970: 1_700_000_000)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "UTC"))
    let projects = [Project("Design", client: "Studio", rate: 10, workspace: "Clients")]
    var plan = WorkPlan("Sketch", project: "Design", due: day, minutes: 30)
    plan.blocks = [PlannedBlock(start: day, minutes: 30)]
    var other = WorkPlan("Write", project: "Other", due: day, minutes: 60)
    other.blocks = [PlannedBlock(start: day.addingTimeInterval(-3600), minutes: 60)]
    let saved = try db.saveWork(
        WorkEntry(title: "Notes", project: "Design", start: day, end: day.addingTimeInterval(120)))
    let open = try db.saveWork(
        WorkEntry(title: "Timer", project: "Design", start: saved.end, end: saved.end.addingTimeInterval(30)))
    try db.saveWork(
        WorkEntry(title: "Review", project: "Other", start: open.end, end: open.end.addingTimeInterval(90)))
    for (workspace, planned, logged) in [
        ("Clients" as String?, 1800, 120), ("", 3600, 90), (nil, 5400, 210), ("None", 0, 0),
    ] {
        let result = try await db.workCalendar(
            containing: day, weekly: false, plans: [plan, other], projects: projects,
            workspace: workspace, running: open.id, calendar: cal)
        #expect(result.days.count == 30)
        #expect(result.planned == Double(planned))
        #expect(result.logged == Double(logged))
    }
    let week = try await db.workCalendar(
        containing: day, weekly: true, plans: [], projects: projects,
        workspace: "Clients", running: nil, calendar: cal)
    #expect(week.days.count == 7)
    #expect(week.logged == 150)
    await #expect(throws: ModeError.wrongHistory) {
        try await home.workCalendar(
            containing: day, weekly: true, plans: [], projects: projects,
            workspace: nil, running: nil, calendar: cal)
    }
}

@Test func calendarCancelsWhileReadingBlocksAndLogs() throws {
    let day = Date(timeIntervalSince1970: 1_700_000_000)
    let interval = DateInterval(start: Calendar.current.startOfDay(for: day), duration: 86400)
    var plan = WorkPlan("Task", project: "A", due: day, minutes: 1)
    plan.blocks = (0..<256).map { PlannedBlock(start: day.addingTimeInterval(Double($0 * 60)), minutes: 1) }
    let row = WorkEntry(title: "Task", project: "A", start: day, end: day.addingTimeInterval(30))
    for blocks in [false, true] {
        var count = 0
        #expect(throws: CancellationError.self) {
            try WorkCalendar(
                span: interval, plans: blocks ? [plan] : [],
                entries: blocks ? [] : Array(repeating: row, count: 512),
                calendar: .current
            ) {
                count += 1
                if count == 4 { throw CancellationError() }
            }
        }
        #expect(count == 4)
    }
}
