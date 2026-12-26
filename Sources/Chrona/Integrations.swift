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
        let editor =
            defaults.bool(forKey: "editor")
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
        let request = contextRevision
        let exclusions = defaults.string(forKey: "excludedHosts") ?? ""
        Task {
            let result = await Task.detached(priority: .utility) {
                web
                    ? ContextReader.domain(id, exclusions: exclusions)
                    : ContextReader.project(pid, names: names, folders: folders)
            }.value
            readingContext = false
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, contextApp == id,
                pausedUntil == nil, contextRevision == request, defaults.bool(forKey: web ? "web" : "editor")
            else { return }
            if web {
                guard (defaults.string(forKey: "excludedHosts") ?? "") == exclusions else { return }
                currentDomain = result
            } else {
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
        Monitor.shared.show()
        return .result()
    }
}
struct PauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Chrona for 15 minutes"
    @MainActor func perform() async throws -> some IntentResult {
        Monitor.shared.pause(Date().addingTimeInterval(900))
        return .result()
    }
}
struct ChronaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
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
                        let monitor = Monitor.shared
                        monitor.pause(monitor.pausedUntil == nil ? .distantFuture : nil)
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
