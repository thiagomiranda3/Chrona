import Foundation
import Testing

@testable import ChronaCore

@Test func gitTimesMergeOverlappingRunsAndUseLocalDays() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let day = try #require(cal.date(from: DateComponents(year: 2025, month: 3, day: 9)))
    func time(_ seconds: Double) -> Date { day.addingTimeInterval(seconds) }
    let runs = [
        DateInterval(start: time(2000), end: time(2400)), DateInterval(start: time(-10), end: time(100)),
        DateInterval(start: time(60), end: time(110)), DateInterval(start: time(82000), end: time(83000)),
    ]
    let data = try GitActivity(
        runs: runs, commits: [-15, -10, 100, 110, 1009, 1010, 2030, 83000].map { time(Double($0)) }, calendar: cal)
    #expect(data.days.map(\.seconds) == [200, 1310, 10])
    #expect(data.during == 3 && data.after == 2 && data.count == 6)
    #expect(data.days.map(\.other) == [0, 1, 0])
    let capped = try GitActivity(runs: runs, commits: Array(repeating: day, count: 5001), calendar: cal)
    #expect(capped.truncated && capped.count == 5000)
    #expect(throws: HistoryError.invalid) { try GitActivity(runs: [], commits: []) }
}

@Test func gitReadsOnlyTheChosenTemporaryRepository() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let child = root.appending(path: "sub")
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    func git(_ arguments: [String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        task.arguments = ["-C", root.path, "-c", "core.hooksPath=/dev/null"] + arguments
        task.environment = [
            "PATH": "/usr/bin:/bin", "HOME": root.path, "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_AUTHOR_DATE": "@1700000000 +0000",
            "GIT_COMMITTER_DATE": "@1700000000 +0000", "GIT_AUTHOR_NAME": "Fixture",
            "GIT_COMMITTER_NAME": "Fixture", "GIT_AUTHOR_EMAIL": "test@example.invalid",
            "GIT_COMMITTER_EMAIL": "test@example.invalid",
        ]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        try #require(task.terminationStatus == 0)
    }
    try git(["init", "--quiet"])
    try git(["commit", "--allow-empty", "-m", "Fixture"])
    let runs = [DateInterval(start: Date(timeIntervalSince1970: 1_699_999_900), duration: 200)]
    let result = try GitActivity(root: root.path, runs: runs)
    #expect(result.during == 1 && result.count == 1)
    #expect(throws: (any Error).self) { try GitActivity(root: child.path, runs: runs) }
}
