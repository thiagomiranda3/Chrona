import AppKit
import ChronaCore
import CoreGraphics
import LocalAuthentication
import ServiceManagement
import SwiftUI
import UserNotifications

private extension NSWindow {
    func closeHistorySheets() {
        guard let sheet = attachedSheet else { return }
        sheet.closeHistorySheets()
        endSheet(sheet)
    }
}

var uiLocale: Locale {
    let code = UserDefaults.standard.string(forKey: "language") ?? "auto"
    return code == "auto" ? .current : Locale(identifier: code)
}
func l(_ en: String, _ pt: String) -> String {
    let code = UserDefaults.standard.string(forKey: "language") ?? "auto"
    let portuguese =
        code == "auto" ? Locale.preferredLanguages.first?.hasPrefix("pt") == true : code.hasPrefix("pt")
    return portuguese ? pt : en
}
let ownID = "io.github.thiagomiranda3.Chrona"

/// Keep an icon-only menu item independent of app changes, checkpoints and dashboard updates.
@MainActor
final class MenuIndicator: ObservableObject {
    enum State { case active, paused, outside }
    @Published private(set) var state = State.active
    func update(paused:Bool, outside:Bool) {
        let next: State = paused ? .paused : outside ? .outside : .active
        if next != state { state = next }
    }
}

@MainActor
final class Monitor: NSObject, ObservableObject {
    unowned let hub: ModeHub
    var mode: TrackingMode { store.mode }
    var professional: Bool { mode == .professional }
    let storage: StorageController
    @Published var deliveries = [PeriodicReport]()
    @Published var deliveryIssues = Set<UUID>()
    @Published var planFeed: PlanFeed?
    @Published var savedPlanGrant: SavedPlanSource?
    @Published var planWatch: PlanWatch?
    var planWatchExpiry: Task<Void, Never>?
    var repositoryRetryAfter = Date.distantPast
    var planWatchJob: Task<Void, Never>?
    @Published var feedStatus = ""
    var nextFeedCheck = Date.distantPast
    var feedStamp: PlanFeed.Stamp?
    var feedJob: Task<PlanFeed.Update?, Error>?
    var deliveryJob: Task<Set<UUID>, Never>?
    var deliveryRetry = Date.distantPast
    var enabled = false
    var wakeAfter: Double?
    private var previousZone: WorkSchedule?
    private var boundary: (hours: WorkSchedule, zone: TimeZone, computed: Date, next: Date?)?
    private func scheduleBoundary(_ hours: WorkSchedule?, at now: Date) -> Date? {
        guard let hours else {
            boundary = nil
            return nil
        }
        if let boundary, boundary.hours == hours, boundary.zone == .current, boundary.computed <= now,
            now < (boundary.next ?? .distantFuture)
        {
            return boundary.next
        }
        let next = hours.nextBoundary(after: now)
        boundary = (hours, .current, now, next)
        return next
    }
    let indicator = MenuIndicator()
    @Published var outsideSchedule = false {
        didSet { indicator.update(paused:pausedUntil != nil, outside:outsideSchedule) }
    }
    var collectionSchedule: WorkSchedule? {
        guard defaults.bool(forKey: "scheduledTracking") else { return nil }
        return WorkSchedule(
            workdays: workdays, start: defaults.integer(forKey: "startHour"),
            end: defaults.integer(forKey: "endHour"))
    }
    var canRegister: Bool {
        enabled && pausedUntil == nil && zone?.includes(Date()) != true
            && (collectionSchedule?.includes(Date()) ?? true)
    }

    let store: Store
    private var tracker = Tracker()
    private var gamepad = GamepadMonitor()
    private(set) var window: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private var categoryScan: Task<Void, Never>?
    private var lastCategoryScan = Date.distantPast
    private var wantsRefresh = false
    private var opening = false
    private var lastCheckpoint = Date.distantPast
    private var pruning: Task<Void, Error>?
    private var lastPrune = Date.distantPast
    var retentionPolicy: RetentionPolicy {
        get {
            guard let data = defaults.data(forKey: "retentionPolicy") else {
                return RetentionPolicy(base: defaults.integer(forKey: "retention"))
            }
            guard let policy = try? JSONDecoder().decode(RetentionPolicy.self, from: data), policy.valid
            else { return RetentionPolicy() }
            return policy
        }
        set {
            guard newValue.valid, let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: "retentionPolicy")
            defaults.set(newValue.base, forKey: "retention")
        }
    }
    var lastWidget = Date.distantPast
    private var lastMenuRefresh = Date.distantPast
    private var reminderClock = ReminderClock()
    private(set) var windowsApps = WindowsApps([AppInfo]())
    var windowsProcesses = [pid_t: String]()
    @Published var apps: [String: AppInfo] = [:] {
        didSet { windowsApps = WindowsApps(apps.values) }
    }
    var reportApps: [AppInfo] { windowsApps.visible(apps.values) }
    var privateAppIDs: Set<String> {
        let ids = Set(defaults.stringArray(forKey: "privateApps") ?? [])
        return windowsApps.expanded(ids)
    }
    @Published var projects: [Project] = []
    @Published var goals: [Goal] = []
    @Published var mcp = false
    @Published var workdays: Set<Int> = [2, 3, 4, 5, 6]
    @Published var focus = 25
    @Published var active: Session?
    @Published private(set) var workTimer: WorkEntry?
    @Published private(set) var idleReviews: [IdleReview] = []
    private var awaySince: Date?
    private var awayGaps = [DateInterval]()

    func resolveIdle(_ review: IdleReview, discard: Bool) {
        guard enabled, professional, unlocked, !changingHistory else { return }
        attempt {
            if discard {
                try store.excludeIdle(review)
                revision += 1
            }
            idleReviews.removeAll { $0.id == review.id }
        }
    }

    private func endAbsence(_ now: Date) {
        guard let start = awaySince else { return }
        awaySince = nil
        if start < now { awayGaps.append(DateInterval(start: start, end: now)) }
    }

    private var manualTimerID: String?
    func beginWork(
        _ title: String, project: String, billable: Bool = false, planID: String? = nil, tags: String? = nil,
        team: String? = nil, at now: Date = .now, manual: Bool = false
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? l("Untitled task", "Tarefa sem título") : trimmed
        guard professional, workTimer == nil, canRegister, !hub.locked, !changingHistory,
            !name.isEmpty, name.count <= 200
        else { return }
        awaySince = nil
        awayGaps.removeAll()
        var new = WorkEntry(
            title: name, project: project, start: now, end: now, timed: true, billable: billable, planID: planID,
            tags: tags, team: team)
        new.cleanLabels()
        guard new.validLabels else {
            errorMessage = workMessage(WorkError.invalid)
            return
        }
        pendingBrowser = nil
        manualTimerID = manual ? new.id : nil
        workTimer = new
        runTimerShortcut(.started, row: new, manual: manual)
    }

    func updateRunningTask(_ draft: WorkEntry) throws {
        guard professional, canRegister, unlocked, !changingHistory, !hub.locked, let current = workTimer,
            current.id == draft.id
        else { throw WorkError.stale }
        var next = current
        next.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        next.billable = draft.billable
        next.tags = draft.tags
        next.team = draft.team
        next.cleanLabels()
        guard !next.title.isEmpty, next.title.count <= 200, next.validLabels else { throw WorkError.invalid }
        if next.planID == nil { next.project = draft.project }
        if current.seconds > 0 { next = try store.saveWork(next, replacing: current) }
        workTimer = next
    }
    func saveTimer(at time: Date = .now, finish: Bool = true, manual: Bool = false) {
        guard var row = workTimer else { return }
        let now = min(time, eventStop ?? time)
        let manuallyStarted = manualTimerID == row.id
        let previous = row.seconds > 0 ? row : nil
        if !finish && now.timeIntervalSince(row.end) < 60 { return }
        if finish {
            endAbsence(now)
            workTimer = nil
            manualTimerID = nil
            browserTimer = nil
            if manual, !foregroundRules.isEmpty { suppressedApp = timedApp ?? active?.app }
            timedApp = nil
            sessionPID = nil
            eventStop = nil
        }
        guard now > row.end, now.timeIntervalSince(row.start) >= 0.001 else { return }
        row.end = now
        do {
            let saved = try store.saveWork(row, replacing: previous, now: now)
            if finish {
                if let review = IdleReview(saved, gaps: awayGaps) {
                    idleReviews.insert(review, at: 0)
                    if idleReviews.count > 20 { idleReviews.removeLast() }
                }
                awayGaps.removeAll()
                revision += 1
                runTimerShortcut(.saved, row: saved, manual: manual && manuallyStarted)
            } else {
                workTimer = saved
            }
        } catch { errorMessage = workMessage(error) }
    }
    @Published var pausedUntil: Date? {
        didSet { indicator.update(paused:pausedUntil != nil, outside:outsideSchedule) }
    }
    @Published var status = ""
    @Published var errorMessage = ""
    @Published var searchGeneration = 0
    var lastCoachEvaluation = Date.distantPast
    var samples = 0
    private(set) var scheduledSamples = 0
    private var logged = [IntegrationUse: Date]()
    func logUse(_ activity: IntegrationUse, frequent: Bool = false) {
        guard !preview, enabled, !changingHistory else { return }
        let now = Date()
        if frequent, let last = logged[activity], now.timeIntervalSince(last) < 900 { return }
        if frequent { logged[activity] = now }
        attempt { try store.audit(activity, at: now) }
    }
    @Published var projectDraft: ProjectDraft?
    var acceptsProjectDraft: Bool {
        professional && canRegister && !needsAuth && !hub.locked && !changingHistory
            && defaults.bool(forKey: "shortcutProjects")
    }
    func stageProject(_ name: String) -> Bool {
        guard acceptsProjectDraft, projectDraft == nil, window?.attachedSheet == nil,
            let draft = ProjectDraft(name)
        else { return false }
        projectDraft = draft
        return true
    }
    func reviewProject(_ name: String) -> Bool {
        guard !preview, !opening, stageProject(name) else { return false }
        logUse(.shortcutProjects)
        request(.projects)
        show()
        return true
    }

    @Published var requestedPage: Page?
    var requestedProfile: String?
    var requestedTime: DateInterval?
    func request(_ page: Page, app: String? = nil, time: DateInterval? = nil) {
        requestedProfile = app
        requestedTime = time
        requestedPage = page
    }
    @Published var revision = 0
    @Published var today = MenuSnapshot()
    @Published var selectedProject = ""
    @Published var icons: [String: NSImage] = [:]
    @Published var unlocked = false {
        didSet { if !unlocked { endPlanWatch() } }
    }
    @Published var refreshing = false
    let clock = FocusClock()
    var floating: NSPanel?
    var menuOpen = false
    let defaults: UserDefaults
    var idleMinutes: Int { max(1, defaults.integer(forKey: "idleMinutes")) }
    var needsAuth: Bool { defaults.bool(forKey: "protect") }
    let preview = CommandLine.arguments.contains("--preview")
    var browserSignal: DomainSignal?
    var lastPacket: Double = 0
    @Published var timerAutomations = [TimerAutomation]()
    @Published var timerAutomationStatus = ""
    var runningAutomations = Set<TimerAutomation.Event>()
    @Published var foregroundRules = [ForegroundTimerRule]()
    @Published var eventQueue = [EventTimer]()
    @Published var eventNotice = ""
    var eventStop: Date?
    var suspendedEvents = false
    var checkingEvent: String?
    var verifiedEvent: String?
    var pendingBrowser: (id: String, pid: pid_t, opened: Date)?
    var sessionPID: pid_t?
    var timedApp: String?
    var suppressedApp: String?
    var browserTimer: (id: String, app: String, quitPID: pid_t?)?
    var currentDomain = ""
    var detectedProject = ""
    var contextRevision: UInt64 = 0
    var developer = ActivityContext()
    var contextApp = ""
    var readingContext = false
    var lastContextUpdate = Date.distantPast

    init(hub: ModeHub, store: Store, preferences: UserDefaults) {
        self.hub = hub
        self.store = store
        defaults = preferences
        storage = StorageController(mode: store.mode, preferences: preferences)
        super.init()
        defaults.register(defaults: ["idleMinutes": 3, "startHour": 9, "endHour": 18])
        if professional { foregroundRules = ForegroundTimerRule.load(defaults.data(forKey: "foregroundTimers")) }
        if professional, let data = defaults.data(forKey: "timerAutomations"),
            let actions = try? JSONDecoder().decode([TimerAutomation].self, from:data),
            actions.allSatisfy(\.valid), Set(actions.map(\.event)).count == actions.count {
            timerAutomations = actions
        }
        reload()
        pausedUntil = defaults.object(forKey: "pause") as? Date
        indicator.update(paused:pausedUntil != nil, outside:outsideSchedule)
    }
    func start() {
        enabled = true
        refreshSearch()
        refreshCategories()
        if needsAuth && widgetEnabled { setWidget(false) }
        if preview {
            status = "Preview"
        } else if canRegister && !hub.locked {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                _ = info(app)
            }
        }
        refreshToday()
    }
    weak var temporaryPortal: TemporaryPortal?
    func hideHistory() {
        temporaryPortal?.stop()
        requestedProfile = nil
        requestedTime = nil
        requestedPage = nil
        projectDraft = nil
        unlocked = false
        floating?.close()
        floating = nil
        window?.closeHistorySheets()
        window?.close()
    }
    func disable() {
        enabled = false
        refreshSearch(clear: true)
        if widgetEnabled { setWidget(false) }
        categoryScan?.cancel()
        clock.stop()
        stop("disabled")
        storage.suspend()
        hideHistory()
    }
    @Published var smartReminders = [SmartReminder]()
    var sendingSmartReminder = false
    var smartApp = ""
    var lastSmartCheck = Date.distantPast
    var lastSmartAlert = Date.distantPast
    @Published var rules = PersonalRules()
    @Published var ruleStatus = ""
    var meetingQuiet = false
    var boardAttached: Bool?
    var lastRuleCheck = Date.distantPast
    var periodicBusy = false
    @Published var inventoryEnabled = false
    var inventoryExclusions: Set<String> {
        privateAppIDs.union([ownID, Confidential.id])
            .union(apps.values.filter(\.ignored).map(\.id))
    }
    func observeLaunch(_ info: AppInfo, at url: URL?) {
        guard inventoryEnabled, !professional, !preview, let url, !inventoryExclusions.contains(info.id) else {
            return
        }
        Task {
            let version = await Task.detached(priority: .utility) { InstalledApp.version(at: url) }.value
            guard inventoryEnabled, canRegister, !changingHistory, !hub.locked,
                !inventoryExclusions.contains(info.id)
            else { return }
            attempt { _ = try store.observeVersions([info.id: version], excluding: inventoryExclusions) }
        }
    }
    func reload() {
        attempt {
            apps = Dictionary(uniqueKeysWithValues: try store.apps().map { ($0.id, $0) })
            goals = try store.get("goals", [])
            projects = try store.get("projects", [])
            workdays = try store.get("workdays", [2, 3, 4, 5, 6])
            focus = try store.get("focus", 25)
            mcp = try store.get("mcp", false)
            if professional {
                try refreshPeriodicReports()
                planFeed = try store.planFeed()
                savedPlanGrant = try store.savedPlanSource()
                if let grant = planWatch?.repository, grant.id != savedPlanGrant?.id { endPlanWatch() }
            }
            if !professional {
                smartReminders = try store.smartReminders()
                inventoryEnabled = try store.inventoryLog() != nil
                if let data = defaults.data(forKey: "personalRules"),
                    let value = try? JSONDecoder().decode(PersonalRules.self, from: data), value.valid
                {
                    rules = value
                }
            }
        }
    }
    func attempt(_ body: () throws -> Void) {
        do { try body() } catch { errorMessage = error.localizedDescription }
    }
    func info(_ running: NSRunningApplication) -> AppInfo? {
        guard !changingHistory, let name = running.localizedName, !running.isTerminated else { return nil }
        let rawID = running.bundleIdentifier ?? running.bundleURL?.lastPathComponent ?? name
        let id = windowsApps.trackingID(raw: rawID, name: name)
        let pid = running.processIdentifier
        if rawID != id {
            windowsProcesses[pid] = id
            if !windowsApps.reusedHost(rawID, name: name) {
                let hidden = privateAppIDs
                if apps[rawID]?.ignored == true || (hidden.contains(rawID) && !hidden.contains(id)) { return nil }
            }
        } else if windowsProcesses[pid] != nil {
            windowsProcesses.removeValue(forKey: pid)
        }
        guard id != ownID, running.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            ![
                "com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.dock",
                "com.apple.controlcenter",
            ].contains(id)
        else { return nil }
        if icons[id] == nil, running.isActive, let icon = running.icon {
            icon.size = NSSize(width: 24, height: 24)
            icons[id] = icon
        }
        if let app = apps[id] { return app }
        let suggestion = CategorySuggestion.lookup(rawID, name, url: running.bundleURL)
        var app = AppInfo(id, name, category: suggestion?.category ?? AppInfo.otherApps)
        app.automaticCategory = true
        update(app, resample: false)
        return app
    }
    private func refreshCategories(unresolvedOnly: Bool = false) {
        guard !preview else { return }
        categoryScan?.cancel()
        lastCategoryScan = .now
        let candidates = apps.values.filter {
            $0.usesAutomaticCategory && !$0.ignored && (!unresolvedOnly || $0.needsCategory)
        }
        let db = store
        let scan = Task.detached(priority: .utility) {
            var changes = [String: CategorySuggestion]()
            for app in candidates {
                if Task.isCancelled { break }
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)
                changes[app.id] = CategorySuggestion.automatic(app, url: url)
            }
            return changes
        }
        categoryScan = Task { [weak self] in
            let results = await withTaskCancellationHandler {
                await scan.value
            } onCancel: {
                scan.cancel()
            }
            guard let self, !Task.isCancelled, enabled, !changingHistory else { return }
            let current = candidates.filter { results[$0.id] != nil && apps[$0.id] == $0 }
            if !current.isEmpty {
                let review = CategoryReview(mode: mode, apps: current, seconds: [:])
                attempt {
                    let ids = Set(current.map(\.id))
                    try store.applyCategories(results.filter { ids.contains($0.key) }, review: review)
                    reload()
                    revision += 1
                    refreshToday()
                }
            }
            let measurement = await Task.detached(priority: .utility) { () -> CategoryCheckpoint? in
                let previous = try? db.categoryCheckpoints().last?.date
                guard Date().timeIntervalSince(previous ?? .distantPast) >= 604800 else { return nil }
                return try? db.measureCategories()
            }.value
            if let measurement, !Task.isCancelled, enabled, !changingHistory {
                attempt { try db.recordCategories(measurement) }
            }
        }
    }

    func update(_ app: AppInfo, resample: Bool = true) {
        attempt {
            try store.save(app)
            apps[app.id] = app
            if searchChoices["app/" + app.id] != nil { refreshSearch() }
            if inventoryEnabled && inventoryExclusions.contains(app.id) {
                _ = try store.observeVersions([:], excluding: inventoryExclusions)
            }
            if resample {
                sample()
                revision += 1
                refreshToday()
            }
        }
    }
    var idle: Double {
        CGEventSource.secondsSinceLastEventType(
            .combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
    }
    func stop(_ reason: String, at now: Date = .now, elapsed: Double? = nil) {
        gamepad.stop()
        pendingBrowser = nil
        endPlanWatch()
        feedJob?.cancel()
        deliveryJob?.cancel()
        if widgetEnabled && lastWidget != .distantPast { clearWidget() }
        if !automaticTimer { saveTimer(at: now) }
        if professional {
            if ["restore", "quit", "disabled"].contains(reason) {
                clearEvents()
            } else {
                suspendedEvents = !eventQueue.isEmpty
                skipBlockedEvents(at: now)
            }
        }
        if clock.until != nil { clock.toggle(resample: false) }
        wakeAfter = nil
        invalidateContext()
        if let s = tracker.update(at: now, app: nil, idle: elapsed ?? idle, threshold: 180, reason: reason) {
            if automaticTimer { saveTimer(at: s.end) }
            attempt { try store.save(s) }
        }
        if automaticTimer { saveTimer(at: active?.end ?? now) }
        active = nil
        lastCheckpoint = .distantPast
    }
    func setPause(_ until: Date?) {
        defaults.set(until, forKey: "pause")
        pausedUntil = until
    }
    func pause(_ until: Date?) {
        setPause(until)
        sample()
        refreshToday()
    }
    func sample() { if enabled { hub.sample() } }
    func schedule(_ seconds: Double) { wakeAfter = seconds }
    @Published private(set) var changingHistory = false
    func replaceHistory(with archive: Archive?) async {
        guard !changingHistory else { return }
        changingHistory = true
        projectDraft = nil
        refreshSearch(clear: true)
        if widgetEnabled { setWidget(false) }
        categoryScan?.cancel()
        storage.suspend()
        clock.stop(resample: false)
        stop("restore")
        idleReviews.removeAll()
        defer {
            changingHistory = false
            refreshCategories()
            revision += 1
            sample()
            refreshToday()
        }
        do {
            _ = await pruning?.result
            let db = store
            try await Task.detached(priority: .userInitiated) {
                if let archive { try db.restore(archive) } else { try db.clearHistory() }
            }.value
            if archive != nil { selectedProject = "" }
            if professional { clearTimerAutomations() }
            if !professional {
                rules.shortcutEnabled = false
                defaults.set(try JSONEncoder().encode(rules), forKey: "personalRules")
                defaults.removeObject(forKey: "ruleThreshold")
                defaults.removeObject(forKey: "coachDelivery")
                defaults.removeObject(forKey: "coachCalendar")
                defaults.removeObject(forKey: "coachSnooze")
                defaults.set(Date(), forKey: "ruleReportSince")
                defaults.removeObject(forKey: "ruleLastReport")
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func process(
        now: Date, idle elapsed: Double, allowed: Bool, front: NSRunningApplication?, saving: Bool,
        audio: @autoclosure () -> Presence?, simulated: AppInfo? = nil, scheduled: Bool = false, simulatedPID: pid_t? = nil
    ) {
        wakeAfter = nil
        guard enabled, !preview || simulated != nil, !changingHistory else { return }
        samples += 1
        if scheduled { scheduledSamples += 1 }
        if hub.locked {
            storage.suspend()
            stop("locked", at: now, elapsed: elapsed)
            status = l("Locked", "Bloqueado")
            return
        }
        if let until = pausedUntil {
            if until > now {
                stop("pause", at: now, elapsed: elapsed)
                status = l("Paused", "Pausado")
                if until != .distantFuture { schedule(until.timeIntervalSince(now)) }
                return
            }
            setPause(nil)
        }
        let hours = collectionSchedule
        let previous = boundary
        let edge = scheduleBoundary(hours, at: now)
        let quiet = zone
        let wasQuiet = previousZone
        previousZone = quiet
        let zoneBoundary = quiet == nil ? nil : Calendar.current.dateInterval(of: .hour, for: now)?.end
        let next = [edge, zoneBoundary].compactMap { $0 }.min()
        if let quiet, quiet.includes(now) {
            let hour = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
            let observed = active?.end ?? workTimer?.end
            let finish = wasQuiet == quiet ? (observed.map { max($0, hour) } ?? now) : now
            stop("private", at: finish, elapsed: max(0, elapsed - now.timeIntervalSince(finish)))
            if !outsideSchedule { outsideSchedule = true }
            status = l("Private hours", "Horário privado")
            if let next { schedule(next.timeIntervalSince(now)) }
            return
        }
        let out = hours?.includes(now) == false
        if outsideSchedule != out { outsideSchedule = out }
        if out {
            let cutoff: Date
            if let previous, previous.hours == hours, previous.zone == .current, let edge = previous.next,
                edge <= now, active != nil || workTimer != nil
            {
                cutoff = edge
            } else {
                cutoff = now
            }
            stop("schedule", at: cutoff, elapsed: max(0, elapsed - now.timeIntervalSince(cutoff)))
            status = l("Outside schedule", "Fora do horário")
            if let next { schedule(next.timeIntervalSince(now)) }
            return
        }
        if !automaticTimer, let running = workTimer {
            saveTimer(at: now, finish: now < running.end)
        }
        guard allowed else {
            gamepad.stop()
            pendingBrowser = nil
            suspendedEvents = !eventQueue.isEmpty
            if automaticTimer { saveTimer(at: active?.end ?? now) }
            schedule(3)
            return
        }
        if suspendedEvents {
            skipBlockedEvents(at: now)
            suspendedEvents = false
        }
        let app = simulated ?? front.flatMap(info)
        let eligible = privateApp(app?.ignored == false ? app : nil)
        let game = GamepadActivity.eligible(
            eligible, mode: mode,
            enabled: !preview && defaults.bool(forKey: "gamepadActivity"))
        let elapsed = gamepad.sample(game, at: now, idle: elapsed)
        let threshold = TrackingPolicy.threshold(
            minutes: (eligible?.idleMinutes ?? 0) > 0 ? eligible!.idleMinutes : idleMinutes,
            reader: defaults.bool(forKey: "reading") && (eligible?.idleMinutes ?? 0) == 0, app: eligible?.id)
        let probe =
            eligible != nil && defaults.bool(forKey: "detectMedia") && (rules.quiet || active?.app == eligible?.id)
        let presence = probe ? audio() : nil
        if rules.quiet {
            meetingQuiet = rules.silence(category: eligible?.category, presence: presence)
        }
        let contextual = updateContext(elapsed >= threshold && presence == nil ? nil : eligible, at: now)
        let autoProject = detectedProject.isEmpty ? (eligible?.project ?? "") : detectedProject
        let standardProject = selectedProject.isEmpty ? autoProject : selectedProject
        let project = eligible?.id == Confidential.id ? "" : (clock.activeProject ?? standardProject)
        let closed = tracker.update(
            at: now, app: eligible?.id, idle: elapsed, threshold: threshold,
            project: project, domain: currentDomain, reason: app?.ignored == true ? "ignored" : "switch",
            presence: presence, context: environment(eligible))
        if professional, !eventQueue.isEmpty || eventStop != nil {
            followEvents(current: tracker.current, closed: closed, checkpoint: tracker.checkpoint, at: now)
        }
        if professional, checkingEvent == nil, !foregroundRules.isEmpty || timedApp != nil {
            followForeground(eligible, current: tracker.current, closed: closed, checkpoint: tracker.checkpoint,
                at: now, pid: front?.processIdentifier ?? simulatedPID)
        }
        if !automaticTimer, let running = workTimer {
            if let closed, closed.reason == "idle", awaySince == nil {
                awaySince = max(running.start, closed.end)
            }
            if tracker.isIdle {
                if awaySince == nil { awaySince = max(running.start, now.addingTimeInterval(-elapsed)) }
            } else if awaySince != nil {
                endAbsence(tracker.current?.start ?? now)
            }
        }
        if let closed {
            attempt { try store.save(closed) }
            if window?.isKeyWindow == true { revision += 1 }
        }
        if active != tracker.current { active = tracker.current }
        let oldStatus = status
        let nextStatus = tracker.isIdle ? l("Away", "Ausente") : (eligible?.name ?? l("Waiting", "Aguardando"))
        if oldStatus != nextStatus { status = nextStatus }
        if let snapshot = tracker.checkpoint, now.timeIntervalSince(lastCheckpoint) >= 60 || closed != nil {
            attempt {
                try store.save(snapshot)
                lastCheckpoint = now
            }
        }
        let label = defaults.integer(forKey: "label")
        let floatingTotals = floating != nil && (1...2).contains(defaults.integer(forKey: "floatMetric"))
        let display = !needsAuth && (menuOpen || floatingTotals || label == 1 || label == 3 || label == 4)
        let due = now < lastMenuRefresh || now.timeIntervalSince(lastMenuRefresh) >= 60
        let reminders = dueReminders(at: now)
        if !reminders.needsMenu { startReminders(reminders, at: now) }
        if (display && (closed != nil || oldStatus != status || due))
            || (due && widgetDue(now)) || reminders.needsMenu
        {
            refreshToday()
        }
        if !preview {
            if !smartReminders.isEmpty { checkSmartReminders(at: now) }
            if rules.displays && boardAttached == nil { updateRuleLayout() }
            if hasScheduledRules { runPeriodicRules(at: now) }
            storage.tick(now, db: store)
            if professional && !deliveries.isEmpty { exportDueReports(now) }
            if professional && planFeed != nil { checkPlanFeed(now) }
            if planWatch != nil || savedPlanGrant != nil { checkPlanWatch(now) }
            if now.timeIntervalSince(lastCategoryScan) >= 604800 { refreshCategories(unresolvedOnly: true) }
            if now.timeIntervalSince(lastPrune) >= 86400 {
                UpdateService.shared.checkForUpdates()
                lastPrune = now
                let policy = retentionPolicy
                if policy.active {
                    let database = store
                    let job = Task.detached(priority: .utility) {
                        _ = try database.retention(policy, at: now, apply: true)
                    }
                    pruning = job
                    Task {
                        defer { pruning = nil }
                        do {
                            try await job.value
                            if enabled && !changingHistory { revision += 1 }
                        } catch { errorMessage = error.localizedDescription }
                    }
                }
            }
        }
        let delay = TrackingPolicy.interval(
            away: tracker.isIdle, contextual: contextual, media: probe, saving: saving,
            remaining: presence == nil && elapsed < threshold ? threshold - elapsed : threshold)
        var interval = min(delay, next?.timeIntervalSince(now) ?? delay)
        if let eventStop { interval = min(interval, eventStop.timeIntervalSince(now)) }
        if let start = eventQueue.first?.event.start, start > now {
            interval = min(interval, start.timeIntervalSince(now))
        }
        schedule(interval)
    }
    private func dueReminders(at now: Date) -> ReminderClock.Due {
        guard !preview, defaults.bool(forKey: "notifications") else { return .none }
        return reminderClock.due(
            at: now, allowed: canNotify, personal: !professional, active: active != nil,
            goals: !goals.isEmpty, breaks: defaults.integer(forKey: "breakMinutes") > 0,
            category: rules.suggestBreak, coach: defaults.integer(forKey: "coachDaily") > 0,
            bedtime: defaults.bool(forKey: "restReminder") && defaults.object(forKey: "bedtime") != nil,
            weekly: defaults.bool(forKey: "weekly"),
            costs: defaults.bool(forKey: "renewalNotice") || defaults.bool(forKey: "lowNotice"))
    }
    private func startReminders(_ due: ReminderClock.Due, at now: Date) {
        guard due.any && canNotify else { return }
        reminderClock.begin(due, at: now)
        checkGoals(due)
    }
    func refreshToday() {
        guard !refreshing else {
            wantsRefresh = true
            return
        }
        refreshing = true
        lastMenuRefresh = Date()
        let db = store
        let info = apps
        let windows = windowsApps
        let idle = idleMinutes
        let includeHourly = !needsAuth && defaults.integer(forKey: "label") == 4
        let categoryRule = !professional && rules.suggestBreak && dueReminders(at: lastMenuRefresh).needsMenu
        let chart = menuOpen && !needsAuth && defaults.object(forKey: "quickChart") as? Bool != false
        let minutes = focus
        let now = Date()
        let current = active
        Task {
            defer {
                refreshing = false
                if wantsRefresh {
                    wantsRefresh = false
                    refreshToday()
                }
            }
            do {
                let refreshed = try await Task.detached(priority: .utility) {
                    try db.menu(
                        at: now, current: current, apps: info, focus: minutes, idle: idle, chart: chart,
                        includeHourly: includeHourly, categoryRule: categoryRule, windows: windows)
                }.value
                guard enabled, !changingHistory, !wantsRefresh else { return }
                today = refreshed
                if widgetDue(now) { publishWidget(now) }
                if preview && CommandLine.arguments.contains("--menu-only") { signalPreview("menu") }
                let finished = Date()
                let due = dueReminders(at: finished)
                if due.needsMenu && !professional && rules.suggestBreak && !categoryRule {
                    wantsRefresh = true
                } else {
                    startReminders(due, at: finished)
                }
            } catch { errorMessage = error.localizedDescription }
        }
    }
    func signalPreview(_ surface: String) {
        guard preview, CommandLine.arguments.contains("--check-runtime"), !apps.isEmpty, errorMessage.isEmpty
        else { return }
        FileHandle.standardOutput.write(Data("Chrona preview ready: \(surface)\n".utf8))
    }
    func show() {
        guard enabled, !opening, !hub.locked else { return }
        opening = true
        let request = hub.generation
        Task { [self] in
            defer { opening = false }
            if !preview && needsAuth && !unlocked {
                do {
                    guard
                        try await LAContext().evaluatePolicy(
                            .deviceOwnerAuthentication,
                            localizedReason: l("Open Chrona history", "Abrir o histórico do Chrona"))
                    else { return }
                } catch {
                    errorMessage = error.localizedDescription
                    return
                }
            }
            #if DEBUG
                if preview, let raw = ProcessInfo.processInfo.environment["CHRONA_PAGE"] {
                    requestedPage = Page(rawValue: raw)
                }
            #endif
            guard enabled, request == hub.generation, !hub.locked else {
                projectDraft = nil
                return
            }
            #if DEBUG
                if preview, professional, ProcessInfo.processInfo.environment["CHRONA_PROJECT_DRAFT"] == "1" {
                    defaults.set(true, forKey: "shortcutProjects")
                    _ = stageProject(l("Website redesign", "Redesign do site"))
                }
            #endif
            unlocked = true
            if window == nil {
                let panel = NSWindow(
                    contentViewController: NSHostingController(
                        rootView: Dashboard(model: self).defaultAppStorage(defaults)))
                panel.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
                panel.title = "Chrona · " + mode.title
                panel.titlebarAppearsTransparent = true
                panel.titleVisibility = .hidden
                panel.isMovableByWindowBackground = true
                panel.setContentSize(NSSize(width: 1160, height: 798))
                panel.center()
                panel.isReleasedWhenClosed = false
                if !preview { panel.setFrameAutosaveName("ChronaWorkspace" + mode.namespace) }
                #if DEBUG
                    if preview {
                        switch ProcessInfo.processInfo.environment["CHRONA_SMALL"] {
                        case "1": panel.setContentSize(NSSize(width: 960, height: 678))
                        case "narrow": panel.setContentSize(NSSize(width: 848, height: 650))
                        case "wide": panel.setContentSize(NSSize(width: 1520, height: 930))
                        default: break
                        }
                    }
                #endif
                window = panel
                closeObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification, object: panel, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.temporaryPortal?.stop()
                        self.projectDraft = nil
                        self.unlocked = false
                        if let token = self.closeObserver { NotificationCenter.default.removeObserver(token) }
                        self.closeObserver = nil
                        self.window = nil
                    }
                }
            }
            revision += 1
            if preview && CommandLine.arguments.contains("--check-runtime") {
                window?.orderBack(nil)
            } else {
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
            }
            if !preview { sample() }
            #if DEBUG
                if preview, let window, CommandLine.arguments.contains("--check-runtime"),
                    ProcessInfo.processInfo.environment["CHRONA_KEYS"] != nil
                {
                    try? await Task.sleep(for: .milliseconds(800))
                    await checkPreviewKeys(window)
                    if ProcessInfo.processInfo.environment["CHRONA_SNAPSHOT"] == nil {
                        window.closeHistorySheets()
                        NSApp.terminate(nil)
                        return
                    }
                }
                if preview, let window, let path = ProcessInfo.processInfo.environment["CHRONA_SNAPSHOT"] {
                    try? await Task.sleep(for: .seconds(2))
                    if ProcessInfo.processInfo.environment["CHRONA_PAGE"] == "appAudit" {
                        let host = NSHostingView(rootView: AppAudit(model: self).environment(\.locale, uiLocale))
                        window.contentView = host
                        window.setContentSize(host.fittingSize)
                        try? await Task.sleep(for: .milliseconds(450))
                    }
                    if ProcessInfo.processInfo.environment["CHRONA_PAGE"] == "reviewEditor" {
                        let begin = Calendar.current.startOfDay(for: .now).addingTimeInterval(36123)
                        let previewSession = Session("com.apple.Safari", begin, begin.addingTimeInterval(0.25))
                        let host = NSHostingView(
                            rootView: SessionEditor(model: self, session: previewSession, reviewReason: .veryShort)
                                .environment(\.locale, uiLocale))
                        window.contentView = host
                        window.setContentSize(host.fittingSize)
                        try? await Task.sleep(for: .milliseconds(450))
                    }
                    if ProcessInfo.processInfo.environment["CHRONA_LINKS"] != nil, professional {
                        let project = Project("Review", client: "Orbit Studio", rate: 140, workspace: "Orbit")
                        let rows = [1.0, 2.0, 3.0].compactMap { hours -> Invoice? in
                            let entry = WorkEntry(
                                title: "Review", project: project.id, start: .now,
                                end: Date.now.addingTimeInterval(hours * 3600), billable: true)
                            return try? Invoice(entries: [entry], projects: [project], currency: "BRL")
                        }
                        if let statement = ClientStatement.groups(rows).first {
                            let host = NSHostingView(
                                rootView: ClientPortalView(model: self, statement: statement).environment(
                                    \.locale, uiLocale))
                            window.contentView = host
                            window.setContentSize(host.fittingSize)
                            try? await Task.sleep(for: .milliseconds(450))
                        }
                    }
                    if ProcessInfo.processInfo.environment["CHRONA_PAGE"] == "menuOptions" {
                        let host = NSHostingView(rootView: MenuOptions(model: self).defaultAppStorage(defaults))
                        window.contentView = host
                        window.setContentSize(host.fittingSize)
                        try? await Task.sleep(for: .milliseconds(450))
                    }
                    if ProcessInfo.processInfo.environment["CHRONA_PAGE"] == "popover" {
                        if ProcessInfo.processInfo.environment["CHRONA_PINS"] == "1" {
                            defaults.set(professional ? "tasks,timesheet" : "daily,routine", forKey: "quickPins")
                            defaults.set(false, forKey: "quickClock")
                        }
                        let host = NSHostingView(rootView: QuickView(model: self).defaultAppStorage(defaults))
                        window.contentView = host
                        window.setContentSize(host.fittingSize)
                        try? await Task.sleep(for: .milliseconds(450))
                    }
                    var front = window
                    while let sheet = front.attachedSheet { front = sheet }
                    if let view = front.contentView,
                        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                    {
                        view.cacheDisplay(in: view.bounds, to: bitmap)
                        try? bitmap.representation(using: .png, properties: [:])?.write(
                            to: URL(fileURLWithPath: path))
                    }
                    window.closeHistorySheets()
                    NSApp.terminate(nil)
                }
            #endif
        }
    }
}
