import Foundation
import Testing

@testable import ChronaCore

@Test func reviewLongDistractionsRespectsPrivacyPartialSecondsAndVisitBoundaries() async throws {
    let start = Date(timeIntervalSince1970: 1_730_000_000)
    func row(_ app: String, _ a: Double, _ b: Double) -> Session {
        Session(app, start.addingTimeInterval(a), start.addingTimeInterval(b))
    }
    var game = AppInfo("a", "Game")
    var news = AppInfo("b", "News")
    game.rating = "Distracting"
    news.rating = "Distracting"
    var ignored = AppInfo("hidden", "Hidden")
    ignored.ignored = true
    ignored.rating = "Distracting"
    let apps = [AppInfo("work", "Work"), game, news, ignored, AppInfo(Confidential.id, "Private")]
    let lookup = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
    let sessions = [
        row("work", 0, 1), row("a", 1, 301), row("b", 301, 601), row("work", 601, 602),
        row("a", 602, 1201.5), row("b", 1202, 1202.1), row(Confidential.id, 1202.1, 1202.3),
        row("a", 1202.3, 1803.3), row("hidden", 1803.3, 1803.5), row("b", 1803.5, 2405.5),
        row("work", 2410, 2420),
    ]
    let result = try await Behavior.analyze(Report(Archive(apps: apps, sessions: sessions)), apps: lookup)
    #expect(result.detours == 3 && result.detourSeconds == 1803)
    #expect(result.longestDetours.map(\.seconds) == [602, 601, 600])
    let normal = try #require(result.longestDetours.last)
    #expect(normal.before == "work" && normal.after == "work" && normal.apps == ["a": 300, "b": 300])
    for event in result.longestDetours.prefix(2) {
        #expect(event.before == nil && event.after == nil)
    }
    #expect(result.returns.allSatisfy { $0.id != Confidential.id && $0.id != ignored.id })
}

@Test func longestDistractionListIsBoundedAndCancellable() async throws {
    let start = Date(timeIntervalSince1970: 1_730_000_000)
    var app = AppInfo("app", "App")
    app.rating = "Distracting"
    let lookup = [app.id: app]
    var report = Report(Archive(apps: [app], sessions: []))
    for i in 0..<2048 {
        let time = start.addingTimeInterval(Double(i) * 3600)
        report.sessions.append(Session(app.id, time, time.addingTimeInterval(650)))
    }
    let value = try await Behavior.analyze(report, apps: lookup)
    #expect(value.detours == 2048 && value.longestDetours.count == 20)
    #expect(value.longestDetours.first?.start == report.sessions.last?.start)
    var checks = 0
    #expect(throws: CancellationError.self) {
        try Behavior(report, apps: lookup) {
            checks += 1
            if checks == 4 { throw CancellationError() }
        }
    }
    let snapshot = report
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await Behavior.analyze(snapshot, apps: lookup)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}
