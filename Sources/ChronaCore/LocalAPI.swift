import CryptoKit
import Foundation
import GRDB

public enum ReadScope: String, Codable, CaseIterable, Sendable {
    case totals, calendar, applications, categories
}

public struct LocalGrant: Codable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let scopes: Set<ReadScope>
    public let days: Int
    public let expires: Date
    fileprivate let digest: Data
}

public struct AccessEvent: Codable, Identifiable, Sendable {
    public let id: UUID
    public let client: String
    public let grantID: UUID?
    #if DEBUG
        public static func sample() -> Self {
            Self(
                id: UUID(), client: "MCP", grantID: nil, date: .now, operation: "usage_summary",
                permissions: ["totals", "applications", "daily"])
        }
    #endif
    public let date: Date
    public let operation: String
    public let permissions: [String]
}

public struct LocalQuery: Sendable {
    public enum Group: String, Sendable, CaseIterable {
        case total, day, week, hour, weekday, app, category
    }
    public let group: Group
    public let days: Int
    public let offset: Int
    public let app: String?
    public let category: String?
    public let weekday: Int?
    public let minimum: Int
    public var required: Set<ReadScope> {
        var scopes: Set<ReadScope> = [.totals]
        if [.day, .week, .hour, .weekday].contains(group) || weekday != nil { scopes.insert(.calendar) }
        if group == .app || app != nil { scopes.insert(.applications) }
        if group == .category || category != nil { scopes.insert(.categories) }
        return scopes
    }
    public init(
        _ group: Group, days: Int = 1, offset: Int = 0, app: String? = nil,
        category: String? = nil, weekday: Int? = nil, minimum: Int = 0
    ) throws {
        guard (1...3650).contains(days), (0...3649).contains(offset), days + offset <= 3650,
            (1...7).contains(weekday ?? 1), minimum >= 0,
            [app, category].compactMap({ $0 }).allSatisfy({ (1...500).contains($0.count) })
        else { throw HistoryError.invalid }
        self.group = group
        self.days = days
        self.offset = offset
        self.app = app
        self.category = category
        self.weekday = weekday
        self.minimum = minimum
    }
}

public struct LocalDataset: Encodable, Sendable {
    public struct Record: Encodable, Sendable {
        public let key: String
        public let label: String
        public let seconds: Double
    }
    public let version = 1
    public let mode: TrackingMode
    public let group: String
    public let start: Date
    public let end: Date
    public let timeZone: String
    public let rows: [Record]

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
    public var csv: String {
        func cell(_ text: String) -> String {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let safe = clean.first.map { "=+-@".contains($0) } == true ? "'" + text : text
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let prefix =
            "1,\(mode.rawValue),\(group),\(start.ISO8601Format()),\(end.ISO8601Format()),\(cell(timeZone)),"
        return "version,mode,group,start,end,timeZone,key,label,seconds\n"
            + rows.map {
                prefix + cell($0.key) + "," + cell($0.label) + "," + String($0.seconds) + "\n"
            }.joined()
    }
}

extension Store {
    public func clients() throws -> [LocalGrant] { try get("clients.v1", []) }
    public func accesses() throws -> [AccessEvent] { try get("access.v1", []) }
    public func grant(
        _ name: String, scopes: Set<ReadScope>, days: Int,
        lifetime: Int, now: Date = .now
    ) throws -> String {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(label.count), scopes.contains(.totals), (1...3650).contains(days),
            (1...365).contains(lifetime)
        else { throw HistoryError.invalid }
        let key = UUID().uuidString + UUID().uuidString
        let grant = LocalGrant(
            id: UUID(), name: label, scopes: scopes, days: days,
            expires: now.addingTimeInterval(Double(lifetime) * 86400),
            digest: Data(SHA256.hash(data: Data(key.utf8))))
        try db.write { db in
            var list = try Self.value(db, "clients.v1", [LocalGrant]()).filter { $0.expires > now }
            guard list.count < 50,
                !list.contains(where: { $0.name.localizedCaseInsensitiveCompare(label) == .orderedSame })
            else { throw HistoryError.invalid }
            list.append(grant)
            try Self.put(db, "clients.v1", JSONEncoder().encode(list))
        }
        return key
    }
    public func revoke(_ id: UUID?) throws {
        try db.write { db in
            let clients = try Self.value(db, "clients.v1", [LocalGrant]()).filter { id != nil && $0.id != id }
            try Self.put(db, "clients.v1", JSONEncoder().encode(clients))
        }
    }
    static func recordAccess(
        _ db: Database, client: String, grantID: UUID? = nil, operation: String, permissions: [String], now: Date
    )
        throws
    {
        var log = try value(db, "access.v1", [AccessEvent]())
        log.insert(
            AccessEvent(
                id: UUID(), client: client, grantID: grantID, date: now, operation: operation,
                permissions: permissions.sorted()),
            at: 0)
        try put(db, "access.v1", JSONEncoder().encode(Array(log.prefix(100))))
    }
    public func dataset(_ query: LocalQuery, key: String, now: Date = .now, calendar: Calendar = .current) throws
        -> LocalDataset
    {
        guard key.utf8.count == 72 else { throw HistoryError.disabled }
        let digest = Data(SHA256.hash(data: Data(key.utf8)))
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: 1 - query.days - query.offset, to: today)!
        let end = query.offset == 0 ? now : calendar.date(byAdding: .day, value: 1 - query.offset, to: today)!
        let range = DateInterval(start: start, end: end)
        return try db.write { db in
            guard
                let grant = try Self.value(db, "clients.v1", [LocalGrant]()).first(where: { $0.digest == digest }),
                grant.expires > now, grant.days >= query.days + query.offset,
                query.required.isSubset(of: grant.scopes)
            else { throw HistoryError.disabled }
            var labels = [String: String]()
            var seconds = [String: Double]()
            if query.group == .total { seconds["total"] = 0 }
            let apps = try AppInfo.fetchAll(db).filter {
                !$0.ignored && $0.id != Confidential.id && (query.app == nil || $0.id == query.app)
                    && (query.category == nil || $0.category == query.category)
            }
            let visible = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
            let sql = "SELECT app, start, end FROM (\(Self.overlapping))"
            let cursor = try Row.fetchCursor(db, sql: sql, arguments: Self.bounds(range))
            while let row = try cursor.next() {
                try Task.checkCancellation()
                let id: String = row["app"]
                guard let app = visible[id] else { continue }
                var position = max(start, row["start"] as Date)
                let finish = min(end, row["end"] as Date)
                while position < finish {
                    var boundary = finish
                    if query.required.contains(.calendar) {
                        let unit: Calendar.Component = query.group == .hour ? .hour : .day
                        guard let next = calendar.dateInterval(of: unit, for: position)?.end, next > position
                        else { throw HistoryError.invalid }
                        boundary = min(next, finish)
                    }
                    defer { position = boundary }
                    if let weekday = query.weekday, calendar.component(.weekday, from: position) != weekday {
                        continue
                    }
                    let key: String
                    switch query.group {
                    case .app:
                        key = id
                        labels[key] = app.name
                    case .category: key = app.category
                    case .total: key = "total"
                    case .day: key = calendar.startOfDay(for: position).ISO8601Format()
                    case .week: key = calendar.dateInterval(of: .weekOfYear, for: position)!.start.ISO8601Format()
                    case .weekday: key = String(calendar.component(.weekday, from: position))
                    case .hour: key = String(format: "%02d", calendar.component(.hour, from: position))
                    }
                    seconds[key, default: 0] += boundary.timeIntervalSince(position)
                }
            }
            try Self.recordAccess(
                db, client: grant.name, grantID: grant.id, operation: query.group.rawValue,
                permissions: query.required.map(\.rawValue), now: now)
            let records: [LocalDataset.Record] = seconds.keys.sorted().compactMap { key in
                guard let value = seconds[key], value >= Double(query.minimum) else { return nil }
                return LocalDataset.Record(key: key, label: labels[key] ?? key, seconds: value)
            }
            return LocalDataset(
                mode: self.mode, group: query.group.rawValue, start: start, end: end,
                timeZone: calendar.timeZone.identifier, rows: records)
        }
    }
}

public enum IntegrationUse: String, Sendable {
    case calendarList, meetingTimes, calendar, reminderLists, reminders, domainBridge, timerBridge, browser, editor, developer, widget
    case backup, sync, shortcuts, stripeEvent, shortcutProjects, siri, focus, macro, spotlight, inventory, signedReview, git
    public var scopes: [String] {
        switch self {
        case .calendarList: ["calendar.list"]
        case .meetingTimes: ["calendar.busy"]
        case .calendar: ["calendar.events"]
        case .reminderLists: ["reminders.lists"]
        case .reminders: ["reminders.selected"]
        case .timerBridge: ["work.timer"]
        case .domainBridge, .browser: ["browser.domain"]
        case .editor: ["editor.project"]
        case .developer: ["editor.context"]
        case .git: ["git.timestamps"]
        case .widget: ["focus", "totals"]
        case .backup: ["history.full"]
        case .sync: ["applications", "intervals"]
        case .stripeEvent: ["stripe.event.read"]
        case .shortcutProjects: ["work.project.draft"]
        case .shortcuts, .siri: ["totals"]
        case .focus: ["timer.start"]
        case .macro: ["goal.trigger"]
        case .spotlight: ["search.links"]
        case .signedReview: ["work.daily", "work.billable", "review.decision"]
        case .inventory: ["applications.installed"]
        }
    }
}
extension Store {
    public func audit(_ activity: IntegrationUse, at now: Date = .now) throws {
        try db.write { db in
            try Self.recordAccess(
                db, client: activity.rawValue, operation: "integration", permissions: activity.scopes, now: now)
        }
    }
    public func auditMCP(_ tool: String, at now: Date = .now) throws {
        let scopes: [String]
        switch tool {
        case "usage_summary": scopes = ["applications", "categories", "daily", "totals"]
        case "application_journey": scopes = ["applications", "journey"]
        case "weekend_analysis": scopes = ["applications", "workdays", "totals"]
        case "focus_summary": scopes = ["focus", "switches"]
        default: throw HistoryError.invalid
        }
        try db.write { db in
            guard try Self.value(db, "mcp", false) else { throw HistoryError.disabled }
            try Self.recordAccess(db, client: "MCP", operation: tool, permissions: scopes, now: now)
        }
    }
}
