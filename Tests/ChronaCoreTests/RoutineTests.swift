import Foundation
import Testing

@testable import ChronaCore

private func calendarForPlan() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal
}

@Test func idealDayHonorsClockChangesAndClipsBothEnds() throws {
    let cal = calendarForPlan()
    let day = cal.date(from: DateComponents(year: 2025, month: 3, day: 9))!
    let full = IdealBlock("Day", start: 0, end: 1440)
    let springSpan = try #require(full.window(on: day, calendar: cal))
    #expect(springSpan.duration == 82800.0)
    let autumn = cal.date(from: DateComponents(year: 2025, month: 11, day: 2))!
    let fallSpan = try #require(full.window(on: autumn, calendar: cal))
    #expect(fallSpan.duration == 90000.0)
    let block = IdealBlock("Read", category: "Books", start: 60, end: 240)
    let apps = [AppInfo("a", "A", category: "Books"), AppInfo("b", "B", category: "Other")]
    let rows = [
        Session("a", day, day.addingTimeInterval(5400)),
        Session("b", day.addingTimeInterval(7200), day.addingTimeInterval(14400)),
    ]
    let report = Report(Archive(apps: apps, sessions: rows), calendar: cal)
    let usage = try #require(block.usage(in: report, on: day, calendar: cal))
    #expect(usage.matched == 1800)
    #expect(usage.other == 3600)
    #expect(usage.gap == 1800)
    #expect(IdealBlock("Monday", start: 0, end: 60, weekdays: [2]).window(on: day, calendar: cal) == nil)
}

@Test func routineRejectsOnlyOverlappingWeekdaysAndInvalidBudgets() {
    var plan = Routine()
    plan.blocks = [
        IdealBlock("A", start: 0, end: 60, weekdays: [1]), IdealBlock("B", start: 30, end: 70, weekdays: [2]),
    ]
    #expect(plan.valid)
    plan.blocks[1].weekdays.insert(1)
    #expect(!plan.valid)
    plan.blocks[1].start = 60
    #expect(plan.valid)
    plan.budgets = ["Design": 1200, "Games": 240]
    #expect(plan.valid)
    plan.budgets["Games"] = 241
    #expect(!plan.valid)
    plan.budgets.removeAll()
    plan.blocks[0].end = 1441
    #expect(!plan.valid)
}

@Test func personalCheckInsRespectRestMissedPartialAndPendingDays() {
    let cal = calendarForPlan()
    let now = cal.date(from: DateComponents(year: 2025, month: 3, day: 11))!
    func offset(_ days: Int) -> Date { cal.date(byAdding: .day, value: -days, to: now)! }
    func key(_ days: Int) -> Int { Habit.key(offset(days), cal) }
    var habit = Habit("Reading", start: offset(8), target: 30, hours: 8, calendar: cal)
    for i in [1, 3, 4, 6, 7, 8] { habit.minutes[key(i)] = 30 }
    habit.minutes[key(5)] = 12
    habit.rest.insert(key(2))
    #expect(habit.valid)
    let value = habit.progress(through: now, now: now, calendar: cal)
    #expect(value.streak == 3)
    #expect(value.wins == 4 && value.due == 6)
    #expect(value.total == 192)
    #expect(habit.mark(on: offset(2), now: now, calendar: cal) == .rest)
    habit.minutes[key(0)] = 35
    #expect(habit.progress(through: now, now: now, calendar: cal).streak == 4)
    habit.minutes[key(2)] = 5
    #expect(!habit.valid)
    habit.minutes[key(2)] = nil
    habit.minutes[20_250_230] = 45
    #expect(!habit.valid)
}

@Test func personalRoutineRoundTripAndModeBoundary() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appending(path: "home.sqlite")
    let home = try Store(url: url)
    let work = try Store(url: TrackingMode.professional.location(relativeTo: url), mode: .professional)
    var plan = Routine()
    var habit = Habit("Guitar")
    habit.minutes[Habit.key(.now)] = 35
    plan.habits = [habit]
    plan.blocks = [IdealBlock("A", start: 0, end: 60)]
    plan.budgets = ["Music": 60]
    try home.saveRoutine(plan, replacing: Routine())
    #expect(throws: HistoryError.self) { try home.saveRoutine(Routine(), replacing: Routine()) }
    #expect(throws: ModeError.self) { try work.saveRoutine(plan, replacing: Routine()) }
    try home.set("mcp", true)
    #expect(try home.history(mcp: true).routine == nil)
    #expect(try home.history(DateInterval(start: .now, duration: 60)).routine == nil)
    let archive = try home.history()
    #expect(archive.sessions.isEmpty && archive.routine == plan)
    let file = root.appending(path: "routine.chronabackup")
    try Backup.writeVerified(archive, to: file, password: "Synthetic example only")
    #expect(try Backup.openEncrypted(file, password: "Synthetic example only").routine == plan)
    let copy = try JSONDecoder().decode(Archive.self, from: JSONEncoder().encode(archive))
    try home.clearHistory()
    let cleared = try home.routine()
    #expect(cleared.habits.first?.minutes.isEmpty == true && cleared.budgets == plan.budgets)
    try home.restore(copy)
    #expect(try home.routine() == plan)
    var invalid = copy
    invalid.routine?.budgets["Music"] = -1
    #expect(throws: HistoryError.self) { try home.restore(invalid) }
    #expect(try home.routine() == plan)
    invalid = copy
    invalid.mode = .professional
    #expect(throws: HistoryError.self) { try work.restore(invalid) }
    try home.restore(Archive(apps: [], sessions: []))
    #expect(try home.routine() == Routine())
}

@Test func flexibleDailyGoalsUseConfiguredDaysAndBackwardCompatibleDefaults() {
    let cal = calendarForPlan()
    let sunday = cal.date(from: DateComponents(year: 2025, month: 3, day: 9))!
    var goal = Goal("Total", minutes: 60, period: "day", isLimit: true)
    #expect(goal.targetMinutes(on: sunday, workdays: [2], calendar: cal) == 60)
    goal.restDayMinutes = 15
    #expect(goal.targetMinutes(on: sunday, workdays: [2], calendar: cal) == 15)
    #expect(goal.targetMinutes(on: sunday, workdays: [1], calendar: cal) == 60)
}

@Test func timerReviewMergesGapsAndPreservesLabelsAndAppHistory() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let home = try Store(url: root.appending(path: "home.sqlite"))
    let work = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    func time(_ n: Double) -> Date { base.addingTimeInterval(n) }
    func gap(_ a: Double, _ b: Double) -> DateInterval { DateInterval(start: time(a), end: time(b)) }
    let app = AppInfo("editor", "Editor")
    try work.save(app)
    let session = Session(app.id, time(0), time(900))
    try work.save(session)
    let entry = try work.saveWork(
        WorkEntry(
            title: "Draft", project: "A", start: base, end: time(900), timed: true, billable: true,
            planID: UUID().uuidString))
    let decision = try #require(
        IdleReview(entry, gaps: [gap(310, 400), gap(200, 325), gap(800, 1020), gap(-10, 0)]))
    #expect(decision.seconds == 300)
    #expect(decision.remaining == [gap(0, 200), gap(400, 800)])
    #expect(throws: ModeError.self) { try home.excludeIdle(decision) }
    try work.excludeIdle(decision)
    let kept = try work.workEntries()
    #expect(kept.map(\.seconds) == [200, 400])
    #expect(
        kept.allSatisfy {
            $0.timed && $0.planID == entry.planID && $0.title == entry.title && $0.billable == true
                && $0.project == "A"
        })
    #expect(try work.history().sessions == [session])
    #expect(throws: WorkError.stale) { try work.excludeIdle(decision) }
    let full = try #require(IdleReview(kept[0], gaps: [gap(-1, 1000)]))
    try work.excludeIdle(full)
    #expect(try work.workEntries() == [kept[1]])
    let projects = [Project("A", client: "Studio", rate: 100)]
    try work.set("projects", projects)
    var book = BusinessBook()
    try book.issue(Invoice(entries: [kept[1]], projects: projects, currency: "USD"))
    try work.saveBusiness(book, replacing: BusinessBook())
    let locked = try #require(IdleReview(kept[1], gaps: [gap(420, 500)]))
    #expect(throws: BillingError.locked) { try work.excludeIdle(locked) }
}
