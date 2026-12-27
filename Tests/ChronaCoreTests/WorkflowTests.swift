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
                    DELETE FROM grdb_migrations WHERE identifier IN ('professional-work','automatic-categories');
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
