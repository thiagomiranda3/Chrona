import ChronaCore
import Foundation
import Testing

/// Optional local benchmark. Compare identical queries against one synthetic database.
/// Timing is diagnostic only, with correctness assertions independent of machine speed.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_BENCHMARK"] == "1"))
func comparisonBenchmark() throws {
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
