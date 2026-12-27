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
                currentDomain = result
            } else {
                developer = details
                detectedProject = projects.contains(where: { $0.id == result }) ? result : ""
            }
            sample()
        }
        return true
    }
}

struct CalendarEvents: View {
    let day: Date
    @State private var events: [String] = []
    @State private var note = ""
    @State private var store = EKEventStore()
    var body: some View {
        DisclosureGroup(l("Calendar · local comparison", "Calendário · comparação local")) {
            Button(l("Show events on this date", "Exibir eventos desta data")) {
                Task { @MainActor in
                    do {
                        guard try await store.requestFullAccessToEvents() else {
                            note = l("Calendar access denied", "Acesso negado")
                            return
                        }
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
    @State private var note = ""
    @State private var expanded = false
    @State private var busy = false
    var body: some View {
        DisclosureGroup(l("Compare with Calendar", "Conferir com o Calendário"), isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                hint(
                    l(
                        "Read this day once to find unlogged time. Review each entry before saving. Calendar stays unchanged.",
                        "Leia este dia para encontrar horários livres de lançamentos. Revise cada item antes de salvar. O Calendário permanece intacto."
                    ))
                HStack {
                    DatePicker(l("Date", "Data"), selection: $day, in: ...Date.now, displayedComponents: .date)
                        .disabled(busy)
                    Button(l("Read events", "Ler eventos")) { Task { await read() } }.disabled(
                        busy || model.preview)
                }
                if !note.isEmpty { Text(note) }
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
            .onChange(of: expanded) { clear() }
            .onChange(of: model.revision) { clear() }
    }
    private func clear() {
        options = []
        note = ""
    }
    private func read() async {
        busy = true
        defer { busy = false }
        clear()
        let store = EKEventStore()
        do {
            guard try await store.requestFullAccessToEvents() else {
                note = l("Calendar access denied", "Acesso negado")
                return
            }
            guard model.enabled, model.unlocked, expanded,
                let range = Calendar.current.dateInterval(of: .day, for: day)
            else { return }
            let rows = try model.store.workEntries(in: range)
            let events = store.events(
                matching: store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil))
            for event in events
            where !event.isAllDay && event.status != .canceled && event.endDate > event.startDate {
                let gaps = availableWork(
                    event: DateInterval(start: event.startDate, end: event.endDate), day: range,
                    entries: rows, until: model.workTimer?.start ?? .now)
                for gap in gaps {
                    options.append(
                        WorkEntry(
                            title: String((event.title ?? "").prefix(200)), project: project, start: gap.start,
                            end: gap.end))
                }
            }
            if options.isEmpty { note = l("No unlogged events", "Nenhum evento pendente") }
        } catch { note = error.localizedDescription }
    }
}
