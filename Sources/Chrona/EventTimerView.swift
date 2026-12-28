import ChronaCore
import EventKit
import SwiftUI

private func unchanged(_ slot: EventTimer) -> Bool {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return false }
    let source = EKEventStore()
    guard let calendar = source.calendar(withIdentifier: slot.calendar) else { return false }
    let start = slot.event.start
    let filter = source.predicateForEvents(
        withStart: start, end: start.addingTimeInterval(1), calendars: [calendar])
    return source.events(matching: filter).contains { event in
        guard !event.isAllDay, event.status != .canceled, let from = event.startDate, let to = event.endDate,
            event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true
        else { return false }
        return slot.matches(item: event.calendarItemIdentifier, title: event.title ?? "", start: from, end: to)
    }
}

extension Monitor {
    var automaticTimer: Bool { timedApp != nil || eventStop != nil }

    func queue(_ slot: EventTimer) {
        guard enabled, professional, !preview, unlocked, !hub.locked, !changingHistory,
            EKEventStore.authorizationStatus(for: .event) == .fullAccess,
            slot.canQueue(among: eventQueue, at: .now)
        else {
            eventNotice = l(
                "Could not schedule. Check Calendar access and event time.",
                "Não foi possível agendar. Confira o acesso ao Calendário e o horário.")
            return
        }
        eventQueue.append(slot)
        eventQueue.sort { $0.event.start < $1.event.start }
        eventNotice = ""
        sample()
    }

    func cancelEvent(_ slot: EventTimer) {
        if checkingEvent == slot.id { checkingEvent = nil }
        if verifiedEvent == slot.id { verifiedEvent = nil }
        eventQueue.removeAll { $0.id == slot.id }
    }

    func skipBlockedEvents(at now: Date) {
        while let first = eventQueue.first, first.event.start <= now { cancelEvent(first) }
    }

    func clearEvents() {
        suspendedEvents = false
        checkingEvent = nil
        verifiedEvent = nil
        if !eventQueue.isEmpty { eventQueue = [] }
        if !eventNotice.isEmpty { eventNotice = "" }
    }

    func followEvents(current: Session?, closed: Session?, checkpoint: Session?, at now: Date) {
        let eligible = current != nil && current?.app != Confidential.id
        if let eventStop {
            if now >= eventStop || !eligible || closed?.reason == "idle" {
                saveTimer(at: closed?.end ?? now)
            } else if let checkpoint {
                saveTimer(at: checkpoint.end, finish: false)
            }
        }
        while let slot = eventQueue.first, slot.event.start <= now {
            guard eligible, workTimer == nil, !needsAuth || unlocked, slot.canStart(at: now, projects: projects)
            else {
                cancelEvent(slot)
                eventNotice = l("Skipped a scheduled timer.", "Um cronômetro agendado foi ignorado.")
                continue
            }
            if verifiedEvent == slot.id {
                cancelEvent(slot)
                beginWork(slot.event.title, project: slot.event.project, at: now)
                if workTimer != nil { eventStop = slot.event.end }
                return
            }
            guard checkingEvent != slot.id, !preview else { return }
            checkingEvent = slot.id
            logUse(.calendar)
            Task {
                guard checkingEvent == slot.id, enabled, !hub.locked, canRegister, !changingHistory else {
                    cancelEvent(slot)
                    return
                }
                let valid = await Task.detached(priority: .utility) { unchanged(slot) }.value
                guard checkingEvent == slot.id else { return }
                checkingEvent = nil
                if valid, enabled, !hub.locked, canRegister, !changingHistory,
                    EKEventStore.authorizationStatus(for: .event) == .fullAccess
                {
                    verifiedEvent = slot.id
                } else {
                    cancelEvent(slot)
                    eventNotice = l(
                        "Event changed or unavailable. Timer skipped.",
                        "Evento alterado ou indisponível. Cronômetro ignorado.")
                }
                sample()
            }
            return
        }
    }
}

struct EventTimerView: View {
    @ObservedObject var model: Monitor
    let slot: EventTimer
    @State private var project = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Schedule timer", "Agendar cronômetro"), systemImage: "calendar.badge.clock")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(slot.event.title).font(.headline).lineLimit(3)
            Text(
                slot.event.start.formatted(.dateTime.day().month().year().hour().minute().locale(uiLocale))
                    + " – " + slot.event.end.formatted(.dateTime.day().month().hour().minute().locale(uiLocale)))
            Picker(l("Project", "Projeto"), selection: $project) {
                Text(l("No project", "Sem projeto")).tag("")
                ForEach(model.projects) { Text($0.id).tag($0.id) }
            }.onAppear {
                if model.projects.contains(where: { $0.id == slot.event.project }) { project = slot.event.project }
            }
            hint(
                l(
                    "One occurrence, non-billable. Chrona rechecks Calendar at the start. It skips changed events, idle or private time and active timers. Switching off Professional or quitting clears the queue.",
                    "Uma ocorrência, sem cobrança. O Chrona confere o Calendário no início. Pula eventos alterados, inatividade, períodos privados e cronômetros em uso. Sair ou desativar o modo Profissional limpa a fila."
                ))
            hint(
                l(
                    "Stops at the scheduled end or earlier if tracking stops, goes idle or switches to excluded activity.",
                    "Termina no horário previsto ou antes, em caso de pausa, inatividade ou atividade excluída."))
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Schedule once", "Agendar uma vez")) {
                    var event = slot.event
                    event.project = project
                    model.queue(EventTimer(event: event, calendar: slot.calendar, item: slot.item))
                    dismiss()
                }
                .disabled(model.preview || !slot.canQueue(among: model.eventQueue, at: .now))
            }
        }.padding(24).frame(width: 480).fixedSize(horizontal: false, vertical: true).background(Color.page)
    }
}

struct EventQueueView: View {
    @ObservedObject var model: Monitor
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(l("Scheduled timers", "Cronômetros agendados")).font(.headline)
            ForEach(model.eventQueue) { slot in
                HStack {
                    Text(slot.event.title).lineLimit(1)
                    Spacer()
                    Text(slot.event.start.formatted(.dateTime.day().month().hour().minute().locale(uiLocale)))
                    Button(l("Cancel", "Cancelar")) { model.cancelEvent(slot) }.accessibilityHint(slot.event.title)
                }
            }
            if !model.eventNotice.isEmpty {
                HStack {
                    hint(model.eventNotice)
                    Button(l("Dismiss", "Dispensar")) { model.eventNotice = "" }
                }
            }
        }.padding(14).surface()
    }
}
