import Darwin
import Foundation
import GRDB

/// A local destination remains tied to the directory selected by the user.
/// Holding the directory open during delivery prevents accidental redirection.
public struct ReportFolder: Codable, Equatable, Sendable {
    public let path: String
    private let device: dev_t
    private let inode: ino_t

    public init(_ url: URL) throws {
        guard url.isFileURL else { throw HistoryError.invalid }
        let target = url.resolvingSymlinksInPath()
        guard try target.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true else {
            throw HistoryError.invalid
        }
        path = target.path
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw HistoryError.invalid }
        device = info.st_dev
        inode = info.st_ino
    }

    func withDirectory<T>(_ body: (Int32) throws -> T) throws -> T {
        let directory = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw CocoaError(.fileNoSuchFile) }
        defer { close(directory) }
        var info = stat()
        guard fstat(directory, &info) == 0, info.st_dev == device, info.st_ino == inode else {
            throw HistoryError.disabled
        }
        return try body(directory)
    }

    fileprivate func write(_ csv: String, name: String) throws {
        guard !name.contains("/") else { throw HistoryError.invalid }
        try withDirectory { directory in
            let fd = openat(directory, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            do {
                try file.write(contentsOf: Data(csv.utf8))
                try file.close()
            } catch {
                unlinkat(directory, name, 0)
                throw error
            }
        }
    }
}

public struct PeriodicReport: Codable, Equatable, Identifiable, Sendable {
    public enum Frequency: String, Codable, CaseIterable, Sendable {
        case daily, weekly, monthly
        fileprivate var unit: Calendar.Component {
            switch self {
            case .daily: .day
            case .weekly: .weekOfYear
            case .monthly: .month
            }
        }
    }
    public let id: UUID
    public let workspace: String
    public let client: String
    public let projects: [String]
    public let frequency: Frequency
    public let folder: ReportFolder
    public let zone: String
    public let device: UUID
    public private(set) var due: Date
    public private(set) var lastFile: String?
    public private(set) var checked: Date?

    public init(
        workspace: String, client: String, projects: [String], frequency: Frequency, folder: ReportFolder,
        device: UUID, now: Date = .now, timeZone: TimeZone = .current
    ) throws {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        guard client.isWorkLabel, workspace.isEmpty || workspace.isWorkLabel,
            (1...250).contains(projects.count), projects.allSatisfy(\.isWorkLabel),
            Set(projects).count == projects.count,
            let current = calendar.dateInterval(of: frequency.unit, for: now)
        else { throw HistoryError.invalid }
        id = UUID()
        self.workspace = workspace
        self.client = client
        self.projects = projects.sorted()
        self.frequency = frequency
        self.folder = folder
        self.device = device
        self.zone = timeZone.identifier
        self.due = current.end
    }

    private var calendar: Calendar {
        get throws {
            guard let zone = TimeZone(identifier: zone) else { throw HistoryError.invalid }
            var calendar = Calendar(identifier: .iso8601)
            calendar.timeZone = zone
            return calendar
        }
    }

    public func period(at now: Date) throws -> DateInterval {
        let cal = try calendar
        guard let current = cal.dateInterval(of: frequency.unit, for: now),
            let previous = cal.dateInterval(of: frequency.unit, for: current.start.addingTimeInterval(-1))
        else {
            throw HistoryError.invalid
        }
        return previous
    }

    fileprivate func verify(_ db: Database) throws {
        let all = try Store.value(db, "projects", [Project]())
        let eligible = Set(all.filter { ($0.workspace ?? "") == workspace && $0.client == client }.map(\.id))
        guard Set(projects).isSubset(of: eligible) else { throw WorkError.stale }
    }

    public static let header = "date,total_seconds,billable_seconds,nonbillable_seconds"
    fileprivate func csv(_ db: Database, period: DateInterval) throws -> String? {
        try verify(db)
        let entries = try WorkEntry.filter(
            projects.contains(Column("project")) && Column("start") < period.end && Column("end") > period.start
        ).fetchAll(db)
        let sheet = try Timesheet(
            entries: entries, projects: [], book: BusinessBook(), range: period, calendar: calendar)
        guard !sheet.days.isEmpty else { return nil }
        let review = try SheetReview(sheet, title: "Report", zone: calendar.timeZone)
        func seconds(_ ms: Int64) -> String { String(format: "%lld.%03lld", ms / 1000, ms % 1000) }
        let lines = review.days.map { row in
            [row.date, seconds(row.milliseconds), seconds(row.billable), seconds(row.milliseconds - row.billable)]
                .joined(separator: ",")
        }
        return ([Self.header] + lines).joined(separator: "\r\n") + "\r\n"
    }
    fileprivate mutating func deliver(_ db: Database, at now: Date) throws {
        guard now >= due, let interval = try calendar.dateInterval(of: frequency.unit, for: now) else {
            throw HistoryError.disabled
        }
        let period = try period(at: now)
        checked = now
        due = interval.end
        if let csv = try csv(db, period: period) {
            let name = "Chrona-\(id.uuidString)-\(Int(period.start.timeIntervalSince1970)).csv"
            try Store.recordAccess(
                db, client: "periodicReport", operation: "csv", permissions: ["work.daily", "work.billable"],
                now: now)
            try Task.checkCancellation()
            try folder.write(csv, name: name)
            lastFile = name
        } else {
            lastFile = nil
        }
    }
}

extension Store {
    public func periodicReports() throws -> [PeriodicReport] {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try get("periodicReports.v1", [PeriodicReport]())
    }

    public func reportPreview(_ report: PeriodicReport, at now: Date = .now) throws -> String? {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.read { db in try report.csv(db, period: report.period(at: now)) }
    }

    public func configureReport(_ report: PeriodicReport, remove: Bool = false) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            var all = try Self.value(db, "periodicReports.v1", [PeriodicReport]())
            if remove {
                all.removeAll { $0.id == report.id }
            } else {
                try report.verify(db)
                guard all.count < 20,
                    !all.contains(where: {
                        $0.id == report.id
                            || ($0.projects == report.projects && $0.frequency == report.frequency
                                && $0.folder == report.folder)
                    })
                else { throw HistoryError.invalid }
                all.append(report)
            }
            try Self.put(db, "periodicReports.v1", JSONEncoder().encode(all))
        }
    }

    public func deliverReport(
        _ report: PeriodicReport, device: UUID, at now: Date = .now, running: WorkEntry? = nil
    ) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard device == report.device else { throw HistoryError.disabled }
        let period = try report.period(at: now)
        if let running, report.projects.contains(running.project), running.start < period.end {
            throw WorkError.stale
        }
        try db.write { db in
            var all = try Self.value(db, "periodicReports.v1", [PeriodicReport]())
            guard let index = all.firstIndex(of: report) else { throw WorkError.stale }
            try Task.checkCancellation()
            try all[index].deliver(db, at: now)
            try Self.put(db, "periodicReports.v1", JSONEncoder().encode(all))
        }
    }
}
