import Foundation

/// A local timestamp comparison. It never infers commit authorship.
public struct GitActivity: Sendable {
    public struct Day: Identifiable, Sendable {
        public let id: Date
        public fileprivate(set) var seconds = 0.0
        public fileprivate(set) var during = 0
        public fileprivate(set) var after = 0
        public fileprivate(set) var other = 0
        public var total: Int { during + after + other }
    }

    public let days: [Day]
    public let truncated: Bool
    public let during: Int
    public let after: Int
    public let count: Int

    public init(runs: [DateInterval], commits: [Date], calendar cal: Calendar = .current) throws {
        var spans = [DateInterval]()
        for run in runs.sorted(by: { $0.start < $1.start }) where run.duration > 0 {
            if let last = spans.last, last.end >= run.start {
                spans[spans.count - 1] = DateInterval(start: last.start, end: max(last.end, run.end))
            } else {
                spans.append(run)
            }
        }
        guard let first = spans.first, let last = spans.last else { throw HistoryError.invalid }
        var values = [Date: Day]()
        var window: DateInterval?
        for (n, span) in spans.enumerated() {
            if n.isMultiple(of: 256) { try Task.checkCancellation() }
            var cursor = span.start
            while cursor < span.end {
                if cursor >= (window?.end ?? .distantPast) { window = cal.dateInterval(of: .day, for: cursor) }
                guard let day = window, day.end > cursor else { throw HistoryError.invalid }
                let end = min(span.end, day.end)
                values[day.start, default: Day(id: day.start)].seconds += end.timeIntervalSince(cursor)
                cursor = end
            }
        }
        let stamps = commits.prefix(5000).filter { $0 >= first.start && $0 < last.end }.sorted()
        var i = 0
        for time in stamps {
            while i < spans.count && spans[i].end <= time { i += 1 }
            let day = cal.startOfDay(for: time)
            if i < spans.count && spans[i].start <= time {
                values[day, default: Day(id: day)].during += 1
            } else if i > 0 && time.timeIntervalSince(spans[i - 1].end) < 900 {
                values[day, default: Day(id: day)].after += 1
            } else {
                values[day, default: Day(id: day)].other += 1
            }
        }
        try Task.checkCancellation()
        days = values.values.sorted { $0.id > $1.id }
        truncated = commits.count > 5000
        count = stamps.count
        during = days.reduce(0) { $0 + $1.during }
        after = days.reduce(0) { $0 + $1.after }
    }

    public init(root: String, runs: [DateInterval], calendar: Calendar = .current) throws {
        guard let first = runs.map(\.start).min(), let last = runs.map(\.end).max(), first < last
        else { throw HistoryError.invalid }
        let times = try Self.commits(root, since: first, until: last)
        try self.init(runs: runs, commits: times, calendar: calendar)
    }

    static func commits(_ path: String, since: Date, until: Date) throws -> [Date] {
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let marker = try root.appending(path: ".git").resourceValues(forKeys: [
            .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
        ])
        guard marker.isSymbolicLink == false, marker.isDirectory == true || marker.isRegularFile == true else {
            throw CocoaError(.fileReadUnknown)
        }
        try Task.checkCancellation()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        task.arguments = [
            "--no-pager", "--no-optional-locks", "-c", "core.fsmonitor=false", "-C", path, "log",
            "--no-show-signature", "--format=%ct", "--since=@\(Int(since.timeIntervalSince1970))",
            "--until=@\(Int(until.timeIntervalSince1970))", "--max-count=5001", "HEAD", "--",
        ]
        task.environment = [
            "PATH": "/usr/bin:/bin", "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1",
            "GIT_ALLOW_PROTOCOL": "",
            "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
        ]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        try Task.checkCancellation()
        guard task.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap {
            Double($0).map { Date(timeIntervalSince1970: $0) }
        }
    }
}
