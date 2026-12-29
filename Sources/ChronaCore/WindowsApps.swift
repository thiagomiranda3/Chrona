import Foundation

/// Wine may report the loader or a graphics probe as the bundle ID while
/// localizedName identifies the foreground Windows executable. Keep the
/// original records for backups, edits and rules. Group only positive matches.
public struct WindowsApps: Sendable {
    private var primary = [String: String]()
    public private(set) var aliases = [String: String]()
    private var legacyHosts = [String: String]()
    private var grouped = [String: Set<String>]()
    private var distinct = Set<String>()

    private static let hosts: Set<String> = [
        "wine", "wine64", "wineloader", "wine64loader", "wine-preloader", "wine64-preloader",
        "gldriverquery.exe", "gldriverquery64.exe", "vulkandriverquery.exe", "vulkandriverquery64.exe",
    ]

    // These names often belong to unrelated installers in different bottles.
    private static let generic: Set<String> = [
        "setup.exe", "launcher.exe", "install.exe", "update.exe", "updater.exe", "unins000.exe",
        "uninstall.exe", "game.exe", "start.exe", "bootstrapper.exe",
    ]

    private static func executable(_ id: String, _ name: String) -> String? {
        guard name.contains(".") else { return nil }
        let file = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard file.hasSuffix(".exe"), file.count > 4,
            file.rangeOfCharacter(from: .controlCharacters) == nil,
            !file.contains("/"), !file.contains("\\"), !file.contains(":")
        else { return nil }
        let key = id.lowercased()
        guard
            key == file || hosts.contains(key) || key.hasPrefix("org.winehq.")
                || key.hasPrefix("com.codeweavers.crossover.") || key.hasPrefix("com.codeweavers.crossoverhelper.")
        else { return nil }
        return file
    }

    private static func key(for file: String, host: String) -> String {
        guard generic.contains(file), host.lowercased() != file else { return file }
        return "wine-app:" + host + ":" + file
    }

    public init(_ apps: some Sequence<AppInfo>) {
        var groups = [String: [AppInfo]]()
        for app in apps {
            guard let file = Self.executable(app.id, app.name) else { continue }
            groups[Self.key(for: file, host: app.id), default: []].append(app)
            if app.id.lowercased() != file { legacyHosts[app.id] = file }
        }
        for (file, group) in groups {
            // Prefer the existing executable ID, preserving its exact spelling.
            // A single customized record wins over untouched aliases. Leave
            // competing customizations separate so both remain editable.
            let configured = group.filter { app in
                !app.usesAutomaticCategory || app.ignored || !app.tags.isEmpty || !app.groupName.isEmpty
                    || !app.color.isEmpty || app.rating != "Neutral" || app.idleMinutes != 0
                    || !app.project.isEmpty
            }
            let candidates = configured.isEmpty ? group : configured
            let sorted = candidates.sorted { a, b in
                let aDirect = a.id.lowercased() == file
                let bDirect = b.id.lowercased() == file
                return aDirect == bDirect ? a.id < b.id : aDirect
            }
            guard let owner = sorted.first else { continue }
            primary[file] = owner.id
            if configured.count > 1, let first = configured.first,
                configured.contains(where: { candidate in
                    var normalized = candidate
                    normalized.id = first.id
                    normalized.name = first.name
                    return normalized != first
                })
            {
                distinct.formUnion(group.map(\.id))
                continue
            }
            if group.count > 1 {
                grouped[owner.id] = Set(group.map(\.id))
                for app in group where app.id != owner.id { aliases[app.id] = owner.id }
            }
        }
    }

    /// One loader can run unrelated programs in succession. Never give a new
    /// program the last name cached under that loader's ID.
    public func trackingID(raw: String, name: String) -> String {
        guard let file = Self.executable(raw, name) else {
            return legacyHosts[raw] == nil ? raw : "wine-host:" + raw
        }
        let key = Self.key(for: file, host: raw)
        if let owner = primary[key] {
            if distinct.contains(raw) && (raw.lowercased() == file || legacyHosts[raw] == file) { return raw }
            return owner
        }
        // A real graphics probe can have the same ID previously reported for a game.
        return legacyHosts[key] == nil ? key : "wine-host:" + key
    }

    /// Rules on a named executable follow that program. A rule covering a
    /// generic Wine host still applies when we cannot establish its identity.
    public func reusedHost(_ raw: String, name: String) -> Bool {
        guard let previous = legacyHosts[raw], let current = Self.executable(raw, name) else { return false }
        return previous != current
    }

    public func representative(_ id: String) -> String { aliases[id] ?? id }

    public func members(of id: String) -> Set<String> {
        let owner = representative(id)
        return grouped[owner] ?? [owner]
    }

    public func expanded(_ ids: Set<String>) -> Set<String> {
        guard !ids.isEmpty, !aliases.isEmpty else { return ids }
        return ids.reduce(into: ids) { $0.formUnion(members(of: $1)) }
    }

    public func sourceCount(_ id: String) -> Int {
        grouped[representative(id)]?.count ?? 1
    }

    /// Keep stored rules intact, including IDs referenced by older backups.
    public func resolved(_ goal: Goal) -> Goal {
        guard !aliases.isEmpty else { return goal }
        var result = goal
        if let selection = goal.selection {
            result.selection = resolved(selection)
        } else {
            result.target = representative(goal.target)
        }
        return result
    }

    func resolved(_ selection: GoalSelection) -> GoalSelection {
        GoalSelection(scope: resolved(selection.scope), subject: resolved(selection.subject))
    }

    public func resolved(_ reminder: SmartReminder) -> SmartReminder {
        guard reminder.target == .app else { return reminder }
        var result = reminder
        result.match = representative(reminder.match)
        return result
    }

    func resolved(_ filter: UsageFilter?) -> UsageFilter? {
        if case .app(let id) = filter { return .app(representative(id)) }
        return filter
    }

    public func visible(_ apps: some Sequence<AppInfo>) -> [AppInfo] {
        apps.filter { aliases[$0.id] == nil }
    }

    /// SQL still selects the stored IDs. Filters and presentation use the
    /// representative's current metadata, including manual category changes.
    func selection(_ apps: [AppInfo], filter: UsageFilter?, visibleOnly: Bool = false) -> [String: AppInfo] {
        let canonical = resolved(filter)
        var selected = [String: AppInfo]()
        for app in apps where aliases[app.id] == nil {
            if visibleOnly && (app.ignored || app.id == Confidential.id) { continue }
            if canonical?.matches(app) != false { selected[app.id] = app }
        }
        for (alias, owner) in aliases { selected[alias] = selected[owner] }
        return selected
    }
}
