import Foundation
import Testing

@testable import ChronaCore

@Test func categoryEvidencePriorityAndBoundaries() throws {
    let game = "public.app-category.puzzle-games"
    let tools = "public.app-category.developer-tools"
    let name = "Microsoft Word"
    let exact = CategorySuggestion.resolve("COM.JetBrains.DataGrip", name, declared: game, indexed: [tools])
    #expect(exact?.category == "Games")
    #expect(exact?.source == .declaration)
    #expect(CategorySuggestion.resolve("com.jetbrains.DataGrip", name)?.category == "Databases")
    #expect(CategorySuggestion.resolve("com.apple.Notes", name, indexed: [tools])?.category == "Development")
    #expect(AppInfo.classify("com.JetBrains.PyCharm", "Editor") == "Development")
    #expect(AppInfo.classify("com.adobe.Photoshop.2026", "App") == "Design")
    #expect(AppInfo.classify("com.adobe.Photoshopper", "App") == AppInfo.otherApps)
    #expect(AppInfo.classify("com.google.Chrome.app.website", "Shopping") == AppInfo.otherApps)
    let declared = CategorySuggestion.resolve("test", name, declared: game, indexed: [tools])
    #expect(declared?.category == "Games")
    #expect(declared?.source == .declaration)
    let indexed = CategorySuggestion.resolve("test", name, declared: "fake.music", indexed: [tools, tools])
    #expect(indexed?.category == "Development")
    #expect(indexed?.source == .spotlight)
    #expect(CategorySuggestion.resolve("test", name)?.source == .name)
    #expect(CategorySuggestion.resolve("test", name, indexed: [game, tools]) == nil)
    #expect(CategorySuggestion.resolve("test", "Asset Browser") == nil)
    #expect(CategorySuggestion.resolve("test", "Browser Helper", declared: "public.app-category.not-games") == nil)
    #expect(CategorySuggestion.resolve("test", "Browser Helper", declared: "private.value.music") == nil)
}

@Test func categoryLookupUsesMatchingBundleAndChecksKnownURLs() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "Fiction.app")
    try FileManager.default.createDirectory(at: url.appending(path: "Contents"), withIntermediateDirectories: true)
    let id = "test.chrona.\(UUID().uuidString)"
    let info = [
        "CFBundleIdentifier": id, "CFBundlePackageType": "APPL",
        "LSApplicationCategoryType": "public.app-category.social-networking",
    ]
    try PropertyListEncoder().encode(info).write(to: url.appending(path: "Contents/Info.plist"))
    let result = CategorySuggestion.lookup(id, "Fiction", url: url)
    #expect(result?.category == "Social Networking")
    #expect(result?.source == .declaration)
    #expect(CategorySuggestion.lookup("wrong", "Fiction", url: url) == nil)
    #expect(CategorySuggestion.lookup("unknown", "Fiction", url: nil) == nil)
    #expect(CategorySuggestion.lookup("com.apple.Notes", "Notes", url: nil)?.source == .catalog)
}

@Test func categoryCoverageAndModeIsolation() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "test.sqlite")
    let home = try Store(url: url)
    let work = try Store(url: TrackingMode.professional.location(relativeTo: url), mode: .professional)
    // Frozen 2.3 categories for a synthetic mix of known, unrecognized and explicitly labeled apps.
    let fixture: [(String, String, String, Int)] = [
        ("com.apple.Safari", "Safari", "Browsing", 10),
        ("com.apple.dt.Xcode", "Xcode", "Development", 15),
        ("com.apple.Notes", "Notes", "Uncategorized", 10),
        ("com.spotify.client", "Spotify", "Uncategorized", 10),
        ("com.microsoft.Word", "Word", "Uncategorized", 12),
        ("com.google.Chrome.beta", "Chrome Beta", "Uncategorized", 8),
        ("com.adobe.Photoshop.2026", "Photoshop", "Uncategorized", 8),
        ("md.obsidian", "Obsidian", "Uncategorized", 7),
        ("com.apple.Calendar.fake", "Fiction", "Uncategorized", 5),
        ("local.meeting", "Zoom Workplace", "Uncategorized", 5),
        ("com.apple.Music", "Music", "Practice", 5),
        ("local.other", "Fiction", "Uncategorized", 5),
    ]
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    var cursor = start
    for (id, name, category, seconds) in fixture {
        var app = AppInfo(id, name, category: category)
        app.tags = "Home"
        app.project = "Test"
        app.groupName = "Group"
        app.rating = "Productive"
        app.color = "2"
        app.idleMinutes = 15
        try home.save(app)
        try work.save(AppInfo(id, name, category: "Office"))
        let end = cursor.addingTimeInterval(Double(seconds))
        let middle = cursor.addingTimeInterval(Double(seconds) / 2)
        try home.save(Session(id, cursor, middle))
        try home.save(Session(id, middle, end))
        cursor = end
    }
    let archive = try home.history()
    let report = Report(archive)
    let review = CategoryReview(mode: home.mode, apps: archive.apps, seconds: report.apps)
    #expect(report.total == 100)
    #expect(review.coverage().count == 3)
    #expect(review.coverage().timeShare == 0.30)
    #expect(review.coverage(adding: ["com.apple.Notes"]).timeShare == 0.40)
    var changes = [String: CategorySuggestion]()
    for app in review.candidates {
        changes[app.id] = CategorySuggestion.lookup(app.id, app.name, url: nil)
    }
    let forecast = review.coverage(adding: Set(changes.keys))
    #expect(forecast.count == 10)
    #expect(forecast.timeShare == 0.90)
    #expect(throws: ModeError.self) { try work.applyCategories(changes, review: review) }
    #expect(try work.apps().allSatisfy { $0.category == "Office" })
    var updated = try #require(archive.apps.first { $0.id == "com.apple.Notes" })
    updated.ignored = true
    try home.save(updated)
    try home.applyCategories(changes, review: review)
    let reopened = try Store(url: url).history()
    let final = CategoryReview(mode: .personal, apps: reopened.apps, seconds: Report(reopened).apps)
    #expect(final.coverage().count == forecast.count)
    #expect(final.coverage().timeShare == forecast.timeShare)
    #expect(reopened.sessions == archive.sessions)
    updated.category = "Productivity"
    updated.automaticCategory = true
    #expect(reopened.apps.contains(updated))
    #expect(reopened.apps.first { $0.id == "com.apple.Music" }?.category == "Practice")
    #expect(final.candidates.count == 2)
    let summary = try home.comparison(in: DateInterval(start: start, end: cursor))
    #expect(summary.categories[AppInfo.uncategorized] == 10)
    #expect(summary.total == report.total)
}

@Test func categoryReviewRejectsStaleAndIneligibleChoices() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "test.sqlite"))
    let first = AppInfo("com.apple.Notes", "Notes", category: AppInfo.uncategorized)
    var second = AppInfo("com.apple.TV", "TV", category: AppInfo.uncategorized)
    let masked = AppInfo(Confidential.id, "Private", category: AppInfo.uncategorized)
    let custom = AppInfo("com.apple.Music", "Music", category: "Rehearsal")
    for app in [first, second, masked, custom] { try store.save(app) }
    let review = CategoryReview(mode: .personal, apps: try store.apps(), seconds: [:])
    #expect(review.coverage().timeShare == nil)
    #expect(Set(review.candidates.map(\.id)) == [first.id, second.id])
    let match = try #require(CategorySuggestion.resolve(first.id, first.name))
    #expect(throws: HistoryError.self) { try store.applyCategories([masked.id: match], review: review) }
    #expect(throws: HistoryError.self) { try store.applyCategories([custom.id: match], review: review) }
    second.category = "Manual"
    try store.save(second)
    let other = try #require(CategorySuggestion.resolve(second.id, second.name))
    #expect(throws: HistoryError.self) {
        try store.applyCategories([first.id: match, second.id: other], review: review)
    }
    let result = try store.apps()
    #expect(result.contains(first))
    #expect(result.contains(second))
    #expect(result.contains(custom))
    #expect(result.contains(masked))
}
