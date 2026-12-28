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

@Test func compareCategoryAcrossShortMonthsAndMissingPeriods() throws {
    let cal = calendarForPlan()
    let now = cal.date(from: DateComponents(year: 2025, month: 5, day: 31, hour: 10))!
    let app = AppInfo("example", "Chat", category: "Social Networking")
    let query = try #require(
        HistoryComparison(
            "Estou usando redes sociais mais do que há três meses?", apps: [app], now: now, calendar: cal))
    #expect(query.filter == .category("Social Networking"))
    #expect(cal.component(.month, from: query.prior.start) == 2)
    #expect(cal.component(.day, from: query.current.end) == 29)
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "local.sqlite"))
    try db.save(app)
    try db.save(Session(app.id, query.current.start, query.current.start.addingTimeInterval(100)))
    let before = try query.totals(db)
    #expect(before.0 == 100 && before.1 == nil)
    try db.save(Session(app.id, query.prior.start, query.prior.start.addingTimeInterval(20)))
    let after = try query.totals(db)
    #expect(after.0 == 100 && after.1 == 20)
    #expect(
        HistoryComparison("Am I using social media more than three months ago?", apps: [app])?.filter
            == .category(app.category))
    #expect(HistoryComparison("Compare esta semana vs semana passada", apps: []) != nil)
    #expect(HistoryComparison("Chat today vs yesterday", apps: [app])?.filter == .app(app.id))
    #expect(HistoryComparison("Chat today vs yesterday", apps: [app, app]) == nil)
}

@Test func routineInsightsUseComparableDatesAndKeepMissingHistoryDistinct() throws {
    let cal = calendarForPlan()
    let now = cal.date(from: DateComponents(year: 2025, month: 11, day: 26, hour: 12))!
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try Store(url: root.appending(path: "plan.sqlite"))
    let work = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    #expect(throws: ModeError.self) { try RoutineInsights(store: work, focus: 15) }
    let sparse = try RoutineInsights(store: store, focus: 15, now: now, calendar: cal)
    #expect(sparse.prediction == nil && sparse.hours.isEmpty && sparse.shifts.isEmpty)
    let app = AppInfo("editor", "Editor", category: "Design")
    try store.save(app)
    func day(_ i: Int) -> Date { cal.date(byAdding: .day, value: -i, to: now)! }
    var habit = Habit("Reading", start: day(30), target: 30, calendar: cal)
    for i in 1...28 {
        let morning = day(i).addingTimeInterval(-10800)
        let evening = day(i).addingTimeInterval(10800)
        try store.save(Session(app.id, morning, morning.addingTimeInterval(i <= 14 ? 3600 : 1800)))
        if i.isMultiple(of: 7) {
            try store.save(Session(app.id, evening, evening.addingTimeInterval(1800)))
        }
        if i.isMultiple(of: 2) { habit.minutes[Habit.key(day(i), cal)] = 30 }
    }
    var plan = Routine()
    plan.habits = [habit]
    try store.saveRoutine(plan, replacing: Routine())
    let result = try RoutineInsights(store: store, focus: 15, now: now, calendar: cal)
    #expect(result.samples == 4 && result.forecastSamples == 4)
    #expect(result.prediction == 1800.0...1800.0)
    #expect(result.hours.first?.id == 9)
    #expect(result.shifts.count == 2)
    #expect(result.shifts.allSatisfy { $0.delta == 1800 && $0.samples == 14 })
    #expect(result.habits.first?.counts == [14, 14])
    #expect(result.habits.first?.firstUseMinutes == [540, 540])
}

@Test func routineSuggestionsRespectChoicesConflictsAndCooldowns() throws {
    let cal = calendarForPlan()
    let now = cal.date(from: DateComponents(year: 2025, month: 11, day: 26, hour: 12))!
    var plan = Routine()
    let hours = [
        RoutineInsights.FocusHour(id: 9, mean: 1200, observed: 3), .init(id: 16, mean: 1100, observed: 3),
    ]
    func offer(_ offset: Int) -> Int? {
        plan.suggestion(hours, now: cal.date(byAdding: .day, value: offset, to: now)!, calendar: cal)
    }
    #expect(offer(0) == 9)
    plan.respond(.dismiss, hour: 9, title: "", now: now, calendar: cal)
    #expect(offer(0) == nil)
    #expect(offer(7) == 16)
    #expect(offer(14) == 16)
    plan.resetFeedback()
    plan.respond(.skip, hour: 9, title: "", now: now, calendar: cal)
    #expect(offer(1) == 16)
    plan.resetFeedback()
    plan.respond(.accept, hour: 16, title: "Focus", now: now, calendar: cal)
    #expect(offer(1) == 16)
    #expect(offer(7) == 9)
    #expect(plan.blocks.count == 1 && plan.valid)
    plan.clearCheckIns()
    #expect(plan.feedback == nil && plan.blocks.count == 1)
}

@Test func shortVisitPeaksMergeSplitsAndExcludePrivateActivity() {
    let start = Date()
    func row(_ id: String, _ offset: Double, _ seconds: Double = 10) -> Session {
        Session(id, start.addingTimeInterval(offset), start.addingTimeInterval(offset + seconds))
    }
    let sessions = [row("a", 0), row("a", 10), row("b", 20), row("a", 60), row("b", 70), row("a", 590)]
    let peak = VisitBurst.peaks(sessions)
    #expect(peak.count == 1 && peak.first?.count == 3)
    #expect(VisitBurst.peaks(sessions, excluding: ["a"]).isEmpty)
    #expect(VisitBurst.peaks([row("a", 0), row("a", 90), row("a", 591)]).isEmpty)
    #expect(VisitBurst.peaks([row("a", 0), row("a", 90, 61), row("a", 200)]).isEmpty)
    #expect(
        VisitBurst.peaks([row(Confidential.id, 0), row(Confidential.id, 100), row(Confidential.id, 200)]).isEmpty)
}

@Test func windDownCoversMidnightOnlyOnceAndExcludesPrivateApps() throws {
    let cal = calendarForPlan()
    let day = cal.date(from: DateComponents(year: 2025, month: 11, day: 25, hour: 12))!
    let span = try #require(WindDown.window(evening: day, bedtime: 5, calendar: cal))
    #expect(cal.component(.day, from: span.end) == 26)
    #expect(cal.component(.day, from: span.start) == 25)
    let target = WindDown.reminder(at: span.end.addingTimeInterval(-899), bedtime: 5, last: nil, calendar: cal)
    #expect(target == span.end)
    #expect(
        WindDown.reminder(at: span.end.addingTimeInterval(-11), bedtime: 5, last: target, calendar: cal) == nil)
    #expect(
        WindDown.reminder(at: span.end.addingTimeInterval(-3), bedtime: 5, last: nil, calendar: cal) == span.end)
    #expect(WindDown.reminder(at: span.end, bedtime: 5, last: nil, calendar: cal) == nil)
    #expect(WindDown.window(evening: day, bedtime: -1, calendar: cal) == nil)
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try Store(url: root.appending(path: "wind.sqlite"))
    try store.save(AppInfo("public", "Public"))
    var secret = AppInfo("hidden", "Hidden")
    secret.ignored = true
    try store.save(secret)
    try store.save(Session("hidden", span.start, span.start.addingTimeInterval(1200)))
    try store.save(Session("public", span.end.addingTimeInterval(-360), span.end.addingTimeInterval(60)))
    let review = try DailyReview(
        store: store, day: day, report: Report(try store.history()), active: nil, now: span.end, calendar: cal,
        bedtime: 5)
    #expect(review.eveningSeconds == 360)
}

@Test func reflectionsAreIndependentAndRemovedWithPersonalHistory() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try Store(url: root.appending(path: "ratings.sqlite"))
    var plan = Routine()
    var value = Reflection()
    value.mood = 4
    value.energy = 5
    let day = Date()
    plan.reflect(value, on: day, period: 2)
    #expect(plan.reflection(on: day, period: 0) == Reflection())
    try store.saveRoutine(plan, replacing: Routine())
    #expect(try store.history().routine?.reflection(on: day, period: 2) == value)
    try store.clearHistory()
    #expect(try store.routine().reflections == nil)
    try store.saveRoutine(plan, replacing: Routine())
    try store.pruneRoutine(before: day)
    #expect(try store.routine() == plan)
    try store.pruneRoutine(before: day.addingTimeInterval(172800))
    #expect(try store.routine().reflections == nil)
    plan.reflect(Reflection(), on: day, period: 2)
    #expect(plan.reflections == nil)
}

@Test func shortGapsDoNotCountAsActiveBreakTime() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try Store(url: root.appending(path: "break.sqlite"))
    let app = AppInfo("a", "A")
    try store.save(app)
    let cal = calendarForPlan()
    let start = cal.date(from: DateComponents(year: 2025, month: 11, day: 25, hour: 12))!
    func t(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
    try store.save(Session("a", t(0), t(720)))
    try store.save(Session("a", t(840), t(1620)))
    try store.save(Session("a", t(1800), t(2100)))
    func due(_ time: Double) throws -> Bool {
        let data = try store.menu(
            at: t(time), current: nil, apps: [app.id: app], focus: 15, idle: 3, chart: false, calendar: cal)
        return data.breakDue(minutes: 25, now: t(time), last: .distantPast)
    }
    #expect(try !due(1500))
    #expect(try due(1620))
    #expect(try !due(2100))
}

@Test func dayMapPreservesBothRepeatedHoursGapsFocusAndGroups() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try Store(url: root.appending(path: "day.sqlite"))
    let cal = calendarForPlan()
    let day = cal.date(from: DateComponents(year: 2025, month: 11, day: 2))!
    func t(_ seconds: Double) -> Date { day.addingTimeInterval(seconds) }
    var a = AppInfo("a", "A", category: "Design")
    var b = AppInfo("b", "B", category: "Design")
    a.groupName = "suite"
    b.groupName = "suite"
    var hidden = AppInfo("private", "Private")
    hidden.ignored = true
    for app in [a, b, hidden, AppInfo("c", "C", category: "Music")] { try store.save(app) }
    try store.save(Session("a", t(3600), t(5400)))
    try store.save(Session("b", t(5400), t(7200)))
    try store.save(Session("c", t(7200), t(7500)))
    try store.save(Session("private", t(7500), t(9000)))
    try store.save(Session("a", t(9000), t(9600)))
    let map = try DayMap(store: store, date: day, focus: 25, calendar: cal)
    #expect(map.hours.count == 25 && map.peaks.count == 28)
    #expect(map.arcs.count == 3)
    #expect(map.categories == ["Design": 4200.0, "Music": 300.0])
    #expect(map.hours[1].seconds == 3600 && map.hours[2].seconds == 900)
    #expect(map.hours[1].switches == 0 && map.hours[2].switches == 1)
    #expect(map.routes.count == 1 && map.routes.first?.key.from == "b")
    #expect(map.peaks.last?.block?.duration == 3600)
    let spring = cal.date(from: DateComponents(year: 2025, month: 3, day: 9))!
    let empty = try DayMap(store: store, date: spring, focus: 25, calendar: cal)
    #expect(empty.hours.count == 23 && empty.arcs.isEmpty && empty.routes.isEmpty)
    let work = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    #expect(throws: ModeError.self) { try DayMap(store: work, date: day, focus: 25, calendar: cal) }
}

@Test func wrappedWindowsMatchCalendarCutoffsAndSeparateHabitTime() throws {
    let cal = calendarForPlan()
    func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
    let now = date(2025, 3, 4)
    let yearly = RecapPeriod.year.window(containing: now, calendar: cal)
    let prior = try #require(RecapPeriod.year.priorYear(yearly, now: now, calendar: cal))
    #expect(prior.end == date(2024, 3, 4))
    let week = RecapPeriod.week.window(containing: now, calendar: cal)
    let lastWeek = try #require(RecapPeriod.week.priorYear(week, now: now, calendar: cal))
    #expect(cal.component(.weekday, from: lastWeek.end) == cal.component(.weekday, from: now))
    let q = RecapPeriod.quarter.window(containing: date(2025, 12, 29), calendar: cal)
    #expect(q.start == cal.startOfDay(for: date(2025, 10, 1)))
    #expect(q.end == cal.startOfDay(for: date(2026, 1, 1)))
    let feb = RecapPeriod.month.window(containing: date(2024, 2, 29), calendar: cal)
    let before = try #require(RecapPeriod.month.priorYear(feb, now: now, calendar: cal))
    #expect(cal.dateComponents([.day], from: before.start, to: before.end).day == 28)
    let apps = [AppInfo("a", "A", category: "Design"), AppInfo("b", "B", category: "Music")]
    let old = date(2024, 3, 2)
    let new = date(2025, 3, 2)
    let raw = Archive(
        apps: apps,
        sessions: [
            Session("a", old, old.addingTimeInterval(300)), Session("b", new, new.addingTimeInterval(1800)),
        ])
    let current = Report(raw, in: yearly, calendar: cal)
    let previous = Report(raw, in: prior, calendar: cal)
    var plan = Routine()
    var habit = Habit("Reading", start: new, calendar: cal)
    habit.rest.insert(Habit.key(date(2025, 3, 3), cal))
    habit.minutes[Habit.key(new, cal)] = 30
    plan.habits = [habit]
    let result = Retrospective(
        current: current, prior: previous, range: yearly, comparison: prior, plan: plan, now: now, calendar: cal)
    #expect(result.habits.first?.current == 100 && result.habits.first?.previous == nil)
    #expect(result.entered == ["b"] && result.left == ["a"])
    #expect(result.shifts["Design"] == -1.0 && result.shifts["Music"] == 1.0)
    #expect(result.currentDays == 63 && result.priorDays == 64)
    let sparse = Retrospective(
        current: current, prior: Report(Archive(apps: [], sessions: [])), range: yearly, comparison: nil,
        plan: nil, now: now, calendar: cal)
    #expect(sparse.shifts.isEmpty && sparse.entered.isEmpty && sparse.left.isEmpty)
    let years = MemoryBook(Report(raw, calendar: cal), now: now, calendar: cal, plan: plan).years
    #expect(years.map(\.id) == [2025, 2024])
    #expect(years.first?.habits["Reading"] == 30 && years.first?.seconds == 1800)
}

@Test func desktopWidgetSummaryExpiresAndCanBeRevokedWithoutHistory() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "sample.json")
    let cal = calendarForPlan()
    let day = cal.date(from: DateComponents(year: 2025, month: 4, day: 10))!
    let data = DesktopSnapshot(timestamp: day, recorded: 3700, focus: 1200)
    try DesktopSnapshot.publish(data, to: url)
    let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    #expect(Set(json.keys) == ["recordedMinutes", "focusMinutes", "timestamp"])
    #expect(data.recordedMinutes == 61 && data.focusMinutes == 20)
    #expect(DesktopSnapshot.read(url, now: day.addingTimeInterval(-1), calendar: cal) == nil)
    #expect(DesktopSnapshot.read(url, now: day.addingTimeInterval(1799), calendar: cal) == data)
    #expect(DesktopSnapshot.read(url, now: day.addingTimeInterval(1800), calendar: cal) == nil)
    let last = DesktopSnapshot(timestamp: day.addingTimeInterval(86300), recorded: 7200, focus: 90)
    try DesktopSnapshot.publish(last, to: url)
    #expect(DesktopSnapshot.read(url, now: day.addingTimeInterval(86400), calendar: cal) == nil)
    try Data("{}".utf8).write(to: url)
    #expect(DesktopSnapshot.read(url, now: day, calendar: cal) == nil)
    try DesktopSnapshot.publish(nil, to: url)
    try DesktopSnapshot.publish(nil, to: url)
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func outcomeHistoryUsesPriorCivilDaysAndOnlyCountsSavedOutcomes() throws {
    let cal = calendarForPlan()
    for (month, day) in [(3, 10), (11, 3), (1, 1)] {
        let now = try #require(cal.date(from: DateComponents(year: 2025, month: month, day: day, hour: 15)))
        var plan = Routine()
        func date(_ offset: Int) -> Date { cal.date(byAdding: .day, value: -offset, to: now)! }
        var rating = Reflection()
        rating.energy = 5
        plan.reflect(rating, on: date(3), period: 0, calendar: cal)
        plan.reflect(rating, on: date(4), period: 2, calendar: cal)
        #expect(OutcomeHistory(plan, before: now, window: .quarter, calendar: cal).completion == nil)
        for offset in [-1, 0, 1, 7, 8, 30, 31, 90, 91] {
            var value = Reflection()
            try value.outcome("Day \(offset)", done: offset.isMultiple(of: 2))
            plan.reflect(value, on: date(offset), period: 0, calendar: cal)
        }
        let week = OutcomeHistory(plan, before: now, window: .week, calendar: cal)
        #expect(week.entries.map(\.text) == ["Day 1", "Day 7"])
        #expect(week.completed == 0 && week.open == 2)
        #expect(week.entries.first?.id == cal.startOfDay(for: date(1)))
        let recent = OutcomeHistory(plan, before: now, window: .month, calendar: cal)
        #expect(recent.completion == 0.5)
        #expect(recent.entries.last?.text == "Day 30")
        let all = OutcomeHistory(plan, before: now, window: .quarter, calendar: cal)
        #expect(all.entries.map(\.text) == ["Day 1", "Day 7", "Day 8", "Day 30", "Day 31", "Day 90"])
        #expect(all.completed == 3 && all.open == 3)
        plan.reflect(Reflection(), on: date(1), period: 0, calendar: cal)
        let removed = OutcomeHistory(plan, before: now, window: .week, calendar: cal)
        #expect(removed.entries.map(\.text) == ["Day 7"])
    }
}

@Test func ratingHistoryUsesSeparateScalesPeriodsAndCalendarDays() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    for (month, day) in [(3, 10), (11, 3), (1, 2)] {
        let anchor = try #require(cal.date(from: DateComponents(year: 2025, month: month, day: day, hour: 20)))
        func date(_ days: Int) -> Date {
            cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: anchor))!
        }
        var plan = Routine()
        for (offset, period, quality, mood, energy) in [
            (-1, 1, 5, 5, 5), (0, 1, 1, 0, 4), (0, 2, 5, 0, 0),
            (2, 1, 2, 0, 0), (6, 1, 0, 5, 2), (7, 1, 0, 1, 0), (13, 1, 0, 3, 0), (14, 1, 5, 5, 5)
        ] {
            var value = Reflection()
            value.quality = quality
            value.mood = mood
            value.energy = energy
            plan.reflect(value, on: date(offset), period: period, calendar: cal)
        }
        let week = RatingHistory(plan, through: anchor, period: 1, window: .week, calendar: cal)
        #expect(week.days.map(\.id) == (0...6).map(date))
        #expect(week.prior.map(\.id) == (7...13).map(date))
        #expect(week.summary(.quality).average == 1.5)
        #expect(week.summary(.energy).average == 3)
        #expect(week.summary(.mood).count == 1)
        #expect(week.summary(.mood).average == 5)
        #expect(week.summary(.mood, previous: true).average == 2)
        #expect(week.summary(.quality, previous: true).average == nil)
        #expect(week.days.filter(\.rated).count == 3)
        #expect(week.days.first?[.mood] == nil)
        #expect(week.days.first?[.energy] == 4)
        plan.reflect(Reflection(), on: date(0), period: 1, calendar: cal)
        let after = RatingHistory(plan, through: anchor, period: 1, window: .week, calendar: cal)
        #expect(after.summary(.energy).average == 2)
        #expect(after.summary(.quality).average == 2)
    }
}

@Test func ratingHistoryIgnoresWrittenOutcomesAndNeverUsesAllDayAsFallback() throws {
    let day = Date(timeIntervalSince1970: 1_735_689_600)
    var plan = Routine()
    var written = Reflection()
    try written.outcome("Review", done: true)
    plan.reflect(written, on: day, period: 0)
    let initial = RatingHistory(plan, through: day, period: 0, window: .quarter)
    #expect(initial.days.count == 90 && initial.prior.count == 90)
    #expect(initial.days.allSatisfy { !$0.rated })
    written.energy = 2
    plan.reflect(written, on: day, period: 0)
    let morning = RatingHistory(plan, through: day, period: 1, window: .month)
    #expect(morning.days.count == 30 && morning.summary(.energy).count == 0)
    #expect(morning.summary(.energy).average == nil)
}
