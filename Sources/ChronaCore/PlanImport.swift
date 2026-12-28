import CryptoKit
import Foundation
import GRDB

public struct PlanImport: Sendable {
    public enum Source: String, CaseIterable, Sendable, Codable {
        case notion, todoist, projects, asana, github, tasks
    }
    public enum Issue: Error { case malformed, large, stale, duplicate }
    public static let limit = 2 * 1024 * 1024

    public struct Item: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let due: Date?
        public let minutes: Int?
    }

    public let source: Source
    public let items: [Item]
    public let skipped: Int
    public let more: Bool

    struct GitHubIssue: Decodable {
        struct PullRequest: Decodable {}
        let id: Int64
        let number: Int
        let title: String
        let state: String
        let pull_request: PullRequest?
    }

    // GitHub returns an array including pull requests. Keep only open issue titles and a stable digest.
    init(issues: [GitHubIssue], more: Bool) throws {
        guard issues.count <= 500 else { throw Issue.large }
        var results = [Item]()
        var seen = Set<String>()
        for row in issues where row.state == "open" && row.pull_request == nil {
            let title = row.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard row.id > 0, row.number > 0, title.isWorkLabel,
                title.rangeOfCharacter(from: .controlCharacters) == nil
            else { continue }
            let label = "#\(row.number) " + title
            guard label.isWorkLabel else { continue }
            let digest = Self.key(.github, String(row.id))
            guard seen.insert(digest).inserted else { throw Issue.duplicate }
            results.append(Item(id: digest, title: label, due: nil, minutes: nil))
        }
        source = .github
        self.more = more
        items = results
        skipped = issues.count - results.count
    }

    private static func key(_ source: Source, _ identifier: String) -> String {
        Data(SHA256.hash(data: Data((source.rawValue + "/" + identifier).utf8))).base64EncodedString()
    }

    private struct Page: Decodable {
        let results: [Record]
        let next_cursor: String?
        let has_more: Bool?
    }

    struct AsanaCursor: Decodable { let offset: String }
    private struct AsanaPage: Decodable {
        let data: [Record]
        let next_page: AsanaCursor?
    }

    private struct Record: Decodable {
        struct Property: Decodable {
            struct Span: Decodable { let plain_text: String }
            struct Day: Decodable { let start: String? }
            let type: String?
            let title: [Span]?
            let date: Day?
        }
        struct Due: Decodable { let date: String? }
        struct Duration: Decodable {
            let amount: Int?
            let unit: String?
        }
        let id: String?
        let gid: String?
        let resource_type: String?
        let completed: Bool?
        let due_on: String?
        let due_at: String?
        let object: String?
        let name: String?
        let content: String?
        let title: String?
        let checked: Bool?
        let is_deleted: Bool?
        let is_archived: Bool?
        let archived: Bool?
        let in_trash: Bool?
        let properties: [String: Property]?
        let due: Due?
        let duration: Duration?
        let minutes: Int?
        let day: String?
    }

    private static func localDate(_ raw: String, calendar: Calendar) throws -> Date {
        let key = String(raw.prefix(10))
        let parts = key.split(separator: "-").compactMap { Int($0) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        guard parts.count == 3, (1970...9999).contains(parts[0]),
            raw.count == 10 || raw.dropFirst(10).first == "T",
            let date = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
            StaffMember.dayKey(date, calendar: cal) == key
        else { throw Issue.malformed }
        return date
    }

    public init(data: Data, source: Source, calendar: Calendar = .current) throws {
        try self.init(pages: [data], source: source, calendar: calendar)
    }

    init(pages: [Data], source: Source, calendar: Calendar = .current) throws {
        guard (1...5).contains(pages.count) else { throw Issue.large }
        if source == .github {
            let issues = try pages.flatMap { data in
                guard data.count <= Self.limit else { throw Issue.large }
                return try JSONDecoder().decode([GitHubIssue].self, from: data)
            }
            self = try Self(issues: issues, more: false)
            return
        }
        var records = [Record]()
        var hasMore = false
        for data in pages {
            guard data.count <= Self.limit else { throw Issue.large }
            let entries: [Record]
            if source == .asana {
                let page = try JSONDecoder().decode(AsanaPage.self, from: data)
                entries = page.data
                hasMore = page.next_page != nil
            } else {
                let page = try JSONDecoder().decode(Page.self, from: data)
                entries = page.results
                hasMore = page.has_more == true || page.next_cursor?.isEmpty == false
            }
            guard records.count + entries.count <= 500 else { throw Issue.large }
            records += entries
        }
        self.source = source
        more = hasMore
        var rows = [Item]()
        var keys = Set<String>()
        for record in records {
            guard let identifier = source == .asana ? record.gid : record.id else { throw Issue.malformed }
            guard record.is_deleted != true, record.is_archived != true, record.archived != true,
                record.in_trash != true, record.checked != true, !identifier.hasPrefix("tmp-")
            else { continue }
            var day: String?
            var minutes: Int?
            let name: String?
            switch source {
            case .github: throw Issue.malformed
            case .notion:
                if record.object != "page" { continue }
                guard let properties = record.properties,
                    properties.values.filter({ $0.type == "title" }).count == 1,
                    let spans = properties.values.first(where: { $0.type == "title" })?.title
                else { continue }
                name = spans.map(\.plain_text).joined()
                let dates = properties.values.filter { $0.type == "date" }
                if dates.count == 1 { day = dates.first?.date?.start }
            case .asana:
                guard record.completed == false, record.resource_type == nil || record.resource_type == "task"
                else { continue }
                name = record.name
                day = record.due_on
                if day == nil, let raw = record.due_at {
                    guard
                        let time =
                            (try? Date(raw, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
                            ?? (try? Date(raw, strategy: .iso8601))
                    else { throw Issue.malformed }
                    day = StaffMember.dayKey(time, calendar: calendar)
                }
            case .todoist:
                name = record.content
                day = record.due?.date
                if record.duration?.unit == "minute" { minutes = record.duration?.amount }
            case .projects:
                name = record.name
            case .tasks:
                name = record.title
                minutes = record.minutes
                day = record.day
            }
            guard let title = name?.trimmingCharacters(in: .whitespacesAndNewlines), title.isWorkLabel,
                title.rangeOfCharacter(from: .controlCharacters) == nil, identifier.isWorkLabel,
                minutes.map({ (1...600000).contains($0) }) ?? true
            else { continue }
            let key = Self.key(source, identifier)
            guard keys.insert(key).inserted else { throw Issue.duplicate }
            let date = try day.map { try Self.localDate($0, calendar: calendar) }
            rows.append(Item(id: key, title: title, due: date, minutes: minutes))
        }
        items = rows
        skipped = records.count - items.count
    }

    public func available(book: BusinessBook, projects: [Project]) -> [Item] {
        if source == .projects {
            var existing = Set(projects.map { $0.id.lowercased() })
            return items.filter { existing.insert($0.title.lowercased()).inserted }
        }
        let existing = Set(book.plans.compactMap(\.sourceKey))
        return items.filter { !existing.contains($0.id) }
    }

    public static func read(_ url: URL, source: Source) throws -> Self {
        try Self(data: readJSON(url), source: source)
    }

    static func readJSON(_ url: URL) throws -> Data {
        guard url.isFileURL else { throw Issue.malformed }
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Issue.malformed }
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? input.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw Issue.malformed }
        guard info.st_size <= limit else { throw Issue.large }
        guard let bytes = try input.read(upToCount: limit + 1), bytes.count == info.st_size else {
            throw Issue.malformed
        }
        return bytes
    }
}

extension Store {
    /// Revalidate the exact selection against the current book and append in a single transaction.
    public func importPlans(
        _ batch: PlanImport, selection: Set<String>, project: String, due: Date, minutes: Int,
        expectedProjects: [Project]
    ) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard !selection.isEmpty, (1...600000).contains(minutes), due.timeIntervalSince1970.isFinite else {
            throw PlanImport.Issue.malformed
        }
        try db.write { db in
            _ = try Self.appendPlans(
                batch, selection: selection, project: project, due: due, minutes: minutes,
                expectedProjects: expectedProjects, db: db)
        }
    }

    static func appendPlans(
        _ batch: PlanImport, selection: Set<String>, project: String, due: Date,
        minutes: Int, expectedProjects: [Project]?, db: Database
    ) throws -> Int {
        var book: BusinessBook = try Self.value(db, "business", BusinessBook())
        var projects: [Project] = try Self.value(db, "projects", [])
        guard expectedProjects == nil || projects == expectedProjects,
            project.isEmpty || projects.contains(where: { $0.id == project })
        else { throw PlanImport.Issue.stale }
        let chosen = batch.available(book: book, projects: projects).filter { selection.contains($0.id) }
        guard expectedProjects == nil || chosen.count == selection.count else { throw PlanImport.Issue.stale }
        if chosen.isEmpty { return 0 }
        if batch.source == .projects {
            projects += chosen.map { Project($0.title, client: "", rate: 0) }
            try Self.put(db, "projects", JSONEncoder().encode(projects))
        } else {
            for item in chosen {
                var plan = WorkPlan(
                    item.title, project: project, due: item.due ?? due, minutes: item.minutes ?? minutes)
                plan.sourceKey = item.id
                book.plans.append(plan)
            }
            guard book.valid else { throw PlanImport.Issue.malformed }
            try Self.put(db, "business", JSONEncoder().encode(book))
        }
        return chosen.count
    }
}
