import Foundation
import Testing

@testable import ChronaCore

private func reference(_ trial: Experiment, _ report: Report, until: Date, cal: Calendar) throws -> (Int, Int) {
    var pass = 0
    var count = 0
    for day in report.daily.keys {
        let end = try #require(cal.date(byAdding: .day, value: 1, to: day))
        let edge = trial.hour == 24 ? end : cal.date(bySettingHour: trial.hour, minute: 0, second: 0, of: day)
        guard let edge, edge <= until else { continue }
        let window = DateInterval(start: day, end: edge)
        let seconds = report.sessions.lazy.filter { $0.app == trial.app }.compactMap {
            $0.clipped(to: window)?.seconds
        }.reduce(0, +)
        count += 1
        if seconds <= Double(trial.limit) * 60 { pass += 1 }
    }
    return (pass, count)
}

@Test func experimentScoresMatchDayClippingAcrossClockChanges() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let apps = [AppInfo("a", "Design"), AppInfo("b", "Notes")]
    for month in [3, 11] {
        let day = try #require(cal.date(from: DateComponents(year: 2025, month: month, day: month == 3 ? 8 : 1)))
        let end = day.addingTimeInterval(259200)
        let rows = [
            Session("b", day, day.addingTimeInterval(600)),
            Session("a", day.addingTimeInterval(86000), day.addingTimeInterval(89000)),
            Session("a", day.addingTimeInterval(91000), day.addingTimeInterval(199000)),
            Session("b", day.addingTimeInterval(223000), end),
        ]
        let report = Report(Archive(apps: apps, sessions: rows), calendar: cal)
        for hour in [1, 2, 3, 12, 24] {
            for limit in [0, 15, 60, 1500] {
                let trial = Experiment("Trial", app: "a", start: day, days: 4, hour: hour, limit: limit)
                let target = try reference(trial, report, until: end, cal: cal)
                let result = trial.adherence(report, through: end, calendar: cal)
                #expect(target.0 == result.0 && target.1 == result.1)
            }
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_BENCHMARK"] == "1"))
func experimentBenchmark() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let day = cal.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
    let trial = Experiment("Study", app: "demo", start: day, days: 180, hour: 12, limit: 15)
    let end = day.addingTimeInterval(180 * 86400)
    var report = Report(Archive(apps: [], sessions: []))
    for n in 0..<180 {
        let start = day.addingTimeInterval(Double(n * 86400))
        report.daily[start] = 30_000
        for i in 0..<500 {
            let stamp = start.addingTimeInterval(Double(i * 60))
            report.sessions.append(Session(i % 10 == 0 ? "demo" : "other", stamp, stamp.addingTimeInterval(60)))
        }
    }
    let clock = ContinuousClock()
    var old = (0, 0)
    var new = (0, 0)
    let slow = try clock.measure { old = try reference(trial, report, until: end, cal: cal) }
    let fast = clock.measure { new = trial.adherence(report, through: end, calendar: cal) }
    #expect(old.0 == new.0 && old.1 == new.1 && new.1 == 180)
    print("Experiment 90k reference \(slow) indexed \(fast)")
}

@Test func experimentComparisonStaysPersonalAndStopsWhenCancelled() async throws {
    let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let db = try Store(url: temp.appending(path: "home.sqlite"))
    let work = try Store(url: temp.appending(path: "professional.sqlite"), mode: .professional)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let day = cal.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
    let end = day.addingTimeInterval(86400)
    let trial = Experiment("Study", app: "a", start: day, days: 1, hour: 12, limit: 10)
    var app = AppInfo("a", "Design")
    app.rating = "Productive"
    let rows = [
        Session("a", day.addingTimeInterval(-120), day.addingTimeInterval(120)),
        Session("a", day.addingTimeInterval(120), day.addingTimeInterval(1800)),
    ]
    try db.restore(Archive(apps: [app], sessions: rows))
    let value = try #require(
        try ExperimentComparison(store: db, experiment: trial, focus: 25, now: end, calendar: cal))
    #expect(value.before.productive == 120 && value.before.focus == 0)
    #expect(value.current.focus == 1800 && value.current.productive == 1800)
    #expect(value.current.days == 1 && value.score.1 == 1 && value.score.0 == 0)
    #expect(throws: ModeError.wrongHistory) {
        try ExperimentComparison(store: work, experiment: trial, focus: 25, now: end, calendar: cal)
    }
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try ExperimentComparison(store: db, experiment: trial, focus: 25, now: end)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}
