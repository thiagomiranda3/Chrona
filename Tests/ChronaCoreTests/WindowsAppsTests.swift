import Foundation
import Testing

@testable import ChronaCore

private func windowsApp(_ id: String, name: String = "SkyRacers.exe") -> AppInfo {
    var app = AppInfo(id, name, category: "Games")
    app.automaticCategory = true
    return app
}

private let game = "SkyRacers.exe"
private let helpers = ["wine", "wineloader", "gldriverquery64.exe", "vulkandriverquery64.exe"]

@Test func windowsExecutableSurvivesLoaderChangesAndHostReuse() {
    let fresh = WindowsApps([AppInfo]())
    let hosts =
        helpers + [
            "wine64", "wine64-preloader", "org.winehq.wine.abc", "com.codeweavers.CrossOverHelper.sandbox",
            "com.codeweavers.CrossOver.test",
        ]
    for host in hosts {
        #expect(fresh.trackingID(raw: host, name: game) == "skyracers.exe")
        #expect(fresh.trackingID(raw: host, name: "  SKYRACERS.EXE ") == "skyracers.exe")
        #expect(fresh.trackingID(raw: host, name: "Planets.exe") == "planets.exe")
    }
    let apps = ([game] + helpers).map { windowsApp($0) }
    for order in [apps, Array(apps.reversed())] {
        let index = WindowsApps(order)
        #expect(index.visible(order).map(\.id) == [game])
        #expect(index.members(of: game) == Set([game] + helpers))
        #expect(index.trackingID(raw: "wine", name: "Planets.exe") == "planets.exe")
        #expect(index.trackingID(raw: "wine", name: "wine") != "wine")
        #expect(index.trackingID(raw: "gldriverquery64.exe", name: "gldriverquery64.exe") != "gldriverquery64.exe")
        for host in hosts { #expect(index.trackingID(raw: host, name: game) == game) }
    }
}

@Test func windowsKeepsNativeAppsLaunchersHelpersAndUncertainNamesSeparate() {
    let apps = [
        windowsApp("com.example.mac"), windowsApp("com.codeweavers.CrossOver", name: "CrossOver"),
        windowsApp("com.valvesoftware.steam", name: "Steam"),
        windowsApp("com.codeweavers.CrossOverHelper.bottle", name: "Steam"),
        windowsApp("steam.exe", name: "Steam.exe"),
        windowsApp("steamwebhelper.exe", name: "steamwebhelper.exe"),
        windowsApp("wine"), windowsApp("otherservice.exe"),
    ]
    let index = WindowsApps(apps)
    #expect(index.visible(apps) == apps)
    #expect(index.trackingID(raw: "com.example.mac", name: game) == "com.example.mac")
    #expect(index.trackingID(raw: "steam.exe", name: game) == "steam.exe")
    #expect(index.trackingID(raw: "wine", name: "SteamWebHelper.exe") == "steamwebhelper.exe")
    #expect(index.trackingID(raw: "wineloader", name: game) == "wine")
    for value in ["", ".exe", "tool.exe.app", "bad\nname.exe", "Z:\\games\\app.exe", "/tmp/demo.exe"] {
        #expect(index.trackingID(raw: "wine64", name: value) == "wine64")
    }
}

@Test func windowsPrefersExplicitRulesWithoutHidingConflicts() {
    var custom = windowsApp("wine")
    custom.category = "Simulations"
    custom.automaticCategory = false
    custom.tags = "Racing"
    let direct = windowsApp(game)
    let index = WindowsApps([direct, custom])
    #expect(index.representative(game) == custom.id)
    #expect(index.trackingID(raw: game, name: game) == custom.id)
    #expect(index.selection([direct, custom], filter: .tag("Racing")).count == 2)
    var blocked = direct
    blocked.ignored = true
    let conflicting = WindowsApps([blocked, custom])
    #expect(conflicting.aliases.isEmpty)
    #expect(conflicting.trackingID(raw: game, name: game) == game)
    #expect(conflicting.trackingID(raw: "wine", name: game) == "wine")
    let hidden = WindowsApps([blocked, windowsApp("wine")])
    #expect(hidden.selection([blocked, windowsApp("wine")], filter: nil, visibleOnly: true).isEmpty)
}

@Test func windowsReportsGroupBeforeFilteringAndKeepOriginalHistory() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_735_689_600)).addingTimeInterval(
        3600)
    let range = DateInterval(start: start.addingTimeInterval(30), duration: 240)
    var direct = windowsApp(game)
    direct.tags = "Arcade"
    direct.category = "Favorites"
    direct.automaticCategory = false
    let apps = [direct] + helpers.map { windowsApp($0) } + [windowsApp("steam.exe", name: "steam.exe")]
    let rows = apps.enumerated().map { i, app in
        let time = start.addingTimeInterval(Double(i * 60))
        return Session(app.id, time, time.addingTimeInterval(60), project: "Demo")
    }
    for mode in [TrackingMode.personal, .professional] {
        let db = try Store(url: root.appending(path: mode.rawValue + ".sqlite"), mode: mode)
        try db.restore(Archive(apps: apps, sessions: rows, mode: mode))
        let full = try db.dashboard(nil)
        #expect(full.apps.count == 2)
        #expect(full.sessions.map(\.id) == rows.map(\.id))
        let report = Report(full)
        #expect(report.total == 360)
        #expect(report.apps == [game: 300, "steam.exe": 60])
        #expect(report.switches == 1)
        #expect(report.journeys[game]?.visits == 5)
        for filter in [UsageFilter.app(game), .app("wineloader"), .tag("Arcade"), .category("Favorites")] {
            let dashboard = Report(try db.dashboard(range, filter: filter), in: range)
            let totals = try db.comparison(in: range, filter: filter, includeTags: true, includeProjects: true)
            #expect(dashboard.apps == [game: 240])
            #expect(dashboard.apps == totals.apps)
            #expect(totals.categories == ["Favorites": 240])
            #expect(totals.tags == ["Arcade": 240])
            #expect(totals.projects == ["Demo": 240])
            #expect(try db.evidence(in: range, filter: filter).count == 5)
        }
        let study = try await db.usageStudy(report: report, scope: .app(game), now: start.addingTimeInterval(600))
        #expect(try await study.scenario(target: .app(game)).lifetime == 300)
        #expect(try await study.scenario(target: .app("wine")).lifetime == 300)
        let day = Calendar.current.startOfDay(for: start)
        #expect(try await study.breakdown(on: day, target: .app("wine")) == [game: 300])
        let snapshot = try db.menu(
            at: start.addingTimeInterval(360), current: nil,
            apps: Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) }), focus: 3, idle: 3, chart: true)
        #expect(snapshot.apps == report.apps)
        #expect(snapshot.total == 360)
        let backup = try db.history()
        #expect(backup.sessions == rows)
        #expect(Set(backup.apps) == Set(apps))
        #expect(try db.apps().count == apps.count)
    }
}

@Test func windowsSwitchingThroughSteamAndReturningFromIdle() {
    let index = WindowsApps([windowsApp(game), windowsApp("wine")])
    let base = Date(timeIntervalSince1970: 1_740_000_000)
    var tracker = Tracker()
    func visit(_ time: Double, _ raw: String, _ name: String, idle: Double = 0) -> Session? {
        tracker.update(
            at: base.addingTimeInterval(time), app: index.trackingID(raw: raw, name: name),
            idle: idle, threshold: 180)
    }
    #expect(visit(0, "wine", game) == nil)
    let first = tracker.current?.id
    #expect(visit(30, "vulkandriverquery64.exe", game) == nil)
    #expect(visit(60, game, game) == nil)
    #expect(tracker.current?.id == first)
    let finished = visit(75, "wineloader", "SteamWebHelper.exe")
    #expect(finished?.app == game)
    #expect(finished?.seconds == 75)
    let steam = visit(90, "wine", "Planets.exe")
    #expect(steam?.app == "steamwebhelper.exe")
    #expect(steam?.seconds == 15)
    #expect(visit(100, "wine", "Planets.exe") == nil)
    let idle = visit(285, "wine", "Planets.exe", idle: 185)
    #expect(idle?.app == "planets.exe")
    #expect(idle?.seconds == 10)
    #expect(tracker.current == nil)
    #expect(visit(310, "wine", game) == nil)
    #expect(tracker.current?.start == base.addingTimeInterval(310))
    #expect(tracker.current?.app == game)
}

@Test func windowsExistingGoalsPrivateAliasesAndCheckpoints() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "test.sqlite"), mode: .personal)
    let apps = [windowsApp(game), windowsApp("wine"), windowsApp("wineloader")]
    let lookup = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
    let index = WindowsApps(apps)
    #expect(index.expanded(["wine", "unrelated"]) == Set([game, "wine", "wineloader", "unrelated"]))
    #expect(index.expanded([game]) == Set([game, "wine", "wineloader"]))
    let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_735_689_600)).addingTimeInterval(
        3600)
    let visits = apps.enumerated().map { i, app in
        Session(app.id, start.addingTimeInterval(Double(i) * 60), start.addingTimeInterval(Double(i + 1) * 60))
    }
    try db.restore(Archive(apps: apps, sessions: visits, mode: .personal))
    let now = start.addingTimeInterval(200)
    let menu = try db.menu(at: now, current: visits.last, apps: lookup, focus: 3, idle: 3, chart: false)
    #expect(menu.total == 200)
    #expect(menu.focusSeconds == 200)
    #expect(menu.liveApps(at: now.addingTimeInterval(5), active: visits.last) == [game: 205])
    let target = Goal("wine", minutes: 3, period: "day", isLimit: true)
    var scoped = target
    scoped.selection = GoalSelection(scope: .category("Games"), subject: .app("wineloader"))
    let report = Report(try db.dashboard(nil))
    for goal in [target, scoped] {
        #expect(index.resolved(goal).seconds(in: report, apps: lookup) == 180)
        let history = try db.goalHistory(
            for: goal, count: 1, workdays: [], focusMinutes: 3, mode: .personal,
            now: start.addingTimeInterval(86400))
        #expect(history.entries.first?.seconds == 180)
        #expect(
            try RuleThreshold.measure(goal, store: db, now: now, excluding: [], focus: 3, workdays: [])?.reached
                == true)
        #expect(
            try RuleThreshold.measure(
                goal, store: db, now: now, excluding: ["wineloader"], focus: 3, workdays: [])?.reached != true)
    }
}

@Test func windowsGenericInstallersAndRemindersRespectIdentity() {
    let a = "com.codeweavers.CrossOverHelper.first"
    let b = "com.codeweavers.CrossOverHelper.second"
    let empty = WindowsApps([AppInfo]())
    #expect(empty.trackingID(raw: a, name: "Launcher.exe") != empty.trackingID(raw: b, name: "launcher.exe"))
    let apps = [
        windowsApp(a, name: "Setup.exe"), windowsApp(b, name: "setup.EXE"),
        windowsApp(game), windowsApp("wine"),
    ]
    let index = WindowsApps(apps)
    #expect(index.visible(apps).count == 3)
    #expect(index.trackingID(raw: a, name: "Setup.exe") == a)
    #expect(index.trackingID(raw: b, name: "SETUP.exe") == b)
    #expect(index.trackingID(raw: b, name: game) == game)
    var reminder = SmartReminder("Sample")
    reminder.target = .app
    reminder.match = "wine"
    #expect(index.resolved(reminder).match == game)
    reminder.target = .category
    #expect(index.resolved(reminder) == reminder)
}

@Test func windowsPracticeJournalRatingsAndLocalQueriesShareTheSameTotals() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "test.sqlite"), mode: .personal)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .gmt
    let base = Date(timeIntervalSince1970: 1_735_689_600)
    func at(_ seconds: Double) -> Date { base.addingTimeInterval(seconds) }
    var direct = windowsApp(game)
    direct.tags = "Circuit"
    direct.category = "Favorites"
    direct.automaticCategory = false
    let apps = [direct, windowsApp("wine"), windowsApp("wineloader")]
    let rows = apps.enumerated().map { i, app in
        Session(app.id, at(Double(i * 60)), at(Double((i + 1) * 60)))
    }
    try db.restore(Archive(apps: apps, sessions: rows, mode: .personal))
    var plan = Routine()
    for selection: Set<String> in [[game], ["wine"], [game, "wine", "wineloader"]] {
        var habit = Habit("Practice \(plan.habits.count)", start: base, calendar: cal)
        var goal = Practice(.hobby, hours: 2)
        goal.apps = selection
        habit.practice = goal
        plan.habits.append(habit)
    }
    var rating = Reflection()
    rating.quality = 5
    plan.reflect(rating, on: base, period: 0, calendar: cal)
    try db.saveRoutine(plan, replacing: Routine())
    let practice = try db.practiceProgress(plan, on: at(600), now: at(600), calendar: cal)
    #expect(practice.map(\.tracked) == [180, 180, 180])
    #expect(try db.searchJournal("Circuit", now: at(600)).count == 3)
    let phase = JournalEntry(.phase, start: base, end: at(86400), text: "Season")
    let summary = try PhaseSummary(store: db, phase: phase, focus: 2, now: at(600), calendar: cal)
    #expect(summary.switches == 0)
    #expect(summary.applications == [game: 180])
    #expect(summary.focus == 180)
    let ratings = try db.ratingActivity(
        through: base, period: 0, window: .week, previous: false,
        now: at(86400), calendar: cal)
    #expect(ratings[.quality].categories == ["Favorites"])
    let key = try db.grant(
        "Synthetic", scopes: [.totals, .applications, .categories], days: 1, lifetime: 1, now: at(200))
    let query = try LocalQuery(.app, app: "wine", category: "Favorites")
    let usage = try db.dataset(query, key: key, now: at(600), calendar: cal)
    #expect(usage.rows.map(\.key) == [game])
    #expect(usage.rows.map(\.seconds) == [180])
    direct.ignored = true
    try db.save(direct)
    #expect(try db.searchJournal("SkyRacers", now: at(600)).isEmpty)
    #expect(try db.dataset(LocalQuery(.app), key: key, now: at(600), calendar: cal).rows.isEmpty)
    #expect(try db.practiceProgress(plan, on: at(600), now: at(600), calendar: cal).map(\.tracked) == [0, 0, 0])
}

@Test func windowsMemoriesShareSlotsAndConflictingGoalsAreRejected() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "personal.sqlite"))
    var gameApp = windowsApp(game)
    gameApp.rating = "Distracting"
    let apps = [gameApp, windowsApp("wine"), windowsApp("wineloader")]
    let start = Date(timeIntervalSince1970: 1_735_689_600)
    let end = start.addingTimeInterval(180)
    let rows = apps.enumerated().map { i, app in
        Session(app.id, start.addingTimeInterval(Double(i) * 60), start.addingTimeInterval(Double(i + 1) * 60))
    }
    let original = Goal("wine", minutes: 5, period: "day", isLimit: true)
    try db.restore(Archive(apps: apps, sessions: rows, goals: [original]))
    let memories = try await db.memorySnapshot(focusMinutes: 2, now: end)
    #expect(memories.book.appSeconds == [game: 180])
    #expect(memories.book.distracted.values.reduce(0, +) == 180)
    #expect(memories.book.longestFocus?.duration == 180)
    #expect(MemoryLayout<IndexedMemoryVisit>.stride < MemoryLayout<MemoryVisit>.stride)
    let duplicate = Goal(game, minutes: 10, period: "day", isLimit: true)
    #expect(throws: Store.GoalChangeError.duplicate) {
        try db.changeGoal(original: nil, replacement: duplicate, mode: .personal)
    }
    let selection = GoalSelection(scope: nil, subject: .app("wineloader"))
    #expect(throws: Store.LimitError.duplicate) {
        try db.saveDailyLimit(selection: selection, minutes: 10, rest: nil, mode: .personal)
    }
    #expect(try db.history().goals == [original])
    gameApp.ignored = true
    try db.save(gameApp)
    let hidden = try await db.memorySnapshot(focusMinutes: 2, now: end)
    #expect(hidden.book.appSeconds.isEmpty)
    #expect(throws: Store.GoalChangeError.invalid) {
        try db.changeGoal(
            original: nil, replacement: Goal("wineloader", minutes: 10, period: "week", isLimit: true),
            mode: .personal)
    }
}
