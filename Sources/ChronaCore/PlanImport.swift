import CryptoKit
import Foundation
import GRDB

public struct PlanImport: Sendable, Equatable {
    public enum Source: String, CaseIterable, Sendable, Codable {
        case notion, todoist, projects, asana, clickup, github, gitlab, jira, linear, linearProjects, tasks

        public var supportsPublicIssues: Bool { self == .github || self == .gitlab }
        public var importsProjects: Bool { self == .projects || self == .linearProjects }
        public var isLinear: Bool { self == .linear || self == .linearProjects }
    }
    public enum Issue: Error { case malformed, large, stale, duplicate }
    public static let limit = 2 * 1024 * 1024

    public struct Item: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let due: Date?
        public let minutes: Int?
        public internal(set) var sourceProject: String? = nil
    }

    /// Search the review copy only. Never send a query to the source or search private notes.
    public struct ReviewFilter {
        private let terms: [String]
        public var active: Bool { !terms.isEmpty }

        public init(_ query: String) {
            terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        }

        public func hidden(_ selected: Set<String>, among items: [Item]) -> Int {
            active ? selected.subtracting(items.map(\.id)).count : 0
        }

        public func hidden(_ fields: Set<PlanUpdates.Key>, among rows: [PlanUpdates.Row]) -> Int {
            active ? fields.subtracting(rows.flatMap(\.changes)).count : 0
        }

        private func matches(_ text: String) -> Bool {
            terms.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }

        public func visible(_ items: [Item]) -> [Item] {
            guard active else { return items }
            return items.filter { matches($0.title + " " + ($0.sourceProject ?? "")) }
        }

        public func visible(_ rows: [PlanUpdates.Row]) -> [PlanUpdates.Row] {
            guard active else { return rows }
            return rows.filter { matches([$0.before.title, $0.after.title, $0.before.project].joined(separator: " ")) }
        }
    }

    public let source: Source
    public let items: [Item]
    public let skipped: Int
    public let more: Bool

    struct GitLabIssue: Decodable {
        struct Stats: Decodable { let time_estimate: Int? }
        let id: Int64
        let iid: Int64
        let project_id: Int64
        let title: String
        let state: String
        let confidential: Bool
        let issue_type: String
        let due_date: String?
        let time_stats: Stats?
    }

    init(gitLab issues: [GitLabIssue], more: Bool, calendar: Calendar = .current) throws {
        guard issues.count <= 500 else { throw Issue.large }
        var rows = [Item]()
        var seen = Set<String>()
        for issue in issues where issue.state == "opened" && !issue.confidential && issue.issue_type == "issue" {
            let title = issue.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = "#\(issue.iid) " + title
            guard issue.id > 0, issue.iid > 0, issue.project_id > 0, !title.isEmpty, label.isWorkLabel,
                label.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
            let key = Self.key(.gitlab, String(issue.id))
            guard seen.insert(key).inserted else { throw Issue.duplicate }
            let date = try issue.due_date.map { try Self.localDate($0, calendar: calendar) }
            let seconds = issue.time_stats?.time_estimate ?? 0
            let minutes = (1...36_000_000).contains(seconds) ? (seconds + 59) / 60 : nil
            rows.append(Item(id: key, title: label, due: date, minutes: minutes))
        }
        source = .gitlab
        self.more = more
        items = rows
        skipped = issues.count - rows.count
    }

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

    static func key(_ source: Source, _ identifier: String) -> String {
        Data(SHA256.hash(data: Data((source.rawValue + "/" + identifier).utf8))).base64EncodedString()
    }

    struct ClickUpPage: Decodable {
        struct TaskRow: Decodable {
            struct Status: Decodable { let type: String }
            struct ListInfo: Decodable { let name: String? }
            let id: String
            let name: String
            let status: Status
            let archived: Bool?
            let date_closed: String?
            let date_done: String?
            let parent: String?
            let due_date: String?
            let list: ListInfo?
            let time_estimate: Int64?
        }
        let tasks: [TaskRow]
        let last_page: Bool?
        var more: Bool { last_page.map { !$0 } ?? (tasks.count == 100) }
    }

    private init(clickUp pages: [Data], calendar: Calendar) throws {
        var seen = Set<String>()
        var rows = [Item]()
        var more = false
        var count = 0
        for data in pages {
            guard data.count <= Self.limit else { throw Issue.large }
            let page = try JSONDecoder().decode(ClickUpPage.self, from: data)
            more = page.more
            count += page.tasks.count
            guard count <= 500 else { throw Issue.large }
            for task in page.tasks {
                guard task.archived != true, task.parent == nil, task.date_closed == nil, task.date_done == nil,
                    ["open", "custom"].contains(task.status.type),
                    let title = Self.validName(task.name), task.id.isWorkLabel
                else { continue }
                let digest = Self.key(.clickup, task.id)
                guard seen.insert(digest).inserted else { throw Issue.duplicate }
                var date: Date?
                if let raw = task.due_date {
                    guard let ms = Int64(raw), (0..<253_402_300_800_000).contains(ms) else {
                        throw Issue.malformed
                    }
                    date = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(ms) / 1000))
                }
                var minutes: Int?
                if let ms = task.time_estimate, ms > 0 {
                    guard ms <= 600000 * 60000 else { throw Issue.malformed }
                    minutes = Int((ms + 59999) / 60000)
                }
                var item = Item(id: digest, title: title, due: date, minutes: minutes)
                item.sourceProject = Self.validName(task.list?.name)
                rows.append(item)
            }
        }
        self.more = more
        source = .clickup
        items = rows
        skipped = count - rows.count
    }

    struct LinearPage: Decodable {
        struct Problem: Decodable {}
        struct Result: Decodable {
            struct Viewer: Decodable { let assignedIssues: Connection }
            let viewer: Viewer?
            let projects: Connection?
        }
        struct Connection: Decodable {
            struct PageInfo: Decodable {
                let hasNextPage: Bool
                let endCursor: String?
            }
            struct Node: Decodable {
                struct State: Decodable { let type: String }
                struct Parent: Decodable { let name: String }
                let project: Parent?
                let id: String
                let name: String?
                let title: String?
                let identifier: String?
                let dueDate: String?
                let archivedAt: String?
                let status: State?
                let state: State?
            }
            let nodes: [Node]
            let pageInfo: PageInfo
            var next: String? { pageInfo.hasNextPage ? pageInfo.endCursor : nil }
        }
        let errors: [Problem]?
        let data: Result?

        func connection(_ source: Source) throws -> Connection {
            guard errors?.isEmpty != false, let result = data,
                let page = source.importsProjects ? result.projects : result.viewer?.assignedIssues,
                !page.pageInfo.hasNextPage || page.next?.isEmpty == false
            else { throw Issue.malformed }
            return page
        }
    }

    private init(linear pages: [Data], source: Source, calendar: Calendar) throws {
        var seen = Set<String>()
        var rows = [Item]()
        var count = 0
        var more = false
        for data in pages {
            guard data.count <= Self.limit else { throw Issue.large }
            let page = try JSONDecoder().decode(LinearPage.self, from: data).connection(source)
            more = page.next != nil
            count += page.nodes.count
            guard count <= 500 else { throw Issue.large }
            for node in page.nodes where node.archivedAt == nil {
                guard let uuid = UUID(uuidString: node.id) else { throw Issue.malformed }
                let label: String
                var due: Date?
                if source.importsProjects {
                    guard let type = node.status?.type, let name = node.name else { throw Issue.malformed }
                    guard ["backlog", "planned", "started", "paused"].contains(type) else { continue }
                    label = name
                } else {
                    guard let type = node.state?.type, let code = node.identifier, let title = node.title,
                        code.isWorkLabel, title.isWorkLabel
                    else { throw Issue.malformed }
                    guard ["triage", "backlog", "unstarted", "started"].contains(type) else { continue }
                    label = code + " " + title
                    due = try node.dueDate.map { try Self.localDate($0, calendar: calendar) }
                }
                let title = label.trimmingCharacters(in: .whitespacesAndNewlines)
                guard title.isWorkLabel, title.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
                let digest = Self.key(source, uuid.uuidString)
                guard seen.insert(digest).inserted else { throw Issue.duplicate }
                var item = Item(id: digest, title: title, due: due, minutes: nil)
                if source == .linear { item.sourceProject = Self.validName(node.project?.name) }
                rows.append(item)
            }
        }
        self.source = source
        self.more = more
        items = rows
        skipped = count - rows.count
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
        let projectName: String?
    }

    static func localDate(_ raw: String, calendar: Calendar) throws -> Date {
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
        guard !pages.isEmpty, pages.count <= (source == .clickup ? 5 : 10) else { throw Issue.large }
        if source == .clickup {
            self = try Self(clickUp: pages, calendar: calendar)
            return
        }
        if source.isLinear {
            self = try Self(linear: pages, source: source, calendar: calendar)
            return
        }
        if source == .jira {
            guard pages.count == 1, let data = pages.first, data.count <= Self.limit else { throw Issue.large }
            let decoder = JSONDecoder()
            if let page = try? decoder.decode(JiraIssues.Page.self, from: data) {
                self = try Self(
                    jira: page.issues, more: page.isLast == false || page.nextPageToken?.isEmpty == false,
                    calendar: calendar)
            } else {
                let issue = try decoder.decode(JiraIssues.Issue.self, from: data)
                self = try Self(jira: [issue], more: false, calendar: calendar)
            }
            return
        }
        if source == .gitlab {
            let issues = try pages.flatMap { data in
                guard data.count <= Self.limit else { throw Issue.large }
                return try JSONDecoder().decode([GitLabIssue].self, from: data)
            }
            self = try Self(gitLab: issues, more: false, calendar: calendar)
            return
        }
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
            case .clickup, .github, .gitlab, .jira, .linear, .linearProjects: throw Issue.malformed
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
            var item = Item(id: key, title: title, due: date, minutes: minutes)
            if source == .tasks { item.sourceProject = Self.validName(record.projectName) }
            rows.append(item)
        }
        items = rows
        skipped = records.count - items.count
    }

    private static func validName(_ value: String?) -> String? {
        guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines),
            name.isWorkLabel, name.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        return name
    }

    /// Only one matching local project can receive a suggestion. Never create projects here.
    public func matchingProjects(in projects: [Project]) -> [String: String] {
        guard source == .linear || source == .tasks || source == .clickup else { return [:] }
        let grouped = Dictionary(grouping: projects) { $0.id.lowercased() }
        var matches = [String: String]()
        for item in items {
            guard let key = item.sourceProject?.lowercased(), let candidates = grouped[key],
                candidates.count == 1
            else { continue }
            matches[item.id] = candidates[0].id
        }
        return matches
    }

    public func available(book: BusinessBook, projects: [Project]) -> [Item] {
        if source.importsProjects {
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
        expectedProjects: [Project], destinations: [String: String] = [:],
        updates: PlanUpdates? = nil, fields: Set<PlanUpdates.Key> = []
    ) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard !selection.isEmpty || !fields.isEmpty, (1...600000).contains(minutes), due.timeIntervalSince1970.isFinite else {
            throw PlanImport.Issue.malformed
        }
        try db.write { db in
            if !fields.isEmpty {
                guard let updates, updates.batch == batch else { throw PlanImport.Issue.stale }
                let current = try Self.value(db, "business", BusinessBook())
                let next = try updates.merging(fields, with: current)
                guard next.valid else { throw PlanImport.Issue.malformed }
                try Self.put(db, "business", JSONEncoder().encode(next))
            }
            _ = try Self.appendPlans(
                batch, selection: selection, project: project, due: due, minutes: minutes,
                expectedProjects: expectedProjects, db: db, destinations: destinations)
        }
    }

    static func appendPlans(
        _ batch: PlanImport, selection: Set<String>, project: String, due: Date,
        minutes: Int, expectedProjects: [Project]?, db: Database, destinations: [String: String] = [:]
    ) throws -> Int {
        var book: BusinessBook = try Self.value(db, "business", BusinessBook())
        var projects: [Project] = try Self.value(db, "projects", [])
        guard expectedProjects == nil || projects == expectedProjects,
            project.isEmpty || projects.contains(where: { $0.id == project })
        else { throw PlanImport.Issue.stale }
        if !destinations.isEmpty {
            let allowed = Set(projects.map(\.id))
            guard expectedProjects != nil, !batch.source.importsProjects,
                destinations.allSatisfy({
                    selection.contains($0.key) && ($0.value.isEmpty || allowed.contains($0.value))
                })
            else { throw PlanImport.Issue.stale }
        }
        let chosen = batch.available(book: book, projects: projects).filter { selection.contains($0.id) }
        guard expectedProjects == nil || chosen.count == selection.count else { throw PlanImport.Issue.stale }
        if chosen.isEmpty { return 0 }
        if batch.source.importsProjects {
            projects += chosen.map { Project($0.title, client: "", rate: 0) }
            try Self.put(db, "projects", JSONEncoder().encode(projects))
        } else {
            for item in chosen {
                var plan = WorkPlan(
                    item.title, project: destinations[item.id] ?? project, due: item.due ?? due,
                    minutes: item.minutes ?? minutes)
                plan.sourceKey = item.id
                book.plans.append(plan)
            }
            guard book.valid else { throw PlanImport.Issue.malformed }
            try Self.put(db, "business", JSONEncoder().encode(book))
        }
        return chosen.count
    }
}
