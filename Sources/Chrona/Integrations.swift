import AppIntents
import AppKit
import Carbon.HIToolbox
import ChronaCore
import EventKit
import SwiftUI

enum ContextReader {
    static let browsers = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac"]
    static func domain(_ id: String, exclusions: String) -> String {
        guard browsers.contains(id) else { return "" }
        let source = """
            tell application id "\(id)"
              if not frontmost then return ""
              if (count of windows) is 0 then return ""
              set currentWindow to front window
              if mode of currentWindow is not "normal" then return ""
              return URL of active tab of currentWindow
            end tell
            """
        guard let raw = NSAppleScript(source: source)?.executeAndReturnError(nil).stringValue else { return "" }
        return ContextPolicy.host(of: raw, exclusions: exclusions)
    }
    static func project(_ pid: pid_t, names: [String], folders: [String: String]) -> String {
        guard AXIsProcessTrusted() else { return "" }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        var window: CFTypeRef?
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
            let window, CFGetTypeID(window) == AXUIElementGetTypeID()
        else { return "" }
        var document: CFTypeRef?
        if !folders.isEmpty,
            AXUIElementCopyAttributeValue(window as! AXUIElement, kAXDocumentAttribute as CFString, &document)
                == .success, let url = document as? String,
            let project = ContextPolicy.workspace(document: url, folders: folders, projects: names)
        {
            return project
        }
        guard
            AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title)
                == .success,
            let text = title as? String
        else { return "" }
        return ContextPolicy.project(title: text, names: names)
    }
}

extension Monitor {
    func invalidateContext() {
        contextRevision &+= 1
        developer = ActivityContext()
        contextApp = ""
        browserSignal = nil
        currentDomain = ""
        detectedProject = ""
        lastContextUpdate = .distantPast
    }

    func updateContext(_ app: AppInfo?, at now: Date) -> Bool {
        let id = app?.id ?? ""
        if defaults.bool(forKey: "domainBridge") && DomainSignal.browsers.contains(id) {
            if contextApp != id {
                invalidateContext()
                contextApp = id
            }
            currentDomain =
                browserSignal?.value(at: now, exclusions: defaults.string(forKey: "excludedHosts") ?? "") ?? ""
            return !currentDomain.isEmpty
        }
        let web = defaults.bool(forKey: "web") && ContextReader.browsers.contains(id)
        let dev = defaults.bool(forKey: "devInsights")
        let projectsEnabled = defaults.bool(forKey: "editor")
        let editor =
            (projectsEnabled || dev)
            && (id.hasPrefix("com.jetbrains.")
                || ["com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"].contains(id))
        guard web || editor, let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == id
        else {
            if !contextApp.isEmpty { invalidateContext() }
            return false
        }
        if contextApp != id {
            invalidateContext()
            contextApp = id
        }
        guard !readingContext, now.timeIntervalSince(lastContextUpdate) >= 4 else { return true }
        readingContext = true
        lastContextUpdate = now
        let folders = defaults.dictionary(forKey: "workspaceFolders") as? [String: String] ?? [:]
        let names = projects.map(\.id)
        let pid = front.processIdentifier
        let roots = repositories
        let request = contextRevision
        let exclusions = defaults.string(forKey: "excludedHosts") ?? ""
        Task {
            let (result, details) = await Task.detached(priority: .utility) {
                let value =
                    web
                    ? ContextReader.domain(id, exclusions: exclusions)
                    : projectsEnabled ? ContextReader.project(pid, names: names, folders: folders) : ""
                return (value, dev && editor ? DeveloperReader.read(pid, folders: roots) : ActivityContext())
            }.value
            readingContext = false
            guard enabled, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, contextApp == id,
                pausedUntil == nil, contextRevision == request, canRegister,
                web ? defaults.bool(forKey: "web") : (projectsEnabled || dev)
            else { return }
            if web {
                guard (defaults.string(forKey: "excludedHosts") ?? "") == exclusions else { return }
                if !result.isEmpty { logUse(.browser, frequent: true) }
                currentDomain = result
            } else {
                if details.value != nil { logUse(.developer, frequent: true) }
                if !result.isEmpty { logUse(.editor, frequent: true) }
                developer = details
                detectedProject = projects.contains(where: { $0.id == result }) ? result : ""
            }
            sample()
        }
        return true
    }
}

struct CalendarEvents: View {
    @ObservedObject var model: Monitor
    let day: Date
    @State private var events: [String] = []
    @State private var note = ""
    @State private var store = EKEventStore()
    var body: some View {
        DisclosureGroup(l("Calendar · local comparison", "Calendário · comparação local")) {
            Button(l("Show events on this date", "Exibir eventos desta data")) {
                guard !model.preview, model.enabled, model.unlocked, !model.hub.locked else { return }
                Task { @MainActor in
                    do {
                        guard try await store.requestFullAccessToEvents() else {
                            note = l("Calendar access denied", "Acesso negado")
                            return
                        }
                        guard model.enabled, model.unlocked, !model.hub.locked else { return }
                        model.logUse(.calendar)
                        let range = Calendar.current.dateInterval(of: .day, for: day)!
                        events = store.events(
                            matching: store.predicateForEvents(
                                withStart: range.start, end: range.end, calendars: nil)
                        )
                        .sorted { $0.startDate < $1.startDate }.map {
                            $0.startDate.formatted(date: .omitted, time: .shortened) + "   " + ($0.title ?? "")
                        }
                        note = events.isEmpty ? l("No events", "Sem eventos") : ""
                    } catch { note = error.localizedDescription }
                }
            }
            Text(note)
            ForEach(events.indices, id: \.self) { Text(events[$0]) }
        }.id(day)
    }
}

struct DraftProjectIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let title: LocalizedStringResource = "Review a Professional project in Chrona"
    static let openAppWhenRun = true
    @Parameter(title: "Project name") var name: String

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        guard let work = ModeHub.shared.monitors[.professional], !work.preview else {
            return .result(value: false)
        }
        return .result(value: work.reviewProject(name))
    }
}

struct DashboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Chrona Dashboard"
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        ModeHub.shared.open()
        return .result()
    }
}
struct PauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Chrona for 15 minutes"
    @MainActor func perform() async throws -> some IntentResult {
        ModeHub.shared.pauseAll(Date().addingTimeInterval(900))
        return .result()
    }
}
struct ChronaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SpokenToday(), phrases: ["How much time today in \(.applicationName)"], shortTitle: "Read today", systemImageName: "sun.max")
        AppShortcut(
            intent: SpokenYesterday(), phrases: ["How much time yesterday in \(.applicationName)"], shortTitle: "Read yesterday", systemImageName: "clock.arrow.circlepath")
        AppShortcut(
            intent: SpokenWeek(), phrases: ["How much time this week in \(.applicationName)"], shortTitle: "Read week", systemImageName: "calendar")
        AppShortcut(
            intent: SpokenFocus(), phrases: ["Start focus in \(.applicationName)"], shortTitle: "Start focus", systemImageName: "scope")
        AppShortcut(
            intent: UsageIntent(), phrases: ["Today's time in \(.applicationName)"], shortTitle: "Time today",
            systemImageName: "timer")
        AppShortcut(
            intent: DashboardIntent(), phrases: ["Open \(.applicationName) dashboard"], shortTitle: "Dashboard",
            systemImageName: "clock")
        AppShortcut(
            intent: PauseIntent(), phrases: ["Pause \(.applicationName)"], shortTitle: "Pause",
            systemImageName: "pause.circle")
    }
}

@MainActor final class PauseShortcut {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    func enable(_ enabled: Bool) throws {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard enabled else { return }
        if handler == nil {
            var event = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ in
                    var key = EventHotKeyID()
                    guard
                        GetEventParameter(
                            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                            MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                        key.signature == 0x4348_524E
                    else { return OSStatus(eventNotHandledErr) }
                    Task { @MainActor in
                        ModeHub.shared.togglePause()
                    }
                    return noErr
                }, 1, &event, nil, &handler)
            guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        }
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_P), UInt32(cmdKey | optionKey | controlKey),
            EventHotKeyID(signature: 0x4348_524E, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}

struct CalendarMatching: View {
    @ObservedObject var model: Monitor
    let project: String
    @Binding var editing: WorkEntry?
    @State private var day = Date()
    @State private var options = [WorkEntry]()
    @State private var events = [WorkEntry]()
    @State private var snapshot = [WorkEntry]()
    @State private var slots = [String: EventTimer]()
    @State private var proposal: EventTimer?
    @State private var batch: EventDay?
    private var choices: [EventTimer] { events.compactMap { slots[$0.id] } }
    @State private var scheduling: WorkPlan?
    @State private var book = BusinessBook()
    @State private var requestID = UUID()
    @State private var note = ""
    @State private var expanded = false
    @State private var busy = false
    var body: some View {
        if !model.eventQueue.isEmpty || !model.eventNotice.isEmpty {
            EventQueueView(model: model)
        }
        DisclosureGroup(l("Compare with Calendar", "Conferir com o Calendário"), isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                hint(
                    l(
                        "Read one day to start a timer for a live event, schedule upcoming timers or review unlogged time. Chrona never changes Calendar.",
                        "Leia um dia para iniciar uma tarefa em um evento atual, agendar cronômetros ou revisar horas sem lançamento. O Chrona não altera o Calendário."
                    ))
                HStack {
                    DatePicker(l("Date", "Data"), selection: $day, displayedComponents: .date)
                        .disabled(busy)
                    Button(l("Read events", "Ler eventos")) { Task { await read() } }.disabled(
                        busy || model.preview)
                }
                if !note.isEmpty { Text(note) }
                if !events.isEmpty {
                    HStack {
                        Text(l("Current and upcoming", "Em andamento e próximos")).font(.headline)
                        Spacer()
                        if choices.count > 1 {
                            Button(l("Schedule several…", "Agendar vários…")) {
                                batch = EventDay(slots: choices, project: project)
                            }.disabled(model.eventQueue.count >= 20)
                        }
                    }
                    ForEach(events) { event in eventRow(event) }
                }
                if !options.isEmpty { Text(l("Unlogged time", "Horas sem lançamento")).font(.headline) }
                ForEach(options) { entry in
                    HStack {
                        Text(entry.title).lineLimit(1)
                        Spacer()
                        Text(entry.start, style: .time)
                        Text("–")
                        Text(entry.end, style: .time)
                        Button(l("Review", "Revisar")) {
                            var draft = entry
                            draft.project = project
                            editing = draft
                        }.accessibilityHint(entry.title)
                    }
                }
            }.padding(.top, 10)
        }.padding(14).surface()
            .onChange(of: day) { clear() }
            .onChange(of: expanded) { if !expanded { clear() } }
            .onChange(of: model.revision) { compare() }
            .onChange(of: model.workTimer?.id) { compare() }
            .onChange(of: model.unlocked) { if !model.unlocked { clear() } }
            .onDisappear { clear() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                if !model.preview && EKEventStore.authorizationStatus(for: .event) != .fullAccess { clear() }
            }
            .sheet(item: $batch) { day in EventDayView(model: model, day: day) }
            .sheet(item: $proposal) { item in EventTimerView(model: model, slot: item) }
            .sheet(item: $scheduling) { plan in PlanEditor(model: model, book: book, draft: plan) }
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_EVENTS"] == "1" {
                        expanded = true
                        if let action = ProcessInfo.processInfo.environment["CHRONA_QUEUE"], ["day", "list"].contains(action) {
                            let start = Date.now.addingTimeInterval(1800)
                            let names = ["Design review", "Planning", "Studio", "Research"]
                            let slots = names.enumerated().map { index, title in
                                let date = start.addingTimeInterval([0.0, 600.0, 3600.0, 5400.0][index])
                                let row = WorkEntry(title: title, project: "", start: date, end: date.addingTimeInterval(1800))
                                return EventTimer(event: row, calendar: "sample", item: String(index))
                            }
                            if action == "list" {
                                model.eventQueue = [slots[0].assigned(to: "Atlas"), slots[2]]
                            } else {
                                batch = EventDay(slots: slots, project: "Atlas")
                            }
                        } else if ProcessInfo.processInfo.environment["CHRONA_QUEUE"] != nil {
                            let event = WorkEntry(title: "Orbit Studio", project: "Atlas", start: Date.now.addingTimeInterval(600), end: Date.now.addingTimeInterval(2400))
                            proposal = EventTimer(event: event, calendar: "test", item: "test")
                        }
                    }
                }
                .onChange(of: expanded) {
                    if model.preview && expanded && ProcessInfo.processInfo.environment["CHRONA_EVENTS"] == "1" {
                        snapshot = [
                            WorkEntry(
                                title: "Design", project: "", start: Date.now.addingTimeInterval(-600),
                                end: Date.now.addingTimeInterval(1200))
                        ]
                        compare()
                    }
                }
            #endif
    }
    private func eventRow(_ event: WorkEntry) -> some View {
        HStack {
            Text(event.title).lineLimit(1)
            Spacer()
            Text(event.start, style: .time)
            Text("–")
            Text(event.end, style: .time)
            Button(l("Plan…", "Planejar…")) {
                model.attempt {
                    book = try model.store.business()
                    scheduling = WorkPlan(
                        event.title, project: project, due: event.start,
                        minutes: min(600000, max(1, Int(ceil(event.seconds / 60)))))
                }
            }
            if event.start > Date.now, let slot = slots[event.id] {
                Button(l("Schedule timer…", "Agendar cronômetro…")) { proposal = slot }
                    .disabled(!slot.canQueue(among: model.eventQueue, at: .now))
                    .accessibilityHint(event.title)
            }
            if event.start <= Date.now {
                Button(l("Start now", "Iniciar agora")) {
                    guard Date.now < event.end else {
                        clear()
                        note = l("Event ended. Read the day again.", "O evento terminou. Leia o dia novamente.")
                        return
                    }
                    model.beginWork(event.title, project: project, manual: true)
                }.disabled(!model.canRegister || model.workTimer != nil || !model.unlocked)
                    .help(
                        l(
                            "Start a separate timer now. Stop it manually.",
                            "Inicia um cronômetro separado agora. Pare manualmente."))
            }
        }
    }
    private func clear() {
        requestID = UUID()
        options = []
        snapshot = []
        batch = nil
        proposal = nil
        slots = [:]
        events = []
        note = ""
    }
    private func compare() {
        guard expanded, !snapshot.isEmpty else { return }
        guard model.enabled, model.unlocked,
            model.preview || EKEventStore.authorizationStatus(for: .event) == .fullAccess,
            let range = Calendar.current.dateInterval(of: .day, for: day)
        else {
            clear()
            return
        }
        do {
            let rows = try model.store.workEntries(in: range)
            let summary = CalendarReview(
                events: snapshot, day: range, saved: rows, running: model.workTimer?.start)
            events = summary.upcoming
            options = summary.drafts
            note = events.isEmpty && options.isEmpty ? l("No unlogged events", "Nenhum evento pendente") : ""
        } catch {
            clear()
            note = error.localizedDescription
        }
    }
    private func read() async {
        busy = true
        defer { busy = false }
        clear()
        let store = EKEventStore()
        let request = requestID
        do {
            guard try await store.requestFullAccessToEvents() else {
                note = l("Calendar access denied", "Acesso negado")
                return
            }
            guard requestID == request, model.enabled, model.unlocked, expanded,
                let range = Calendar.current.dateInterval(of: .day, for: day)
            else { return }
            model.logUse(.calendar)
            let results = store.events(
                matching: store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil))
            for event in results
            where !event.isAllDay && event.status != .canceled && event.endDate > event.startDate {
                let title = String((event.title ?? "").prefix(200))
                let row = WorkEntry(title: title, project: project, start: event.startDate, end: event.endDate)
                snapshot.append(row)
                if let calendar = event.calendar, event.startDate > Date.now,
                    event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true {
                    slots[row.id] = EventTimer(event: row, calendar: calendar.calendarIdentifier,
                                               item: event.calendarItemIdentifier)
                }
            }
            if snapshot.isEmpty { note = l("No events", "Sem eventos") }
            compare()
        } catch { note = error.localizedDescription }
    }
}
