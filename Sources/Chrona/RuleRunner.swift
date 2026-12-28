import AppKit
import ChronaCore
import UserNotifications

enum MacShortcut {
    static func invoke(_ name: String?, input: Data? = nil) throws -> [String] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        let pipe = Pipe()
        if let input {
            guard name != nil, input.count <= 4096 else { throw HistoryError.invalid }
            let source = Pipe()
            try source.fileHandleForWriting.write(contentsOf: input)
            try source.fileHandleForWriting.close()
            task.standardInput = source
        } else {
            task.standardInput = FileHandle.nullDevice
        }
        task.standardError = FileHandle.nullDevice
        if let name {
            guard PersonalRules.safeName(name) else { throw HistoryError.invalid }
            task.arguments = ["run", name]
            task.standardOutput = FileHandle.nullDevice
        } else {
            task.arguments = ["list"]
            task.standardOutput = pipe
        }
        try task.run()
        let data = name == nil ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            .map(String.init).filter(PersonalRules.safeName).sorted()
    }
}

extension Monitor {
    var savedBoards: [BoardPreset] {
        guard let data = defaults.data(forKey: "boards") else { return [] }
        return (try? JSONDecoder().decode([BoardPreset].self, from: data)) ?? []
    }
    var rulesAllowed: Bool {
        !professional && canRegister && !hub.locked && !preview && !changingHistory
    }
    var hasScheduledRules: Bool { !professional && (rules.scheduled || rules.shortcutEnabled) }
    var canNotify: Bool {
        enabled && !hub.locked && !changingHistory && canRegister && !meetingQuiet
            && defaults.bool(forKey: "notifications")
    }
    func configure(_ next: PersonalRules, approveShortcut: Bool = false) throws {
        guard !professional, unlocked, !changingHistory, next.valid else { throw HistoryError.invalid }
        let newGrant =
            next.shortcutEnabled
            && (!rules.shortcutEnabled || rules.shortcut != next.shortcut || rules.goalID != next.goalID)
        guard !newGrant || (approveShortcut && goals.contains { $0.id == next.goalID }) else {
            throw HistoryError.disabled
        }
        let data = try JSONEncoder().encode(next)
        if next.scheduled != rules.scheduled || next.weekday != rules.weekday || next.hour != rules.hour {
            try store.saveRecap(nil)
            defaults.set(Date(), forKey: "ruleReportSince")
            defaults.removeObject(forKey: "ruleLastReport")
        }
        if newGrant || !next.shortcutEnabled { defaults.removeObject(forKey: "ruleThreshold") }
        if !next.quiet { meetingQuiet = false }
        if !next.displays || rules.external != next.external || rules.internalBoard != next.internalBoard {
            boardAttached = nil
        }
        defaults.set(data, forKey: "personalRules")
        rules = next
        ruleStatus = ""
        if next.shortcutEnabled && newGrant && rulesAllowed { runPeriodicRules(at: .now, initialize: true) }
        if next.displays { updateRuleLayout() }
    }
    func focusOnLaunch(_ info: AppInfo) {
        guard rules.launch, rulesAllowed,
            rules.beginsFocus(on: info, excluded: inventoryExclusions, busy: clock.running)
        else { return }
        do {
            guard try !store.timeOff().contains(where: { $0.contains(.now) }) else { return }
            clock.start(self, seconds: Double(rules.focusMinutes) * 60)
        } catch { errorMessage = error.localizedDescription }
    }
    func updateRuleLayout() {
        guard rules.displays, rulesAllowed else { return }
        let external = NSScreen.screens.contains { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDisplayIsBuiltin(id.uint32Value) == 0
        }
        defer { boardAttached = external }
        guard let name = rules.layout(connected: external, prior: boardAttached),
            let board = savedBoards.first(where: { $0.id == name })
        else { return }
        defaults.set(board.style ?? Data(), forKey: "boardStyle")
        defaults.set(board.canvas ?? Data(), forKey: "boardCanvas")
        defaults.set(board.stacked ?? true, forKey: "stack")
        defaults.set(board.sections, forKey: "overviewSections")
        defaults.set(board.extra, forKey: "chartExtraHeight")
        defaults.set(board.rows, forKey: "breakdownExtraRows")
        defaults.set(board.accent, forKey: "boardTint")
        defaults.set(board.compact, forKey: "boardCompact")
    }
    func suggestCategoryBreak() async throws {
        guard rules.suggestBreak, rulesAllowed, canNotify, let current = active?.app else { return }
        let excluded = inventoryExclusions
        guard !excluded.contains(current) else { return }
        let now = Date()
        let key = "ruleBreak." + rules.category
        let seconds = today.apps.reduce(0.0) { total, item in
            total + (apps[item.key]?.category == rules.category && !excluded.contains(item.key) ? item.value : 0)
        }
        guard
            rules.dueForBreak(
                seconds: seconds, current: apps[current]?.category, now: now,
                last: defaults.object(forKey: key) as? Date)
        else { return }
        let note = UNMutableNotificationContent()
        note.title = l("Time for a pause?", "Que tal uma pausa?")
        if !needsAuth { note.body = categoryName(rules.category) + " · " + seconds.elapsed }
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "categoryBreak", content: note, trigger: nil))
        defaults.set(now, forKey: key)
    }
    func runPeriodicRules(at now: Date, initialize: Bool = false) {
        guard rulesAllowed, hasScheduledRules, !periodicBusy,
            initialize || now.timeIntervalSince(lastRuleCheck) >= 60
        else { return }
        lastRuleCheck = now
        if !initialize {
            guard let app = active?.app, !inventoryExclusions.contains(app) else { return }
        }
        let setting = rules
        let db = store
        let candidate = setting.scheduleDate(now: now)
        let since = defaults.object(forKey: "ruleReportSince") as? Date ?? .distantFuture
        let stamp = defaults.object(forKey: "ruleLastReport") as? Date
        let due = candidate.flatMap { $0 >= since && $0 != stamp ? $0 : nil }
        let goal = goals.first { $0.id == setting.goalID && setting.shortcutEnabled }
        guard due != nil || goal != nil else { return }
        let excluded = inventoryExclusions
        let focusLength = focus
        let weekdays = workdays
        periodicBusy = true
        Task {
            defer { periodicBusy = false }
            do {
                let result = try await Task.detached(priority: .utility) { () -> (LocalRecap?, RuleThreshold?) in
                    guard try !db.timeOff().contains(where: { $0.contains(now) }) else { return (nil, nil) }
                    let recap = try due.map { try LocalRecap(store: db, scheduled: $0, excluding: excluded) }
                    let threshold = try goal.flatMap {
                        try RuleThreshold.measure(
                            $0, store: db, now: now, excluding: excluded, focus: focusLength, workdays: weekdays)
                    }
                    return (recap, threshold)
                }.value
                guard rulesAllowed, rules == setting, inventoryExclusions == excluded else { return }
                guard initialize || active.map({ !excluded.contains($0.app) }) == true else { return }
                if let recap = result.0 {
                    try db.saveRecap(recap)
                    defaults.set(recap.scheduled, forKey: "ruleLastReport")
                    ruleStatus = l("Local report ready", "Relatório local pronto")
                }
                guard let hit = result.1, let goal, goals.contains(where: { $0.id == goal.id })
                else { return }
                let previous = defaults.data(forKey: "ruleThreshold").flatMap {
                    try? JSONDecoder().decode(RuleThreshold.self, from: $0)
                }
                let next = previous?.advance(period: hit.period, reached: hit.reached)
                let state = next?.state ?? hit
                if previous != state { try defaults.set(JSONEncoder().encode(state), forKey: "ruleThreshold") }
                guard !initialize, next?.trigger == true else { return }
                _ = try await Task.detached(priority: .utility) { try MacShortcut.invoke(setting.shortcut) }.value
                logUse(.macro)
                ruleStatus = l("Shortcut completed", "Atalho concluído")
            } catch { ruleStatus = error.localizedDescription }
        }
    }
}
