import ChronaCore
import EventKit
import SwiftUI

private struct MeetingCalendar: Identifiable {
    let id: String
    let title: String
}

/// The short-lived EventKit store and event objects stay on the same task.
private func meetingWindow(_ id: String, at now: Date) -> MeetingMoment? {
    guard !id.isEmpty, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
    let source = EKEventStore()
    guard let calendar = source.calendar(withIdentifier: id), calendar.allowedEntityTypes.contains(.event) else {
        return nil
    }
    let predicate = source.predicateForEvents(
        withStart: now.addingTimeInterval(-901),
        end: now.addingTimeInterval(301), calendars: [calendar])
    var slots = [DateInterval]()
    for event in source.events(matching: predicate) {
        guard !event.isAllDay, event.status != .canceled, event.availability != .free,
            let start = event.startDate, let end = event.endDate, end > start
        else { continue }
        slots.append(DateInterval(start: start, end: end))
    }
    return MeetingMoment(slots, now: now)
}

extension Monitor {
    func checkMeetingCalendar(_ id: String, at now: Date) async -> MeetingMoment {
        guard rulesAllowed, !id.isEmpty, canNotify, !needsAuth || unlocked,
            defaults.string(forKey: "coachCalendar") == id,
            EKEventStore.authorizationStatus(for: .event) == .fullAccess
        else { return .none }
        let result = await Task.detached(priority: .utility) { meetingWindow(id, at: now) }.value
        guard let result, rulesAllowed, canNotify, defaults.string(forKey: "coachCalendar") == id,
            EKEventStore.authorizationStatus(for: .event) == .fullAccess
        else { return .none }
        logUse(.meetingTimes, frequent: true)
        return result
    }
}

struct MeetingCoach: View {
    @ObservedObject var model: Monitor
    @AppStorage("coachCalendar") private var selected = ""
    @State private var choices = [MeetingCalendar]()
    @State private var draft = ""
    @State private var busy = false
    @State private var error = ""
    @State private var request = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(l("After a meeting", "Depois de uma reunião"), systemImage: "calendar.badge.clock").fontWeight(
                .medium)
            hint(
                l(
                    "Choose one calendar. Check busy times during eligible use, silence coaching during events and ask about next steps up to once a day. Titles and attendees are never saved.",
                    "Escolha um calendário. Consulte horários ocupados durante o uso ativo, silencie a orientação durante eventos e receba uma pergunta sobre os próximos passos até uma vez por dia. Títulos e participantes não são salvos."
                ))
            if !selected.isEmpty {
                HStack {
                    Text(l("One calendar connected", "Um calendário conectado"))
                    Spacer()
                    Button(l("Disconnect", "Desconectar"), role: .destructive) {
                        request = UUID()
                        selected = ""
                        clear()
                    }
                }
            } else if choices.isEmpty {
                Button(l("Choose a calendar…", "Escolher calendário…")) { Task { await load() } }
                    .disabled(busy || model.preview)
                hint(
                    l(
                        "macOS requests full event access to read calendar times.",
                        "O macOS solicita acesso completo aos eventos para ler horários."))
            } else {
                Picker(l("Calendar", "Calendário"), selection: $draft) {
                    Text(l("Choose", "Escolha")).tag("")
                    ForEach(choices) { row in Text(row.title).tag(row.id) }
                }
                HStack {
                    Button(l("Cancel", "Cancelar")) { clear() }
                    Button(l("Enable meeting prompts", "Ativar lembretes de reunião")) {
                        guard !model.preview, model.unlocked, model.enabled, !model.changingHistory,
                            !model.professional, choices.contains(where: { $0.id == draft }),
                            EKEventStore.authorizationStatus(for: .event) == .fullAccess
                        else {
                            clear()
                            return
                        }
                        selected = draft
                        clear()
                    }.disabled(draft.isEmpty || model.preview)
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
        }
        .onDisappear {
            request = UUID()
            clear()
        }
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_MEETING"] != nil {
                    choices = [MeetingCalendar(id: "preview", title: l("Team", "Equipe"))]
                    draft = "preview"
                }
            }
        #endif
    }

    private func clear() {
        choices = []
        draft = ""
        error = ""
    }

    private func load() async {
        guard !busy, !model.preview, model.enabled, model.unlocked, !model.professional else { return }
        clear()
        let token = UUID()
        request = token
        let source = EKEventStore()
        busy = true
        defer { busy = false }
        do {
            guard try await source.requestFullAccessToEvents() else { throw HistoryError.disabled }
            guard model.unlocked, model.enabled, !model.changingHistory, request == token else { return }
            model.logUse(.calendarList)
            choices = source.calendars(for: .event).map { calendar in
                MeetingCalendar(
                    id: calendar.calendarIdentifier, title: calendar.title + " · " + (calendar.source?.title ?? ""))
            }.sorted { $0.title < $1.title }
            if choices.isEmpty { error = l("No available calendars.", "Nenhum calendário disponível.") }
        } catch { self.error = l("Check Calendar access in macOS.", "Confira o acesso ao Calendário no macOS.") }
    }
}
