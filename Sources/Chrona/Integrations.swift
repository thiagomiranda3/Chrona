import AppIntents
import AppKit
import Carbon.HIToolbox
import ChronaCore
import EventKit
import SwiftUI

enum ContextReader {
    static let browsers = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac"]
    static func domain(_ id: String) -> String {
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
        guard let raw = NSAppleScript(source: source)?.executeAndReturnError(nil).stringValue,
            let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else { return "" }
        return url.host?.lowercased() ?? ""
    }
    static func project(_ pid: pid_t, names: [String]) -> String {
        guard AXIsProcessTrusted() else { return "" }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        var window: CFTypeRef?
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
            let window, CFGetTypeID(window) == AXUIElementGetTypeID(),
            AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title)
                == .success,
            let text = title as? String
        else { return "" }
        return names.sorted { $0.count > $1.count }.first { text.localizedCaseInsensitiveContains($0) } ?? ""
    }
}

extension Monitor {
    func updateContext(_ app: AppInfo?, at now: Date) -> Bool {
        let id = app?.id ?? ""
        let web = defaults.bool(forKey: "web") && ContextReader.browsers.contains(id)
        let editor =
            defaults.bool(forKey: "editor")
            && (id.hasPrefix("com.jetbrains.")
                || ["com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"].contains(id))
        if contextApp != id || !web { currentDomain = "" }
        if contextApp != id || !editor { detectedProject = "" }
        if contextApp != id {
            lastContextUpdate = .distantPast
            contextApp = id
        }
        guard web || editor, let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == id
        else { return false }
        guard !readingContext, now.timeIntervalSince(lastContextUpdate) >= 4 else { return true }
        readingContext = true
        lastContextUpdate = now
        let names = projects.map(\.id)
        let pid = front.processIdentifier
        Task {
            let result = await Task.detached(priority: .utility) {
                web ? ContextReader.domain(id) : ContextReader.project(pid, names: names)
            }.value
            readingContext = false
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, contextApp == id,
                pausedUntil == nil
            else { return }
            if web {
                let excluded = (defaults.string(forKey: "excludedHosts") ?? "").lowercased().split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                currentDomain =
                    excluded.contains(where: { result == $0 || result.hasSuffix("." + $0) }) ? "" : result
            } else {
                detectedProject = result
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
