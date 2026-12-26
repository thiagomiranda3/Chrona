import AppKit
import ChronaCore
import CoreGraphics
import LocalAuthentication
import ServiceManagement
import SwiftUI
import UserNotifications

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

@MainActor
final class Monitor: NSObject, ObservableObject {
    static let shared = Monitor()
    let shortcut = PauseShortcut()
    let storage = StorageController()
    let store: Store
    private var tracker = Tracker()
    private var timer: Timer?
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private var gate = ActivityGate()
    private var wantsRefresh = false
    private var opening = false
    private var observers: [NSObjectProtocol] = []
    private var lastCheckpoint = Date.distantPast
    private var lastPrune = Date.distantPast
    private var lastNotice = Date.distantPast
    private var reminderCheck = Date.distantPast
    @Published var apps: [String: AppInfo] = [:]
    @Published var projects: [Project] = []
    @Published var goals: [Goal] = []
    @Published var mcp = false
    @Published var workdays: Set<Int> = [2, 3, 4, 5, 6]
    @Published var focus = 25
    @Published var active: Session?
    @Published var pausedUntil: Date?
    @Published var status = ""
    @Published var errorMessage = ""
    var updateGeneration = 0
    var pendingUpdate: Updater.Pending?
    @Published var updateStatus = ""
    var samples = 0
    @Published var availableVersion = ""
    @Published var requestedPage: Page?
    var requestedProfile: String?
    var requestedTime: DateInterval?
    func request(_ page: Page, app: String? = nil, time: DateInterval? = nil) {
        requestedProfile = app
        requestedTime = time
        requestedPage = page
    }
    @Published var revision = 0
    @Published var today = Report(Archive(apps: [], sessions: []))
    @Published var selectedProject = ""
    @Published var icons: [String: NSImage] = [:]
    @Published var unlocked = false
    @Published var refreshing = false
    var menuOpen = false
    var defaults: UserDefaults { .standard }
    var idleMinutes: Int { max(1, defaults.integer(forKey: "idleMinutes")) }
    var needsAuth: Bool { defaults.bool(forKey: "protect") }
    let preview = CommandLine.arguments.contains("--preview")
    var browserSignal: DomainSignal?
    var lastPacket: Double = 0
    var currentDomain = ""
    var detectedProject = ""
    var contextRevision: UInt64 = 0
    var contextApp = ""
    var readingContext = false
    var lastContextUpdate = Date.distantPast

    override init() {
        do {
            if preview {
                let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
                store = try Store(url: temp.appending(path: "sample.sqlite"))
                try Demo.seed(store)
            } else {
                store = try Store()
            }
        } catch {
            NSAlert(error: error).runModal()
            exit(1)
        }
        super.init()
        defaults.register(defaults: ["idleMinutes": 3, "startHour": 9, "endHour": 18])
        reload()
        if preview {
            status = "Preview"
            refreshToday()
            if !CommandLine.arguments.contains("--menu-only") { Task { [self] in show() } }
            return
        }
        pausedUntil = defaults.object(forKey: "pause") as? Date
        observe()
        attempt { try shortcut.enable(defaults.bool(forKey: "hotkey")) }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            _ = info(app)
        }
        sample()
        refreshToday()
    }
    func reload() {
        attempt {
            apps = Dictionary(uniqueKeysWithValues: try store.apps().map { ($0.id, $0) })
            goals = try store.get("goals", [])
            projects = try store.get("projects", [])
            workdays = try store.get("workdays", [2, 3, 4, 5, 6])
            focus = try store.get("focus", 25)
            mcp = try store.get("mcp", false)
        }
    }
    func attempt(_ body: () throws -> Void) {
        do { try body() } catch { errorMessage = error.localizedDescription }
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
        listen(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] in self?.sample() }
        observers.append(
            ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) {
                [weak self] event in
                guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                    app.activationPolicy == .regular
                else { return }
                MainActor.assumeIsolated { _ = self?.info(app) }
            })
        listen(ws, NSWorkspace.didTerminateApplicationNotification) { [weak self] in self?.sample() }
        let distributed = DistributedNotificationCenter.default()
        observers.append(
            distributed.addObserver(forName: Notification.Name(ownID + ".domain"), object: nil, queue: .main) {
                [weak self] event in
                guard let packet = event.object as? String else { return }
                MainActor.assumeIsolated { self?.receiveDomain(packet) }
            })
        func pair(_ center: NotificationCenter, _ off: Notification.Name, _ on: Notification.Name, _ key: String) {
            listen(center, off) { [weak self] in
                guard let self else { return }
                gate.suspend(key)
                requestedProfile = nil
                requestedTime = nil
                requestedPage = nil
                unlocked = false
                window?.close()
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
            self?.stop("quit")
            self?.finishUpdate()
        }
        listen(NotificationCenter.default, .NSCalendarDayChanged) { [weak self] in self?.refreshToday() }
    }
    func info(_ running: NSRunningApplication) -> AppInfo? {
        guard !changingHistory, let name = running.localizedName, !running.isTerminated else { return nil }
        let id = running.bundleIdentifier ?? running.bundleURL?.lastPathComponent ?? name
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
        let declared = running.bundleURL.flatMap {
            Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        }
        let app = AppInfo(id, name, category: AppInfo.classify(id, name, declared: declared))
        update(app, resample: false)
        return app
    }
    func update(_ app: AppInfo, resample: Bool = true) {
        attempt {
            try store.save(app)
            apps[app.id] = app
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
    func stop(_ reason: String) {
        timer?.invalidate()
        invalidateContext()
        if let s = tracker.update(at: Date(), app: nil, idle: idle, threshold: 180, reason: reason) {
            attempt { try store.save(s) }
        }
        active = nil
        lastCheckpoint = .distantPast
    }
    func pause(_ until: Date?) {
        defaults.set(until, forKey: "pause")
        pausedUntil = until
        sample()
        refreshToday()
    }
    func schedule(_ seconds: Double) {
        timer?.invalidate()
        let next = Timer(timeInterval: max(0.25, seconds), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        next.tolerance = min(2, seconds * 0.05)
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
    @Published private(set) var changingHistory = false
    func replaceHistory(with archive: Archive?) async {
        guard !changingHistory else { return }
        changingHistory = true
        storage.suspend()
        stop("restore")
        defer {
            changingHistory = false
            revision += 1
            sample()
            refreshToday()
        }
        do {
            let db = store
            try await Task.detached(priority: .userInitiated) {
                if let archive { try db.restore(archive) } else { try db.clearHistory() }
            }.value
            if archive != nil { selectedProject = "" }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func sample() {
        guard !preview, !changingHistory else { return }
        samples += 1
        let now = Date()
        if gate.isBlocked {
            storage.suspend()
            stop("locked")
            status = l("Locked", "Bloqueado")
            return
        }
        if let until = pausedUntil {
            if until > now {
                stop("pause")
                status = l("Paused", "Pausado")
                if until != .distantFuture { schedule(until.timeIntervalSince(now)) }
                return
            }
            pausedUntil = nil
            defaults.removeObject(forKey: "pause")
        }
        let elapsed = idle
        if !gate.allowsTracking(at: now, idle: elapsed) {
            schedule(3)
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        let app = front.flatMap(info)
        let eligible = app?.ignored == false ? app : nil
        let threshold = TrackingPolicy.threshold(
            minutes: (eligible?.idleMinutes ?? 0) > 0 ? eligible!.idleMinutes : idleMinutes,
            reader: defaults.bool(forKey: "reading") && (eligible?.idleMinutes ?? 0) == 0, app: eligible?.id)
        let saving =
            ProcessInfo.processInfo.isLowPowerModeEnabled || ProcessInfo.processInfo.thermalState.rawValue >= 2
        let probe = eligible != nil && defaults.bool(forKey: "detectMedia") && active?.app == eligible?.id
        let presence = probe ? front.flatMap { ForegroundAudio.signal($0.processIdentifier) } : nil
        let contextual = updateContext(elapsed >= threshold && presence == nil ? nil : eligible, at: now)
        let autoProject = detectedProject.isEmpty ? (eligible?.project ?? "") : detectedProject
        let project = selectedProject.isEmpty ? autoProject : selectedProject
        let closed = tracker.update(
            at: now, app: eligible?.id, idle: elapsed, threshold: threshold,
            project: project, domain: currentDomain, reason: app?.ignored == true ? "ignored" : "switch",
            presence: presence)
        if let closed {
            attempt { try store.save(closed) }
            if window?.isKeyWindow == true { revision += 1 }
        }
        active = tracker.current
        let oldStatus = status
        status = tracker.isIdle ? l("Away", "Ausente") : (eligible?.name ?? l("Waiting", "Aguardando"))
        if let snapshot = tracker.checkpoint, now.timeIntervalSince(lastCheckpoint) >= 60 || closed != nil {
            attempt {
                try store.save(snapshot)
                lastCheckpoint = now
            }
        }
        if menuOpen || window?.isVisible == true || defaults.integer(forKey: "label") > 0
            || defaults.bool(forKey: "notifications")
        {
            if closed != nil || oldStatus != status || now.timeIntervalSince(lastNotice) >= 60 { refreshToday() }
        }
        storage.tick(now, db: store)
        if now.timeIntervalSince(lastPrune) >= 86400 {
            checkForUpdates()
            lastPrune = now
            let keep = defaults.integer(forKey: "retention")
            if keep > 0, let cutoff = Calendar.current.date(byAdding: .day, value: -keep, to: now) {
                attempt { try store.remove(DateInterval(start: Date(timeIntervalSince1970: 0), end: cutoff)) }
            }
        }
        schedule(
            TrackingPolicy.interval(
                away: tracker.isIdle, contextual: contextual, media: probe, saving: saving,
                remaining: presence == nil && elapsed < threshold ? threshold - elapsed : threshold))
    }
    func refreshToday() {
        guard !refreshing else {
            wantsRefresh = true
            return
        }
        refreshing = true
        lastNotice = Date()
        let db = store
        let work = workdays
        let minutes = focus
        let now = Date()
        let current = active
        let interval = DateInterval(start: Calendar.current.startOfDay(for: now), end: now)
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
                    let data = try db.history(interval)
                    var rows = data.sessions
                    if var s = current {
                        rows.removeAll { $0.id == s.id }
                        s.end = now
                        rows.append(s)
                    }
                    return Report(
                        Archive(apps: data.apps, sessions: rows), in: interval, workdays: work,
                        focusMinutes: minutes)
                }.value
                guard !changingHistory, !wantsRefresh else { return }
                today = refreshed
                if preview && CommandLine.arguments.contains("--menu-only") { signalPreview("menu") }
                if !preview && defaults.bool(forKey: "notifications") && now.timeIntervalSince(reminderCheck) >= 60
                {
                    reminderCheck = now
                    checkGoals()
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
        guard !opening, !gate.isBlocked else { return }
        opening = true
        let request = gate.generation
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
            guard request == gate.generation, !gate.isBlocked else { return }
            unlocked = true
            if window == nil {
                let panel = NSWindow(contentViewController: NSHostingController(rootView: Dashboard(model: self)))
                panel.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
                panel.title = "Chrona"
                panel.titlebarAppearsTransparent = true
                panel.titleVisibility = .hidden
                panel.isMovableByWindowBackground = true
                panel.setContentSize(NSSize(width: 1160, height: 798))
                panel.center()
                panel.isReleasedWhenClosed = false
                if !preview { panel.setFrameAutosaveName("ChronaWorkspace") }
                #if DEBUG
                    if preview && ProcessInfo.processInfo.environment["CHRONA_SMALL"] == "1" {
                        panel.setContentSize(NSSize(width: 960, height: 678))
                    }
                #endif
                window = panel
                closeObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification, object: panel, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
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
                if preview, let window, let path = ProcessInfo.processInfo.environment["CHRONA_SNAPSHOT"] {
                    try? await Task.sleep(for: .seconds(2))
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
                    if ProcessInfo.processInfo.environment["CHRONA_PAGE"] == "popover" {
                        let host = NSHostingView(rootView: QuickView(model: self))
                        window.contentView = host
                        window.setContentSize(host.fittingSize)
                        try? await Task.sleep(for: .milliseconds(450))
                    }
                    if let view = window.contentView,
                        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                    {
                        view.cacheDisplay(in: view.bounds, to: bitmap)
                        try? bitmap.representation(using: .png, properties: [:])?.write(
                            to: URL(fileURLWithPath: path))
                    }
                    NSApp.terminate(nil)
                }
            #endif
        }
    }
}
