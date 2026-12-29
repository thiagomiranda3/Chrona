import ChronaCore
import Foundation
import Testing

/// Optional local benchmark. Compare identical queries against one synthetic database.
/// Timing is diagnostic only, with correctness assertions independent of machine speed.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_BENCHMARK"] == "1"))
func comparisonBenchmark() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "synthetic.sqlite"))
    let apps = (0..<20).map { AppInfo("demo.\($0)", "Demo \($0)", category: "Group \($0 % 5)") }
    let days = ProcessInfo.processInfo.environment["CHRONA_MILLION"] == "1" ? 2000 : 365
    let start = Date(timeIntervalSince1970: 1_735_603_200 - Double(days * 86400))
    let perDay = 500
    func populate() throws {
        var rows = [Session]()
        rows.reserveCapacity(days * perDay)
        for day in 0..<days {
            for n in 0..<perDay {
                let a = start.addingTimeInterval(Double(day * 86400 + n * 60))
                rows.append(Session(apps[n % apps.count].id, a, a.addingTimeInterval(60)))
            }
        }
        try store.restore(Archive(apps: apps, sessions: rows))
    }
    try populate()
    let end = start.addingTimeInterval(Double(days * 86400))
    let clock = ContinuousClock()
    for (count, end) in [(1, end), (1, start.addingTimeInterval(86400)), (30, end), (days, end)] {
        let range = DateInterval(start: end.addingTimeInterval(Double(-count * 86400)), end: end)
        let reference = { try Report.comparison(store.history(range), in: range) }
        let aggregate = { try store.comparison(in: range) }
        let expected = try reference()
        let actual = try aggregate()
        #expect(actual.total == Double(count * perDay * 60))
        #expect(actual.total == expected.total)
        #expect(actual.categories == expected.categories)
        let chart = HistoryQuestion(range: range, subject: .total)
        let duration = try clock.measure {
            let series = try HistorySeries(store: store, question: chart, now: end)
            #expect(series.bins.reduce(0) { $0 + $1.total } == actual.total)
        }
        print("Answer chart sessions=\(count * perDay) elapsed=\(duration)")
        if count == days || count == 30 {
            let phase = JournalEntry(.phase, start: range.start, end: range.end, text: "Sample")
            let streaming = try clock.measure {
                let summary = try PhaseSummary(store: store, phase: phase, focus: 25, now: end)
                #expect(summary.total == actual.total && summary.categories == actual.categories)
                #expect(summary.applications == actual.apps && summary.switches == count * (perDay - 1))
            }
            print("Phase stream sessions=\(count * perDay) elapsed=\(streaming)")
            if count == 30 {
                let full = try clock.measure {
                    let report = Report(try store.dashboard(range), in: range)
                    #expect(report.apps == actual.apps && report.switches == count * (perDay - 1))
                }
                print("Phase dashboard sessions=\(count * perDay) elapsed=\(full)")
                let input = try store.dashboard(range)
                let checked = try clock.measure {
                    let report = try Report(input, in: range, checking: Task.checkCancellation)
                    let bins = try TimeBin.journey(report, interval: range, checking: Task.checkCancellation)
                    #expect(bins.count == count)
                    #expect(bins.reduce(0) { $0 + $1.total } == report.total)
                    #expect(report.apps == actual.apps)
                }
                print("Dashboard + journey (loaded) sessions=\(count * perDay) elapsed=\(checked)")
            }
        }
        if count == days {
            let then = clock.now
            let snapshot = try await store.memorySnapshot(focusMinutes: 25, now: end)
            let loadTime = then.duration(to: clock.now)
            #expect(snapshot.book.appSeconds.values.reduce(0, +) == Double(days * perDay * 60))
            let recalc = clock.now
            for hours in 1...23 {
                _ = try await snapshot.balance(days: 90, hours: hours, minutes: 30, now: end)
            }
            print("Memories sessions=\(count * perDay) load=\(loadTime) 23 changes=\(recalc.duration(to: clock.now))")
            let month = DateInterval(start: end.addingTimeInterval(-30 * 86400), end: end)
            let selection = Report(try store.dashboard(month), in: month)
            let started = clock.now
            let study = try await store.usageStudy(report: selection, now: end)
            let prepared = started.duration(to: clock.now)
            let switchStart = clock.now
            var total = 0.0
            for app in apps {
                let scenario = try await study.scenario(target: .app(app.id))
                total += scenario.lifetime
                #expect(scenario.savings(days: 30, reduction: 0.25, minutes: 60).capped == 0)
            }
            #expect(total == Double(days * perDay * 60))
            print("Simulations sessions=\(count * perDay) load=\(prepared) 20 changes=\(switchStart.duration(to: clock.now))")
            let id = apps[0].id
            var before = [Duration]()
            var after = [Duration]()
            for _ in 0..<3 {
                var all = [Session]()
                var subset = [Session]()
                before.append(
                    try clock.measure { all = try store.history(range).sessions.filter { $0.app == id } })
                after.append(try clock.measure { subset = try store.dashboard(range, filter: .app(id)).sessions })
                #expect(all == subset)
            }
            print("Filtered dashboard median before=\(before.sorted()[1]) after=\(after.sorted()[1])")
        }
        var baseline = [Duration]()
        var optimized = [Duration]()
        for _ in 0..<5 {
            baseline.append(try clock.measure { _ = try reference() })
            optimized.append(try clock.measure { _ = try aggregate() })
        }
        print(
            "start=\(range.start) sessions=\(count * perDay) median reference=\(baseline.sorted()[2]) aggregate=\(optimized.sorted()[2])"
        )
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_BENCHMARK"] == "1"))
func menuBenchmark() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "menu.sqlite"))
    let apps = (0..<30).map { AppInfo("demo.\($0)", "Demo \($0)", category: "Group \($0 % 5)") }
    let info = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
    let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_730_000_000))
    var sessions = [Session]()
    for n in 0..<5000 {
        let a = start.addingTimeInterval(Double(n * 12))
        sessions.append(Session(apps[n % apps.count].id, a, a.addingTimeInterval(12)))
    }
    try store.restore(Archive(apps: apps, sessions: sessions))
    let range = DateInterval(start: start, duration: 60000)
    let clock = ContinuousClock()
    var reference = [Duration]()
    var compact = [Duration]()
    var plotted = [Duration]()
    var plain = [Duration]()
    for _ in 0..<9 {
        var full = Report(Archive(apps: [], sessions: []))
        var small = MenuSnapshot()
        reference.append(try clock.measure { full = Report(try store.history(range), in: range) })
        compact.append(
            try clock.measure {
                small = try store.menu(at: range.end, current: nil, apps: info, focus: 25, idle: 3, chart: false)
            })
        #expect(
            small.total == full.total && small.focusSeconds == full.focusSeconds && small.hourly == full.hourly)
        plain.append(
            try clock.measure {
                small = try store.menu(
                    at: range.end, current: nil, apps: info, focus: 25, idle: 3, chart: false, includeHourly: false)
            })
        #expect(small.total == full.total && small.hourly.isEmpty && small.bins.isEmpty)
        plotted.append(
            try clock.measure {
                small = try store.menu(at: range.end, current: nil, apps: info, focus: 25, idle: 3, chart: true)
            })
        #expect(small.bins.map(\.values) == TimeBin.series(full, interval: nil, isDay: true).map(\.values))
    }
    print(
        "5000 sessions, median full=\(reference.sorted()[4]) compact=\(compact.sorted()[4]) chart=\(plotted.sorted()[4]) plain=\(plain.sorted()[4])"
    )
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_BENCHMARK"] == "1"))
func suggestionsBenchmark() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let apps = (0..<10).map { AppInfo("test.\($0)", "Sample \($0)", category: "Design") }
    let projects = (0..<50).map { Project("Work \($0)", client: "Studio", rate: 1) }
    let start = Date(timeIntervalSince1970: 1_735_689_600)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let range = DateInterval(start: start, duration: 7 * 86400)
    let count = 14_000
    let sessions = (0..<count).map { i in
        let from = start.addingTimeInterval(Double(i * 40))
        return Session(apps[i % apps.count].id, from, from.addingTimeInterval(40),
                       project: projects[i % projects.count].id, domain: "sample.invalid")
    }
    try store.restore(Archive(apps: apps, sessions: sessions, projects: projects, mode: .professional))
    let clock = ContinuousClock()
    var elapsed = [Duration]()
    for _ in 0..<6 {
        let begin = clock.now
        let sheet = try store.suggestions(in: range, calendar: calendar)
        elapsed.append(begin.duration(to: clock.now))
        #expect(sheet.rows.count == count)
        #expect(sheet.rows.reduce(0.0) { $0 + $1.seconds } == Double(count * 40))
    }
    print("Suggestions, \(count) visits, median of five warm reads: \(elapsed.dropFirst().sorted()[2])")
}
