import AppKit
import ChronaCore
#if DEBUG
import CryptoKit
#endif
import IOKit.ps
import SwiftUI

extension TrackingMode {
    var title: String { self == .personal ? l("Personal", "Pessoal") : l("Professional", "Profissional") }
    var symbol: String { self == .personal ? "leaf.fill" : "briefcase.fill" }
    var color: Color { self == .personal ? .sea : .lilac }
}
extension ModeChoice {
    var title: String { self == .both ? l("Both modes", "Ambos os modos") : modes[0].title }
}

/// One process watches macOS. Mode-specific rules, clocks, records and context never leave their Monitor.
@MainActor final class ModeHub: ObservableObject {
    static let shared = ModeHub()
    let preview = CommandLine.arguments.contains("--preview")
    let shortcut = PauseShortcut()
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var lastPowerCheck: TimeInterval = -.infinity
    private(set) var onBattery = false

    private func updatePower() {
        let uptime = ProcessInfo.processInfo.systemUptime
        guard uptime - lastPowerCheck >= 60 else { return }
        lastPowerCheck = uptime
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            onBattery = false
            return
        }
        let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        onBattery = source == kIOPSBatteryPowerValue
    }

    func conservesPower(_ defaults: UserDefaults) -> Bool {
        let system = ProcessInfo.processInfo
        return TrackingPolicy.conservesPower(
            lowPower: system.isLowPowerModeEnabled, thermalPressure: system.thermalState.rawValue >= 2,
            onBattery: onBattery, adapt: defaults.object(forKey: "batterySaver") as? Bool != false)
    }
    private var gate = ActivityGate()
    private var choiceWindow: NSWindow?
    private var previewRoot = URL.temporaryDirectory.appending(path: UUID().uuidString).appending(
        path: "personal.sqlite")
    @Published private(set) var choice: ModeChoice?
    @Published private(set) var selected: TrackingMode = .personal
    @Published private(set) var monitors: [TrackingMode: Monitor] = [:]
    @Published var failure = ""
    @Published var unavailable: TrackingMode?
    var current: Monitor? { monitors[selected] }
    var dual: Bool { choice == .both }
    var all: [Monitor] { TrackingMode.allCases.compactMap { monitors[$0] } }
    var locked: Bool { gate.isBlocked }
    var generation: Int { gate.generation }
    private var initial: ModeChoice? {
        if preview {
            if CommandLine.arguments.contains("--choose-mode") { return nil }
            return CommandLine.arguments.contains("--both")
                ? .both : (CommandLine.arguments.contains("--professional") ? .professional : .personal)
        }
        let exists = FileManager.default.fileExists(atPath:)
        return .initial(
            saved: UserDefaults.standard.string(forKey: "enabledModes"), hasPersonal: exists(Store.location.path),
            hasProfessional: exists(TrackingMode.professional.location().path))
    }
    private init() {
        if !preview { observe() }
        if let initial {
            configure(initial)
            if preview && CommandLine.arguments.contains("--check-runtime")
                && CommandLine.arguments.contains("--exercise-runtime")
            {
                if CommandLine.arguments.contains("--exercise-idle") && CommandLine.arguments.contains("--menu-only") {
                    Task { self.exerciseIdle(from: Date(), scheduled: false) }
                } else {
                    exercisePreview()
                }
            }
            if preview && !CommandLine.arguments.contains("--menu-only")
                && !CommandLine.arguments.contains("--check-modes")
            {
                Task { self.current?.show() }
            }
        }
        if !preview {
            do { try shortcut.enable(UserDefaults.standard.bool(forKey: "hotkey")) } catch {
                failure = error.localizedDescription
            }
        }
    }
    /// Exercise the same foreground transition and checkpoint paths without reading real desktop activity.
    private func exercisePreview() {
        guard preview, !all.isEmpty else { return }
        let dashboard = !CommandLine.arguments.contains("--menu-only")
        let ids = ["com.apple.dt.Xcode", "com.apple.Terminal", "com.apple.Preview"]
        let pulse = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Date()
                self.updatePower()
                for monitor in self.all {
                    let id = ids[monitor.samples % ids.count]
                    guard let app = monitor.apps[id] else { exit(2) }
                    monitor.process(
                        now: now, idle: 0, allowed: true, front: nil, saving: self.conservesPower(monitor.defaults),
                        audio: nil, simulated: app)
                    guard monitor.active?.app == id, monitor.errorMessage.isEmpty else { exit(3) }
                    if dashboard && monitor === self.current { monitor.revision += 1 }
                }
                FileHandle.standardOutput.write(Data("Chrona preview switch\n".utf8))
            }
        }
        RunLoop.main.add(pulse, forMode: .common)
        timer = pulse
    }
    /// Real timers and power state, with synthetic input at 0...20 s and again at 85 s.
    /// This uses only the disposable preview stores. It never observes desktop events.
    private func exerciseIdle(from start: Date, scheduled: Bool) {
        guard preview, !all.isEmpty else { exit(4) }
        let now = scheduled ? Date() : start
        let elapsed = now.timeIntervalSince(start)
        let resumed = elapsed >= 85
        let idle = max(0, elapsed - (resumed ? 85 : 20))
        updatePower()
        for monitor in all {
            if !scheduled {
                monitor.defaults.set(!CommandLine.arguments.contains("--no-adapt"), forKey: "batterySaver")
            }
            guard var app = monitor.apps["com.apple.dt.Xcode"] else { exit(5) }
            app.idleMinutes = 1
            let saving = conservesPower(monitor.defaults)
            monitor.process(
                now: now, idle: idle, allowed: true, front: nil, saving: saving, audio: nil,
                simulated: app, scheduled: scheduled)
            guard monitor.errorMessage.isEmpty, let delay = monitor.wakeAfter else { exit(6) }
            let away = elapsed >= 80 && !resumed
            guard (monitor.active == nil) == away else { exit(7) }
            if away && delay != (saving ? 15 : 8) { exit(8) }
            let line = "poll \(monitor.mode.rawValue) \(elapsed) \(onBattery) \(saving) \(away) \(delay)\n"
            FileHandle.standardOutput.write(Data(line.utf8))
            if resumed {
                guard let active = monitor.active, active.app == app.id,
                    abs(active.start.timeIntervalSince(start) - 85) < 0.001,
                    let rows = try? monitor.store.dashboard(DateInterval(start: start, end: now)).sessions,
                    rows.contains(where: {
                        $0.app == app.id && $0.reason == "idle" && abs($0.start.timeIntervalSince(start)) < 0.001
                            && abs($0.seconds - 20) < 0.001
                    })
                else { exit(9) }
            }
        }
        if resumed {
            FileHandle.standardOutput.write(Data("Chrona preview idle verified\n".utf8))
            exit(0)
        }
        scheduleNext { $0.exerciseIdle(from: start, scheduled: true) }
    }
    func cancelChoice() { choiceWindow?.close() }
    func presentChoice() {
        guard !locked else { return }
        choiceWindow?.close()
        do {
            let host = NSHostingController(rootView: ModeChooser(hub: self))
            let panel = NSWindow(contentViewController: host)
            panel.styleMask = [.titled, .closable, .fullSizeContentView]
            panel.titlebarAppearsTransparent = true
            panel.titleVisibility = .hidden
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.center()
            choiceWindow = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        choiceWindow?.makeKeyAndOrderFront(nil)
        #if DEBUG
            if preview, let path = ProcessInfo.processInfo.environment["CHRONA_SNAPSHOT"] {
                Task {
                    try? await Task.sleep(for: .milliseconds(800))
                    if let view = choiceWindow?.contentView,
                        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                    {
                        view.cacheDisplay(in: view.bounds, to: image)
                        try? image.representation(using: .png, properties: [:])?.write(
                            to: URL(fileURLWithPath: path))
                    }
                    NSApp.terminate(nil)
                }
            }
        #endif
    }
    func choose(_ next: ModeChoice) {
        guard !locked else { return }
        configure(next)
        if choice == next && failure.isEmpty {
            choiceWindow?.close()
            current?.show()
        }
    }
    private func configure(_ next: ModeChoice) {
        let prefs = UserDefaults.standard
        let removed = all.filter { !next.modes.contains($0.mode) }
        guard !removed.contains(where: { $0.changingHistory || !$0.storage.busy.isEmpty }) else {
            failure = l("Wait for the current data transfer to finish.", "Aguarde a transferência em andamento.")
            return
        }
        unavailable = nil
        do {
            var ready = [TrackingMode: Monitor]()
            for mode in next.modes {
                if let existing = monitors[mode] {
                    ready[mode] = existing
                    continue
                }
                let db: Store
                if preview {
                    let url = mode.location(relativeTo: previewRoot)
                    let fresh = !FileManager.default.fileExists(atPath: url.path)
                    db = try Store(url: url, mode: mode)
                    if fresh { try Demo.seed(db) }
                } else {
                    do { db = try StorageRoute(mode: mode).open() }
                    catch { unavailable = mode; throw error }
                }
                let preferences: UserDefaults
                if preview {
                    preferences = UserDefaults(
                        suiteName: ownID + ".preview." + previewRoot.deletingLastPathComponent().lastPathComponent
                            + mode.namespace)!
                } else {
                    preferences = mode == .personal ? .standard : UserDefaults(suiteName: ownID + mode.namespace)!
                }
                let nextMonitor = Monitor(hub: self, store: db, preferences: preferences)
                try nextMonitor.handleArrival()
                ready[mode] = nextMonitor
            }
            for old in removed {
                try old.store.revoke(nil)
                if old.mcp {
                    try old.store.set("mcp", false)
                    old.mcp = false
                }
                old.disable()
            }
            if choice == nil {
                selected = TrackingMode(rawValue: prefs.string(forKey: "menuMode") ?? "") ?? .personal
                if preview && CommandLine.arguments.contains("--professional") { selected = .professional }
            }
            if !next.modes.contains(selected) { selected = next.modes[0] }
            monitors = ready
            choice = next
            if !preview {
                prefs.set(next.rawValue, forKey: "enabledModes")
                prefs.set(selected.rawValue, forKey: "menuMode")
            }
            failure = ""
            for monitor in all where !monitor.enabled { monitor.start() }
            sample()
        } catch {
            if let mode = unavailable {
                failure = mode.title + " · " + l("Cannot open the database. Mount the drive or image and retry.", "Não foi possível abrir o banco. Monte o volume ou imagem e tente de novo.")
            } else { failure = error.localizedDescription }
        }
    }
    func select(_ mode: TrackingMode, open: Bool = false) {
        guard let monitor = monitors[mode], !locked else { return }
        selected = mode
        if !preview { UserDefaults.standard.set(mode.rawValue, forKey: "menuMode") }
        if open { monitor.show() }
    }
    func open(_ page: Page? = nil) {
        guard let current else {
            presentChoice()
            return
        }
        if let page { current.request(page) }
        current.show()
    }
    func pauseAll(_ until: Date?) {
        for monitor in all {
            if let until, let existing = monitor.pausedUntil, existing >= until { continue }
            monitor.setPause(until)
        }
        sample()
        for monitor in all { monitor.refreshToday() }
    }
    func togglePause() {
        if all.allSatisfy({ $0.pausedUntil != nil }) { pauseAll(nil) } else { pauseAll(.distantFuture) }
    }
    func sample() { sample(scheduled: false) }
    private func sample(scheduled: Bool) {
        guard !preview else { return }
        timer?.invalidate()
        let now = Date()
        let idle = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        let allowed = gate.allowsTracking(at: now, idle: idle)
        let front = allowed ? NSWorkspace.shared.frontmostApplication : nil
        updatePower()
        lazy var audio = front.flatMap { ForegroundAudio.signal($0.processIdentifier) }
        for monitor in all {
            monitor.process(
                now: now, idle: idle, allowed: allowed, front: front, saving: conservesPower(monitor.defaults),
                audio: audio, scheduled: scheduled)
        }
        scheduleNext { $0.sample(scheduled: true) }
    }
    private func scheduleNext(_ action: @escaping @MainActor @Sendable (ModeHub) -> Void) {
        guard let seconds = all.compactMap(\.wakeAfter).min() else { return }
        let next = Timer(timeInterval: max(0.25, seconds), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        next.tolerance = min(1, seconds * 0.03)
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
    private func register(_ app: NSRunningApplication) {
        guard !gate.isBlocked else { return }
        for monitor in all where monitor.canRegister {
            if let info = monitor.info(app) {
                monitor.observeLaunch(info, at: app.bundleURL)
                monitor.focusOnLaunch(info)
                if monitor.armBrowser(info, pid: app.processIdentifier, now: .now), app.isActive {
                    monitor.sample()
                }
            }
        }
    }
    func observe() {
        let ws = NSWorkspace.shared.notificationCenter
        func listen(
            _ center: NotificationCenter, _ name: Notification.Name, _ action: @MainActor @escaping () -> Void
        ) {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { action() }
                })
        }
        listen(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            guard let self else { return }
            for monitor in self.all where monitor.rules.displays {
                if monitor.rulesAllowed { monitor.updateRuleLayout() } else { monitor.boardAttached = nil }
            }
        }
        listen(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] in self?.sample() }
        observers.append(
            ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) {
                [weak self] event in
                guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                    app.activationPolicy == .regular
                else { return }
                MainActor.assumeIsolated { _ = self?.register(app) }
            })
        observers.append(
            ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
                [weak self] event in
                guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let rawID = app.bundleIdentifier ?? app.bundleURL?.lastPathComponent ?? app.localizedName
                    var resample = rawID == nil
                    for monitor in self.all {
                        let pid = app.processIdentifier
                        guard let id = monitor.windowsProcesses.removeValue(forKey: pid) ?? rawID else { continue }
                        if monitor.professional {
                            if monitor.sessionPID == pid && monitor.timedApp == id { resample = true }
                            monitor.browserQuit(id, pid: pid, now: Date())
                        }
                        if monitor.icons[id] != nil { monitor.icons.removeValue(forKey: id) }
                        if monitor.active?.app == id || monitor.active?.app == Confidential.id { resample = true }
                    }
                    if resample { self.sample() }
                }
            })
        let distributed = DistributedNotificationCenter.default()
        observers.append(
            distributed.addObserver(forName: Notification.Name(ownID + ".domain"), object: nil, queue: .main) {
                [weak self] event in
                guard let packet = event.object as? String else { return }
                MainActor.assumeIsolated { for monitor in self?.all ?? [] { monitor.receiveDomain(packet) } }
            })
        func pair(_ center: NotificationCenter, _ off: Notification.Name, _ on: Notification.Name, _ key: String) {
            listen(center, off) { [weak self] in
                guard let self else { return }
                gate.suspend(key)
                choiceWindow?.close()
                for monitor in all { monitor.hideHistory() }
                sample()
            }
            listen(center, on) { [weak self] in
                guard let self else { return }
                gate.resume(key, at: Date())
                sample()
            }
        }
        pair(ws, NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, "sleep")
        pair(ws, NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "screen")
        pair(
            ws, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
            "user")
        pair(
            distributed, Notification.Name("com.apple.screenIsLocked"),
            Notification.Name("com.apple.screenIsUnlocked"), "lock")
        listen(NotificationCenter.default, NSApplication.willTerminateNotification) { [weak self] in
            for monitor in self?.all ?? [] { monitor.stop("quit") }
            UpdateService.shared.finishUpdate()
        }
        listen(NotificationCenter.default, .NSProcessInfoPowerStateDidChange) { [weak self] in
            self?.lastPowerCheck = -.infinity
            self?.sample()
        }
        listen(NotificationCenter.default, ProcessInfo.thermalStateDidChangeNotification) { [weak self] in
            self?.sample()
        }
        listen(NotificationCenter.default, .NSSystemTimeZoneDidChange) { [weak self] in self?.sample() }
        listen(NotificationCenter.default, .NSSystemClockDidChange) { [weak self] in self?.sample() }
        listen(NotificationCenter.default, .NSCalendarDayChanged) { [weak self] in
            for monitor in self?.all ?? [] { monitor.refreshToday() }
            self?.sample()
        }
    }
}

#if DEBUG
    extension ModeHub {
        /// Deliver nested sleep, screen lock and user-switch transitions to the real monitors.
        private func checkEventTimers(_ work: Monitor, base: Date) throws {
            let app = AppInfo("test.call", "Call")
            func visit(_ offset: Double, idle: Double = 0) {
                work.process(
                    now: base.addingTimeInterval(offset), idle: idle, allowed: true, front: nil,
                    saving: false, audio: nil, simulated: app)
            }
            func schedule(_ start: Double, _ end: Double) {
                let event = WorkEntry(
                    title: "Scheduled", project: "Atlas", start: base.addingTimeInterval(start),
                    end: base.addingTimeInterval(end))
                work.eventQueue = [EventTimer(event: event, calendar: "sample", item: "one")]
                work.verifiedEvent = event.id
            }
            schedule(750, 800)
            visit(749)
            guard work.workTimer == nil, work.eventQueue.count == 1 else { throw HistoryError.invalid }
            visit(752)
            guard work.workTimer?.title == "Scheduled", work.workTimer?.billable == false,
                work.eventQueue.isEmpty else { throw HistoryError.invalid }
            visit(810)
            guard work.workTimer == nil, work.eventStop == nil,
                try work.store.workEntries().last?.seconds == 48 else { throw HistoryError.invalid }
            schedule(830, 850)
            work.beginWork("Own", project: "", at: base.addingTimeInterval(820), manual: true)
            visit(832)
            guard work.workTimer?.title == "Own", work.eventQueue.isEmpty else { throw HistoryError.invalid }
            work.saveTimer(at: base.addingTimeInterval(840), manual: true)
            schedule(860, 900)
            visit(893)
            guard work.workTimer == nil, work.eventQueue.isEmpty else { throw HistoryError.invalid }
            schedule(910, 1180)
            visit(910)
            visit(920)
            visit(1110, idle: 190)
            guard work.workTimer == nil, try work.store.workEntries().last?.seconds == 10,
                work.idleReviews.isEmpty else { throw HistoryError.invalid }
            schedule(1130, 1150)
            work.stop("locked", at: base.addingTimeInterval(1120), elapsed: 0)
            visit(1135)
            guard work.workTimer == nil, work.eventQueue.isEmpty else { throw HistoryError.invalid }
            schedule(1150, 1170)
            work.stop("disabled", at: base.addingTimeInterval(1140), elapsed: 0)
            guard work.eventQueue.isEmpty, work.verifiedEvent == nil else { throw HistoryError.invalid }
        }

        private func checkForegroundTimers(_ work: Monitor, app: AppInfo, base: Date) throws {
            let rule = ForegroundTimerRule(app: app.id, title: "Design", project: "Atlas")
            work.foregroundRules = [rule]
            work.defaults.set(try JSONEncoder().encode([rule]), forKey: "foregroundTimers")
            work.defaults.set(3, forKey: "idleMinutes")
            func visit(_ offset: Double, _ idle: Double = 0, other: Bool = false) {
                work.process(
                    now: base.addingTimeInterval(offset), idle: idle, allowed: true, front: nil,
                    saving: false, audio: nil, simulated: other ? AppInfo("test.other", "Other") : app)
            }
            visit(100)
            guard work.timedApp == app.id, work.workTimer?.billable == false,
                work.workTimer?.project == "Atlas" else { throw HistoryError.invalid }
            visit(170, 5)
            guard work.workTimer?.seconds == 65 else { throw HistoryError.invalid }
            visit(240, 75)
            visit(350, 185)
            guard work.workTimer == nil, work.idleReviews.isEmpty,
                try work.store.workEntries().last?.seconds == 65 else { throw HistoryError.invalid }
            visit(370, 5)
            visit(380, other: true)
            guard work.workTimer == nil, try work.store.workEntries().last?.seconds == 15 else {
                throw HistoryError.invalid
            }
            visit(390)
            work.saveTimer(at: base.addingTimeInterval(400), manual: true)
            visit(410)
            guard work.workTimer == nil else { throw HistoryError.invalid }
            visit(420, other: true)
            visit(430)
            visit(450)
            visit(640, 5)
            guard work.workTimer?.start == base.addingTimeInterval(635),
                try work.store.workEntries().last?.seconds == 20 else { throw HistoryError.invalid }
            work.stop("locked", at: base.addingTimeInterval(650), elapsed: 0)
            work.defaults.set([app.id], forKey: "privateApps")
            visit(660)
            guard work.workTimer == nil else { throw HistoryError.invalid }
            work.defaults.set([], forKey: "privateApps")
            work.beginWork("Manual", project: "", at: base.addingTimeInterval(670), manual: true)
            visit(680)
            visit(690, other: true)
            guard work.workTimer?.title == "Manual", work.timedApp == nil else { throw HistoryError.invalid }
            work.saveTimer(at: base.addingTimeInterval(700), manual: true)
            visit(710)
            work.stop("disabled", at: base.addingTimeInterval(720), elapsed: 0)
            let rows = try work.store.workEntries().filter { $0.title == rule.title }
            guard rows.map(\.seconds) == [65, 15, 10, 20, 15, 10] else { throw HistoryError.invalid }
        }

        private func checkBrowserSessions(_ work: Monitor, base: Date) throws {
            let browser = AppInfo("com.apple.Safari", "Browser")
            let editor = AppInfo("test.edit", "Editor")
            let rule = ForegroundTimerRule(app: browser.id, title: "Research", project: "", spansApps: true)
            try work.store.save(browser)
            try work.store.save(editor)
            work.apps[browser.id] = browser
            work.apps[editor.id] = editor
            work.foregroundRules = [rule]
            func tick(_ offset: Double, _ app: AppInfo, _ pid: pid_t) {
                work.process(now: base.addingTimeInterval(offset), idle: 0, allowed: true, front: nil, saving: false,
                    audio: nil, simulated: app, simulatedPID: pid)
            }
            func open(_ offset: Double) -> Bool {
                work.armBrowser(browser, pid: 15, now: base.addingTimeInterval(offset))
            }
            tick(0, browser, 15)
            guard work.workTimer == nil, open(1) else { throw HistoryError.invalid }
            tick(2, editor, 23)
            tick(3, browser, 16)
            guard work.workTimer == nil else { throw HistoryError.invalid }
            tick(12, browser, 15)
            guard work.workTimer == nil, work.pendingBrowser == nil, open(13) else { throw HistoryError.invalid }
            tick(14, browser, 15)
            tick(17, editor, 23)
            work.browserQuit(browser.id, pid: 16, now: base.addingTimeInterval(18))
            guard work.sessionPID == 15, work.workTimer?.title == "Research", work.active?.app == editor.id,
                work.workTimer?.billable == false, !open(19) else { throw HistoryError.invalid }
            work.browserQuit(browser.id, pid: 15, now: base.addingTimeInterval(20))
            guard work.workTimer == nil, work.sessionPID == nil, work.active?.app == editor.id,
                try work.store.workEntries().last?.seconds == 6 else { throw HistoryError.invalid }
            tick(21, browser, 15)
            guard work.workTimer == nil, open(22) else { throw HistoryError.invalid }
            tick(23, browser, 15)
            work.saveTimer(at: base.addingTimeInterval(25), manual: true)
            tick(26, editor, 23)
            tick(27, browser, 15)
            guard work.workTimer == nil, open(28) else { throw HistoryError.invalid }
            tick(29, browser, 15)
            work.defaults.set([editor.id], forKey: "privateApps")
            tick(31, editor, 23)
            guard work.workTimer == nil, work.sessionPID == nil else { throw HistoryError.invalid }
            work.defaults.set([], forKey: "privateApps")
            guard open(32) else { throw HistoryError.invalid }
            work.stop("locked", at: base.addingTimeInterval(33), elapsed: 0)
            tick(34, browser, 15)
            guard work.workTimer == nil, work.pendingBrowser == nil else { throw HistoryError.invalid }
            guard open(35) else { throw HistoryError.invalid }
            work.browserQuit(browser.id, pid: 15, now: base.addingTimeInterval(36))
            tick(37, browser, 15)
            guard work.workTimer == nil, work.pendingBrowser == nil else { throw HistoryError.invalid }
            guard open(38) else { throw HistoryError.invalid }
            var ignored = editor
            ignored.ignored = true
            tick(39, ignored, 23)
            tick(40, browser, 15)
            guard work.workTimer == nil, work.pendingBrowser == nil else { throw HistoryError.invalid }
            work.stop("disabled", at: base.addingTimeInterval(41), elapsed: 0)
        }

        private func checkProjectDrafts(_ home: Monitor, _ work: Monitor) throws {
            let before = work.projects
            let key = Permission.shortcutProjects.rawValue
            guard !work.stageProject("Draft") else { throw HistoryError.invalid }
            home.defaults.set(true, forKey: key)
            work.defaults.set(true, forKey: key)
            defer {
                for monitor in [home, work] { monitor.defaults.removeObject(forKey: key) }
            }
            guard !home.granted(.shortcutProjects), !home.stageProject("Draft"),
                work.granted(.shortcutProjects), !work.stageProject("  "),
                !work.stageProject("one\ntwo"), !work.stageProject(String(repeating: "A", count: 121))
            else { throw HistoryError.invalid }
            work.setPause(.distantFuture)
            guard !work.stageProject("Paused") else { throw HistoryError.invalid }
            work.setPause(nil)
            work.defaults.set(true, forKey: "protect")
            guard !work.stageProject("Protected") else { throw HistoryError.invalid }
            work.defaults.set(false, forKey: "protect")
            guard work.stageProject("  Revisão  "), !work.stageProject("Replace"),
                work.projectDraft?.name == "Revisão", work.projects == before, current === home
            else { throw HistoryError.invalid }
            work.hideHistory()
            guard work.projectDraft == nil, work.projects == before else { throw HistoryError.invalid }
        }

        private func checkWake(_ home: Monitor, _ work: Monitor, app: AppInfo) throws {
            guard preview, all.count == 2 else { throw HistoryError.invalid }
            let origin = Date(timeIntervalSince1970: 1_700_000_000)
            let portal = TemporaryPortal()
            let project = Project("Local review", client: "Preview", rate: 60)
            let entry = WorkEntry(title: "Example", project: project.id, start: origin,
                                  end: origin.addingTimeInterval(600), billable: true)
            let invoice = try Invoice(entries: [entry], projects: [project], currency: "BRL")
            guard let statement = ClientStatement.groups([invoice]).first else { throw HistoryError.invalid }
            try portal.start(statement: statement, portuguese: true, projects: false, payments: false, seconds: 60)
            work.temporaryPortal = portal
            defer { portal.stop() }
            for cycle in 0..<12 {
                let base = origin.addingTimeInterval(Double(cycle * 86400))
                func sampleAt(_ seconds: Double, idle: Double = 0, scheduled: Bool = false) {
                    let time = base.addingTimeInterval(seconds)
                    let allowed = gate.allowsTracking(at: time, idle: idle)
                    for monitor in all {
                        monitor.process(
                            now: time, idle: idle, allowed: allowed, front: nil, saving: cycle % 2 == 0,
                            audio: nil, simulated: app, scheduled: scheduled)
                    }
                }
                let counts = all.map(\.scheduledSamples)
                sampleAt(0)
                work.beginWork("Synthetic timer", project: "", at: base)
                sampleAt(20, scheduled: true)
                guard all.map(\.scheduledSamples) == counts.map({ $0 + 1 }) else { throw HistoryError.invalid }
                let keys = ["lock", "sleep", "screen", "user"]
                for key in keys { gate.suspend(key) }
                for monitor in all { monitor.hideHistory() }
                sampleAt(30)
                guard locked, !portal.active, work.workTimer == nil, all.allSatisfy({ $0.active == nil && !$0.unlocked }) else {
                    throw HistoryError.invalid
                }
                let wake = base.addingTimeInterval(28800)
                let order = cycle % 2 == 0 ? keys : Array(keys.reversed())
                for key in order.dropLast() {
                    gate.resume(key, at: wake)
                    sampleAt(28800)
                    guard locked, all.allSatisfy({ $0.active == nil }) else { throw HistoryError.invalid }
                }
                gate.resume(order.last!, at: wake)
                sampleAt(28801, idle: 30)
                guard !locked, all.allSatisfy({ $0.active == nil && $0.wakeAfter == 3 }) else {
                    throw HistoryError.invalid
                }
                sampleAt(28810)
                for monitor in all {
                    guard monitor.active?.start == base.addingTimeInterval(28810) else { throw HistoryError.invalid }
                    monitor.stop("quit", at: base.addingTimeInterval(28850), elapsed: 0)
                }
            }
            let expected = Array(repeating: [30.0, 40.0], count: 12).flatMap { $0 }
            guard try home.store.history().sessions.map(\.seconds) == expected,
                  try work.store.history().sessions.map(\.seconds) == expected,
                  try work.store.workEntries().map(\.seconds) == Array(repeating: 30.0, count: 12)
            else { throw HistoryError.invalid }
            for monitor in all { try monitor.store.clearHistory() }
        }

        private func checkWindowsPrivacy(_ home: Monitor, _ work: Monitor) throws {
            let key = Permission.gamepadActivity.rawValue
            guard !home.granted(.gamepadActivity), !work.granted(.gamepadActivity) else { throw HistoryError.invalid }
            home.defaults.set(true, forKey: key)
            work.defaults.set(true, forKey: key)
            defer { for monitor in [home, work] { monitor.defaults.removeObject(forKey: key) } }
            guard home.granted(.gamepadActivity), !work.granted(.gamepadActivity) else { throw HistoryError.invalid }
            let unlocked = home.unlocked
            home.unlocked = true
            defer { home.unlocked = unlocked }
            try home.revokePermission(.gamepadActivity)
            guard !home.granted(.gamepadActivity) else { throw HistoryError.invalid }
            let name = "SkyRacers.exe"
            let original = home.apps
            defer {
                home.defaults.removeObject(forKey: "privateApps")
                home.apps = original
            }
            for id in [name, "wine"] {
                var game = AppInfo(id, name, category: "Games")
                game.automaticCategory = true
                home.apps[id] = game
            }
            home.defaults.set(["wine"], forKey: "privateApps")
            let index = home.windowsApps
            guard index.trackingID(raw: "wine", name: name) == name,
                home.privateAppIDs == [name, "wine"], home.inventoryExclusions.contains(name),
                work.privateAppIDs.isEmpty, work.windowsApps.aliases.isEmpty,
                index.reusedHost("wine", name: "Planets.exe"),
                !home.privateAppIDs.contains(index.trackingID(raw: "wine", name: "Planets.exe")),
                !index.reusedHost("wine", name: "Wine")
            else { throw HistoryError.invalid }
        }

        /// Exercise the actual mode lifecycle with synthetic events, isolated preferences and temporary files.
        func checkIsolation() throws {
            guard preview, choice == .personal, let home = current else { throw HistoryError.invalid }
            let workURL = TrackingMode.professional.location(relativeTo: previewRoot)
            guard !FileManager.default.fileExists(atPath: workURL.path) else { throw HistoryError.invalid }
            configure(.both)
            guard let work = monitors[.professional], monitors[.personal] === home else {
                throw HistoryError.invalid
            }
            for monitor in all { try monitor.store.clearHistory() }
            try checkWindowsPrivacy(home, work)
            let app = AppInfo("fiction.app", "Sample")
            try home.store.save(app)
            try work.store.save(app)
            try AtlasSnapshot.checkValues()
            try checkProjectDrafts(home, work)
            try checkWake(home, work, app: app)
            home.reload()
            home.setSearch("app/" + app.id, enabled: true)
            guard let token = home.searchChoices["app/" + app.id] else { throw HistoryError.invalid }
            let route = home.searchDomain + "." + token
            guard home.searchRoute(route)?.1 == app.id, work.searchRoute(route) == nil,
                !home.spokenAllowed else { throw HistoryError.invalid }
            home.defaults.set([app.id], forKey: "privateApps")
            home.refreshSearch()
            guard home.searchChoices.isEmpty, home.searchRoute(route) == nil else { throw HistoryError.invalid }
            home.defaults.set([], forKey: "privateApps")
            home.setSearch("overview", enabled: true)
            home.defaults.set(true, forKey: "protect")
            home.refreshSearch()
            guard home.searchChoices.isEmpty else { throw HistoryError.invalid }
            home.defaults.set(false, forKey: "protect")
            work.setSearch("timesheet", enabled: true)
            _ = try work.store.grant("Synthetic", scopes: [.totals], days: 1, lifetime: 1)
            var dstCalendar = Calendar(identifier: .gregorian)
            dstCalendar.timeZone = TimeZone(identifier: "America/New_York")!
            let afterDST = dstCalendar.date(from: DateComponents(year: 2025, month: 3, day: 10, hour: 12))!
            guard SpokenRange.yesterday.interval(at: afterDST, calendar: dstCalendar).duration == 23 * 3600,
                SpokenRange.today.interval(at: afterDST, calendar: dstCalendar).duration == 12 * 3600 else {
                throw HistoryError.invalid
            }
            let now = Date().addingTimeInterval(-600)
            func emit(_ delta: Double) {
                for monitor in all {
                    monitor.process(
                        now: now.addingTimeInterval(delta), idle: 0, allowed: true, front: nil, saving: false,
                        audio: nil, simulated: app)
                }
            }
            guard DesktopLink(URL(string: "chrona://applications/yesterday")!, now: afterDST, calendar: dstCalendar)?.day?.duration == 23 * 3600,
                  DesktopLink(URL(string: "chrona://timeline/today")!)?.page == .timeline,
                  DesktopLink(URL(string: "chrona://focus")!)?.page == .focus,
                  DesktopLink(URL(string: "chrona://settings")!) == nil,
                  DesktopLink(URL(string: "chrona://overview?mode=personal")!) == nil else { throw HistoryError.invalid }
            home.defaults.set(11, forKey: "idleMinutes")
            guard work.idleMinutes == 3 else { throw HistoryError.invalid }
            home.beginWork("Hidden", project: "", at: now)
            work.beginWork("Review draft", project: "Office", billable: true, at: now)
            work.beginWork("Duplicate", project: "", at: now)
            guard home.workTimer == nil, work.workTimer?.title == "Review draft" else {
                throw HistoryError.invalid
            }
            work.selectedProject = "Office"
            emit(0)
            let original = home.active?.id
            select(.professional)
            guard home.active?.id == original, home.active?.project == "", work.active?.project == "Office",
                original != work.active?.id
            else { throw HistoryError.invalid }
            work.setPause(.distantFuture)
            emit(40)
            guard work.workTimer == nil, try work.store.workEntries().map(\.seconds) == [40],
                work.active == nil, home.active?.id == original
            else { throw HistoryError.invalid }
            pauseAll(Date().addingTimeInterval(60))
            guard work.pausedUntil == .distantFuture else { throw HistoryError.invalid }
            pauseAll(nil)
            emit(70)
            pauseAll(.distantFuture)
            emit(100)
            guard try work.store.history().sessions.map(\.seconds) == [40, 30],
                try home.store.history().sessions.map(\.seconds) == [100]
            else { throw HistoryError.invalid }
            work.setPause(nil)
            work.beginWork("Checkpoint", project: "", at: now.addingTimeInterval(105))
            work.saveTimer(at: now.addingTimeInterval(170), finish: false)
            work.saveTimer(at: now.addingTimeInterval(195))
            guard try work.store.workEntries().map(\.seconds) == [40, 90] else { throw HistoryError.invalid }
            let tasks = try work.store.workEntries()
            guard tasks.first?.billable == true, tasks.last?.billable == false,
                !Page.groups(professional: false).flatMap(\.pages).contains(where: {
                    [.tasks, .planning, .timesheet].contains($0)
                })
            else { throw HistoryError.invalid }
            let pdf = try workPDF(
                "Sample", subtitle: "Synthetic", lines: Array(repeating: "Project · 30 min", count: 70))
            guard let provider = CGDataProvider(data: pdf as CFData), let document = CGPDFDocument(provider),
                document.numberOfPages > 1
            else { throw HistoryError.invalid }
            // Check an untitled timer across a checkpoint and a simulated return from idle.
            work.unlocked = true
            let firstPage = try PlanImport(data: Data("[]".utf8), source: .github)
            for reason in ["close", "locked", "pause"] {
                let watch = try PlanWatch(store: work.store, first: firstPage, token: "", database: "test/repository")
                work.planWatch = watch
                if reason == "close" {
                    work.unlocked = false
                    work.unlocked = true
                } else { work.stop(reason, at: now.addingTimeInterval(198), elapsed: 0) }
                guard work.planWatch == nil && watch.latest == nil else { throw HistoryError.invalid }
            }
            work.beginWork("  ", project: "", at: now.addingTimeInterval(200))
            guard let timed = work.workTimer, !timed.title.isEmpty, timed.billable == false,
                !Page.groups(professional: true).flatMap(\.pages).contains(.routine)
            else { throw HistoryError.invalid }
            func workSample(_ delta: Double, _ idle: Double) {
                work.process(
                    now: now.addingTimeInterval(delta), idle: idle, allowed: true, front: nil, saving: false,
                    audio: nil, simulated: app)
            }
            workSample(200, 0)
            workSample(220, 0)
            workSample(410, 190)
            workSample(450, 0)
            work.stop("pause", at: now.addingTimeInterval(470), elapsed: 0)
            guard let review = work.idleReviews.first, abs(review.seconds - 230) < 0.01 else {
                throw HistoryError.invalid
            }
            work.resolveIdle(review, discard: true)
            guard work.idleReviews.isEmpty,
                try work.store.workEntries().suffix(2).allSatisfy({ abs($0.seconds - 20) < 0.01 })
            else { throw HistoryError.invalid }
            for row in try work.store.workEntries().suffix(2) { try work.store.deleteWork(row) }
            try work.store.remove(DateInterval(start: now.addingTimeInterval(199), duration: 300))
            // Deliver a late timer callback one second past a scheduled stop.
            let calendar = Calendar.current
            let midnight = calendar.startOfDay(for: .now)
            let edge = calendar.date(byAdding: .day, value: 1, to: midnight)!
            work.defaults.set(true, forKey: "scheduledTracking")
            work.defaults.set(0, forKey: "startHour")
            work.defaults.set(24, forKey: "endHour")
            work.workdays = [calendar.component(.weekday, from: midnight)]
            work.setPause(nil)
            let offset = edge.timeIntervalSince(now)
            emit(offset - 30)
            guard work.active != nil, home.active == nil else { throw HistoryError.invalid }
            emit(offset + 1)
            guard work.outsideSchedule, work.active == nil, try work.store.history().sessions.last?.seconds == 30,
                try home.store.history().sessions.count == 1
            else { throw HistoryError.invalid }
            // A private app must not leak even an explicit project or activity label.
            work.defaults.set(false, forKey: "scheduledTracking")
            work.defaults.set([app.id], forKey: "privateApps")
            work.defaults.set(true, forKey: "focusLabels")
            work.defaults.set("Confidential", forKey: "focusLabel")
            emit(offset + 2)
            guard work.active?.app == Confidential.id, work.active?.project == "", work.active?.domain == "",
                work.active?.context == nil
            else { throw HistoryError.invalid }
            work.projects = [Project("Atlas", client: "", rate: 0)]
            work.clock.start(work, seconds: 1500)
            work.clock.link("Atlas", in: work)
            emit(offset + 3)
            guard work.clock.activeProject == "Atlas", work.active?.project == "" else {
                throw HistoryError.invalid
            }
            work.defaults.set(true, forKey: "privateHours")
            work.defaults.set(0, forKey: "privateFrom")
            work.defaults.set(8, forKey: "privateTo")
            emit(offset + 12)
            guard work.outsideSchedule, work.active == nil, work.clock.held != nil, home.clock.held == nil else {
                throw HistoryError.invalid
            }
            work.mcp = true
            try work.store.set("mcp", true)
            configure(.personal)
            guard work.searchChoices.isEmpty, try work.store.clients().isEmpty else { throw HistoryError.invalid }
            guard !work.enabled, monitors[.professional] == nil, current === home,
                try !work.store.get("mcp", false)
            else { throw HistoryError.invalid }
            configure(.professional)
            guard !home.enabled, let restored = current, restored.mode == .professional,
                try restored.store.history().sessions.count == 4
            else { throw HistoryError.invalid }
            restored.defaults.set(false, forKey: "privateHours")
            restored.defaults.set([], forKey: "privateApps")
            restored.projects = [Project("Atlas", client: "", rate: 0)]
            restored.selectedProject = "Office"
            try restored.store.clearHistory()
            let base = Date().addingTimeInterval(-1200)
            func visit(_ seconds: Double) {
                restored.process(
                    now: base.addingTimeInterval(seconds), idle: 0, allowed: true, front: nil,
                    saving: false, audio: nil, simulated: app)
            }
            visit(0)
            restored.clock.start(restored, seconds: 1500, project: "Atlas")
            visit(10)
            guard restored.active?.project == "Atlas", restored.selectedProject == "Office" else {
                throw HistoryError.invalid
            }
            restored.clock.toggle()
            visit(20)
            guard restored.active?.project == "Office", restored.selectedProject == "Office" else {
                throw HistoryError.invalid
            }
            restored.clock.toggle()
            visit(25)
            guard restored.active?.project == "Atlas" else { throw HistoryError.invalid }
            restored.clock.stop()
            visit(40)
            guard restored.active?.project == "Office", restored.workTimer == nil else {
                throw HistoryError.invalid
            }
            restored.clock.start(restored, seconds: 300, rest: true, project: "Atlas")
            visit(50)
            restored.stop("test", at: base.addingTimeInterval(60), elapsed: 0)
            let rows = try restored.store.history().sessions
            guard rows.map(\.seconds) == [10, 10, 5, 15, 20],
                rows.map(\.project) == ["Office", "Atlas", "Office", "Atlas", "Office"],
                try restored.store.workEntries().isEmpty
            else { throw HistoryError.invalid }
            restored.unlocked = true
            restored.beginWork("Draft", project: "Office", at: base)
            guard var draft = restored.workTimer else { throw HistoryError.invalid }
            draft.tags = " Mac, mac, Review "
            draft.team = " Studio "
            draft.title = "Updated"
            draft.project = "Atlas"
            try restored.updateRunningTask(draft)
            restored.saveTimer(at: base.addingTimeInterval(62), finish: false)
            draft.title = "Final"
            try restored.updateRunningTask(draft)
            restored.saveTimer(at: base.addingTimeInterval(91))
            let result = try restored.store.workEntries()
            guard result.count == 1, let final = result.first, final.seconds == 91, final.title == "Final",
                final.tags == "Mac, Review", final.team == "Studio", final.project == "Atlas"
            else { throw HistoryError.invalid }
            do {
                try restored.updateRunningTask(draft)
                throw HistoryError.invalid
            } catch WorkError.stale {}
            let key = DomainSignal.newKey()
            let browser = "org.mozilla.firefox"
            func command(_ action:String, _ offset:Double, app:String = "org.mozilla.firefox") throws {
                let time = base.addingTimeInterval(offset)
                let payload: [String: Any] = ["action":action,"app":app,"title": action == "start" ? "Review" : "",
                                             "project":"","timestamp":time.timeIntervalSince1970*1000]
                let bytes = try JSONSerialization.data(withJSONObject:payload)
                let box = try AES.GCM.seal(bytes,using:SymmetricKey(data:Data(base64Encoded:key)!))
                restored.browserCommand("timer." + box.combined!.base64EncodedString(), front: app, now: time, pid: 42)
            }
            guard restored.indicator.state == .active else { throw HistoryError.invalid }
            restored.outsideSchedule = true
            guard restored.indicator.state == .outside else { throw HistoryError.invalid }
            restored.pausedUntil = .distantFuture
            guard restored.indicator.state == .paused else { throw HistoryError.invalid }
            restored.pausedUntil = nil
            restored.outsideSchedule = false
            guard restored.indicator.state == .active else { throw HistoryError.invalid }
            restored.defaults.set(key, forKey:"timerPairing")
            restored.defaults.set(true, forKey:"timerBridge")
            try command("start",92)
            guard restored.workTimer?.title == "Review", restored.browserTimer?.app == browser,
                restored.workTimer?.billable == false else { throw HistoryError.invalid }
            restored.defaults.set(true, forKey: "timerStopOnQuit")
            restored.browserQuit(browser, pid: 42, now: base.addingTimeInterval(92.5))
            try command("stop",93,app:"com.apple.Safari")
            guard restored.workTimer != nil else { throw HistoryError.invalid }
            try command("stop",94)
            try command("start",92)
            guard restored.workTimer == nil, try restored.store.workEntries().last?.seconds == 2 else { throw HistoryError.invalid }
            restored.beginWork("Native",project:"",at:base.addingTimeInterval(95))
            restored.browserQuit(browser, pid: 42, now: base.addingTimeInterval(95.5))
            try command("stop",96)
            guard restored.workTimer?.title == "Native" else { throw HistoryError.invalid }
            restored.saveTimer(at:base.addingTimeInterval(97))
            try command("start", 97.1)
            restored.browserQuit("com.apple.Safari", pid: 42, now: base.addingTimeInterval(97.2))
            restored.browserQuit(browser, pid: 43, now: base.addingTimeInterval(97.3))
            guard restored.browserTimer?.quitPID == 42, restored.workTimer != nil else { throw HistoryError.invalid }
            restored.browserQuit(browser, pid: 42, now: base.addingTimeInterval(97.6))
            guard restored.workTimer == nil, try restored.store.workEntries().last?.seconds == 0.5 else {
                throw HistoryError.invalid
            }
            try command("start", 98)
            try restored.revokePermission(.timerBridge)
            restored.browserQuit(browser, pid: 42, now: base.addingTimeInterval(98.2))
            guard restored.workTimer != nil, !restored.defaults.bool(forKey: "timerStopOnQuit") else {
                throw HistoryError.invalid
            }
            restored.saveTimer(at: base.addingTimeInterval(98.5))
            try command("start",99)
            guard restored.workTimer == nil, restored.defaults.string(forKey:"timerPairing") == nil else { throw HistoryError.invalid }
            home.defaults.set(true, forKey: "domainBridge")
            restored.defaults.set(true, forKey: "domainBridge")
            restored.defaults.set("synthetic", forKey: "domainPairing")
            try restored.revokePermission(.domainBridge)
            guard home.granted(.domainBridge), !restored.granted(.domainBridge),
                  restored.defaults.string(forKey: "domainPairing") == nil else { throw HistoryError.invalid }
            try checkForegroundTimers(restored, app: app, base: base)
            try checkEventTimers(restored, base: base)
            try checkBrowserSessions(restored, base: base.addingTimeInterval(1141))
            restored.defaults.set(true, forKey: "spokenTotals")
            restored.retentionPolicy = RetentionPolicy(base: 30)
            try restored.store.set("transferArrival", true)
            try restored.handleArrival()
            guard restored.foregroundRules.isEmpty, restored.defaults.data(forKey: "foregroundTimers") == nil,
                  restored.pausedUntil == .distantFuture, !restored.retentionPolicy.active,
                  !restored.defaults.bool(forKey: "spokenTotals"),
                  try !restored.store.get("transferArrival", true) else { throw HistoryError.invalid }
            let reminder = SmartReminder("Temporary")
            try home.store.saveReminders([reminder], replacing: [])
            home.reload()
            guard home.smartReminders == [reminder], restored.smartReminders.isEmpty else { throw HistoryError.invalid }
            try home.store.set("transferArrival", true)
            try home.handleArrival()
            guard home.smartReminders.first?.enabled == false,
                try home.store.smartReminders().first?.enabled == false else { throw HistoryError.invalid }
        }
    }
#endif
