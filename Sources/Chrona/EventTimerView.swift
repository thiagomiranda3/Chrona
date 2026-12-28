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

    @discardableResult func queue(_ slots: [EventTimer]) -> Bool {
        guard enabled, professional, !preview, unlocked, !hub.locked, !changingHistory,
            EKEventStore.authorizationStatus(for: .event) == .fullAccess
        else {
            eventNotice = l("Check Calendar access.", "Confira o acesso ao Calendário.")
            return false
        }
        do {
            eventQueue = try EventTimer.adding(slots, to: eventQueue, projects: projects, at: .now)
            eventNotice = ""
            sample()
            return true
        } catch {
            eventNotice = l(
                "Nothing scheduled. Check the project, times and existing timers.",
                "Nada foi agendado. Confira o projeto, os horários e os cronômetros existentes.")
            return false
        }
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

private struct TimerProjectPicker: View {
    let projects: [Project]
    @Binding var project: String
    @State private var choosing = false
    private var title: String { project.isEmpty ? l("No project", "Sem projeto") : project }
    var body: some View {
        HStack {
            Text(l("Project", "Projeto")).foregroundStyle(.secondary)
            Button {
                choosing = true
            } label: {
                HStack {
                    Text(verbatim: title).lineLimit(1).help(title)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }.contentShape(Rectangle())
            }.accessibilityLabel(l("Project", "Projeto")).accessibilityValue(title)
                .popover(isPresented: $choosing) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            option("")
                            ForEach(projects) { option($0.id) }
                        }.padding(10)
                    }.frame(width: 290, height: CGFloat(min(8, projects.count + 1)) * 34 + 20)
                }
        }
    }
    private func option(_ id: String) -> some View {
        Button {
            project = id
            choosing = false
        } label: {
            HStack {
                Image(systemName: "checkmark").opacity(project == id ? 1 : 0).accessibilityHidden(true)
                Text(verbatim: id.isEmpty ? l("No project", "Sem projeto") : id)
                Spacer()
            }.contentShape(Rectangle())
        }.accessibilityAddTraits(project == id ? .isSelected : [])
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
            TimerProjectPicker(projects: model.projects, project: $project).onAppear {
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
            if !model.eventNotice.isEmpty { hint(model.eventNotice) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Schedule once", "Agendar uma vez")) {
                    if model.queue([slot.assigned(to: project)]) { dismiss() }
                }
                .disabled(model.preview || !slot.canQueue(among: model.eventQueue, at: .now))
            }
        }.padding(24).frame(width: 480).fixedSize(horizontal: false, vertical: true).background(Color.page)
    }
}

struct EventQueueView: View {
    @ObservedObject var model: Monitor
    @State private var removal: [EventTimer] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(l("Scheduled timers", "Cronômetros agendados")).font(.headline)
                Spacer()
                if model.eventQueue.count > 1 {
                    Button(l("Cancel all…", "Cancelar todos…")) { removal = model.eventQueue }
                        .confirmationDialog(
                            l(
                                "Cancel \(removal.count) scheduled timers?",
                                "Cancelar \(removal.count) cronômetros agendados?"),
                            isPresented: Binding(get: { !removal.isEmpty }, set: { if !$0 { removal = [] } }),
                            titleVisibility: .visible, presenting: removal
                        ) { slots in
                            Button(l("Cancel scheduled timers", "Cancelar agendamentos"), role: .destructive) {
                                for slot in slots where model.eventQueue.contains(slot) { model.cancelEvent(slot) }
                            }
                            Button(l("Keep timers", "Manter agendamentos"), role: .cancel) {}
                        } message: { _ in
                            Text(
                                l(
                                    "A running timer will keep going.",
                                    "O cronômetro em andamento continuará ativo."))
                        }
                }
            }
            ForEach(model.eventQueue) { slot in
                HStack {
                    VStack(alignment: .leading) {
                        Text(verbatim: slot.event.title).lineLimit(1).help(slot.event.title)
                        if !slot.event.project.isEmpty {
                            Text(verbatim: slot.event.project).lineLimit(1).font(.callout).foregroundStyle(
                                .secondary)
                        }
                    }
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

struct EventDay: Identifiable {
    let id = UUID()
    let slots: [EventTimer]
    let project: String
}

struct EventDayView: View {
    @ObservedObject var model: Monitor
    let day: EventDay
    @Environment(\.dismiss) private var dismiss
    @State private var project = ""
    @State private var chosen = Set<String>()
    @State private var failed = false

    private var allowed: Bool {
        model.enabled && model.professional && model.unlocked && !model.changingHistory && !model.hub.locked
    }
    private var selection: [EventTimer] {
        day.slots.filter { chosen.contains($0.id) }.map { $0.assigned(to: project) }
    }
    var body: some View {
        let picks = selection
        let queue = model.eventQueue
        let now = Date.now
        let valid = (try? EventTimer.adding(picks, to: queue, projects: model.projects, at: now)) != nil
        VStack(alignment: .leading, spacing: 12) {
            Label(l("Schedule several timers", "Agendar vários cronômetros"), systemImage: "calendar.badge.clock")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            TimerProjectPicker(projects: model.projects, project: $project)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(day.slots) { slot in
                        row(slot, queue: queue, picks: picks, now: now)
                    }
                }.padding(6)
            }.frame(height: 198)
            HStack {
                Text(l("\(picks.count) selected", "\(picks.count) selecionados")).bold()
                Text("· " + picks.reduce(0.0) { $0 + $1.event.seconds }.elapsed)
                Spacer()
                Text(l("\(queue.count) of 20 already queued", "\(queue.count) de 20 já na fila"))
            }.monospacedDigit()
            hint(
                l(
                    "Non-billable. Chrona checks each event again before starting. Changes, idle or private time and other timers can prevent recording. Quitting or disabling Professional clears the queue.",
                    "Sem cobrança. O Chrona confere cada evento antes de iniciar. Alterações, inatividade, horários privados e outros cronômetros podem impedir o registro. Sair ou desativar o modo Profissional limpa a fila."
                ))
            if failed && !model.eventNotice.isEmpty {
                Text(model.eventNotice).foregroundStyle(Color.rose)
            } else if !valid && !picks.isEmpty {
                Text(l("Check the project, times and available slots.", "Confira projeto, horários e vagas."))
                    .foregroundStyle(Color.rose)
            }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Schedule selected", "Agendar seleção")) {
                    if model.queue(picks) { dismiss() } else { failed = true }
                }.buttonStyle(.borderedProminent).disabled(!allowed || !valid || model.preview)
            }
        }.padding(19).frame(width: 534).background(Color.surface)
            .onChange(of: allowed) { if !allowed { dismiss() } }
            .onChange(of: chosen) { failed = false }
            .onChange(of: project) { failed = false }
            .onAppear {
                if model.projects.contains(where: { $0.id == day.project }) { project = day.project }
                #if DEBUG
                    if model.preview {
                        chosen = Set(
                            day.slots.enumerated().compactMap { [0, 2].contains($0.offset) ? $0.element.id : nil })
                    }
                #endif
            }
    }

    private func row(_ slot: EventTimer, queue: [EventTimer], picks: [EventTimer], now: Date) -> some View {
        let selected = chosen.contains(slot.id)
        let others = queue + picks.filter { $0.id != slot.id }
        let enabled = slot.canQueue(among: others, at: now)
        let toggle = Binding<Bool>(
            get: { chosen.contains(slot.id) },
            set: { on in
                if on { chosen.insert(slot.id) } else { chosen.remove(slot.id) }
            })
        let style = Date.FormatStyle().day().month().year().hour().minute().locale(uiLocale)
        let sameDay = Calendar.current.isDate(slot.event.start, inSameDayAs: slot.event.end)
        let end =
            sameDay
            ? slot.event.end.formatted(.dateTime.hour().minute().locale(uiLocale))
            : slot.event.end.formatted(style)
        let time = slot.event.start.formatted(style) + " – " + end
        return Toggle(isOn: toggle) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: slot.event.title).lineLimit(2).help(slot.event.title)
                    Text(time).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if !enabled {
                    Text(
                        others.count >= 20
                            ? l("Queue full", "Fila cheia")
                            : (slot.canQueue(among: [], at: now)
                                ? l("Conflict", "Conflito") : l("Unavailable", "Indisponível"))
                    )
                    .font(.callout).fixedSize()
                }
            }
        }.disabled(!selected && !enabled)
    }
}
