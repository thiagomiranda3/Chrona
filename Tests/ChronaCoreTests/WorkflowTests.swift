import CryptoKit
import Foundation
import GRDB
import Testing

@testable import ChronaCore

private let origin = Date(timeIntervalSince1970: 1_735_689_600)
private func stamp(_ offset: Double) -> Date { origin.addingTimeInterval(offset) }
private func stores(_ body: (Store, Store) throws -> Void) throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let personal = try Store(url: folder.appending(path: "sample.sqlite"))
    let business = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    try body(personal, business)
}

@Test func workLedgerSeparatesModesAndCountsTimeOnce() throws {
    try stores { home, work in
        let one = WorkEntry(title: "Design", project: "A", start: stamp(-40), end: stamp(60))
        let two = WorkEntry(title: "Review", project: "B", start: stamp(60), end: stamp(120), timed: true)
        #expect(throws: ModeError.self) { try home.saveWork(one) }
        #expect(try !home.db.read { try $0.tableExists("workEntries") })
        try work.saveWork(one)
        try work.saveWork(two)
        #expect(throws: WorkError.self) {
            try work.saveWork(WorkEntry(title: "Collision", project: "", start: stamp(10), end: stamp(80)))
        }
        let range = DateInterval(start: origin, end: stamp(100))
        try work.save(AppInfo("a", "App"))
        try work.save(Session("a", stamp(-60), stamp(30)))
        try work.save(Session("a", stamp(40), stamp(65)))
        let report = Report(try work.history(range), in: range)
        let totals = WorkSummary(entries: try work.workEntries(in: range), report: report, range: range)
        #expect(totals.taskSeconds == 100 && totals.overlap == 55 && totals.combined == 100)
        #expect(try work.history(range).workEntries == nil)
        try work.set("mcp", true)
        #expect(try work.history(mcp: true).workEntries == nil)
        #expect(try work.workEntries(in: DateInterval(start: stamp(120), end: stamp(140))).isEmpty)
        var edited = two
        edited.title = "Revised"
        try work.saveWork(edited, replacing: two)
        #expect(throws: WorkError.self) { try work.deleteWork(two) }
        try work.deleteWork(edited)
        #expect(try work.workEntries() == [one])
        #expect(try work.history().sessions.count == 2)
    }
}

@Test func workBackupRetentionAndRejectedRestore() throws {
    try stores { home, work in
        var timed = WorkEntry(title: "Report", project: "", start: stamp(0.1234), end: stamp(70.1234), timed: true)
        let saved = try work.saveWork(timed)
        timed.end = stamp(120)
        let final = try work.saveWork(timed, replacing: saved)
        let archive = try Backup.decode(
            Backup.encode(work.history(), password: "fictional-test"), password: "fictional-test")
        #expect(archive.workEntries == [final])
        try work.clearHistory()
        #expect(try work.workEntries().isEmpty)
        try work.restore(archive)
        var invalid = archive
        invalid.workEntries = [final, WorkEntry(title: "Overlap", project: "", start: stamp(90), end: stamp(150))]
        #expect(throws: HistoryError.self) { try work.restore(invalid) }
        #expect(try work.workEntries() == [final])
        invalid.mode = .personal
        #expect(throws: HistoryError.self) { try home.restore(invalid) }
        try work.pruneWork(before: stamp(90))
        #expect(try work.workEntries().first?.seconds == 30)
        try work.restore(Archive(apps: [], sessions: [], mode: .professional))
        #expect(try work.workEntries().isEmpty)
        for entry in [
            WorkEntry(title: "  ", project: "", start: origin, end: stamp(1)),
            WorkEntry(title: "Zero", project: "", start: origin, end: origin),
            WorkEntry(title: "Future", project: "", start: origin, end: .distantFuture),
        ] {
            #expect(throws: WorkError.self) { try work.saveWork(entry) }
        }
    }
}

@Test func dailyReviewUsesMatchedCutoffsAndReviewState() throws {
    try stores { home, _ in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let week = 7.0 * 86400
        try home.save(AppInfo("a", "A"))
        try home.save(AppInfo("b", "B"))
        try home.save(Session("a", stamp(-week), stamp(-week + 400)))
        try home.save(Session("a", stamp(-week + 4000), stamp(-week + 5000)))
        try home.save(Session("b", stamp(-86400), stamp(-86400 + 500)))
        let row = Session("a", origin, stamp(600), reason: "checkpoint")
        try home.save(row)
        let report = Report(try home.history(DateInterval(start: origin, end: stamp(900))), calendar: cal)
        func review(_ active: String? = nil) throws -> DailyReview {
            try DailyReview(
                store: home, day: origin, report: report, active: active, now: stamp(900), calendar: cal)
        }
        #expect(try review().average == nil)
        try home.save(Session("b", stamp(-3 * week), stamp(-3 * week + 1000)))
        let value = try review()
        #expect(value.dates == [stamp(-week), stamp(-3 * week)])
        #expect(value.average == 650)
        #expect(value.changes.map(\.id) == ["b", "a"])
        #expect(value.changes.first?.difference == -450)
        #expect(try review(row.id).checks.isEmpty)
        let item = try #require(value.checks.first)
        try home.setReviewed(true, for: item)
        #expect(try review().checks.first?.reviewed == true)
        #expect(try home.history().sessions.last == row)
    }
}

@Test func compactMenuMatchesReportWithLiveCheckpointAndFocus() throws {
    try stores { db, _ in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var apps = [String: AppInfo]()
        var rows = [Session]()
        for i in 0..<10 {
            let id = "demo.\(i)"
            var info = AppInfo(id, id, category: "Item")
            info.groupName = "Group"
            apps[id] = info
            try db.save(info)
            let row = Session(id, stamp(i == 0 ? -30 : Double(i * 100)), stamp(Double(i * 100 + 100)))
            rows.append(row)
            try db.save(row)
        }
        var active = Session("demo.9", stamp(4000), stamp(4010))
        try db.save(active)
        active.end = stamp(4050)
        let range = DateInterval(start: origin, end: active.end)
        let expected = Report(
            Archive(apps: Array(apps.values), sessions: rows + [active]), in: range, calendar: cal, focusMinutes: 5
        )
        let result = try db.menu(
            at: active.end, current: active, apps: apps, focus: 5, idle: 3, chart: true, calendar: cal)
        #expect(expected.total == result.total && result.total == 1050)
        #expect(result.focusSeconds == expected.focusSeconds && result.focusSeconds == 1000)
        #expect(result.hourly == expected.hourly)
        #expect(result.runStart == stamp(4000))
        #expect(
            result.bins.map(\.total)
                == TimeBin.series(expected, interval: nil, isDay: true, calendar: cal).map(\.total))
        #expect(result.apps.count <= 6)
        let reduced = try db.menu(
            at: active.end, current: active, apps: apps, focus: 5, idle: 3, chart: true, calendar: cal,
            includeHourly: false, categoryRule: true)
        #expect(reduced.hourly.isEmpty && reduced.total == result.total && reduced.apps == result.apps)
        #expect(reduced.runSeconds == result.runSeconds && reduced.focusSeconds == result.focusSeconds)
        #expect(reduced.bins.map(\.values) == result.bins.map(\.values))
        #expect(result.categorySeconds("Item", apps: apps, excluding: []) == nil)
        #expect(reduced.categorySeconds("Item", apps: apps, excluding: []) == 1050)
        var corrected = apps
        corrected["demo.1"]?.ignored = true
        corrected["demo.3"]?.category = "Other"
        let visible = try #require(reduced.categorySeconds("Item", apps: corrected, excluding: ["demo.5"]))
        #expect(visible == 750)
        var rule = PersonalRules()
        rule.suggestBreak = true
        rule.category = "Item"
        rule.breakMinutes = 10
        #expect(rule.dueForBreak(seconds: visible, current: "Item", now: active.end, last: nil))
        #expect(result.liveTotal(at: stamp(4060), active: active, calendar: cal) == 1060)
        #expect(result.liveTotal(at: stamp(4060), active: nil, calendar: cal) == 1050)
        let closed = try db.menu(
            at: active.end, current: nil, apps: apps, focus: 5, idle: 3, chart: false, calendar: cal)
        #expect(closed.bins.isEmpty && closed.total == 1010)
    }
}

@Test func upgradesLegacyAppsAndKeepsCustomRules() throws {
    try stores { db, _ in
        let old = AppInfo("com.apple.Notes", "Notes", category: AppInfo.uncategorized)
        var custom = AppInfo("com.apple.Safari", "Safari", category: "Research")
        let unknown = AppInfo("example.no-match", "Fiction", category: AppInfo.uncategorized)
        #expect(CategorySuggestion.automatic(custom, url: nil) == nil)
        custom.category = AppInfo.uncategorized
        custom.automaticCategory = false
        #expect(CategorySuggestion.automatic(custom, url: nil) == nil)
        for app in [old, custom, unknown] { try db.save(app) }
        let review = CategoryReview(mode: .personal, apps: try db.apps(), seconds: [:])
        var updates = [String: CategorySuggestion]()
        for app in review.apps { updates[app.id] = CategorySuggestion.automatic(app, url: nil) }
        try db.applyCategories(updates, review: review)
        let stored = try db.apps()
        #expect(stored.contains(custom))
        #expect(stored.first { $0.id == old.id }?.category == "Productivity")
        #expect(stored.first { $0.id == unknown.id }?.category == AppInfo.otherApps)
        #expect(CategoryReview(mode: .personal, apps: stored, seconds: [:]).coverage().count == 1)
    }
}

@Test func upgradeFromPreLedgerStorePreservesRulesAndSessions() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "previous.sqlite")
    let app = AppInfo("com.apple.Notes", "Notes", category: "Research")
    let row = Session(app.id, origin, stamp(90))
    do {
        let old = try Store(url: url, mode: .professional)
        try old.save(app)
        try old.save(row)
        try old.db.write { db in
            try db.execute(
                sql: """
                    DROP TABLE workEntries;
                    ALTER TABLE apps DROP COLUMN automaticCategory;
                    DELETE FROM grdb_migrations WHERE identifier IN ('work-labels','work-planning','professional-work','automatic-categories');
                    """)
        }
    }
    let upgraded = try Store(url: url, mode: .professional)
    #expect(try upgraded.apps() == [app])
    #expect(try upgraded.history().sessions == [row])
    #expect(try upgraded.workEntries().isEmpty)
    #expect(!app.usesAutomaticCategory)
}

@Test func declaredCategoryWinsAndDocumentTypesFillMissingMetadata() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    for (n, id) in ["com.apple.Notes", "example.source-editor", "example.browser"].enumerated() {
        let url = folder.appending(path: "Fiction\(n).app")
        try FileManager.default.createDirectory(
            at: url.appending(path: "Contents"), withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"]
        if n == 0 { info["LSApplicationCategoryType"] = "public.app-category.education" }
        if n == 1 {
            info["CFBundleDocumentTypes"] = [
                ["CFBundleTypeRole": "Editor", "LSItemContentTypes": ["public.source-code"]]
            ]
        }
        if n == 2 { info["CFBundleURLTypes"] = [["CFBundleURLSchemes": ["http", "https"]]] }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: url.appending(path: "Contents/Info.plist"))
        let result = CategorySuggestion.lookup(id, "Fiction", url: url)
        #expect(result?.category == ["Education", "Development", "Browsing"][n])
        #expect(result?.source == (n == 0 ? .declaration : .capabilities))
    }
}

@Test func idlePollingPreservesActiveThresholds() {
    #expect(
        TrackingPolicy.interval(away: true, contextual: false, media: false, saving: false, remaining: 60) == 8)
    #expect(
        TrackingPolicy.interval(away: true, contextual: false, media: false, saving: true, remaining: 60) == 15)
    #expect(TrackingPolicy.interval(away: false, contextual: false, media: false, saving: true, remaining: 2) == 2)
}

@Test func plansRepeatPreservingWallTimeAndResetSteps() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 12)))
    var plan = WorkPlan("Draft", project: "A", due: date, minutes: 60)
    plan.recurrence = .daily
    plan.steps = ["Review"]
    plan.checked = [0]
    var book = BusinessBook()
    book.plans = [plan]
    try book.finish(plan.id, calendar: calendar)
    #expect(book.plans[0].done)
    #expect(book.plans[1].due.timeIntervalSince(date) == 23 * 3600)
    #expect(book.plans[1].checked.isEmpty)
    #expect(book.plans[1].steps == plan.steps)
    #expect(book.plans[1].id != plan.id)
    #expect(throws: WorkError.stale) { try book.finish(plan.id) }
}

@Test func timesheetSplitsLocalDaysAndKeepsNonbillableWork() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
    let before = date.addingTimeInterval(-3600)
    let end = date.addingTimeInterval(86400)
    let rows = [
        WorkEntry(title: "Before", project: "A", start: before.addingTimeInterval(-60), end: before),
        WorkEntry(title: "During", project: "A", start: before, end: end, billable: true),
        WorkEntry(title: "After", project: "B", start: end, end: end.addingTimeInterval(3600), billable: true),
    ]
    let projects = [
        Project("A", client: "C", rate: 120, workspace: "Main", budget: 500), Project("B", client: "C", rate: 180),
    ]
    var book = BusinessBook()
    book.expenses = [
        Expense("Tool", project: "A", date: date, amount: 17),
        Expense("Other", project: "B", date: date, amount: 18),
    ]
    let sheet = Timesheet(
        entries: rows, projects: projects, book: book, range: nil, workspace: "Main", client: "C",
        calendar: calendar)
    #expect(sheet.days.map(\.seconds) == [3660, 82800, 3600])
    #expect(sheet.billable == 90000)
    #expect(sheet.value == 3000)
    #expect(sheet.cost == 17)
    #expect(sheet.balances.first?.budget == 500)
    #expect(sheet.balances.first?.margin == 2983)
    #expect(sheet.pending.count == 1)
    let part = Timesheet(entries: rows, projects: projects, book: book, range: DateInterval(start: date, end: end))
    #expect(part.partial && part.pending.isEmpty)
    #expect(part.billable == 86400)
}

@Test func professionalBookRoundTripAndStaleProtection() throws {
    try stores { home, work in
        let plan = WorkPlan("Draft", project: "A", due: .now, minutes: 30)
        var book = BusinessBook()
        book.plans = [plan]
        book.expenses = [Expense("Tool", project: "A", date: stamp(0), amount: 2.25)]
        let projects = [Project("A", client: "C", rate: 100, workspace: "Team", budget: 1000)]
        try work.set("projects", projects)
        let row = try work.saveWork(
            WorkEntry(
                title: "Draft", project: "A", start: stamp(0), end: stamp(3600), billable: true, planID: plan.id))
        #expect(try work.plannedSeconds(excluding: nil)[plan.id] == 3600)
        #expect(try work.plannedSeconds(excluding: row.id).isEmpty)
        let invoice = try Invoice(entries: [row], projects: projects, currency: "BRL")
        try book.issue(invoice)
        #expect(throws: BillingError.invalid) { try book.issue(invoice) }
        #expect(throws: ModeError.wrongHistory) { try home.saveBusiness(book, replacing: BusinessBook()) }
        try work.saveBusiness(book, replacing: BusinessBook())
        #expect(throws: BillingError.stale) { try work.saveBusiness(book, replacing: BusinessBook()) }
        #expect(throws: BillingError.locked) { try work.deleteWork(row) }
        #expect(throws: BillingError.locked) { try work.saveWork(row, replacing: row) }
        try work.set("mcp", true)
        let limited = try work.history(mcp: true)
        #expect(limited.business == nil)
        #expect(limited.projects.first?.workspace == nil && limited.projects.first?.budget == nil)
        #expect(try work.history(DateInterval(start: stamp(0), end: stamp(300))).business == nil)
        let archive = try work.history()
        #expect(archive.business == book)
        let decoded = try Backup.decode(
            Backup.encode(archive, password: "example phrase for tests"), password: "example phrase for tests")
        try work.restore(decoded)
        #expect(try work.business() == book)
        var bad = archive
        bad.business?.plans[0].priority = 100
        #expect(throws: HistoryError.invalid) { try work.restore(bad) }
        #expect(try work.business() == book)
        try work.set("projects", [Project("A", client: "Other", rate: 300)])
        var paid = book
        paid.markPaid(invoice.id)
        try work.saveBusiness(paid, replacing: book)
        #expect(try work.business().invoices.first?.total == 100)
        var voided = paid
        voided.voidInvoice(invoice.id)
        try work.saveBusiness(voided, replacing: paid)
        try work.deleteWork(row)
        #expect(throws: (any Error).self) { try work.saveBusiness(book, replacing: voided) }
        try work.restore(Archive(apps: [], sessions: [], mode: .professional))
        #expect(try work.business() == BusinessBook())
    }
}

@Test func calendarGapsExcludeExistingEntriesAndFuture() {
    let day = DateInterval(start: stamp(0), end: stamp(86400))
    let event = DateInterval(start: stamp(-120), end: stamp(600))
    let rows = [
        WorkEntry(title: "First", project: "", start: stamp(30), end: stamp(120)),
        WorkEntry(title: "Second", project: "", start: stamp(200), end: stamp(240)),
    ]
    let gaps = availableWork(event: event, day: day, entries: rows.reversed(), until: stamp(300))
    #expect(gaps.map(\.duration) == [30, 80, 60])
    #expect(availableWork(event: event, day: day, entries: rows, until: stamp(-1)).isEmpty)
}

@Test func reviewContainsOnlyDailyTotalsAndCSVProtectsCells() throws {
    let row = WorkEntry(title: "=private", project: " @project", start: stamp(0), end: stamp(3600), billable: true)
    let sheet = Timesheet(entries: [row], projects: [], book: BusinessBook(), range: nil)
    let review = try SheetReview(sheet, title: "Week")
    var reply = review
    reply.decision = .approved
    let data = try JSONEncoder().encode(reply)
    #expect(try SheetReview.read(data).matches(review))
    #expect(!String(decoding: data, as: UTF8.self).contains("private"))
    #expect(!String(decoding: data, as: UTF8.self).contains("project"))
    #expect(try !reply.matches(SheetReview(sheet, title: "Month")))
    #expect(throws: (any Error).self) { try SheetReview.read(Data(repeating: 0, count: 1_000_001)) }
    #expect(sheet.csv(includeTitles: true).contains("'=private"))
    #expect(sheet.csv(includeTitles: true).contains("' @project"))
    #expect(!sheet.csv(includeTitles: false).contains("private"))
}

@Test func questionsUseLocalCalendarAndRejectAmbiguousApps() throws {
    let app = AppInfo("org.test.safari", "Safari")
    let now = stamp(50000)
    let yesterday = try #require(HistoryQuestion("Quanto tempo no Safari ontem?", apps: [app], now: now))
    #expect(yesterday.subject == .app(app.id))
    #expect(yesterday.range.end == Calendar.current.startOfDay(for: now))
    #expect(HistoryQuestion("Time in Safari yesterday", apps: [app, app]) == nil)
    #expect(HistoryQuestion("Quais apps mais usei na semana passada?", apps: [])?.subject == .applications)
    #expect(HistoryQuestion("Categorias mais usadas neste mês", apps: [])?.subject == .categories)
    #expect(HistoryQuestion("Top categories this month", apps: [])?.subject == .categories)
    #expect(HistoryQuestion("Unknown app today", apps: [app]) == nil)
    #expect(HistoryQuestion("Total today yesterday", apps: []) == nil)
}

@Test func localCategoryCorrectionsRequireConsistentProductAndPublisher() {
    var choice = AppInfo("org.test.stable", "Acme Canvas 3.1", category: "Drawing")
    choice.automaticCategory = false
    let candidate = AppInfo("org.test.preview", "Acme Canvas Beta", category: AppInfo.otherApps)
    let unrelated = AppInfo("org.example.preview", "Acme Canvas", category: AppInfo.otherApps)
    let matches = CategorySuggestion.learnedSuggestions(for: [candidate, unrelated], from: [choice])
    #expect(matches[candidate.id]?.category == "Drawing")
    #expect(matches[unrelated.id] == nil)
    var other = choice
    other.id = "org.test.nightly"
    other.category = "Other"
    #expect(CategorySuggestion.learnedSuggestions(for: [candidate], from: [choice, other]).isEmpty)
    choice.ignored = true
    #expect(CategorySuggestion.learnedSuggestions(for: [candidate], from: [choice]).isEmpty)
}

@Test func migrationPreservesOlderTimerAndNeverChargesByDefault() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "prior.sqlite")
    let entry = WorkEntry(title: "Research", project: "Atlas", start: stamp(0), end: stamp(3600), timed: true)
    do {
        let old = try Store(url: url, mode: .professional)
        try old.saveWork(entry)
        try old.db.write { db in
            try db.execute(
                sql: """
                    DROP INDEX workPlan;
                    ALTER TABLE workEntries DROP COLUMN planID;
                    ALTER TABLE workEntries DROP COLUMN billable;
                    ALTER TABLE workEntries DROP COLUMN tags;
                    ALTER TABLE workEntries DROP COLUMN team;
                    DELETE FROM grdb_migrations WHERE identifier IN ('work-planning','work-labels');
                    """)
        }
    }
    let upgraded = try Store(url: url, mode: .professional)
    let rows = try upgraded.workEntries()
    #expect(rows == [entry])
    let sheet = Timesheet(
        entries: rows, projects: [Project("Atlas", client: "C", rate: 100)],
        book: try upgraded.business(), range: nil)
    #expect(sheet.seconds == 3600)
    #expect(sheet.value == 0 && sheet.pending.isEmpty)
}

@Test func invoiceRejectsMixedWorkspacesAndChangedRates() throws {
    try stores { _, db in
        let a = Project("A", client: "Studio", rate: 135, workspace: "One")
        let b = Project("B", client: "Studio", rate: 150, workspace: "Two")
        let first = try db.saveWork(
            WorkEntry(title: "First", project: a.id, start: stamp(0), end: stamp(60), billable: true))
        let second = try db.saveWork(
            WorkEntry(title: "Second", project: b.id, start: stamp(60), end: stamp(120), billable: true))
        #expect(throws: BillingError.invalid) {
            try Invoice(entries: [first, second], projects: [a, b], currency: "USD")
        }
        let draft = try Invoice(entries: [first], projects: [a, b], currency: "USD")
        #expect(draft.total == 2.25)
        var next = BusinessBook()
        try next.issue(draft)
        var changed = a
        changed.rate += 1
        try db.set("projects", [changed, b])
        #expect(throws: BillingError.stale) { try db.saveBusiness(next, replacing: BusinessBook()) }
        #expect(try db.business().invoices.isEmpty)
    }
}

@Test func invoicePaymentsAreExactReversibleAndKeptOutOfPersonalData() throws {
    try stores { home, work in
        let projects = [Project("One", client: "Client", rate: 100, workspace: "Studio")]
        try work.set("projects", projects)
        let entry = try work.saveWork(
            WorkEntry(title: "Draft", project: "One", start: stamp(0), end: stamp(3600), billable: true))
        let item = try Invoice(entries: [entry], projects: projects, currency: "BRL")
        var book = BusinessBook()
        try book.issue(item)
        try work.saveBusiness(book, replacing: BusinessBook())
        let original = book
        for invalid: Decimal in [0, -1, 0.001, 100.01, .nan] {
            #expect(throws: BillingError.invalid) { try book.recordPayment(item.id, amount: invalid) }
        }
        #expect(throws: BillingError.invalid) { try book.recordPayment(item.id, amount: 1, date: .distantFuture) }
        #expect(book == original)
        let amount = try #require(Invoice.paymentAmount("33,33", locale: Locale(identifier: "pt_BR")))
        #expect(Invoice.paymentAmount("33.33", locale: Locale(identifier: "en_US")) == amount)
        #expect(Invoice.paymentAmount("33.333", locale: Locale(identifier: "en_US")) == nil)
        #expect(Invoice.paymentAmount("33.33", locale: Locale(identifier: "pt_BR")) == nil)
        try book.recordPayment(item.id, amount: amount)
        #expect(book.invoices[0].outstanding == Decimal(6667) / 100 && !book.invoices[0].paid)
        #expect(throws: BillingError.invalid) { try book.recordPayment(item.id, amount: 66.68) }
        try work.saveBusiness(book, replacing: original)
        try work.set("mcp", true)
        #expect(try work.history(mcp: true).business == nil)
        #expect(throws: ModeError.wrongHistory) { try home.saveBusiness(book, replacing: BusinessBook()) }
        let backup = try Backup.encode(work.history(), password: "temporary test only")
        try work.restore(Backup.decode(backup, password: "temporary test only"))
        #expect(try work.business() == book)
        let partial = book
        book.markPaid(item.id)
        #expect(book.invoices[0].paid && book.invoices[0].received == 100)
        #expect(book.invoices[0].payments?.count == 2)
        #expect(throws: BillingError.invalid) { try book.recordPayment(item.id, amount: 1) }
        try work.saveBusiness(book, replacing: partial)
        #expect(throws: BillingError.stale) { try work.saveBusiness(original, replacing: partial) }
        let receipt = try #require(book.invoices[0].payments?.last)
        try book.removePayment(receipt.id, from: item.id)
        #expect(book == partial)
        #expect(throws: BillingError.stale) { try book.removePayment(receipt.id, from: item.id) }
        #expect(throws: BillingError.locked) { try work.deleteWork(entry) }
    }
}

@Test func statementsDoNotMixCurrenciesWorkspacesOrLegacyReceipts() throws {
    let entry = WorkEntry(title: "A", project: "One", start: stamp(0), end: stamp(3600), billable: true)
    func invoice(_ name: String, _ currency: String) throws -> Invoice {
        try Invoice(
            entries: [entry], projects: [Project("One", client: "Client", rate: 120, workspace: name)],
            currency: currency)
    }
    var paid = try invoice("West", "BRL")
    paid.paid = true
    let old = try JSONDecoder().decode(Invoice.self, from: JSONEncoder().encode(paid))
    #expect(old.valid && old.payments == nil && old.received == 120 && old.outstanding == 0)
    let groups = try ClientStatement.groups([
        old, invoice("West", "BRL"), invoice("East", "BRL"), invoice("West", "USD"),
    ])
    #expect(groups.count == 3)
    let west = try #require(groups.first { $0.id.workspace == "West" && $0.id.currency == "BRL" })
    #expect(west.billed == 240 && west.received == 120 && west.outstanding == 120)
    var bad = old
    let payment = Invoice.Payment(id: UUID(), date: .now, amount: 60)
    bad.payments = [payment, payment]
    #expect(!bad.valid)
}

@Test func breakdownCountsPurposeBeforeAuthorizedSitesAndPreservesAppRules() {
    let browser = AppInfo("com.apple.Safari", "Safari", category: "Browsing")
    let draft = AppInfo("org.sample.draft", "Draft", category: "Projects / Research")
    var hidden = AppInfo("org.sample.private", "Hidden")
    hidden.ignored = true
    var selected = Session(browser.id, stamp(0), stamp(10), domain: "youtube.com")
    selected.purpose = .study
    let rows = [
        selected, Session(browser.id, stamp(10), stamp(30), domain: "music.youtube.com"),
        Session(browser.id, stamp(30), stamp(60), domain: "www.youtube.com"),
        Session(draft.id, stamp(60), stamp(80), domain: "github.com"),
        Session(hidden.id, stamp(80), stamp(400), domain: "github.com"),
    ]
    let apps = [browser, draft, hidden]
    let lookup = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
    let report = Report(Archive(apps: apps, sessions: rows))
    let lens = CategoryBreakdown(report: report, apps: lookup, browsers: [browser.id])
    #expect(lens.total == 80 && lens.manual == 10 && lens.classifiedWeb == 50)
    #expect(lens.groups["Learning"] == ["Education": 10])
    #expect(lens.groups["Projects"] == ["Research": 20])
    #expect(lens.domains == ["Music": 20, "Video": 30])
    #expect(report.categories["Browsing"] == 60)
    let disabled = CategoryBreakdown(report: report, apps: lookup)
    #expect(disabled.domains.isEmpty && disabled.groups["Tools"] == ["Browsing": 50])
    let excluded = CategoryBreakdown(
        report: report, apps: lookup, browsers: [browser.id], exclusions: "youtube.com")
    #expect(disabled.groups == excluded.groups)
    for bad in [
        "notyoutube.com", "youtube.com.example.net", "youtube.com/a", "x@y.youtube.com", "www..youtube.com",
    ] {
        #expect(CategoryBreakdown.website(bad) == nil)
    }
}

@Test func familyReportAndLearningRespectPublisherAndEditionBoundaries() {
    var stable = AppInfo("org.sample.main", "Acme Studio 3.2", category: "Art")
    stable.automaticCategory = false
    let early = AppInfo("org.sample.preview", "Acme Studio 4 Early Access", category: AppInfo.otherApps)
    let unrelated = AppInfo("org.example.preview", "Acme Studio 4 Early Access", category: AppInfo.otherApps)
    let apps = [stable, early, unrelated]
    let suggestions = CategorySuggestion.learnedSuggestions(for: [early, unrelated], from: [stable])
    #expect(suggestions.count == 1 && suggestions[early.id]?.category == "Art")
    let rows = apps.enumerated().map { n, app in
        Session(app.id, stamp(Double(n * 60)), stamp(Double((n + 1) * 60)))
    }
    let report = Report(Archive(apps: apps, sessions: rows))
    let result = CategoryBreakdown(
        report: report, apps: Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) }))
    #expect(result.families.count == 1 && result.families.first?.seconds == 120)
    #expect(CategorySuggestion.family(AppInfo("org.sample.helper", "Helper")) == nil)
    #expect(CategorySuggestion.family(AppInfo("com.apple.Safari.WebApp.123", "Acme Studio")) == nil)
    #expect(
        CategorySuggestion.family(AppInfo("br.com.acme.editor", "Studio"))
            != CategorySuggestion.family(AppInfo("br.com.other.editor", "Studio")))
}

@Test func upgradingHistoryPreservesSessionsWithNoPurpose() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "old.sqlite")
    let row = Session("a", stamp(0), stamp(30))
    do {
        let old = try Store(url: file)
        try old.save(AppInfo("a", "A"))
        try old.save(row)
        try old.db.write { db in
            try db.execute(
                sql:
                    "ALTER TABLE sessions DROP COLUMN purpose; DELETE FROM grdb_migrations WHERE identifier='session-purpose';"
            )
        }
    }
    let migrated = try Store(url: file)
    #expect(try migrated.history().sessions == [row])
    var edit = row
    edit.purpose = .research
    try migrated.edit(edit)
    #expect(try migrated.history().sessions == [edit])
}

@Test func weeklyCoverageUsesRecentActiveAppsAndClearsWithHistory() throws {
    try stores { db, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var excluded = AppInfo("disabled", "Ignored")
        excluded.ignored = true
        var unknown = AppInfo("b", "B", category: AppInfo.otherApps)
        for app in [AppInfo("a", "A", category: "Games"), unknown, excluded, AppInfo("c", "C"), AppInfo("d", "D")]
        { try db.save(app) }
        try db.save(Session("a", stamp(-180), stamp(-60)))
        try db.save(Session("b", stamp(-60), stamp(0)))
        try db.save(Session("disabled", stamp(-500), stamp(-200)))
        try db.save(Session("d", stamp(-90 * 86400), stamp(-90 * 86400 + 50)))
        #expect(try db.firstActivity()["a"] == stamp(-180))
        let then = try db.measureCategories(now: stamp(0), calendar: cal)
        #expect(then.classified == 1 && then.apps == 2)
        #expect(then.timeShare == 2.0 / 3.0)
        try db.recordCategories(then)
        unknown.category = "Design"
        try db.save(unknown)
        let now = try db.measureCategories(now: stamp(7 * 86400), calendar: cal)
        #expect(now.classified == 2 && now.apps == 2 && now.timeShare == 1)
        try db.recordCategories(now)
        try db.recordCategories(then)
        #expect(try db.categoryCheckpoints() == [then, now])
        #expect(try work.categoryCheckpoints().isEmpty)
        let next = try db.measureCategories(now: stamp(14 * 86400), calendar: cal)
        try db.recordCategories(next)
        #expect(try db.categoryCheckpoints() == [now, next])
        try db.clearHistory()
        #expect(try db.categoryCheckpoints().isEmpty)
    }
}

@Test func retentionPreviewMatchesAtomicCleanupAndDoesNotDeleteAnything() throws {
    try stores { home, work in
        for db in [home, work] {
            try db.save(AppInfo("a", "A"))
            try db.save(Session("a", stamp(-50), stamp(0)))
            try db.save(Session("a", stamp(10), stamp(90)))
            try db.save(Session("a", stamp(100), stamp(120)))
        }
        try work.saveWork(WorkEntry(title: "One", project: "", start: stamp(-60), end: stamp(0)))
        let keep = try work.saveWork(WorkEntry(title: "Two", project: "", start: stamp(0), end: stamp(70)))
        var plan = Routine()
        var habit = Habit("Run", start: stamp(-200000))
        habit.minutes[Habit.key(stamp(-190000))] = 15
        habit.rest.insert(Habit.key(stamp(-90000)))
        plan.habits = [habit]
        var rating = Reflection()
        rating.energy = 4
        plan.reflect(rating, on: stamp(-90000), period: 1)
        try home.saveRoutine(plan, replacing: Routine())
        let cutoff = stamp(40)
        let user = try home.previewRetention(before: cutoff)
        #expect(user.sessions.removed == 1 && user.sessions.clipped == 1 && user.sessions.seconds == 80)
        #expect(user.habitDays == 1 && user.restDays == 1 && user.reflections == 1 && user.tasks == nil)
        #expect(try home.history().sessions.count == 3)
        #expect(try home.routine() == plan)
        let pro = try work.previewRetention(before: cutoff)
        #expect(pro.tasks?.removed == 1 && pro.tasks?.clipped == 1 && pro.tasks?.seconds == 100)
        try work.db.write { db in
            try db.execute(
                sql:
                    "CREATE TRIGGER stopRetention BEFORE DELETE ON workEntries BEGIN SELECT RAISE(ABORT,'test'); END"
            )
        }
        #expect(throws: (any Error).self) { try work.retainHistory(from: cutoff) }
        #expect(try work.history().sessions.count == 3)
        #expect(try work.workEntries(in: nil).count == 2)
        try work.db.write { db in try db.execute(sql: "DROP TRIGGER stopRetention") }
        try work.retainHistory(from: cutoff)
        let result = try work.workEntries(in: nil)
        #expect(result.count == 1 && result.first?.id == keep.id && result.first?.seconds == 30)
        #expect(try work.history().sessions.first?.start == cutoff)
        try home.retainHistory(from: cutoff)
        let after = try home.previewRetention(before: cutoff)
        #expect(
            after.sessions.seconds == 0 && after.habitDays == 0 && after.restDays == 0 && after.reflections == 0)
        #expect(try home.routine().habits.count == 1)
        #expect(throws: HistoryError.invalid) { try home.retainHistory(from: .distantFuture) }
    }
}

@Test func storageTrendIsBoundedAndModeLocal() throws {
    try stores { db, work in
        let value = try db.storageReading()
        #expect(value.allocated > 0 && value.occupied <= value.allocated && value.occupied > 0)
        for index in 1...32 {
            try db.sampleStorage(at: stamp(Double(index * 86400)))
            try db.sampleStorage(at: stamp(Double(index * 86400 + 10)))
        }
        let history = try db.storageTrend()
        #expect(history.count == 30 && history.first?.date == stamp(3 * 86400))
        #expect(try work.storageTrend().isEmpty)
        try db.clearHistory()
        #expect(try db.storageTrend().isEmpty)
    }
}

@Test func dashboardCursorFiltersBeforeDecodingAndOmitsPrivateLedgers() throws {
    try stores { db, work in
        let id = "a?'Test"
        var app = AppInfo(id, "First", category: "Art")
        app.tags = "Hot,Cold"
        let other = AppInfo("b", "B", category: "Music")
        let rows = [
            Session(id, stamp(-200000), stamp(15)), Session("b", stamp(15), stamp(60)),
            Session(id, stamp(60), stamp(120)),
        ]
        try db.restore(Archive(apps: [other, app], sessions: rows))
        let interval = DateInterval(start: stamp(1), end: stamp(61))
        let selected = try db.dashboard(interval, filter: .app(id))
        #expect(selected.sessions == [rows[0], rows[2]])
        #expect(Report(selected, in: interval).total == 15)
        #expect(try db.dashboard(nil, filter: .tag("Cold")).sessions == selected.sessions)
        #expect(try db.dashboard(nil, filter: .category("Music")).sessions == [rows[1]])
        #expect(try db.dashboard(nil, filter: .app("unknown")).sessions.isEmpty)
        #expect(try db.dashboard(nil).sessions == rows)
        #expect(try db.dashboard(nil).routine == nil)
        #expect(try work.dashboard(nil).business == nil)
        #expect(try work.dashboard(nil).mode == .professional)
        #expect(try work.dashboard(nil, filter: .app("none")).mode == .professional)
        let many = (0...905).map { AppInfo("sample.\($0)", "Sample \($0)", category: "Art") }
        try db.restore(Archive(apps: [app, other] + many, sessions: rows))
        #expect(try db.dashboard(interval, filter: .category("Art")).sessions == selected.sessions)
    }
}

@Test func cancellingDashboardReadDoesNotPublishAPartialReport() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try Store(url: root.appending(path: "cancel.sqlite"))
    let cancelled = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        return try store.dashboard(nil)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func batteryPolicyPreservesDeadlinesAndRespectsPerModeChoice() {
    #expect(TrackingPolicy.conservesPower(lowPower: false, thermalPressure: false, onBattery: true, adapt: true))
    #expect(!TrackingPolicy.conservesPower(lowPower: false, thermalPressure: false, onBattery: true, adapt: false))
    #expect(!TrackingPolicy.conservesPower(lowPower: false, thermalPressure: false, onBattery: false, adapt: true))
    #expect(TrackingPolicy.conservesPower(lowPower: true, thermalPressure: false, onBattery: false, adapt: false))
    #expect(TrackingPolicy.conservesPower(lowPower: false, thermalPressure: true, onBattery: false, adapt: false))
    for saving in [true, false] {
        for context in [true, false] {
            let interval = TrackingPolicy.interval(
                away: false, contextual: context, media: true, saving: saving, remaining: 2)
            #expect(interval == 2)
        }
    }
}

@Test func personalJournalExcludesPrivateContentAndClipsGaps() throws {
    var hidden = AppInfo("h", "Hidden")
    hidden.ignored = true
    let archive = Archive(
        apps: [AppInfo("a", "Book"), hidden, AppInfo(Confidential.id, "Private")],
        sessions: [
            Session("a", stamp(-2), stamp(20)), Session("h", stamp(20), stamp(70)),
            Session("a", stamp(80), stamp(150)), Session(Confidential.id, stamp(150), stamp(500)),
            Session("a", stamp(500), stamp(900)),
        ])
    let value = JournalDraft(archive, during: .init(start: stamp(0), end: stamp(700)))
    #expect(value.blocks.map(\.gap) == [false, true, false])
    #expect(value.blocks.flatMap(\.names) == ["Book", "Book"])
    #expect(value.recorded == 290 && value.missing == 410)
    #expect(value.blocks[1].range.duration == 350)
    let empty = JournalDraft(archive, during: .init(start: stamp(200), end: stamp(220)))
    #expect(empty.blocks.count == 1 && empty.blocks[0].gap && empty.recorded == 0)
}

@Test func journalIsPersonalAndAtomicDuringRestoreAndCleanup() throws {
    try stores { home, work in
        let item = JournalEntry(.daily, start: stamp(0), end: stamp(86400), text: "A short note")
        let other = JournalEntry(.daily, start: stamp(0), end: stamp(86400), text: "Another")
        #expect(try !work.db.read { try $0.tableExists("journal") })
        #expect(throws: ModeError.self) { try work.saveJournal(item) }
        #expect(throws: ModeError.self) { try work.searchJournal("note") }
        try home.saveJournal(item)
        #expect(throws: ProtectionError.self) { try home.saveJournal(other) }
        var revised = item
        revised.text = "Research"
        try home.saveJournal(revised, replacing: item)
        #expect(throws: ProtectionError.self) { try home.removeJournal(item) }
        try home.set("mcp", true)
        #expect(try home.history(mcp: true).journal == nil)
        #expect(try home.history(.init(start: stamp(0), end: stamp(700))).journal == nil)
        #expect(try home.dashboard(nil).journal == nil)
        let backup = try Backup.encode(home.history(), password: "synthetic password")
        let verified = try Backup.decode(backup, password: "synthetic password")
        #expect(verified.journal == [revised])
        var invalid = verified
        invalid.journal = [item, other]
        #expect(throws: (any Error).self) { try home.restore(invalid) }
        #expect(try home.journal() == [revised])
        #expect(try home.previewRetention(before: stamp(1)).journalEntries == 1)
        try home.retainHistory(from: stamp(1))
        #expect(try home.journal().isEmpty)
        try home.restore(verified)
        #expect(try home.journal() == [revised])
        try home.clearHistory()
        #expect(try home.journal().isEmpty)
    }
}

@Test func searchOrdersEvidenceAndDoesNotRevealFutureCapsulesOrPrivateSessions() throws {
    try stores { db, _ in
        var hidden = AppInfo("hidden", "Swift Hidden")
        hidden.ignored = true
        try db.save(hidden)
        try db.save(AppInfo("book", "Book"))
        try db.save(AppInfo("dev", "Swift Studio"))
        try db.save(Session("hidden", stamp(1), stamp(2), project: "Swift"))
        try db.save(Session("book", stamp(3), stamp(4), project: "Swift book"))
        try db.save(Session("dev", stamp(10), stamp(12), project: "Swift", domain: "secret.invalid"))
        let sealed = JournalEntry(.capsule, start: stamp(0), end: stamp(60), text: "Swift")
        let note = JournalEntry(.note, start: stamp(6), end: stamp(7), text: "Swift · São Paulo")
        try db.saveJournal(sealed)
        #expect(try db.journalForDay(.init(start: stamp(0), end: stamp(60))).isEmpty)
        #expect(try db.journalForDay(.init(start: stamp(60), end: stamp(70))) == [sealed])
        try db.saveJournal(note)
        for q in ["When did I start learning Swift?", "Quando comecei a aprender Swift?", " swift "] {
            let hits = try db.searchJournal(q, now: stamp(20))
            #expect(hits.map(\.start) == [stamp(3), stamp(6), stamp(10)])
        }
        #expect(try db.searchJournal("Swift", now: stamp(60)).first?.entry == sealed)
        #expect(try db.searchJournal("sao").first?.entry == note)
        #expect(try db.searchJournal("secret").isEmpty)
        #expect(try db.searchJournal("   ").isEmpty)
        #expect(try db.journal(.note, in: .init(start: stamp(7), end: stamp(9))).isEmpty)
    }
}

@Test func phaseSummariesUseCivilDaysAndExcludePrivateSessions() throws {
    try stores { db, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let start = cal.date(from: DateComponents(year: 2025, month: 3, day: 9))!
        let end = cal.date(byAdding: .day, value: 2, to: start)!
        let phase = JournalEntry(.phase, start: start, end: end, text: "Music")
        #expect(end.timeIntervalSince(start) == 47 * 3600)
        try db.save(AppInfo("visible", "Player", category: "Music"))
        try db.save(AppInfo(Confidential.id, "Private"))
        try db.save(Session("visible", start.addingTimeInterval(-5), start.addingTimeInterval(3600)))
        try db.save(Session(Confidential.id, start.addingTimeInterval(3600), end))
        let value = try PhaseSummary(store: db, phase: phase, focus: 25, now: end, calendar: cal)
        #expect(value.days == 1 && value.length == 2 && value.total == 3600 && value.average == 1800)
        #expect(value.top == "Music" && value.focus == 3600)
        #expect(throws: ModeError.self) { try PhaseSummary(store: work, phase: phase, focus: 25) }
        #expect(try db.searchJournal("música", categories: ["Music": "Música"]).count == 1)
    }
}

@Test func returningInterestsRequireActivityAndRespectCorrections() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    func day(_ n: Int) -> Date { stamp(Double(n) * 86400) }
    let app = AppInfo("p", "Piano", category: "Music")
    let rows = [0, 1, 10, 32, 64].map { index in
        Session("p", day(index), day(index).addingTimeInterval(index == 10 ? 60 : 900))
    }
    func book(_ n: Int, _ plan: Routine) -> MemoryBook {
        let report = Report(.init(apps: [app], sessions: Array(rows.prefix(n))), calendar: cal)
        return MemoryBook(report, now: day(65), calendar: cal, plan: plan)
    }
    var plan = Routine()
    #expect(book(3, plan).interests.isEmpty)
    let interest = try #require(book(4, plan).interests.first)
    #expect(interest.gap == 30 && interest.category == "Music")
    plan.dismissReturn(interest)
    #expect(book(4, plan).interests.isEmpty)
    #expect(book(5, plan).interests.first?.date == day(64))
    plan.prune(before: day(35), calendar: cal)
    #expect(plan.dismissedReturns == nil)
}

@Test func weeklyCoverageSeparatesUpcomingAndUnrecordedTime() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.firstWeekday = 2
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let archive = Archive(
        apps: [AppInfo("a", "Writer", category: "Art"), AppInfo("b", "Browser", category: "Web")],
        sessions: [
            Session("a", stamp(-30), stamp(1200)), Session("b", stamp(1800), stamp(3600)),
            Session("a", stamp(3600), stamp(5300)),
        ])
    var plan = Routine()
    plan.blocks = [
        IdealBlock("Plan", category: "Art", start: 0, end: 60, weekdays: [4]),
        IdealBlock("Next", start: 60, end: 120, weekdays: [4]),
    ]
    let week = try WeeklyPlan(
        plan: plan, report: Report(archive, calendar: cal), date: origin, now: stamp(2700), calendar: cal)
    #expect(week.days.count == 7)
    #expect(week.planned == 7200 && week.due == 2700)
    #expect(week.matched == 1200 && week.other == 900 && week.missing == 600)
    let full = try WeeklyPlan(
        plan: plan, report: Report(archive, calendar: cal), date: origin, now: stamp(8100), calendar: cal)
    #expect(full.matched == 2900 && full.other == 1800 && full.missing == 2500)
    plan.breaks = [.init(from: origin, through: origin, calendar: cal)]
    let off = try WeeklyPlan(plan: plan, report: Report(archive), date: origin, calendar: cal)
    #expect(off.planned == 0 && off.coverage == nil)
}

@Test func restScheduleClipsCrossingVisitsWithoutChangingEitherLedger() throws {
    try stores { db, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        cal.firstWeekday = 2
        for (month, day, hours) in [(3, 9, 23), (11, 2, 25)] {
            let start = cal.date(from: DateComponents(year: 2025, month: month, day: day))!
            let end = cal.date(byAdding: .day, value: 1, to: start)!
            let a = start.addingTimeInterval(-30)
            let b = end.addingTimeInterval(60)
            let input = Archive(apps: [AppInfo("p", "Piano")], sessions: [Session("p", a, b)])
            var plan = Routine()
            plan.blocks = [IdealBlock("Weekend", start: 0, end: 1440, weekdays: [1])]
            let full = try WeeklyPlan(
                plan: plan, report: Report(input, calendar: cal), date: start, now: b, calendar: cal)
            #expect(full.planned == Double(hours * 3600))
            #expect(full.matched == full.planned)
            plan.breaks = [TimeOff(from: start, through: start, calendar: cal)]
            let result = plan.eligible(input, in: DateInterval(start: a, end: b), calendar: cal)
            #expect(result.sessions.map(\.seconds) == [30, 60])
            #expect(input.sessions.first?.seconds == Double(hours * 3600 + 90))
            try db.saveRoutine(plan, replacing: db.routine())
            #expect(try db.timeOff().first?.contains(start, calendar: cal) == true)
            #expect(try work.timeOff().isEmpty)
            let backup = try db.history()
            try db.saveRoutine(Routine(), replacing: plan)
            #expect(try db.timeOff().isEmpty)
            try db.restore(backup)
            #expect(try db.timeOff() == plan.breaks)
            plan.breaks?.append(.init(from: start, through: end, calendar: cal))
            #expect(!plan.valid)
        }
    }
}

@Test func workLabelsCarryThroughIdleSplitsAndStayOutOfDefaultExports() throws {
    try stores { _, db in
        var first = WorkEntry(
            title: "One", project: "A", start: stamp(0), end: stamp(120), timed: true, billable: true,
            tags: " Design,  Mac, design ", team: "=Studio ")
        first.cleanLabels()
        #expect(first.tags == "Design, Mac" && first.team == "=Studio")
        let saved = try db.saveWork(first)
        let review = try #require(IdleReview(saved, gaps: [DateInterval(start: stamp(20), end: stamp(40))]))
        try db.excludeIdle(review)
        try db.saveWork(
            WorkEntry(
                title: "Other", project: "A", start: stamp(120), end: stamp(180), tags: "Design", team: "Other"))
        let data = try db.workEntries()
        #expect(data.count == 3 && data[1].tags == "Design, Mac")
        let sheet = Timesheet(
            entries: data, projects: [], book: BusinessBook(), range: nil, team: "=studio", tag: "mac")
        #expect(sheet.rows.count == 2 && sheet.billable == 100)
        #expect(sheet.teams == ["=Studio", "Other"] && sheet.tags == ["Design", "Mac"])
        #expect(!sheet.csv(includeTitles: true).contains("Studio"))
        let csv = sheet.csv(includeTitles: false, includeLabels: true)
        #expect(csv.contains("'=Studio") && csv.contains("Design, Mac") && !csv.contains("One"))
        let restored = try Backup.decode(
            Backup.encode(db.history(), password: "test passphrase"), password: "test passphrase")
        try db.restore(restored)
        #expect(try db.workEntries() == data)
        var bad = data[0]
        bad.tags = String(repeating: "x", count: 61)
        #expect(throws: WorkError.self) { try db.saveWork(bad, replacing: data[0]) }
        bad.tags = "line\nbreak"
        #expect(!bad.validLabels)
    }
}

@Test func calendarReviewSeparatesLivePlannedAndUnloggedIntervals() {
    let day = DateInterval(start: stamp(0), end: stamp(300))
    let events = [
        WorkEntry(title: "Future", project: "", start: stamp(200), end: stamp(350)),
        WorkEntry(title: "Live", project: "", start: stamp(70), end: stamp(160)),
        WorkEntry(title: "Past", project: "", start: stamp(-9), end: stamp(60)),
    ]
    let logged = [WorkEntry(title: "Work", project: "", start: stamp(10), end: stamp(50))]
    let r = CalendarReview(events: events, day: day, saved: logged, running: stamp(90), now: stamp(120))
    #expect(r.upcoming.map(\.title) == ["Live", "Future"])
    #expect(r.drafts.map(\.seconds) == [10, 10, 20])
    #expect(r.drafts.allSatisfy { $0.start >= day.start && $0.end <= stamp(90) })
    let refreshed = CalendarReview(
        events: events, day: day, saved: logged + r.drafts, running: nil, now: stamp(120))
    #expect(refreshed.drafts.map(\.seconds) == [30])
    #expect(refreshed.upcoming == r.upcoming)
}

@Test func practiceGoalsCompareSourcesAndResetAtCivilQuarterBoundaries() throws {
    try stores { db, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var habit = Habit("Piano", start: origin, calendar: cal)
        var target = Practice(.hobby, hours: 5)
        target.apps = ["a", "b"]
        target.steps = [.init("First", hours: 1), .init("Next", hours: 3)]
        var hidden = AppInfo("b", "Ignored")
        hidden.ignored = true
        try db.save(hidden)
        try db.save(AppInfo("a", "Piano"))
        try db.save(Session("a", stamp(-100), stamp(3600)))
        try db.save(Session("b", stamp(4000), stamp(8000)))
        func day(_ n: Int) -> Date { stamp(Double(n * 86400)) }
        for n in 0...2 { habit.minutes[Habit.key(day(n), cal)] = 60 }
        habit.practice = target
        var plan = Routine()
        plan.habits = [habit]
        plan.breaks = [TimeOff(from: day(4), through: day(5), calendar: cal)]
        let date = day(3).addingTimeInterval(100)
        let a = try #require(db.practiceProgress(plan, on: date, now: date, calendar: cal).first)
        #expect(a.tracked == 3600 && a.manual == 10800 && a.credited == 10800)
        #expect(a.dailyPace == 3600 && a.sampleDays == 3 && a.forecast == day(7))
        #expect(a.range.start == origin && a.range.end == day(90))
        plan.habits[0].practice?.addOffline = true
        let b = try #require(db.practiceProgress(plan, on: date, now: date, calendar: cal).first)
        #expect(b.credited == 14400)
        let newQuarter = try #require(db.practiceProgress(plan, on: day(92), now: day(92), calendar: cal).first)
        #expect(newQuarter.credited == 0 && newQuarter.forecast == nil)
        plan.habits[0].practice?.period = .year
        let year = try #require(db.practiceProgress(plan, on: day(92), now: day(92), calendar: cal).first)
        #expect(year.credited == 14400 && year.dailyPace == nil)
        try db.saveRoutine(plan, replacing: Routine())
        #expect(try db.history().routine == plan)
        #expect(throws: ModeError.self) { try work.practiceProgress(plan, on: date, calendar: cal) }
        plan.habits[0].practice?.steps.append(.init("Duplicate", hours: 3))
        #expect(!plan.valid)
        target.apps = [Confidential.id]
        #expect(!target.valid)
    }
}

@Test func followUpsResolveDatesAndSubjectsWithoutRetainingExcludedApps() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let safari = AppInfo("s", "Safari", category: "Browser")
    let chat = AppInfo("c", "Chat", category: "Social Networking")
    func question(_ input: String, _ previous: HistoryQuestion? = nil) -> HistoryQuestion? {
        HistoryQuestion(
            input, apps: [safari, chat], now: stamp(300), calendar: cal,
            previous: previous, aliases: ["Browser": "Navegador"])
    }
    let initial = try #require(question("Quanto tempo no Safari hoje?"))
    let yesterday = try #require(question("E ontem?", initial))
    #expect(yesterday.subject.filter == .app("s") && yesterday.range.end == origin)
    let other = try #require(question("And Chat?", yesterday))
    #expect(other.subject == .app("c") && other.range == yesterday.range)
    #expect(question("E em 2024?", other)?.range.start == stamp(-366 * 86400))
    #expect(question("E em 2024-02-29?", other)?.range.start == stamp(-307 * 86400))
    #expect(question("Total em 2024-02-30", other) == nil)
    let ninety = try #require(question("Top apps last 90 days"))
    #expect(ninety.range.duration == 7776000.0)
    let thirty = try #require(question("Categorias nos últimos 30 dias"))
    #expect(thirty.range.duration == 2592000.0)
    #expect(question("All time", initial)?.range.end == stamp(300))
    #expect(question("Categoria navegador", other)?.subject == .category("Browser"))
    #expect(question("Redes sociais este ano")?.subject == .category("Social Networking"))
    #expect(question("E ontem?") == nil)
    #expect(question("E nada disso?", initial) == nil)
    var hidden = safari
    hidden.ignored = true
    #expect(HistoryQuestion("And yesterday?", apps: [hidden], previous: initial) == nil)
}

@Test func questionEvidencePagesClipTimeAndOmitIgnoredAndPrivateApps() throws {
    try stores { home, _ in
        var hidden = AppInfo("h", "Hidden", category: "Social Networking")
        hidden.ignored = true
        try home.save(hidden)
        try home.save(AppInfo(Confidential.id, "Private"))
        try home.save(AppInfo("a", "App", category: "Social Networking"))
        for i in 0..<30 {
            let s = Double(i) * 60
            try home.save(Session("a", stamp(s), stamp(s + 40)))
            try home.save(Session(i % 2 == 0 ? "h" : Confidential.id, stamp(s + 40), stamp(s + 60)))
        }
        let range = DateInterval(start: stamp(15), end: stamp(1760))
        let report = try home.comparison(in: range, visibleOnly: true)
        #expect(report.apps == ["a": 1165] && report.total == 1165)
        let first = try home.evidence(in: range, filter: .category("Social Networking"))
        let second = try home.evidence(in: range, filter: .app("a"), before: first.last?.start)
        #expect(first.count == 25 && second.count == 5)
        #expect(first.first?.end == range.end && second.last?.start == range.start)
        #expect((first + second).allSatisfy { $0.name == "App" })
        #expect((first + second).reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) } == report.total)
        #expect(try home.evidence(in: range, filter: .app("h")).isEmpty)
    }
}

@Test func weeklyBriefComparesPairedWeekdaysAndDoesNotCrossHiddenVisits() throws {
    try stores { home, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        cal.firstWeekday = 2
        let end = try #require(cal.dateInterval(of: .weekOfYear, for: origin)?.start)
        let from = try #require(cal.date(byAdding: .day, value: -14, to: end))
        for id in ["a", "b", "c", "h"] {
            var app = AppInfo(id, id, category: "Tools")
            app.ignored = id == "h"
            try home.save(app)
        }
        #expect(throws: ModeError.self) { try WeeklyBrief(store: work, focus: 25) }
        for i in 0..<14 where i != 3 {
            let day = from.addingTimeInterval(Double(i) * 86400)
            var cursor = day
            func visit(_ app: String, _ seconds: Double) throws {
                let stop = cursor.addingTimeInterval(seconds)
                try home.save(Session(app, cursor, stop))
                cursor = stop
            }
            try visit("a", i < 7 ? 600 : 900)
            if i == 2 { try visit("h", 10) }
            try visit("b", i.isMultiple(of: 2) ? 100 : 1200)
            try visit("c", 80)
            if i == 1 {
                let early = try WeeklyBrief(store: home, focus: 25, now: origin, calendar: cal)
                #expect(early.change("a").meanDifference == nil && early.change("a").proposedMinutes == nil)
            }
        }
        let brief = try WeeklyBrief(store: home, focus: 25, now: origin, calendar: cal)
        let change = brief.change("a")
        #expect(change.paired == 6 && change.currentDays == 7 && change.priorDays == 6)
        #expect(change.meanDifference == 300 && change.proposedMinutes == 85)
        #expect(brief.apps["h"] == nil && brief.change("h").current == 0)
        #expect(brief.sequences.first { $0.apps == ["a", "b", "c"] }?.examples.count == 12)
        #expect(brief.sequences.contains { $0.consecutiveDays && $0.apps == ["b", "a"] })
        #expect(brief.current.end == end && brief.prior.start == from)
    }
}

@Test func contextHintsRespectPermissionAndExistingChoices() {
    var row = Session("a", origin, stamp(3600))
    var app = AppInfo("a", "App")
    var c = ActivityContext()
    c.language = "Swift"
    c.focus = "Reuniões"
    row.context = c
    #expect(row.suggestedPurpose(for: app, focusLabels: false, developer: false) == nil)
    #expect(row.suggestedPurpose(for: app, focusLabels: true, developer: true) == .meetings)
    #expect(row.suggestedPurpose(for: app, focusLabels: false, developer: true) == .development)
    #expect(row.purpose == nil)
    row.purpose = .study
    #expect(row.suggestedPurpose(for: app, focusLabels: true, developer: true) == nil)
    row.purpose = nil
    app.ignored = true
    #expect(row.suggestedPurpose(for: app, focusLabels: true, developer: true) == nil)
    row.app = Confidential.id
    #expect(
        row.suggestedPurpose(for: AppInfo(Confidential.id, "Private"), focusLabels: true, developer: true) == nil)
}

@Test func weekDraftRespectsAvailabilityPracticeHoursAndClockChanges() throws {
    try stores { home, _ in
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let monday = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 4)))
        let prior = try #require(cal.date(byAdding: .day, value: -7, to: monday))
        let start = prior.addingTimeInterval(13 * 3600)
        try home.save(AppInfo("a", "App", category: "Design"))
        try home.save(Session("a", start, start.addingTimeInterval(3600)))
        let brief = try WeeklyBrief(store: home, focus: 25, now: monday, calendar: cal)
        var plan = Routine()
        plan.blocks = [IdealBlock("Lunch", start: 720, end: 780, weekdays: [2, 3])]
        let tue = try #require(cal.date(byAdding: .day, value: 1, to: monday))
        plan.breaks = [TimeOff(from: tue, through: tue, calendar: cal)]
        let result = try brief.draft(
            for: monday, plan: plan, priorities: ["Design", "Music"], weekdays: [2, 3, 4],
            earliest: 600, latest: 960, duration: 60, calendar: cal)
        #expect(result.count == 2)
        #expect(result.first?.start == 780 && result.first?.weekdays == [2])
        #expect(result.last?.start == 600 && result.last?.weekdays == [4] && result.last?.category == "Music")
        #expect(plan.blocks.count == 1)
        plan.blocks += result
        #expect(plan.valid)
        let blocked = try brief.draft(
            for: monday, plan: plan, priorities: ["Study"], weekdays: [2],
            earliest: 720, latest: 840, duration: 60, calendar: cal)
        #expect(blocked.isEmpty)
        let skipped = try brief.draft(
            for: monday, plan: plan, priorities: ["Study"], weekdays: [1],
            earliest: 120, latest: 180, duration: 60, calendar: cal)
        #expect(skipped.isEmpty)
        #expect(throws: HistoryError.self) {
            try brief.draft(
                for: monday, plan: plan, priorities: [], weekdays: [2], earliest: 8, latest: 12, duration: 60)
        }
    }
}

@Test func inventoryScansBundlesOnlyAndRespectsExclusionsAndCopies() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    func write(_ path: String, _ id: String) throws {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.appending(path: "Contents"), withIntermediateDirectories: true)
        let info = [
            "CFBundleIdentifier": id, "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "2.1",
            "CFBundleVersion": "77", "LSApplicationCategoryType": "public.app-category.education",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: url.appending(path: "Contents/Info.plist"))
        try Data(repeating: 7, count: 8192).write(to: url.appending(path: "Contents/Test"))
    }
    try write("Folder/Sample.app", "test.sample")
    try write("Copy.app", "test.sample")
    try write("Folder/Sample.app/Contents/Embedded.app", "test.helper")
    try write("Ignored.app", "test.hidden")
    try write("Excluded.app", "test.excluded")
    try FileManager.default.createSymbolicLink(
        at: folder.appending(path: "Alias.app"), withDestinationURL: folder.appending(path: "Copy.app"))
    var ignored = AppInfo("test.hidden", "Hidden")
    ignored.ignored = true
    let items = try InstalledApp.scan(
        roots: [folder, folder], known: [ignored.id: ignored], excluding: ["test.excluded"], measure: true)
    #expect(items.count == 1)
    let app = try #require(items.first)
    #expect(app.id == "test.sample" && app.copies == 2)
    #expect(app.info.category == "Education" && app.version == "2.1 (77)")
    #expect((app.bytes ?? 0) > 0)
}

@Test func inventoryLogsOnlyChangesAfterConsentAndPurgesOnDisable() throws {
    try stores { home, work in
        #expect(throws: ModeError.self) { try work.setInventory([:]) }
        #expect(try home.observeVersions(["a": "1"], excluding: []) == nil)
        try home.setInventory(["a": "1", Confidential.id: "1"], now: origin)
        let initial = try #require(try home.inventoryLog())
        #expect(initial.versions == ["a": "1"] && initial.events.isEmpty)
        let changes = try #require(try home.observeVersions(["a": "2", "b": "1"], excluding: [], now: stamp(30)))
        #expect(changes.events.count == 2 && changes.events.first?.previous == "1")
        #expect(changes.events.last?.previous == nil)
        let filtered = try #require(
            try home.observeVersions(["a": "2", "b": "1"], excluding: ["b"], now: stamp(90)))
        #expect(filtered.events.count == 1 && filtered.versions["b"] == nil)
        try home.retainHistory(from: stamp(60))
        #expect(try home.inventoryLog()?.events.isEmpty == true)
        try home.setInventory(nil)
        #expect(try home.observeVersions(["a": "3"], excluding: []) == nil)
        try home.setInventory(["a": "1"])
        try home.clearHistory()
        #expect(try home.inventoryLog() == nil)
    }
}

@Test func inventoryContrastsComparableToolsAndRetainedUseWithCosts() throws {
    try stores { home, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let day = 86400.0
        let items = ["a", "b", "c", "d"].map { InstalledApp(AppInfo($0, $0, category: "Design"), version: "1") }
        for app in items { try home.save(app.info) }
        try home.save(Session("a", stamp(-61 * day), stamp(-61 * day + 60)))
        try home.save(Session("a", stamp(-40 * day), stamp(-40 * day + 3600)))
        try home.save(Session("b", stamp(-5 * day), stamp(-5 * day + 5400)))
        let price = LicenseCost(app: "a", amount: 12, cycle: .monthly, start: stamp(-61 * day))
        try home.set("licenses", [price])
        let data = try InventoryReport(store: home, installed: items, excluding: ["d"], now: origin, calendar: cal)
        #expect(data.items.count == 3 && data.earliest == stamp(-61 * day))
        #expect(data.shifts.first?.falling.id == "a" && data.shifts.first?.rising.id == "b")
        #expect(data.items.filter(\.review).map(\.id) == ["a", "c"])
        #expect(data.items.first?.seconds == 3660 && data.items.first?.cost == 36)
        #expect(data.items.last?.last == nil && data.items.last?.visits == 0)
        #expect(throws: ModeError.self) { try InventoryReport(store: work, installed: items, excluding: []) }
    }
}

@Test func ruleTriggersRespectSelectionsExclusionsAndClockBoundaries() throws {
    var rules = PersonalRules()
    let app = AppInfo("test", "Sample", category: "Meetings")
    #expect(!rules.beginsFocus(on: app, excluded: [], busy: false))
    rules.launch = true
    rules.app = app.id
    #expect(rules.beginsFocus(on: app, excluded: [], busy: false))
    #expect(!rules.beginsFocus(on: app, excluded: [app.id], busy: false))
    #expect(!rules.beginsFocus(on: app, excluded: [], busy: true))
    rules.quiet = true
    #expect(rules.silence(category: "Meetings", presence: nil))
    #expect(rules.silence(category: nil, presence: .meeting))
    #expect(!rules.silence(category: "Music", presence: .playback))
    rules.suggestBreak = true
    rules.category = "Design"
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    #expect(rules.dueForBreak(seconds: 1800, current: "Design", now: origin, last: stamp(-1), calendar: cal))
    #expect(!rules.dueForBreak(seconds: 1800, current: "Design", now: stamp(600), last: origin, calendar: cal))
    #expect(!rules.dueForBreak(seconds: 1799, current: "Design", now: origin, last: nil))
    rules.displays = true
    rules.external = "Studio"
    #expect(rules.layout(connected: true, prior: nil) == "Studio")
    #expect(rules.layout(connected: true, prior: true) == nil)
    rules.scheduled = true
    rules.weekday = 4
    rules.hour = 10
    #expect(rules.scheduleDate(now: stamp(36000), calendar: cal) == stamp(36000))
    #expect(rules.scheduleDate(now: stamp(35999), calendar: cal) == stamp(36000 - 7 * 86400))
    #expect(try JSONDecoder().decode(PersonalRules.self, from: JSONEncoder().encode(rules)) == rules)
    #expect(!PersonalRules.safeName("--help") && !PersonalRules.safeName("one\ntwo"))
    #expect(PersonalRules.safeName("Hora da pausa"))
}

@Test func ruleCrossingsDoNotReplayAndReportsStayInPersonal() throws {
    try stores { home, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let app = AppInfo("a", "App", category: "Design")
        try home.save(app)
        try home.save(AppInfo("b", "Private"))
        try home.save(Session("a", stamp(-100), stamp(600)))
        try home.save(Session("b", stamp(610), stamp(4000)))
        let goal = Goal("Total", minutes: 10, period: "day", isLimit: false)
        let first = try #require(
            try RuleThreshold.measure(
                goal, store: home, now: stamp(599), excluding: ["b"], focus: 25, workdays: [], calendar: cal))
        let hit = try #require(
            try RuleThreshold.measure(
                goal, store: home, now: stamp(600), excluding: ["b"], focus: 25, workdays: [], calendar: cal))
        let fired = first.advance(period: hit.period, reached: hit.reached)
        #expect(!first.reached && fired.trigger)
        let saved = try JSONDecoder().decode(RuleThreshold.self, from: JSONEncoder().encode(fired.state))
        let correction = saved.advance(period: origin, reached: false)
        #expect(!correction.state.advance(period: origin, reached: true).trigger)
        #expect(!saved.advance(period: stamp(-86400), reached: true).trigger)
        #expect(saved.advance(period: stamp(86400), reached: true).trigger)
        let later = Goal("Total", minutes: 11, period: "day", isLimit: false)
        let hidden = try RuleThreshold.measure(
            later, store: home, now: stamp(5000), excluding: ["b"], focus: 25, workdays: [], calendar: cal)
        #expect(hidden?.reached == false)
        let report = try LocalRecap(store: home, scheduled: stamp(86400), excluding: ["b"], calendar: cal)
        #expect(report.categories == ["Design": 700] && report.applications == 1)
        #expect(throws: ModeError.self) { try work.saveRecap(report) }
        try home.saveRecap(report)
        #expect(try home.localRecap()?.seconds == 700)
        try home.retainHistory(from: origin)
        #expect(try home.localRecap() == nil)
    }
}

@Test func freeLayoutResolvesCollisionsAndRejectsAmbiguousDocuments() throws {
    var canvas = DashboardCanvas()
    canvas.enabled = true
    canvas.adjust(.init(.hours, x: 6, y: 9, width: 6))
    let normal = canvas.placement(width: 1250)
    #expect(normal[.apps]?.minY == normal[.categories]?.minY)
    #expect(normal[.hours]!.minY > normal[.categories]!.maxY)
    for w in [300.0, 550, 790, 1024, 1660] {
        let placements = canvas.placement(width: w, minimums: [.summary: 305, .comparison: 820])
        #expect(placements.count == canvas.tiles.count)
        for (id, rect) in placements {
            #expect(rect.minX >= 0 && rect.maxX <= w + 0.01 && rect.minY >= 0)
            for (other, frame) in placements where other != id { #expect(!frame.intersects(rect)) }
        }
    }
    let before = canvas
    canvas.adjust(.init(.summary, x: Int.max, y: 1))
    #expect(canvas == before)
    let file = LayoutFile(
        canvas: canvas, sections: ["sessions", "activity"], compact: true, accent: -1, extra: 32, rows: 4,
        stacked: false)
    let data = try file.export()
    #expect(try LayoutFile.read(data) == file)
    #expect(throws: HistoryError.self) { try LayoutFile.read(Data(repeating: 0, count: 32769)) }
    let wrong = LayoutFile(
        canvas: canvas, sections: ["private label"], compact: true, accent: -1, extra: 32, rows: 4, stacked: false)
    #expect(throws: HistoryError.self) { try wrong.export() }
    canvas.tiles.append(.init(.summary, y: 0))
    #expect(!canvas.valid)
    #expect(DashboardCanvas.read(canvas.encoded()) == DashboardCanvas())
}

@Test func themeScheduleAndMeasuresPreserveDisplayAndLocalBoundaries() throws {
    var style = BoardStyle()
    style.theme = .amber
    style.scheduled = true
    style.start = 19
    style.end = 7
    style.second = .sky
    #expect(style.active(hour: 19) == .amber && style.active(hour: 6) == .amber)
    #expect(style.active(hour: 7) == .sky && style.active(hour: 18) == .sky)
    style.measure = .short
    style.plot = .line
    #expect(BoardStyle.read(style.encoded()) == style)
    let file = LayoutFile(
        canvas: DashboardCanvas(), sections: ["sessions", "activity"], compact: true, accent: -1, extra: 32,
        rows: 4, stacked: false, style: style)
    #expect(try LayoutFile.read(file.export()).style == style)
    style.end = style.start
    #expect(BoardStyle.read(style.encoded()) == BoardStyle())
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let visits = [
        Session("a", origin, stamp(1200)), Session("a", stamp(2400), stamp(2440)),
        Session("a", stamp(3600), stamp(5400)),
    ]
    let data = Report(Archive(apps: [AppInfo("a", "Tool")], sessions: visits), calendar: cal, focusMinutes: 25)
    let regular = TimeBin.measured(data, interval: nil, isDay: true, measure: .activity, calendar: cal)
    let short = TimeBin.measured(data, interval: nil, isDay: true, measure: .short, calendar: cal)
    let focused = TimeBin.measured(data, interval: nil, isDay: true, measure: .focus, calendar: cal)
    #expect(short.map(\.start) == focused.map(\.start) && short.map(\.start) == regular.map(\.start))
    #expect(short.reduce(0.0) { $0 + $1.total } == 40)
    #expect(focused.reduce(0.0) { $0 + $1.total } == data.focusSeconds)
    #expect(regular.reduce(0.0) { $0 + $1.total } == 3040)
}

@Test func historicalRatesHonorLeapDaysAndSelectedScenarioReductions() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    func at(_ year: Int, _ month: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day))!
    }
    var monthly = LicenseCost(app: "A", amount: 10, cycle: .monthly, start: at(2023, 12, 31))
    monthly.changes = [.init(at(2024, 2, 1), amount: 16), .init(at(2024, 3, 31), amount: 20)]
    #expect(monthly.cumulative(at: at(2024, 2, 28), calendar: cal) == 20)
    #expect(monthly.cumulative(at: at(2024, 2, 29), calendar: cal) == 36)
    #expect(monthly.cumulative(at: at(2024, 3, 30), calendar: cal) == 36)
    #expect(monthly.cumulative(at: at(2024, 3, 31), calendar: cal) == 56)
    var annual = LicenseCost(app: "B", amount: 48, cycle: .yearly, start: at(2024, 2, 29))
    annual.changes = [.init(at(2025, 2, 28), amount: 60)]
    #expect(annual.cumulative(at: at(2025, 2, 28), calendar: cal) == 108)
    let lifetime = LicenseCost(app: "C", amount: 80, cycle: .lifetime, start: at(2023, 10, 1))
    let gear = Equipment("Mac", kind: .mac, date: at(2024, 1, 1), amount: 2000)
    let data = TechSpending(
        licenses: [monthly, annual, lifetime], equipment: [gear], now: at(2024, 3, 31), calendar: cal)
    #expect(data.years.map(\.total) == [2094, 90])
    #expect(data.annual == 288)
    let plan = data.project(years: 3, growth: 10, purchases: 100, selected: ["A", "C"], reduction: 50)
    #expect(plan.first?.difference == 120 && plan.first?.standard == 388)
    #expect(abs(plan[2].difference - 145.2) < 0.001)
    #expect(data.project(years: 30, growth: 5, purchases: 0, selected: [], reduction: 50).isEmpty)
    #expect(gear.hourly(seconds: 72000) == 100 && gear.hourly(seconds: 0) == nil)
}

@Test func spendingUsesVisibleHoursAndPrivateBackupWithAtomicRollback() throws {
    try stores { home, work in
        let app = AppInfo("a", "Paint")
        try home.save(app)
        try home.save(AppInfo("b", "Other"))
        try home.save(Session("a", stamp(-300), stamp(300)))
        try home.save(Session("b", stamp(300), stamp(600)))
        var license = LicenseCost(app: "a", amount: 10, cycle: .monthly, start: origin)
        license.usefulness = 4
        license.changes = [.init(stamp(50), amount: 20)]
        let gear = Equipment("Mac", kind: .mac, date: stamp(100), amount: 3000)
        try home.updateSpending(licenses: [license], equipment: [gear], previous: [], previousGear: [])
        #expect(throws: ProtectionError.self) {
            try home.updateSpending(licenses: [], equipment: [], previous: [], previousGear: [])
        }
        #expect(throws: ModeError.self) {
            try work.updateSpending(licenses: [license], equipment: [gear], previous: [], previousGear: [])
        }
        let view = try CostUsage(
            store: home, licenses: [license], equipment: [gear], excluding: ["b"], now: stamp(600))
        #expect(view.recent == ["a": 600] && view.period == ["a": 300])
        #expect(view.computers[gear.id] == 200)
        try home.set("mcp", true)
        let shared = try home.history(mcp: true)
        #expect(shared.equipment == nil && shared.licenses == nil)
        let password = "not a real credential"
        let full = try Backup.encode(home.history(), password: password)
        var snapshot = try Backup.decode(full, password: password)
        try home.restore(snapshot)
        #expect(try home.equipment() == [gear] && home.get("licenses", [LicenseCost]()) == [license])
        snapshot.licenses?[0].usefulness = 12
        #expect(throws: HistoryError.self) { try home.restore(snapshot) }
        #expect(try home.get("licenses", [LicenseCost]()) == [license])
        snapshot.licenses = nil
        snapshot.equipment?[0].amount = -1
        #expect(throws: HistoryError.self) { try home.restore(snapshot) }
        #expect(try home.equipment() == [gear])
    }
}

@Test func extensionScopesClipByCalendarAndRevokeOutsideHistory() throws {
    try stores { home, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = stamp(200)
        var excluded = AppInfo("x", "Ignore")
        excluded.ignored = true
        try home.save(AppInfo("a", "=Spreadsheet", category: "Study"))
        try home.save(excluded)
        try home.save(AppInfo(Confidential.id, "Masked"))
        try home.save(Session("a", stamp(-10), stamp(20), project: "pvt", domain: "private.example"))
        try home.save(Session("x", stamp(25), stamp(45)))
        try home.save(Session(Confidential.id, stamp(50), stamp(120)))
        let key = try home.grant("Menu", scopes: [.totals], days: 1, lifetime: 1, now: now)
        let basic = try LocalQuery(.total)
        let totals = try home.dataset(basic, key: key, now: now, calendar: cal)
        #expect(totals.rows.first?.seconds == 20)
        #expect(throws: HistoryError.self) { try work.dataset(basic, key: key, now: now) }
        #expect(throws: HistoryError.self) { try home.dataset(basic, key: key, now: stamp(86600)) }
        for query in [
            try LocalQuery(.app), try LocalQuery(.total, app: "a"), try LocalQuery(.hour),
            try LocalQuery(.total, category: "Study"), try LocalQuery(.total, weekday: 4),
            try LocalQuery(.total, offset: 1)
        ] {
            #expect(throws: HistoryError.self) { try home.dataset(query, key: key, now: now) }
        }
        #expect(throws: HistoryError.self) { try LocalQuery(.day, offset: Int.max) }
        let full = try home.grant("Data", scopes: Set(ReadScope.allCases), days: 10, lifetime: 30, now: now)
        let daily = try home.dataset(LocalQuery(.day, days: 2, app: "a"), key: full, now: now, calendar: cal)
        #expect(daily.rows.map(\.seconds) == [10, 20])
        let filtered = try home.dataset(LocalQuery(.app, days: 2, category: "Study", weekday: 4), key: full, now: now, calendar: cal)
        #expect(filtered.rows.map(\.seconds) == [20])
        #expect(filtered.csv.contains("'=Spreadsheet"))
        let data = try filtered.json()
        for secret in ["private.example", "pvt", "Ignore", "Masked", key, full] {
            #expect(!String(decoding: data, as: UTF8.self).contains(secret))
        }
        let log = try home.accesses()
        #expect(log.count == 3)
        #expect(log.first?.permissions == ["applications","calendar","categories","totals"])
        let id = try #require(home.clients().first?.id)
        try home.revoke(id)
        #expect(throws: HistoryError.self) { try home.dataset(basic, key: key, now: now) }
        let archive = try home.history()
        try home.restore(archive)
        #expect(try home.clients().isEmpty)
        #expect(try home.accesses().isEmpty)
        #expect(throws: HistoryError.self) { try home.dataset(basic, key: full, now: now) }
    }
}

@Test func journalMarkdownRequiresExplicitSelectionAndPreservesExistingFiles() throws {
    let fence = String(repeating: "\u{60}", count: 4)
    let note = JournalEntry(.note, start: origin, end: stamp(10), text: "A\n" + fence + "\n![[embed]]")
    let capsule = JournalEntry(.capsule, start: origin, end: stamp(10000), text: "secret")
    let other = JournalEntry(.note, start: origin, end: stamp(15), text: "omitted")
    let all = [note, capsule, other]
    let none = JournalMarkdown.document(date: "Today", summary: nil, entries: all, selected: [], now: stamp(15)) { $0.rawValue }
    #expect(none.isEmpty)
    let markdown = JournalMarkdown.document(date: "Today", summary: nil, entries: all, selected: [note.id, capsule.id], now: stamp(15)) { $0.rawValue }
    #expect(markdown.contains(fence + "\u{60}\nA"))
    #expect(!markdown.contains("secret") && !markdown.contains("omitted"))
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = try JournalMarkdown.write(markdown, to: folder, day: origin)
    let second = try JournalMarkdown.write(markdown, to: folder, day: origin)
    #expect(first != second && first.pathExtension == "md")
    #expect(try String(contentsOf: first, encoding: .utf8) == markdown)
}

@Test func communityTemplatesMatchPublishedFilesAndCannotCarryNotes() throws {
    let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Templates")
    for item in CommunityBoard.allCases {
        let board = try Data(contentsOf: directory.appending(path: item.rawValue + "-dashboard.json"))
        let card = try Data(contentsOf: directory.appending(path: item.rawValue + "-card.json"))
        #expect(try LayoutFile.read(board) == item.layout)
        #expect(try item.layout.export() == board)
        #expect(try CardTemplate.read(card) == item.card)
        #expect(try item.card.export() == card)
        let canvas = item.layout.canvas
        #expect(canvas.placement(width: 662).count == canvas.tiles.count)
        var invalid = try #require(JSONSerialization.jsonObject(with: card) as? [String: Any])
        invalid["title"] = "Private heading"
        let extra = try JSONSerialization.data(withJSONObject: invalid)
        #expect(throws: HistoryError.self) { try CardTemplate.read(extra) }
    }
    let large = CardTemplate(focus: false, hours: false, apps: true, categories: true, rows: 999)
    #expect(throws: HistoryError.self) { try large.export() }
}

@Test func retentionOverridesRedactFieldsAndPreserveSelectedKinds() throws {
    try stores { home, work in
        let now = stamp(86400 * 50)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        for db in [home, work] {
            try db.save(AppInfo("a", "Notes", category: "Office"))
            try db.save(AppInfo("b", "Reader", category: "Office"))
            try db.save(AppInfo("c", "Chat", category: "Messages"))
            var first = Session("a", stamp(0), stamp(100), domain: "example.test")
            first.context = ActivityContext()
            first.context?.branch = "test"
            first.purpose = .study
            try db.save(first)
            try db.save(Session("b", stamp(86400 * 40 - 30), stamp(86400 * 40 + 30), domain: "example.test"))
            try db.save(Session("c", stamp(86400), stamp(86400 + 100), domain: "example.test"))
        }
        let task = try work.saveWork(WorkEntry(title: "Demo", project: "", start: origin, end: stamp(10)))
        let entry = JournalEntry(.note, start: origin, end: stamp(10), text: "Keep")
        try home.saveJournal(entry, replacing: nil)
        var plan = Routine()
        var habit = Habit("Water", start: origin)
        habit.minutes[Habit.key(origin)] = 5
        plan.habits = [habit]
        var reflection = Reflection()
        reflection.energy = 3
        plan.reflect(reflection, on: origin, period: 0)
        try home.saveRoutine(plan, replacing: Routine())
        var policy = RetentionPolicy(base: 30)
        policy.apps["a"] = 0
        policy.categories["Office"] = 10
        policy.periods = ["domains": 7, "context": 7, "tasks": 0, "journal": 0, "ratings": 0]
        let estimate = try home.retention(policy, at: now, calendar: calendar)
        #expect(estimate.sessions.removed == 1 && estimate.sessions.clipped == 1 && estimate.sessions.seconds == 130)
        #expect(estimate.other["domains"] == 2 && estimate.other["context"] == 1)
        #expect(estimate.journalEntries == 0 && estimate.habitDays == 1 && estimate.reflections == 0)
        #expect(try home.history().sessions.count == 3)
        let actual = try home.retention(policy, at: now, calendar: calendar, apply: true)
        #expect(actual == estimate)
        let sessions = try home.history().sessions
        #expect(sessions.map(\.seconds) == [100,30])
        #expect(sessions.allSatisfy { $0.domain.isEmpty && $0.context == nil })
        #expect(sessions.first?.purpose == .study)
        #expect(try home.journal() == [entry])
        #expect(try home.routine().reflections?.count == 1)
        #expect(try work.history().sessions.count == 3)
        let outcome = try work.retention(policy, at: now, calendar: calendar, apply: true)
        #expect(outcome.tasks?.removed == 0)
        #expect(try work.workEntries(in: nil) == [task])
        policy.periods["typo"] = 5
        #expect(throws: HistoryError.invalid) { try home.retention(policy, at: now, apply: true) }
        #expect(try home.history().sessions == sessions)
    }
}

@Test func integrationAuditRespectsRevocationLimitsAndIndependentRetention() throws {
    try stores { home, work in
        #expect(throws: HistoryError.disabled) { try home.auditMCP("usage_summary") }
        try home.set("mcp",true)
        try home.auditMCP("focus_summary", at: origin)
        try home.set("mcp",false)
        #expect(throws: HistoryError.disabled) { try home.auditMCP("focus_summary") }
        #expect(throws: HistoryError.invalid) { try home.auditMCP("unrecognized") }
        #expect(try home.accesses().first?.permissions == ["focus","switches"])
        for n in 0...100 { try home.audit(.reminders, at: stamp(Double(n))) }
        let log = try home.accesses()
        #expect(log.count == 100 && log.last?.date == stamp(1))
        #expect(log.first?.permissions == ["reminders.selected"])
        #expect(try work.accesses().isEmpty)
        var policy = RetentionPolicy()
        policy.periods["access"] = 1
        let before = try home.retention(policy, at: stamp(172800))
        #expect(before.other["access"] == 100)
        #expect(try home.accesses().count == 100)
        _ = try home.retention(policy, at: stamp(172800), apply:true)
        #expect(try home.accesses().isEmpty)
    }
}

@Test func plannerSeriesClipMidnightKeepAnchorsAndNeverBecomeWork() throws {
    try stores { home, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.date(from: DateComponents(year: 2024, month: 1, day: 31, hour: 23, minute: 30))!
        var book = BusinessBook()
        var plan = WorkPlan("Prototype", project: "A", due: start, minutes: 120)
        plan.tags = "Mac"
        plan.notes = "Check contrast"
        plan.team = "Design"
        plan.recurrence = .weekly
        book.plans = [plan]
        try book.schedule(plan.id, at: start, minutes: 60, repeatEvery: .monthly, times: 3, calendar: cal)
        let blocks = try #require(book.plans[0].blocks)
        #expect(blocks.map { cal.component(.day, from: $0.start) } == [31, 29, 31])
        let snapshot = book
        #expect(throws: WorkError.overlap) {
            try book.schedule(plan.id, at: start.addingTimeInterval(-86400), minutes: 15, repeatEvery: .daily, times: 2, calendar: cal)
        }
        #expect(book == snapshot)
        let logged = WorkEntry(title: "Logged", project: "A", start: start, end: start.addingTimeInterval(4500))
        let february = WorkCalendar(month: blocks[1].start, plans: book.plans, entries: [logged], calendar: cal)
        #expect(february.days.count == 29)
        #expect(february.planned == 3600 && february.logged == 2700)
        #expect(february.days.first?.planned == 1800 && february.days.last?.planned == 1800)
        let first = try #require(february.days.first?.blocks.first)
        let draft = first.draft()
        #expect(draft.seconds == 1800 && draft.start == february.range.start)
        #expect(draft.planID == plan.id && draft.team == "Design" && draft.tags == "Mac")
        #expect(draft.billable == false && draft.id != first.draft().id)
        try book.schedule(plan.id, at: blocks[1].start.addingTimeInterval(-3600), minutes: 45, replacing: blocks[1].id, calendar: cal)
        #expect(book.plans[0].blocks?.first == blocks.first)
        try book.unschedule(plan.id, block: blocks[1].id, following: true)
        #expect(book.plans[0].blocks == [blocks[0]])
        try book.finish(plan.id, calendar: cal)
        #expect(book.plans.last?.blocks == nil && book.plans.last?.tags == "Mac")
        #expect(throws: ModeError.self) { try home.saveBusiness(book, replacing: BusinessBook()) }
        try work.saveBusiness(book, replacing: BusinessBook())
        try work.restore(work.history())
        #expect(try work.business() == book)
        #expect(try work.workEntries().isEmpty)
        #expect(try work.history().sessions.isEmpty)
        try work.saveWork(draft)
        #expect(throws: WorkError.overlap) { try work.saveWork(first.draft()) }
        #expect(try work.business() == book)
    }
}

@Test func workSuggestionsExplainEvidenceHidePrivateTimeAndRecheckBatch() throws {
    try stores { home, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let range = DateInterval(start: stamp(0), end: stamp(900))
        let projects = ["A","B"].map { Project($0, client:"Client", rate:1) }
        let app = AppInfo("dev", "Editor")
        var assigned = AppInfo("design", "Studio")
        assigned.project = "B"
        var hidden = AppInfo("ignore", "Hidden")
        hidden.ignored = true
        let apps = [app, assigned, hidden, AppInfo(Confidential.id, "Private")]
        try work.restore(Archive(apps:apps, sessions:[], projects:projects, mode:.professional))
        let samples: [Session] = [
            Session("dev", stamp(-500), stamp(-400), project:"A"),
            Session("dev", stamp(-400), stamp(-300), project:"A"),
            Session("dev", stamp(-300), stamp(-200), project:"A"),
            Session("dev", stamp(-20), stamp(120), domain:"example.com"),
            Session("dev", stamp(120), stamp(180), project:"A"),
            Session("design", stamp(180), stamp(300)),
            Session("ignore", stamp(300), stamp(400)),
            Session(Confidential.id, stamp(400), stamp(500)),
            Session("dev", stamp(500), stamp(940), project:"deleted")
        ]
        for sample in samples { try work.save(sample) }
        var book = BusinessBook()
        var plan = WorkPlan("Scheduled", project:"B", due:stamp(90),minutes:2)
        plan.tags = "Planning"
        plan.team = "North"
        book.plans = [plan]
        try book.schedule(plan.id, at:stamp(60), minutes:2)
        try work.saveBusiness(book,replacing: BusinessBook())
        try work.saveWork(WorkEntry(title:"Saved", project:"B", start:stamp(15), end:stamp(30)))
        #expect(throws: ModeError.self) { try home.suggestions(in: range) }
        let report = try work.suggestions(in:range,calendar:cal)
        let rows = report.rows
        #expect(rows.map(\.evidence) == [.history,.history,.scheduled,.recorded,.assigned,.unknown])
        #expect(rows.map(\.seconds) == [15,30,60,60,120,400])
        #expect(rows.map(\.project) == ["A","A","B","A","B",""])
        #expect(rows[2].draft().tags == "Planning" && rows[3].task == nil)
        #expect(throws: WorkError.invalid) { try work.accept([stamp(0),stamp(500)],from:report) }
        #expect(throws: ModeError.self) { try home.accept([stamp(0)],from:report) }
        #expect(throws: WorkError.invalid) { try work.accept([stamp(0),stamp(60)],from:report,before:stamp(90)) }
        #expect(try work.workEntries().count == 1)
        try work.accept([stamp(60)],from: report)
        #expect(throws: WorkError.stale) { try work.accept([stamp(0),stamp(60)],from: report) }
        assigned.ignored = true
        try work.save(assigned)
        #expect(throws: WorkError.stale) { try work.accept([stamp(0),stamp(180)],from: report) }
        let saved = try work.workEntries()
        #expect(saved.count == 2 && saved.last?.billable == false)
        #expect(saved.last?.team == "North" && saved.last?.title == "Scheduled")
        #expect(try work.history().sessions.count == samples.count)
        #expect(try work.suggestions(in:range, calendar:cal).rows.count == 4)
    }
}

@Test func staffingBalancesConcurrentPlansTimeOffAndIndependentReportedHours() throws {
    try stores { home, work in
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:0)!
        cal.firstWeekday = 2
        var book = BusinessBook()
        var partner = StaffMember(name:"Editor", role:"Design",minutes:60)
        partner.daysOff = ["2025-01-01"]
        try book.configure(partner)
        let plan = WorkPlan("Testing",project:"A",due:origin,minutes:120)
        var remote = WorkPlan("Production",project:"B",due:origin,minutes:240)
        remote.member = partner.id
        book.plans = [plan,remote]
        try book.schedule(plan.id,at:origin,minutes:120)
        try book.schedule(remote.id,at:origin,minutes:360)
        let entries = [WorkEntry(title:"Review",project:"A",start:origin,end:stamp(3600),billable:true)]
        let timesheet = Timesheet(entries:entries,projects:[],book:book,range:nil,calendar:cal)
        var review = try SheetReview(timesheet,title:"Wednesday",zone:cal.timeZone)
        #expect(throws: WorkError.invalid) { try partner.replaceTotals(with:review) }
        review.decision = .approved
        var local = book.roster[0]
        #expect(throws: WorkError.invalid) { try local.replaceTotals(with:review) }
        try partner.replaceTotals(with:review)
        try book.configure(partner)
        let report = StaffForecast(book:book,entries:entries,weekOf:origin,now:stamp(3600),calendar:cal)
        #expect(report.loads.map(\.capacity) == [40*3600,4*3600])
        #expect(report.loads.map(\.logged) == [3600,3600])
        #expect(report.loads.map(\.remaining) == [3600,5*3600])
        #expect(report.loads.last?.utilization == 0.25 && report.loads.last?.free == -7200)
        #expect(throws: WorkError.stale) { try book.configure(partner,removing:true) }
        try work.saveBusiness(book,replacing:BusinessBook())
        try work.restore(work.history())
        #expect(try work.business() == book)
        #expect(try home.history().business == nil)
        #expect(try work.workEntries().isEmpty)
        var policy = RetentionPolicy()
        policy.periods["tasks"] = 1
        let preview = try work.retention(policy,at:stamp(172800),calendar:cal)
        #expect(preview.other["reported"] == 1)
        #expect(try work.business() == book)
        _ = try work.retention(policy,at:stamp(172800),calendar:cal,apply:true)
        #expect(try work.business().roster.last?.reported.isEmpty == true)
        try work.saveBusiness(book,replacing:work.business())
        try work.clearHistory()
        #expect(try work.business().roster.last?.reported.isEmpty == true)
        #expect(try work.business().plans == book.plans)
        var broken = partner
        broken.daysOff = ["2025-02-29"]
        #expect(throws: WorkError.invalid) { try book.configure(broken) }
        try partner.replaceTotals(with:nil)
        try book.configure(partner)
        let open = StaffForecast(book:book,entries:[],weekOf:origin,now:stamp(3600),calendar:cal)
        #expect(open.loads.last?.reportedDays == 0 && open.loads.last?.logged == 0)
    }
}

@Test func offlineClientDashboardScopesDataAndEscapesEveryOptionalLabel() throws {
    let project = Project("Design <Prototype>", client:"Studio & Co <demo>",rate:120,workspace:"Internal")
    let entry = WorkEntry(title:"Not shared",project:project.id,start:origin,end:stamp(3600),billable:true,tags:"Hidden")
    let one = try Invoice(entries:[entry],projects:[project],currency:"BRL")
    var book = BusinessBook()
    try book.issue(one)
    try book.recordPayment(one.id,amount:40,date:stamp(86400))
    let report = try #require(ClientStatement.groups(book.invoices).first)
    let html = try report.portal(portuguese:false)
    #expect(html.contains("Studio &amp; Co &lt;demo&gt;"))
    #expect(html.contains("Partial") && html.contains("Outstanding"))
    #expect(html.contains("default-src 'none'"))
    for label in ["Design","Not shared","Hidden","Internal","Payment ·",entry.id,"<script","https://"] {
        #expect(!html.contains(label))
    }
    let pt = try report.portal(portuguese:true,projects:true,payments:true)
    #expect(pt.contains("Design &lt;Prototype&gt;") && pt.contains("Pagamento ·"))
    #expect(pt.contains("Em aberto") && !pt.contains("<Prototype>"))
    let mismatch = ClientStatement(id:.init(client:"Other",workspace:project.workspace!,currency:"BRL"),invoices:book.invoices)
    #expect(throws: BillingError.invalid) { try mismatch.portal(portuguese:true) }
}

@Test func accountingPreservesTemplateAndNeverCopiesSamplesOrPayments() throws {
    let project = Project("Laptop",client:"Studio, \"Blue\"",rate:100,workspace:"Office")
    let row = WorkEntry(title:"private",project:project.id,start:origin,end:stamp(3600),billable:true)
    let invoice = try Invoice(entries:[row],projects:[project],currency:"USD")
    var book = BusinessBook()
    try book.issue(invoice)
    try book.recordPayment(invoice.id,amount:17,date:origin)
    let statement = try #require(ClientStatement.groups(book.invoices).first)
    let template = "*ContactName,EmailAddress,*InvoiceNumber,*InvoiceDate,*DueDate,Description,Quantity,UnitAmount,AccountCode,TaxType,Currency"
    let data = Data(("\u{FEFF}" + template + "\r\nsample@example.org\r\n").utf8)
    let xero = try AccountingBatch(statement:statement,selection:[invoice.id],format:.xero,template:data,dueDays:30,monthFirst:false)
    #expect(xero.total == 100 && xero.csv.hasPrefix(template + "\r\n"))
    #expect(xero.csv.contains("\"Studio, \"\"Blue\"\"\""))
    #expect(xero.csv.contains("\"1\",\"100\",\"\",\"\",\"USD\""))
    for field in ["Laptop","Office","private","sample@example.org",row.id,"\"17\""] {
        #expect(!xero.csv.contains(field))
    }
    let quickBooks = try AccountingBatch(statement:statement,selection:[invoice.id],format:.quickBooks,dueDays:0,monthFirst:true)
    #expect(quickBooks.header.count == 5 && quickBooks.csv.hasSuffix("\"100\"\r\n"))
    #expect(throws: AccountingBatch.Failure.count) {
        try AccountingBatch(statement:statement,selection:[],format:.quickBooks,dueDays:0,monthFirst:true)
    }
    #expect(throws: AccountingBatch.Failure.template) {
        try AccountingBatch.columns(Data((template + ",*ContactName").utf8))
    }
    #expect(throws: AccountingBatch.Failure.template) {
        try AccountingBatch.columns(Data((template + ",=Cell").utf8))
    }
    let unsafe = Project(project.id,client:"=Name",rate:20)
    let other = try Invoice(entries:[row],projects:[unsafe],currency:"USD")
    let invalid = try #require(ClientStatement.groups([other]).first)
    #expect(throws: AccountingBatch.Failure.unsafeName) {
        try AccountingBatch(statement:invalid,selection:[other.id],format:.quickBooks,dueDays:30,monthFirst:true)
    }
}

@Test func dailyActivitiesSuggestPurposeAndRequireExplicitSharingChoices() throws {
    var code = AppInfo("code", "Editor",category:"Development")
    code.tags = "Studio, Studio, Mac"
    var mail = AppInfo("chat","Inbox",category:"Communication")
    mail.tags = "Messages"
    var hidden = AppInfo("hidden","Hidden")
    hidden.ignored = true
    hidden.tags = "Excluded"
    var study = Session("code",stamp(0),stamp(200),project:"Private project",domain:"example.org")
    study.purpose = .study
    let sessions = [study,Session("chat",stamp(240),stamp(260)),Session("hidden",stamp(270),stamp(320)),
                    Session(Confidential.id,stamp(321),stamp(540)),Session("chat",stamp(600),stamp(750)),
                    Session("code",stamp(750),stamp(900))]
    let source = Archive(apps:[code,mail,hidden,AppInfo(Confidential.id,"Anonymous")],sessions:sessions)
    let daily = JournalDraft(source,during:DateInterval(start:origin,end:stamp(1000)))
    #expect(daily.activities.count == 2 && daily.recorded == 520)
    let first = daily.activities[0]
    #expect(first.recorded == 220 && first.category == "Education" && first.tags == ["Mac","Studio"])
    #expect(daily.activities.last?.category == nil)
    var selected = ActivityDraft(first,title:"Read chapter")
    let omit = ActivityDraft(daily.activities[1],title:"Other")
    #expect(throws: HistoryError.invalid) { try ActivityDraft.note([selected,omit],locale:.current) }
    selected.included = true
    let note = try ActivityDraft.note([selected,omit],locale:.current)
    #expect(note.text == "Read chapter · 00:03:40")
    #expect(note.start == origin && note.end == stamp(260))
    let extra = try ActivityDraft.note([selected,omit],locale:.current,times:true,apps:true,tags:true)
    #expect(extra.text.contains("Editor") && extra.text.contains("Studio"))
    for name in ["Hidden","Excluded","Private project","Anonymous","example.org","Other","Messages"] {
        #expect(!extra.text.contains(name))
    }
    try stores { home,work in
        try home.saveJournal(note)
        #expect(try home.journal(.note) == [note])
        #expect(throws: ModeError.self) { try work.saveJournal(note) }
    }
}

@Test func coachLimitsDailyTopicsRespectsRestAndRetainsOnlyPersonalOutcomes() throws {
    var calendar = Calendar(identifier:.gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT:0)!
    let morning = stamp(9*3600)
    let topics = Set(CoachDelivery.Prompt.allCases)
    var delivery = CoachDelivery()
    var routine = Routine()
    func tip(_ date:Date,run:Double=0,distraction:Double=0,limit:Int=2) -> CoachDelivery.Prompt? {
        delivery.next(at:date,limit:limit,routine:routine,run:run,focus:0,
                      distraction:distraction,allowed:topics,calendar:calendar)
    }
    #expect(tip(morning,limit:0) == nil)
    #expect(tip(stamp(6*3600)) == nil)
    #expect(tip(morning) == .intention)
    delivery.record(.intention,at:morning,calendar:calendar)
    #expect(tip(morning.addingTimeInterval(3599),run:8000) == nil)
    var check = Reflection()
    try check.outcome("Finish article",done:false)
    check.energy = 2
    routine.reflect(check,on:morning,period:0,calendar:calendar)
    routine.reflect(check,on:morning,period:2,calendar:calendar)
    #expect(routine.reflection(on:morning,period:2,calendar:calendar) == Reflection())
    let later = stamp(10*3600)
    #expect(tip(later,distraction:299) == nil)
    #expect(tip(later,distraction:300) == .returnToGoal)
    #expect(tip(later,run:2700) == .pause)
    delivery.record(.pause,at:later,calendar:calendar)
    #expect(tip(stamp(11*3600),distraction:300) == nil)
    #expect(tip(stamp(11*3600),run:9000,limit:4) == nil)
    let tomorrow = stamp(33*3600)
    #expect(tip(tomorrow) == .intention)
    routine.breaks = [TimeOff(from:tomorrow,through:tomorrow,calendar:calendar)]
    #expect(tip(tomorrow,run:9000) == nil)
    #expect(throws: HistoryError.invalid) { try check.outcome("A\nB",done:true) }
    try stores { home, work in
        try home.saveRoutine(routine,replacing:Routine())
        try home.restore(home.history())
        #expect(try home.routine().reflection(on:morning,period:0,calendar:calendar) == check)
        #expect(try work.history().routine == nil)
        var policy = RetentionPolicy()
        policy.periods["ratings"] = 1
        _ = try home.retention(policy,at:stamp(3*86400),calendar:calendar,apply:true)
        #expect(try home.routine().reflections == nil)
    }
}

@Test func signedWorkReviewsRequireTheRightPeopleAndActiveRoles() throws {
    try stores { home, author in
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let team = try Store(url: directory.appending(path: "team.sqlite"), mode: .professional)
        let mine = Curve25519.Signing.PrivateKey()
        let other = Curve25519.Signing.PrivateKey()
        let sender = try ReviewContact(
            workspace: "Studio", name: "Sender", role: .contributor,
            code: mine.publicKey.rawRepresentation.base64EncodedString())
        let manager = try ReviewContact(
            workspace: "Studio", name: "Lead", role: .approver,
            code: other.publicKey.rawRepresentation.base64EncodedString())
        let work = WorkEntry(title: "Hidden", project: "Atlas", start: origin, end: stamp(3600), billable: true)
        let source = Timesheet(entries: [work], projects: [], book: BusinessBook(), range: nil)
        let totals = try SheetReview(source, title: "Weekly review")
        #expect(throws: ModeError.self) { try home.authorizeReview(sender) }
        #expect(throws: HistoryError.disabled) { try author.requestReview(totals, from: manager, key: mine) }
        try author.authorizeReview(manager)
        let request = try author.requestReview(totals, from: manager, key: mine)
        let packet = try SignedReview.read(request.data)
        #expect(throws: HistoryError.disabled) { try team.signReview(packet, as: .approved, key: other) }
        try team.authorizeReview(sender)
        #expect(throws: HistoryError.disabled) { try team.requestReview(totals, from: sender, key: other) }
        #expect(throws: HistoryError.disabled) { try team.signReview(packet, as: .approved, key: mine) }
        let changes = try team.signReview(packet, as: .changes, key: other)
        #expect(try SignedReview.read(changes.data).decision == .changes)
        let second = try author.requestReview(totals, from: manager, key: mine)
        var mismatched = try #require(JSONSerialization.jsonObject(with: second.data) as? [String: String])
        let earlier = try #require(JSONSerialization.jsonObject(with: changes.data) as? [String: String])
        mismatched["responseSignature"] = earlier["responseSignature"]
        mismatched["reply"] = earlier["reply"]
        #expect(throws: BillingError.invalid) {
            try SignedReview.read(JSONSerialization.data(withJSONObject: mismatched))
        }
        let response = try team.signReview(packet, as: .approved, key: other)
        let file = try SignedReview.read(response.data)
        #expect(file.decision == .approved && file.sheet.matches(totals))
        #expect(try author.reviewSource(file, own: mine.publicKey.rawRepresentation) == manager)
        #expect(throws: BillingError.invalid) {
            try SignedReview.read(request.data, now: request.created.addingTimeInterval(31 * 86400))
        }
        var broken = try #require(JSONSerialization.jsonObject(with: response.data) as? [String: String])
        broken["responseSignature"] = Data(repeating: 0, count: 64).base64EncodedString()
        #expect(throws: BillingError.invalid) {
            try SignedReview.read(JSONSerialization.data(withJSONObject: broken))
        }
        try author.authorizeReview(manager, removing: true)
        #expect(throws: HistoryError.disabled) {
            try author.reviewSource(file, own: mine.publicKey.rawRepresentation)
        }
        try author.authorizeReview(manager)
        #expect(throws: HistoryError.disabled) {
            try author.reviewSource(file, own: mine.publicKey.rawRepresentation)
        }
        try author.restore(author.history())
        #expect(try author.reviewContacts().isEmpty)
        #expect(try author.workEntries().isEmpty)
    }
}

@Test func reportsStayWithinAuthorizedProjectsFolderAndDates() throws {
    try stores { home, work in
        let root = URL.temporaryDirectory.appending(path:UUID().uuidString)
        let folder = root.appending(path:"reports")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let folderGrant = try ReportFolder(folder)
        let device = UUID()
        let utc = TimeZone(secondsFromGMT:0)!
        let scope = Project("Design",client:"Acme",rate:19,workspace:"One")
        let other = Project("Secret",client:"Acme",rate:23,workspace:"One")
        try work.set("projects",[scope,other])
        let report = try PeriodicReport(workspace:"One",client:"Acme",projects:[scope.id],
            frequency:.daily,folder:folderGrant,device:device,now:origin,timeZone:utc)
        let row = WorkEntry(title:"Private",project:scope.id,start:stamp(-90),end:stamp(61.125),billable:true)
        let excluded = WorkEntry(title:"Other",project:other.id,start:stamp(62),end:stamp(126))
        try work.saveWork(row)
        try work.saveWork(excluded)
        let tomorrow = stamp(86400)
        #expect(report.due == tomorrow)
        #expect(throws: ModeError.self) { try home.configureReport(report) }
        try work.configureReport(report)
        #expect(throws: HistoryError.self) { try work.configureReport(report) }
        #expect(throws: HistoryError.self) { try work.deliverReport(report,device:device,at:origin) }
        #expect(throws: HistoryError.self) { try work.deliverReport(report,device:UUID(),at:tomorrow) }
        #expect(throws: WorkError.self) { try work.deliverReport(report,device:device,at:tomorrow,running:row) }
        let expected = PeriodicReport.header + "\r\n2025-01-01,61.125,61.125,0.000\r\n"
        #expect(try work.reportPreview(report,at:tomorrow) == expected)
        try work.set("projects",[other])
        #expect(throws: WorkError.self) { try work.deliverReport(report,device:device,at:tomorrow) }
        try work.set("projects",[scope,other])
        try FileManager.default.moveItem(at:folder,to:root.appending(path:"original"))
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        #expect(throws: HistoryError.self) { try work.deliverReport(report,device:device,at:tomorrow) }
        try FileManager.default.removeItem(at:folder)
        try FileManager.default.moveItem(at:root.appending(path:"original"),to:folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath:folder.path).isEmpty)
        try work.deliverReport(report,device:device,at:tomorrow)
        let next = try #require(work.periodicReports().first)
        let url = try folder.appending(path:#require(next.lastFile))
        #expect(try String(contentsOf:url,encoding:.utf8) == expected)
        #expect(try work.accesses().first?.operation == "csv")
        #expect(throws: WorkError.self) { try work.deliverReport(report,device:device,at:tomorrow) }
        try work.deliverReport(next,device:device,at:stamp(4*86400))
        let empty = try #require(work.periodicReports().first)
        #expect(empty.lastFile == nil && empty.due == stamp(5*86400))
        #expect(try FileManager.default.contentsOfDirectory(atPath:folder.path).count == 1)
        try work.configureReport(empty,remove:true)
        #expect(throws: WorkError.self) { try work.deliverReport(empty,device:device,at:empty.due) }
        try work.configureReport(report)
        #expect(throws:CocoaError.self) { try work.deliverReport(report,device:device,at:tomorrow) }
        try work.clearHistory()
        #expect(try work.periodicReports().isEmpty)
        #expect(try String(contentsOf:url,encoding:.utf8) == expected)
    }
}

@Test func periodicReportsUseOriginalZoneAndCompleteCalendarPeriods() throws {
    let zone = try #require(TimeZone(identifier:"America/New_York"))
    var cal = Calendar(identifier:.iso8601)
    cal.timeZone = zone
    let now = try #require(cal.date(from:DateComponents(year:2025,month:3,day:10,hour:10)))
    let directory = URL.temporaryDirectory.appending(path:UUID().uuidString)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:directory) }
    let folder = try ReportFolder(directory)
    func previous(_ frequency:PeriodicReport.Frequency) throws -> DateInterval {
        try PeriodicReport(workspace:"",client:"A",projects:["Draft"],frequency:frequency,
                           folder:folder,device:UUID(),now:now,timeZone:zone).period(at:now)
    }
    #expect(try previous(.daily).duration == 23 * 3600)
    #expect(try previous(.weekly).duration == 167 * 3600)
    #expect(try previous(.monthly).duration == 28 * 86400)
}

@Test func timerShortcutsOnlyAcceptManualEventsAndGrantedFields() throws {
    let row = WorkEntry(title:"Private",project:"Orion",start:origin,end:stamp(75.125),timed:true,
                       billable:true,tags:"hidden",team:"Confidential")
    let totals = try TimerAutomation(event:.saved,name:"Demo",input:.totals,project:"Orion")
    #expect(!totals.accepts(row,at:.saved,manual:false))
    #expect(!totals.accepts(row,at:.started,manual:true))
    #expect(throws:HistoryError.self) { try TimerAutomation(event:.started,name:"-flag",input:.none) }
    let wrong = try TimerAutomation(event:.saved,name:"Demo",input:.task,project:"Wrong")
    #expect(throws:HistoryError.disabled) { try wrong.payload(row) }
    let totalsJSON = try #require(try totals.payload(row))
    let limited = try #require(JSONSerialization.jsonObject(with:totalsJSON) as? [String:Any])
    #expect(limited.keys.sorted() == ["billable","event","seconds","version"])
    #expect(limited["seconds"] as? Double == 75.125)
    let details = try TimerAutomation(event:.saved,name:"Demo",input:.task)
    let detailsJSON = try #require(try details.payload(row))
    let message = try #require(JSONSerialization.jsonObject(with:detailsJSON) as? [String:Any])
    #expect(message.keys.sorted() == ["billable","event","project","seconds","title","version"])
    let start = try TimerAutomation(event:.started,name:"Demo",input:.none)
    var active = row
    active.end = origin
    #expect(try start.payload(active) == nil)
    #expect(!totals.accepts(active,at:.saved,manual:true))
    try stores { home,work in
        #expect(throws:HistoryError.disabled) { try home.auditTimerAutomation(details) }
        try work.auditTimerAutomation(totals)
        let record = try #require(work.accesses().first)
        #expect(record.permissions == totals.scopes.sorted() && record.operation == "timer.saved")
    }
}

@Test func coachWrapsUpOnceAndRespectsBackToBackMeetings() throws {
    let now = stamp(9 * 3600)
    var utc = Calendar(identifier:.iso8601)
    utc.timeZone = try #require(TimeZone(secondsFromGMT:0))
    let ended = DateInterval(start:now.addingTimeInterval(-1800),end:now)
    let next = DateInterval(start:now.addingTimeInterval(300),duration:600)
    #expect(MeetingMoment([ended,next],now:now) == .busy)
    #expect(MeetingMoment([ended],now:now.addingTimeInterval(901)) == .none)
    #expect(MeetingMoment([DateInterval(start:now.addingTimeInterval(-60),end:now)],now:now) == .none)
    #expect(MeetingMoment([ended],now:now) == .wrapUp)
    var coach = CoachDelivery()
    func check(_ moment:MeetingMoment, at date:Date, topics:Set<CoachDelivery.Prompt>) -> CoachDelivery.Prompt? {
        coach.next(at:date,limit:3,routine:Routine(),run:0,focus:0,distraction:0,
                   allowed:topics,meeting:moment,calendar:utc)
    }
    #expect(check(.busy,at:now,topics:[.meeting,.intention]) == nil)
    #expect(check(.wrapUp,at:now,topics:[.intention]) == .intention)
    #expect(check(.none,at:now,topics:[.meeting]) == nil)
    #expect(check(.wrapUp,at:now,topics:[.meeting,.intention]) == .meeting)
    coach.record(.meeting,at:now,calendar:utc)
    #expect(check(.wrapUp,at:now.addingTimeInterval(3800),topics:[.meeting]) == nil)
}

@Test func checkoutLinksRequireTheReviewedBalanceAndNeverNavigateInPreview() throws {
    let project = Project("Design", client: "Studio", rate: 100, workspace: "Desk")
    func issue() throws -> Invoice {
        let row = WorkEntry(title: "Design", project: project.id, start: origin, end: stamp(3600), billable: true)
        return try Invoice(entries: [row], projects: [project], currency: "USD")
    }
    let first = try issue()
    let second = try issue()
    let statement = try #require(ClientStatement.groups([first, second]).first)
    let stripe = "https://buy.stripe.com/ExampleABC123"
    let square = "https://square.link/u/Example123"
    let link = try InvoiceCheckout(stripe, for: first)
    let links = [link, try InvoiceCheckout(square, for: second)]
    let preview = try statement.portal(portuguese: true, checkouts: links, preview: true)
    #expect(preview.contains("Pagar via Stripe") && preview.contains("Pagar via Square"))
    #expect(!preview.contains("https:") && !preview.contains("href="))
    let html = try statement.portal(portuguese: false, checkouts: links)
    #expect(html.contains("href=\"\(stripe)\"") && html.contains("href=\"\(square)\""))
    #expect(html.contains("no-referrer") && html.contains("Pay via Square"))
    for bad in [stripe + "\n", stripe + "?email=a", stripe + "#redirect", stripe + "%20",
                "https://buy.stripe.com/test_ABC123", "https://square.link@other.example/u/aaaa",
                "http://square.link/u/Test", "https://square.link/u/abc/def", square + "\"",
                "https://buy.stripe.com.example/abc123", "javascript:alert(1)"] {
        #expect(throws: BillingError.invalid) { try InvoiceCheckout(bad, for: first) }
    }
    let same = try InvoiceCheckout(stripe, for: second)
    #expect(throws: BillingError.invalid) { try statement.portal(portuguese: false, checkouts: [link, same]) }
    #expect(throws: BillingError.invalid) { try statement.portal(portuguese: false, checkouts: [link, link]) }
    var book = BusinessBook()
    try book.issue(first)
    try book.recordPayment(first.id, amount: 15, date: origin)
    let partial = try #require(ClientStatement.groups(book.invoices).first)
    #expect(throws: BillingError.stale) { try partial.portal(portuguese: false, checkouts: [link]) }
    #expect(throws: BillingError.stale) { try partial.portal(portuguese: true, checkouts: [same]) }
    let updated = try InvoiceCheckout(square, for: book.invoices[0])
    #expect(try partial.portal(portuguese: false, checkouts: [updated]).contains("Pay via Square"))
    try book.recordPayment(first.id, amount: 85, date: origin)
    #expect(throws: BillingError.invalid) { try InvoiceCheckout(stripe, for: book.invoices[0]) }
}

@Test func sampleBeforeIdleDeadlineAvoidsDiscardingContinuousWork() {
    for saving in [false, true] {
        for threshold in [60, 180] {
            for jitter in [0.0, 0.25, 1.0] {
                var tracker = Tracker()
                var tick = 0.0
                let end = 900.0
                var work = 0.0
                while tick <= end {
                    // Continuous input, or typing resumed 45 seconds before the idle deadline.
                    let elapsed = tick < Double(threshold - 45) && threshold > 60 ? tick : 0
                    let closed = tracker.update(
                        at: stamp(tick), app: tick == end ? nil : "Editor",
                        idle: elapsed, threshold: Double(threshold))
                    work += closed?.seconds ?? 0
                    if tick == end { break }
                    let delay = TrackingPolicy.interval(
                        away: tracker.isIdle, contextual: false, media: false,
                        saving: saving, remaining: Double(threshold) - elapsed)
                    tick = min(end, tick + delay + min(jitter, delay * 0.03))
                }
                #expect(work == end)
            }
        }
    }
}

@Test func economyReplayPreservesForegroundAndIdleBoundaries() {
    var counts = [Int]()
    for saving in [false, true] {
        var tracker = Tracker()
        var tick = 0
        var sessions = [Session]()
        var polls = 0
        let changes = [0, 197, 3200, 3650, 5200, 7200]
        let apps = ["Editor", "Browser", "Editor", "", "Reader", ""]
        let inputs = [0, 42, 197, 274, 2911, 3200, 3528, 3650, 5200, 5911, 7107, 7200]
        while tick <= 7200 {
            let index = changes.lastIndex(where: { $0 <= tick })!
            let elapsed = tick - inputs.last(where: { $0 <= tick })!
            let id = apps[index]
            let threshold = id == "Reader" ? 720 : 180
            if let session = tracker.update(at: stamp(Double(tick)), app: id.isEmpty ? nil : id,
                                            idle: Double(elapsed), threshold: Double(threshold)) {
                sessions.append(session)
            }
            guard let event = changes.first(where: { $0 > tick }) else { break }
            let remaining = elapsed >= threshold ? threshold : threshold - elapsed
            let wait = TrackingPolicy.interval(away: tracker.isIdle, contextual: id == "Browser", media: false,
                                               saving: saving, remaining: Double(remaining))
            tick = min(event, tick + Int(wait))
            if tick != event { polls += 1 }
        }
        let rows = sessions.filter { $0.seconds > 0 }
        #expect(rows.map(\.app) == ["Editor", "Browser", "Editor", "Reader", "Reader"])
        #expect(rows.map(\.seconds) == [197, 77, 122, 711, 93])
        print("2h replay economy=\(saving) polls=\(polls) foreground=\(rows.reduce(0.0) { $0 + $1.seconds })")
        counts.append(polls)
    }
    #expect(counts[1] < counts[0] * 2 / 3)
}

@Test func typedFieldsSurviveRecurrenceAndFullProfessionalRestoreOnly() throws {
    try stores { personal, work in
        let old = WorkPlan("Review", project: "A", due: origin, minutes: 45)
        let json = try JSONEncoder().encode(old)
        #expect(!String(decoding: json, as: UTF8.self).contains("fields"))
        var plan = try JSONDecoder().decode(WorkPlan.self, from: json)
        #expect(plan.fields == nil)
        plan.fields = [
            PlanField("Stage", kind: .choice, value: "Review", options: ["Review", "Done"]),
            PlanField("Client ID", kind: .text, value: "Synthetic private"),
            PlanField("Área", kind: .number, value: "-32.115"),
            PlanField("QA", kind: .check, value: "1"),
            PlanField("Launch", kind: .date, value: "20240229"),
        ]
        plan.recurrence = .weekly
        var book = BusinessBook()
        book.plans = [plan]
        try book.finish(plan.id)
        #expect(book.plans.last?.fields == plan.fields)
        try work.saveBusiness(book, replacing: BusinessBook())
        #expect(throws: ModeError.self) { try personal.saveBusiness(book, replacing: BusinessBook()) }
        let backup = try work.history()
        #expect(backup.business == book)
        try work.restore(backup)
        #expect(try work.business() == book)
        #expect(try work.history(DateInterval(start: origin, end: stamp(800))).business == nil)
        try work.set("mcp", true)
        #expect(try work.history(mcp: true).business == nil)
        var invalid = backup
        invalid.business?.plans[0].fields?.append(PlanField(" area ", kind: .text, value: "Duplicate"))
        #expect(throws: HistoryError.invalid) { try work.restore(invalid) }
        #expect(try work.business() == book)
    }
}

@Test func malformedPlanFieldValuesAreRejected() {
    for field in [
        PlanField("Flag", kind: .check, value: "yes"),
        PlanField("Start", kind: .date, value: "20250229"),
        PlanField("Start", kind: .date, value: "20241301"),
        PlanField("Rate", kind: .number, value: "1,000.43"),
        PlanField("Rate", kind: .number, value: ".5"),
        PlanField("Rate", kind: .number, value: "1.0000001"),
        PlanField("Free", kind: .text, value: "  "),
        PlanField("Name", kind: .text, value: "A", options: ["B"]),
        PlanField("Stage", kind: .choice, value: "A", options: ["A", "a"]),
        PlanField("Stage", kind: .choice, value: "C", options: ["A", "B"]),
    ] { #expect(!field.valid) }
    let fields = (0..<17).map { PlanField("Flag \($0)", kind: .check) }
    #expect(PlanField.valid(Array(fields.prefix(16))))
    #expect(!PlanField.valid(fields))
}

@Test func linkedPlanFilesAreDeviceLocalAndTransactional() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "Private synthetic source.txt")
    try Data("Local sample".utf8).write(to: file)
    let reference = try PlanFile(url: file)
    let alias = folder.appending(path: "alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
    #expect(throws: PlanFile.Failure.unsupported) { try PlanFile(url: folder) }
    #expect(throws: PlanFile.Failure.unsupported) { try PlanFile(url: alias) }
    #expect(throws: PlanFile.Failure.duplicate) { try PlanFile.validate([reference, PlanFile(url: file)]) }
    #expect(throws: PlanFile.Failure.limit) { try PlanFile.validate(Array(repeating: reference, count: 13)) }
    try stores { personal, work in
        let plan = WorkPlan("QA", project: "Atlas", due: origin, minutes: 90)
        var book = BusinessBook()
        book.plans = [plan]
        let add = PlanFileEdit(planID: plan.id, replacing: [], with: [reference])
        try work.saveBusiness(book, replacing: BusinessBook(), fileEdit: add)
        #expect(try work.planFiles(for: plan.id) == [reference])
        #expect(throws: ModeError.self) { try personal.planFiles(for: plan.id) }
        var changed = book
        changed.plans[0].title = "Changed"
        #expect(throws: BillingError.stale) { try work.saveBusiness(changed, replacing: book, fileEdit: add) }
        #expect(try work.business() == book)
        let backup = try work.history()
        #expect(try !String(decoding: JSONEncoder().encode(backup), as: UTF8.self).contains(reference.name))
        try work.restore(backup)
        #expect(try work.planFiles(for: plan.id).isEmpty)
        try work.saveBusiness(book, replacing: book, fileEdit: add)
        try work.saveBusiness(BusinessBook(), replacing: book)
        #expect(try work.planFiles(for: plan.id).isEmpty)
        #expect(try Data(contentsOf: reference.resolve()) == Data("Local sample".utf8))
    }
    try FileManager.default.removeItem(at: file)
    try Data("Other document".utf8).write(to: file)
    #expect(throws: (any Error).self) { try reference.resolve() }
}

@Test func weeklyWorkCalendarClipsActualAndAssignedTimeAcrossDaylightChanges() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    cal.firstWeekday = 2
    for (month, day, hours) in [(3,10,23), (11,3,25)] {
        let sunday = cal.date(from: DateComponents(year: 2024, month: month, day: day))!
        let monday = cal.date(byAdding: .day, value: 1, to: sunday)!
        let start = sunday.addingTimeInterval(-1800)
        var first = WorkPlan("Task", project: "A", due: sunday, minutes: 60)
        first.blocks = [PlannedBlock(start: start, minutes: 60)]
        var second = WorkPlan("Other", project: "B", due: sunday, minutes: 120)
        let colleague = UUID()
        second.member = colleague
        second.blocks = [PlannedBlock(start: sunday, minutes: 60), PlannedBlock(start: monday.addingTimeInterval(-900), minutes: 60)]
        let entry = WorkEntry(title: "Work", project: "A", start: start, end: sunday.addingTimeInterval(600))
        let week = WorkCalendar(week: sunday, plans: [first, second], entries: [entry], calendar: cal)
        let last = try #require(week.days.last)
        #expect(week.days.count == 7 && week.range.duration == Double(144 + hours) * 3600)
        #expect(last.id == sunday && week.range.end == monday)
        #expect(last.assigned == [StaffMember.local: 1800, colleague: 4500])
        #expect(last.scheduledProjects == ["A": 1800, "B": 4500])
        #expect(last.loggedProjects == ["A": 600])
        #expect(week.planned == 8100 && week.logged == 2400)
        let next = WorkCalendar(week: monday, plans: [first, second], entries: [entry], calendar: cal)
        #expect(next.logged == 0 && next.planned == 2700)
        #expect(next.days.first?.assigned[colleague] == 2700)
    }
}

@Test func profitabilityIncludesNonBillableLaborUnallocatedExpensesAndScopedReviewTotals() throws {
    try stores { home, work in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let span = DateInterval(start: origin, end: stamp(86400))
        let rows = [
            WorkEntry(title: "QA", project: "A", start: origin, end: stamp(3600), billable: true, tags: "Design, Review"),
            WorkEntry(title: "Planning", project: "A", start: stamp(3600), end: stamp(5400), billable: false, tags: "design"),
            WorkEntry(title: "Other", project: "A", start: stamp(86400), end: stamp(90000), billable: true),
        ]
        var book = BusinessBook()
        book.expenses = [Expense("Travel", project: "A", date: origin, amount: 10)]
        let projects = [Project("A", client: "Studio", rate: 100)]
        let sheet = Timesheet(entries: rows, projects: projects, book: book, range: span, calendar: cal)
        func report(_ group: ProfitReport.Group) -> ProfitReport {
            ProfitReport(sheet: sheet, roster: book.roster, group: group, calendar: cal)
        }
        #expect(report(.client).total.profit == nil)
        var me = book.roster[0]
        me.hourlyCost = 40
        try book.configure(me)
        var member = StaffMember(name: "Alex")
        member.hourlyCost = 20
        member.billingRate = 80
        var review = try SheetReview(Timesheet(entries: rows, projects: [], book: book, range: nil, calendar: cal),
                                     title: "Approved", zone: cal.timeZone)
        review.decision = .approved
        try member.replaceTotals(with: review)
        try book.configure(member)
        for group in [ProfitReport.Group.project, .task, .client, .team, .tag] {
            let result = report(group)
            #expect(result.total.seconds == 5400 && result.total.revenue == 100)
            #expect(result.total.labor == 60 && result.total.profit == 30)
            #expect(result.total.margin == Decimal(string: "0.3") && !result.hasRemote)
        }
        #expect(report(.tag).rows.map(\.id) == [.local("design"), .expenses])
        #expect(report(.person).total.profit == 80 && report(.person).hasRemote)
        let scoped = Timesheet(entries: rows, projects: projects, book: book, range: span, client: "Studio", calendar: cal)
        let local = ProfitReport(sheet: scoped, roster: book.roster, group: .person, calendar: cal)
        #expect(local.total.profit == 30 && !local.hasRemote)
        let missing = Timesheet(entries: rows, projects: [], book: book, range: span)
        #expect(ProfitReport(sheet: missing, roster: book.roster, group: .project).total.profit == nil)
        try work.saveBusiness(book, replacing: BusinessBook())
        try work.restore(work.history())
        #expect(try work.business() == book)
        #expect(try home.history().business == nil)
        me.hourlyCost = -1
        #expect(throws: WorkError.invalid) { try book.configure(me) }
        me.hourlyCost = Decimal(string: "5.609")
        #expect(throws: WorkError.invalid) { try book.configure(me) }
    }
}

@Test func budgetOutlookRespectsLocalScopeRunningTimerAndHorizon() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let personal = try Store(url: folder.appending(path: "sample.sqlite"))
    let work = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    do {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let projects = [
            Project("A", client: "Client", rate: 100, budget: 175),
            Project("B", client: "Client", rate: 0, budget: 300),
            Project("C", client: "Client", rate: 90, budget: 100),
            Project("D", client: "Client", rate: 100, budget: 100),
            Project("No budget", client: "Client", rate: 90),
        ]
        let active = try work.saveWork(WorkEntry(title: "Running", project: "A", start: stamp(-3600), end: origin, billable: true))
        _ = try work.saveWork(WorkEntry(title: "Saved", project: "A", start: stamp(-7200), end: stamp(-3600), billable: true))
        _ = try work.saveWork(WorkEntry(title: "Other", project: "A", start: stamp(-10800), end: stamp(-7200), billable: false))
        var plan = WorkPlan("Task", project: "A", due: origin, minutes: 60)
        plan.blocks = [PlannedBlock(start: stamp(-1800), minutes: 60), PlannedBlock(start: stamp(30*86400-1800), minutes: 120)]
        var done = WorkPlan("Done", project: "A", due: origin, minutes: 60)
        done.done = true
        done.blocks = [PlannedBlock(start: stamp(3600), minutes: 60)]
        var book = BusinessBook()
        let remote = StaffMember(name: "Team")
        try book.configure(remote)
        var assigned = WorkPlan("Remote", project: "A", due: origin, minutes: 60)
        assigned.member = remote.id
        assigned.blocks = [PlannedBlock(start: stamp(7200), minutes: 60)]
        book.plans = [plan, done, assigned]
        try work.saveBusiness(book, replacing: BusinessBook())
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await work.budgetOutlook(projects: projects, excluding: nil, at: origin)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        let rows = try await work.budgetOutlook(projects: projects, excluding: active.id, at: origin, calendar: cal)
        let item = try #require(rows.first)
        #expect(item.id == "A" && item.actual == 100 && item.projected == 200)
        #expect(item.availableHours == Decimal(string: "0.75") && item.crossing == stamp(30*86400-1800))
        #expect(rows.map(\.status) == [.risk, .within, .within, .missingRate])
        let actual = try BudgetOutlook.estimate(projects, totals: ["C":3600,"D":3600], plans: [], now: origin)
        #expect(actual.map(\.status) == [.exceeded, .close, .within, .missingRate])
        await #expect(throws: ModeError.self) { try await personal.budgetOutlook(projects: projects, excluding: nil) }
    }
}

@Test func reminderClockGatesMenuAndKeepsIndependentIntervals() {
    var clock = ReminderClock()
    func due(_ offset: Double = 0, allowed: Bool = true, personal: Bool = true, active: Bool = true,
             goals: Bool = false, breaks: Bool = false, category: Bool = false, coach: Bool = false,
             bedtime: Bool = false, weekly: Bool = false, costs: Bool = false) -> ReminderClock.Due {
        clock.due(at: stamp(offset), allowed: allowed, personal: personal, active: active, goals: goals,
                  breaks: breaks, category: category, coach: coach, bedtime: bedtime, weekly: weekly, costs: costs)
    }
    #expect(due() == .none)
    #expect(due(allowed: false, goals: true, weekly: true) == .none)
    #expect(due(personal: false, category: true, coach: true, bedtime: true, costs: true) == .none)
    #expect(due(active: false, breaks: true, category: true, coach: true, bedtime: true) == .none)
    #expect(due(goals: true).frequent && !due(goals: true).needsMenu)
    #expect(due(bedtime: true).frequent && !due(bedtime: true).needsMenu)
    #expect(due(category: true).needsMenu && due(coach: true).needsMenu)
    #expect(due(personal: false, breaks: true).needsMenu)
    #expect(due(weekly: true).periodic && !due(costs: true).needsMenu)
    let both = due(breaks: true, weekly: true)
    #expect(both.frequent && both.periodic && both.needsMenu)
    clock.begin(both, at: origin)
    #expect(due(59, goals: true, costs: true) == .none)
    let next = due(60, goals: true, costs: true)
    #expect(next.frequent && !next.periodic && !next.needsMenu)
    clock.begin(next, at: stamp(60))
    #expect(due(3599, weekly: true) == .none)
    #expect(due(3600, weekly: true).periodic)
    #expect(due(-2, goals: true, weekly: true).periodic)
}

@Test func planSearchIncludesFieldsAndRespectsWorkspaceCompletionAndSort() {
    let projects = [Project("A", client: "Zen", rate: 0, workspace: "Studio"), Project("B", client: "Acme", rate: 0)]
    var a = WorkPlan("Review", project: "A", due: origin, minutes: 30)
    a.fields = [PlanField("Stage", kind: .text, value: "Final")]
    var b = WorkPlan("Design", project: "B", due: stamp(10), minutes: 20)
    b.steps = ["Check references"]
    b.priority = 2
    var done = WorkPlan("Review", project: "A", due: origin, minutes: 30)
    done.done = true
    func find(_ text: String, _ sort: WorkPlan.Order = .due, space: String? = nil, closed: Bool = false) -> [String] {
        WorkPlan.search([a, b, done], projects: projects, completed: closed, workspace: space, query: text,
                        order: sort).map(\.id)
    }
    #expect(find(" final ") == [a.id])
    #expect(find("STAGE") == [a.id])
    #expect(find("references") == [b.id])
    #expect(find("zen", space: "") == [])
    #expect(find("zen", space: "Studio", closed: true) == [done.id])
    #expect(find("", .project) == [a.id, b.id])
    #expect(find("", .priority) == [b.id, a.id])
    #expect(find("", .client) == [b.id, a.id])
    #expect(find("") == [a.id, b.id])
}
