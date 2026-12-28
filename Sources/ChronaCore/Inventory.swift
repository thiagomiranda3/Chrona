import Foundation
import GRDB

public struct InstalledApp: Identifiable, Sendable {
    public let info: AppInfo
    public let version: String
    public let bytes: Int64?
    public let added: Date?
    public let copies: Int
    public var id: String { info.id }

    public init(_ info: AppInfo, version: String, bytes: Int64? = nil, added: Date? = nil, copies: Int = 1) {
        self.info = info
        self.version = version
        self.bytes = bytes
        self.added = added
        self.copies = copies
    }

    public static func version(at url: URL) -> String {
        guard let value = CFBundleCopyInfoDictionaryForURL(url as CFURL) as? [String: Any] else { return "" }
        let release = value["CFBundleShortVersionString"] as? String ?? ""
        let build = value["CFBundleVersion"] as? String ?? ""
        if release.isEmpty { return String(build.prefix(80)) }
        return String((release + (build.isEmpty || build == release ? "" : " (\(build))")).prefix(100))
    }

    public static func scan(roots: [URL], known: [String: AppInfo], excluding: Set<String>, measure: Bool) throws
        -> [InstalledApp]
    {
        let manager = FileManager.default
        var found = [String: InstalledApp]()
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .addedToDirectoryDateKey,
        ]
        var visited = Set<URL>()
        func contents(_ folder: URL, depth: Int) throws {
            guard depth <= 4, folder.isFileURL, visited.insert(folder.standardizedFileURL).inserted,
                (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                let files = try? manager.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            else { return }
            for file in files.sorted(by: { $0.path < $1.path }) {
                try Task.checkCancellation()
                guard let meta = try? file.resourceValues(forKeys: keys), meta.isDirectory == true,
                    meta.isSymbolicLink == false
                else { continue }
                guard file.pathExtension.lowercased() == "app" else {
                    if meta.isPackage == false { try contents(file, depth: depth + 1) }
                    continue
                }
                guard let bundle = Bundle(url: file), let key = bundle.bundleIdentifier, !key.isEmpty,
                    key != Confidential.id, !excluding.contains(key), known[key]?.ignored != true
                else { continue }
                let name =
                    (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? file.deletingPathExtension().lastPathComponent
                let info =
                    known[key]
                    ?? AppInfo(
                        key, name,
                        category: CategorySuggestion.lookup(key, name, url: file)?.category ?? AppInfo.otherApps)
                var size = measure ? try allocated(file) : nil
                let previous = found[key]
                if let previous {
                    if let a = previous.bytes, let b = size { size = a + b } else { size = nil }
                }
                found[key] = InstalledApp(
                    previous?.info ?? info, version: previous?.version ?? version(at: file), bytes: size,
                    added: previous?.added ?? meta.addedToDirectoryDate, copies: (previous?.copies ?? 0) + 1)
            }
        }
        for root in roots { try contents(root, depth: 0) }
        return found.values.sorted { $0.id < $1.id }
    }

    private static func allocated(_ url: URL) throws -> Int64? {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
        ]
        var complete = true
        guard
            let walker = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: Array(keys), options: [],
                errorHandler: { _, _ in
                    complete = false
                    return false
                })
        else { return nil }
        var total: Int64 = 0
        while let file = walker.nextObject() as? URL {
            try Task.checkCancellation()
            let value: Int? = autoreleasepool {
                guard let meta = try? file.resourceValues(forKeys: keys) else { return nil }
                guard meta.isRegularFile == true, meta.isSymbolicLink == false else { return 0 }
                return meta.totalFileAllocatedSize ?? meta.fileAllocatedSize
            }
            guard let value else { return nil }
            total += Int64(value)
        }
        return complete ? total : nil
    }
}

public struct InventoryLog: Codable, Sendable, Equatable {
    public struct Event: Identifiable, Codable, Sendable, Equatable {
        public let id: UUID
        public let app: String
        public let date: Date
        public let previous: String?
        public let version: String
    }
    public let start: Date
    public private(set) var versions: [String: String]
    public private(set) var events: [Event] = []
    public init(baseline: [String: String], now: Date = .now) {
        start = now
        versions = baseline
    }
    mutating func observe(_ changes: [String: String], excluding: Set<String>, at date: Date) {
        versions = versions.filter { !excluding.contains($0.key) }
        events.removeAll { excluding.contains($0.app) }
        for app in changes.keys.sorted() where !excluding.contains(app) && app != Confidential.id {
            guard let version = changes[app], versions[app] != version else { continue }
            let old = versions[app]
            guard old == nil || !version.isEmpty else { continue }
            versions[app] = version
            if old != "" {
                events.append(Event(id: UUID(), app: app, date: date, previous: old, version: version))
            }
        }
        events = Array(events.suffix(250))
    }
    mutating func prune(_ cutoff: Date) { events.removeAll { $0.date < cutoff } }
}

extension Store {
    public func inventoryLog() throws -> InventoryLog? {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try get("inventory", nil as InventoryLog?)
    }
    public func setInventory(_ baseline: [String: String]?, now: Date = .now) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        try db.write { db in
            if let baseline {
                let visible = try Self.visibleInventory(baseline, db: db, excluding: [])
                try Self.put(db, "inventory", JSONEncoder().encode(InventoryLog(baseline: visible, now: now)))
            } else {
                try db.execute(sql: "DELETE FROM settings WHERE key='inventory'")
            }
        }
    }
    private static func visibleInventory(_ versions: [String: String], db: Database, excluding: Set<String>) throws
        -> [String: String]
    {
        let hidden = Set(try String.fetchAll(db, sql: "SELECT id FROM apps WHERE ignored=1")).union(excluding)
        return versions.filter { !hidden.contains($0.key) && $0.key != Confidential.id && !$0.key.isEmpty }
    }
    public func observeVersions(_ versions: [String: String], excluding: Set<String>, now: Date = .now) throws
        -> InventoryLog?
    {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try db.write { db in
            guard var log = try Self.value(db, "inventory", nil as InventoryLog?), now >= log.start else {
                return nil
            }
            let previous = log
            let all = log.versions.merging(versions) { _, new in new }
            let visible = try Self.visibleInventory(all, db: db, excluding: excluding)
            log.observe(visible, excluding: Set(all.keys).subtracting(visible.keys), at: now)
            if log != previous { try Self.put(db, "inventory", JSONEncoder().encode(log)) }
            return log
        }
    }
}

extension LicenseCost {
    public func cumulative(at now: Date, calendar cal: Calendar = .current) -> Double {
        guard now >= start else { return 0 }
        if cycle == .lifetime { return amount }
        let unit: Calendar.Component = cycle == .yearly ? .year : .month
        var n = max(0, cal.dateComponents([unit], from: start, to: now).value(for: unit) ?? 0)
        while let next = cal.date(byAdding: unit, value: n + 1, to: start), next <= now { n += 1 }
        while n > 0, let current = cal.date(byAdding: unit, value: n, to: start), current > now { n -= 1 }
        return amount * Double(n + 1)
    }
}

public struct InventoryReport: Sendable {
    public struct Item: Identifiable, Sendable {
        public let app: InstalledApp
        public let seconds: Double
        public let last: Date?
        public let visits: Int
        public let recent, previous: Double
        public let cost: Double?
        public let review: Bool
        public var delta: Double { recent - previous }
        public var id: String { app.id }
    }
    public struct Shift: Sendable, Identifiable {
        public let id: String
        public let falling, rising: Item
    }
    public let earliest: Date?
    public let asOf: Date
    public let items: [Item]
    public let shifts: [Shift]
    public let recent, previous: DateInterval

    public init(
        store: Store, installed: [InstalledApp], excluding: Set<String>, now: Date = .now,
        calendar cal: Calendar = .current
    ) throws {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        let today = cal.startOfDay(for: now)
        guard let recentStart = cal.date(byAdding: .day, value: -30, to: today),
            let priorStart = cal.date(byAdding: .day, value: -60, to: today)
        else { throw HistoryError.invalid }
        recent = DateInterval(start: recentStart, end: today)
        previous = DateInterval(start: priorStart, end: recentStart)
        asOf = now
        let prices = try store.get("licenses", [LicenseCost]())
        var costs = [String: Double]()
        for price in prices { costs[price.id] = price.cumulative(at: now, calendar: cal) }
        let summary = try store.db.read { db in
            let cursor = try Row.fetchCursor(
                db,
                sql: """
                    SELECT app, MIN(start) AS first, MAX(end) AS last, COUNT(*) AS visits,
                        SUM(ROUND((julianday(end) - julianday(start)) * 86400000)) AS ms
                    FROM sessions JOIN apps ON apps.id = sessions.app
                    WHERE ignored = 0 AND app != ? AND end > start
                    GROUP BY app
                    """, arguments: [Confidential.id])
            var data = [String: (first: Date, last: Date, visits: Int, seconds: Double)]()
            while let row = try cursor.next() {
                try Task.checkCancellation()
                let key: String = row["app"]
                guard !excluding.contains(key) else { continue }
                data[key] = (row["first"], row["last"], row["visits"], (row["ms"] as Double) / 1000)
            }
            return data
        }
        let first = summary.values.map(\.first).min()
        earliest = first
        let current = try store.comparison(in: recent, visibleOnly: true).apps
        let past = try store.comparison(in: previous, visibleOnly: true).apps
        let ignored = Set(try store.apps().filter(\.ignored).map(\.id)).union(excluding)
        var rows = [Item]()
        for app in installed where app.id != Confidential.id && !ignored.contains(app.id) && !app.info.ignored {
            let record = summary[app.id]
            let oldEnough = first.map { $0 <= recentStart } == true && (app.added ?? .distantPast) <= recentStart
            let unused = (record?.last ?? .distantPast) <= recentStart
            rows.append(
                Item(
                    app: app, seconds: record?.seconds ?? 0, last: record?.last, visits: record?.visits ?? 0,
                    recent: current[app.id] ?? 0, previous: past[app.id] ?? 0, cost: costs[app.id],
                    review: oldEnough && (unused || ((record?.visits ?? 0) <= 2 && (record?.seconds ?? 0) < 1800)))
            )
        }
        items = rows.sorted { $0.app.info.name.localizedStandardCompare($1.app.info.name) == .orderedAscending }
        var movements = [Shift]()
        if let first, first <= priorStart {
            let groups = Dictionary(grouping: items.filter { !$0.app.info.needsCategory }) { $0.app.info.category }
            for key in groups.keys.sorted() {
                guard let group = groups[key],
                    let up = group.max(by: { $0.delta < $1.delta }), up.delta >= 1800,
                    let down = group.min(by: { $0.delta < $1.delta }), down.delta <= -1800
                else { continue }
                movements.append(.init(id: key, falling: down, rising: up))
            }
        }
        shifts = movements
    }
}
