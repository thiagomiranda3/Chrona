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

@Test func categoryRecognizesVersionedNamesAndRespectsMetadata() {
    let names = [
        "SoapUI-5.9.0": "Development", "Jaspersoft Studio 6.21.2": "Development",
        "Studio 3T": "Databases", "pgAdmin 4": "Databases", "OBS Studio v30.0.app": "Video",
        "GramMarLy Desktop": "Productivity", "Ableton Live 12": "Music", "Google Planilhas": "Productivity",
    ]
    for (name, expected) in names {
        #expect(CategorySuggestion.resolve("fiction.app", name)?.category == expected)
    }
    for name in ["Asset Browser", "SoapUI-5.x", "Studio 3", "OBS Studio 30 Helper", "IDE for Xcode"] {
        #expect(CategorySuggestion.resolve("fiction.app", name) == nil)
    }
    #expect(CategorySuggestion.resolve("com.3tsoftwarelabs.Robo3T", "Fiction")?.category == "Databases")
    #expect(CategorySuggestion.resolve("com.adobe.Audition.2026", "Fiction")?.category == "Music")
    #expect(CategorySuggestion.resolve("com.adobe.Auditioning", "Fiction") == nil)
    let game = "public.app-category.games"
    let finance = "public.app-category.finance"
    let id = "com.codeweavers.CrossOver"
    #expect(CategorySuggestion.resolve(id, "CrossOver", declared: game, indexed: [finance])?.category == "Games")
    #expect(CategorySuggestion.resolve(id, "CrossOver", indexed: [finance])?.category == "Finance")
    #expect(CategorySuggestion.resolve(id, "CrossOver", indexed: [finance, game]) == nil)
}

@Test func categoryChecksOriginalNamesEditorFormatsAndWebApps() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    func lookup(
        _ name: String, _ formats: [String], viewer: Bool = false, web: Bool = false,
        mime: [String] = [], identifiers: [String]? = nil
    ) throws -> CategorySuggestion?
    {
        let id = (web ? "com.google.Chrome.app." : "test.chrona.") + UUID().uuidString
        let url = root.appending(path: id + ".app")
        try FileManager.default.createDirectory(
            at: url.appending(path: "Contents"), withIntermediateDirectories: true)
        var doc: [String: Any] = [
            "CFBundleTypeRole": viewer ? "Viewer" : "Editor", "CFBundleTypeExtensions": formats,
            "CFBundleTypeMIMETypes": mime,
        ]
        doc["LSItemContentTypes"] = identifiers
        let info: [String: Any] = [
            "CFBundleIdentifier": id, "CFBundlePackageType": "APPL", "CFBundleName": name,
            "CFBundleDocumentTypes": [doc],
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: url.appending(path: "Contents/Info.plist"))
        return CategorySuggestion.lookup(id, "Fiction", url: url)
    }
    #expect(try lookup("Fiction", ["SQL", "sqlite3"])?.category == "Databases")
    #expect(try lookup("Fiction", ["sql", "svg"]) == nil)
    #expect(try lookup("Fiction", ["svg"], viewer: true) == nil)
    #expect(try lookup("Fiction", ["txt", "*"]) == nil)
    #expect(try lookup("HandBrake", [])?.category == "Video")
    #expect(try lookup("Google Chrome", [], web: true) == nil)
    for (type, category) in [
        ("IMAGE/SVG+XML", "Design"), ("text/x-python", "Development"), ("audio/x-aiff", "Music"),
        ("video/webm", "Video"), ("application/vnd.sqlite3", "Databases"),
        ("application/vnd.oasis.opendocument.text", "Productivity"),
    ] {
        #expect(try lookup("Fiction", [], mime: [type])?.category == category)
    }
    #expect(try lookup("Fiction", [], viewer: true, mime: ["audio/flac"]) == nil)
    #expect(try lookup("Fiction", [], web: true, mime: ["audio/flac"]) == nil)
    #expect(try lookup("Fiction", [], mime: ["text/plain", "video/*", "image/png"]) == nil)
    #expect(try lookup("Fiction", ["py"], mime: ["video/mp4"]) == nil)
    #expect(try lookup("Fiction", ["svg"], mime: ["audio/flac"], identifiers: ["public.data"]) == nil)
    let primary = try lookup("Fiction", ["swift"], mime: ["audio/wav"], identifiers: ["public.video"])
    #expect(primary?.category == "Video" && primary?.source == .capabilities)
}

@Test func categoryFollowsOnlyEditedTypeDeclarations() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    func lookup(
        _ types: [String], parent: Any = "public.source-code", ext: Any = ["fixture"],
        role: String = "Editor", declared: String? = nil, mime: Any = [] as [String]
    ) throws -> CategorySuggestion? {
        let id = "test.chrona." + UUID().uuidString
        let url = root.appending(path: id + ".app")
        try FileManager.default.createDirectory(at: url.appending(path: "Contents"), withIntermediateDirectories: true)
        let doc: [String: Any] = ["CFBundleTypeRole": role, "LSItemContentTypes": types]
        let format: [String: Any] = [
            "UTTypeIdentifier": "org.example.format", "UTTypeConformsTo": parent,
            "UTTypeTagSpecification": ["public.filename-extension": ext, "public.mime-type": mime],
        ]
        var info: [String: Any] = [
            "CFBundleIdentifier": id, "CFBundlePackageType": "APPL", "CFBundleName": "Fiction",
            "CFBundleDocumentTypes": [doc],
            "UTExportedTypeDeclarations": [
                ["UTTypeIdentifier": "org.example.child", "UTTypeConformsTo": ["org.example.FORMAT", "public.data"]]
            ],
            "UTImportedTypeDeclarations": [
                format, ["UTTypeIdentifier": "org.example.unrelated", "UTTypeConformsTo": "public.movie"],
                ["UTTypeIdentifier": "public.data", "UTTypeConformsTo": "public.audio"],
            ],
        ]
        info["LSApplicationCategoryType"] = declared
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: url.appending(path: "Contents/Info.plist"))
        return CategorySuggestion.lookup(id, "Fiction", url: url)
    }
    let child = ["org.example.child"]
    let result = try lookup(child)
    #expect(result?.category == "Development")
    #expect(result?.source == .capabilities)
    #expect(try lookup(child, parent: "org.example.child") == nil)
    #expect(try lookup(child, parent: ["org.example.child", "public.image"])?.category == "Design")
    #expect(try lookup(child, parent: "public.data", ext: "DuckDB")?.category == "Databases")
    #expect(try lookup(child, parent: "public.data", ext: ["fixture", "logicx"])?.category == "Music")
    #expect(try lookup(child, ext: "fcpxml") == nil)
    #expect(try lookup(child, parent: "public.data", mime: "audio/midi")?.category == "Music")
    #expect(try lookup(child, parent: "public.data", mime: ["video/webm", "VIDEO/MP4"])?.category == "Video")
    #expect(try lookup(child, mime: "application/pdf") == nil)
    #expect(try lookup(child, mime: Array(repeating: "text/x-python", count: 8193)) == nil)
    #expect(try lookup(child, ext: Array(repeating: "py", count: 8193)) == nil)
    #expect(try lookup(child, role: "Viewer") == nil)
    #expect(try lookup(["public.data", "public.text"]) == nil)
    #expect(try lookup(["org.example.child", "public.movie"]) == nil)
    #expect(try lookup(child, declared: "public.app-category.finance")?.category == "Finance")
}

@Test func mixedCategoryReviewPersistsManualChoicesInOneMode() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appending(path: "test.sqlite")
    let home = try Store(url: url)
    let work = try Store(url: TrackingMode.professional.location(relativeTo: url), mode: .professional)
    let original = AppInfo("com.apple.Notes", "Notes", category: AppInfo.uncategorized)
    let unknown = AppInfo("test.unknown", "Fiction", category: AppInfo.uncategorized)
    var other = AppInfo("test.jdbc", "Studio 3T", category: AppInfo.otherApps)
    other.automaticCategory = true
    for app in [original, unknown, other] {
        try home.save(app)
        try work.save(app)
    }
    let seconds = [original.id: 30.0, unknown.id: 10.0, other.id: 60.0]
    let review = CategoryReview(mode: .personal, apps: try home.apps(), seconds: seconds)
    #expect(CategorySuggestion.manual(" ") == nil)
    #expect(CategorySuggestion.manual(AppInfo.otherApps) == nil)
    #expect(CategorySuggestion.manual(AppInfo.uncategorized) == nil)
    #expect(CategorySuggestion.standardCategories.isSuperset(of: ["Databases", "Education", "Development"]))
    let choice = try #require(CategorySuggestion.manual(" Research "))
    let auto = try #require(CategorySuggestion.automatic(other, url: nil))
    let changes = [original.id: choice, unknown.id: choice, other.id: auto]
    #expect(review.coverage().count == 0)
    #expect(review.coverage(adding: Set(changes.keys)).timeShare == 1)
    try home.applyCategories(changes, review: review)
    let saved = try Store(url: url).apps()
    #expect(saved.count == 3)
    for app in saved where app.id != other.id {
        #expect(app.category == "Research")
        #expect(app.automaticCategory == false)
        #expect(CategorySuggestion.automatic(app, url: nil) == nil)
    }
    #expect(saved.contains { $0.id == other.id && $0.category == "Databases" && $0.usesAutomaticCategory })
    #expect(Set(try work.apps()) == Set(review.apps))
    #expect(throws: HistoryError.self) { try home.applyCategories(changes, review: review) }
}

@Test func categoriesForCompatibilityToolsAndSystemPanels() {
    for (id, name) in [
        ("steam.exe", "Launcher"), ("wineloader", "SteamWebHelper.EXE"),
        ("com.codeweavers.CrossOver.fiction", "DOTA 2"), ("wine", "eldenring.exe"),
    ] {
        #expect(AppInfo.classify(id, name) == "Games")
    }
    #expect(AppInfo.classify("com.apple.SecurityAgent", "Panel") == "System")
    #expect(AppInfo.classify("wine", "EXCEL.exe") == "Productivity")
    #expect(AppInfo.classify("steam.exe", "Launcher", declared: "public.app-category.education") == "Education")
    #expect(AppInfo.classify("com.codeweavers.CrossOver.fiction", "Unknown") == AppInfo.otherApps)
    #expect(AppInfo.classify("wine", "notsteam.exe") == AppInfo.otherApps)
    #expect(AppInfo.classify("excel.exe", "steam.exe") == AppInfo.otherApps)
}

@Test func bulkCategoryReviewProtectsManualPrivateAndHiddenRows() throws {
    var code = AppInfo("c", "Studio Code", category: AppInfo.uncategorized)
    code.tags = "Escritório, Dev"
    let notes = AppInfo("n", "Notes", category: AppInfo.uncategorized)
    let noMatch = AppInfo("z", "Zero", category: AppInfo.uncategorized)
    var fixed = AppInfo("f", "Fixed", category: AppInfo.uncategorized)
    fixed.automaticCategory = false
    let privacy = AppInfo(Confidential.id, "Private", category: AppInfo.uncategorized)
    let other = AppInfo("a", "A", category: "Music")
    let review = CategoryReview(
        mode: .personal, apps: [code, notes, noMatch, fixed, privacy, other],
        seconds: ["c": 20, "n": 10, "z": 30, "f": 5, "a": 35])
    let inferred = CategorySuggestion(category: "Development", source: .capabilities)
    let declared = CategorySuggestion(category: "Productivity", source: .declaration)
    var selection = CategoryChoices(
        review: review, suggestions: ["c": inferred, "n": declared, "f": inferred, "absent": declared])
    func ids(_ scope: CategoryChoices.Scope, _ text: String = "") -> [String] {
        selection.matching(review, scope: scope, query: text) {
            $0 == "Development" ? "Desenvolvimento" : $0
        }.map(\.id)
    }
    #expect(ids(.all) == ["c", "n", "z"])
    #expect(ids(.review, "escritorio desenvol") == ["c"])
    #expect(ids(.high) == ["n"])
    #expect(ids(.missing) == ["z"])
    #expect(selection.selected == ["c", "n"])
    selection.setSelected(false, ids: Set(ids(.review)))
    #expect(selection.changes == ["n": declared])
    selection.setSelected(true, ids: ["z"])
    #expect(!selection.selected.contains("z"))
    selection.assign("Design", ids: Set(ids(.missing)).union(["a", "f", Confidential.id]))
    #expect(ids(.selected) == ["n", "z"])
    #expect(ids(.manual) == ["z"])
    #expect(ids(.missing).isEmpty)
    #expect(selection.changes["n"] == declared && selection.changes["z"]?.source == .manual)
    #expect(review.coverage(adding: selection.selected).timeShare == 0.75)
    selection.assign("Music", ids: ["c", "z"])
    selection.assign(" ", ids: ["n"])
    #expect(selection.changes["n"] == declared)
    #expect(ids(.manual) == ["c", "z"])
    selection.restoreAutomatic("z")
    selection.restoreAutomatic("c")
    #expect(selection.changes == ["c": inferred, "n": declared])
    selection.setSelected(false, ids: selection.selected)
    #expect(selection.changes.isEmpty)
}
