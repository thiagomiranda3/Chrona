import ChronaCore
import SwiftUI
import UserNotifications

extension CoachDelivery.Prompt {
    fileprivate var bit: Int {
        switch self {
        case .intention: 1
        case .pause: 2
        case .returnToGoal: 4
        case .reflect: 8
        case .progress: 16
        case .meeting: 32
        }
    }
    fileprivate var label: String {
        switch self {
        case .intention: l("Set an intention", "Definir objetivo")
        case .pause: l("Take a break", "Fazer uma pausa")
        case .returnToGoal: l("Refocus", "Retomar o foco")
        case .reflect: l("Check in", "Registrar como me sinto")
        case .meeting: l("After a meeting", "Depois de uma reunião")
        case .progress: l("Recognize progress", "Reconhecer progresso")
        }
    }
    fileprivate func text(direct: Bool) -> String {
        switch self {
        case .intention:
            direct
                ? l("Choose one outcome for today.", "Escolha um objetivo para hoje.")
                : l("What would you like to finish today?", "O que gostaria de concluir hoje?")
        case .pause:
            direct
                ? l("Take five minutes away from the screen.", "Faça uma pausa de cinco minutos longe da tela.")
                : l(
                    "Would a few minutes away from the screen help?",
                    "Que tal passar alguns minutos longe da tela?")
        case .returnToGoal:
            direct
                ? l(
                    "Review your intention and choose the next step.",
                    "Reveja o objetivo e escolha o próximo passo.")
                : l("Is this still what you want to be doing?", "Ainda é nisso que quer usar seu tempo?")
        case .reflect:
            direct
                ? l("Record your energy in Daily review.", "Registre sua energia na Revisão diária.")
                : l("How is your energy this afternoon?", "Como está sua energia agora?")
        case .meeting:
            direct
                ? l("Write down the next step from your meeting.", "Anote o próximo passo da reunião.")
                : l(
                    "What do you want to follow up on after your meeting?",
                    "O que você quer acompanhar depois da reunião?")
        case .progress:
            direct
                ? l("Pause to recognize what you finished.", "Reserve um momento para reconhecer o que avançou.")
                : l("What went well that you would like to repeat?", "O que deu certo e você gostaria de repetir?")
        }
    }
}

extension Monitor {
    func coachCheckIn() async throws {
        let limit = defaults.integer(forKey: "coachDaily")
        let now = Date()
        guard rulesAllowed, canNotify, limit > 0, !clock.running,
            let current = active, !inventoryExclusions.contains(current.app),
            defaults.double(forKey: "coachSnooze") <= now.timeIntervalSince1970,
            now.timeIntervalSince(defaults.object(forKey: "lastBreak") as? Date ?? .distantPast) >= 3600,
            now.timeIntervalSince(lastCoachEvaluation) >= 300
        else { return }
        let schedule = WorkSchedule(
            workdays: workdays, start: defaults.integer(forKey: "startHour"),
            end: defaults.integer(forKey: "endHour"))
        guard schedule.includes(now) else { return }
        var state =
            (defaults.data(forKey: "coachDelivery").flatMap {
                try? JSONDecoder().decode(CoachDelivery.self, from: $0)
            }) ?? CoachDelivery()
        guard state.available(at: now, limit: limit) else { return }
        lastCoachEvaluation = now
        let db = store
        let plan = try await Task.detached(priority: .utility) { try db.routine() }.value
        guard rulesAllowed, canNotify, !clock.running, defaults.integer(forKey: "coachDaily") == limit,
            defaults.double(forKey: "coachSnooze") <= now.timeIntervalSince1970,
            active?.id == current.id, !inventoryExclusions.contains(current.app)
        else { return }
        let calendarID = defaults.string(forKey: "coachCalendar") ?? ""
        let moment = await checkMeetingCalendar(calendarID, at: now)
        guard rulesAllowed, canNotify, !clock.running, defaults.integer(forKey: "coachDaily") == limit,
            defaults.double(forKey: "coachSnooze") <= now.timeIntervalSince1970,
            calendarID == (defaults.string(forKey: "coachCalendar") ?? ""),
            active?.id == current.id, !inventoryExclusions.contains(current.app)
        else { return }
        let mask = defaults.object(forKey: "coachTopics") as? Int ?? 31
        var topics = Set(CoachDelivery.Prompt.allCases.filter { $0.bit & mask != 0 })
        if !calendarID.isEmpty { topics.insert(.meeting) }
        if defaults.integer(forKey: "breakMinutes") > 0 || rules.suggestBreak { topics.remove(.pause) }
        let distracted = apps[current.app]?.rating == "Distracting" ? current.seconds : 0
        guard
            let tip = state.next(
                at: now, limit: limit, routine: plan, run: today.runSeconds,
                focus: today.focusSeconds, distraction: distracted, allowed: topics, meeting: moment)
        else { return }
        let message = UNMutableNotificationContent()
        message.title = l("Chrona · Daily review", "Chrona · Revisão diária")
        message.body =
            needsAuth
            ? l("Open Chrona for details.", "Abra o Chrona para ver os detalhes.")
            : tip.text(direct: defaults.bool(forKey: "coachDirect"))
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "personal.coach", content: message, trigger: nil))
        state.record(tip, at: now)
        defaults.set(try JSONEncoder().encode(state), forKey: "coachDelivery")
    }
}

struct CoachingView: View {
    @ObservedObject var model: Monitor
    let day: Date
    let plan: Routine
    let report: Report
    let review: DailyReview
    @AppStorage("coachDaily") private var limit = 0
    @AppStorage("coachTopics") private var topics = 31
    @AppStorage("coachDirect") private var direct = false
    @AppStorage("notifications") private var notifications = false
    @AppStorage("coachSnooze") private var snooze = 0.0
    @State private var text = ""
    @State private var done = false
    @State private var error = ""
    @State private var baseline = Reflection()
    @State private var history = false
    private var reflection: Reflection { plan.reflection(on: day, period: 0) }
    private var off: Bool { plan.breaks?.contains { $0.contains(day) } == true }
    private var current: Bool { Calendar.current.isDateInToday(day) }

    private func save() {
        guard model.enabled, model.unlocked, !model.professional, !model.changingHistory else { return }
        do {
            let before = try model.store.routine()
            var next = before
            var value = before.reflection(on: day, period: 0)
            guard value.intention == baseline.intention, value.completed == baseline.completed else {
                throw ProtectionError.changed
            }
            try value.outcome(text, done: done)
            next.reflect(value, on: day, period: 0)
            try model.store.saveRoutine(next, replacing: before)
            baseline = value
            text = value.intention ?? ""
            done = value.completed ?? false
            model.revision += 1
            error = ""
        } catch {
            self.error = l(
                "Check the text or reopen the day if it changed.", "Confira o texto ou reabra o dia se ele mudou.")
        }
    }
    private var intention: some View {
        panel(l("One outcome", "Objetivo do dia")) {
            HStack {
                let blank = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                TextField(l("What matters today?", "O que é importante hoje?"), text: $text)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(l("Daily outcome", "Objetivo do dia"))
                Toggle(l("Done", "Concluído"), isOn: $done).toggleStyle(.checkbox).disabled(blank)
                Button(l("Save", "Salvar")) { save() }.disabled(
                    text.count > 180 || (blank && baseline.intention == nil))
            }
            if text.count > 180 {
                Text(l("Limit of 180 characters", "Limite de 180 caracteres") + " · " + String(text.count))
                    .foregroundStyle(Color.rose)
            } else if !error.isEmpty {
                Text(error).foregroundStyle(Color.rose)
            }
            HStack {
                hint(l("Clear the text and save to remove this outcome.",
                    "Apague o texto e salve para remover o objetivo."))
                Spacer()
                Button(l("Past outcomes", "Objetivos anteriores")) { history = true }
                    .sheet(isPresented: $history) {
                        OutcomeHistoryView(day: day, plan: plan, canReuse: text.isEmpty) { draft in
                            guard text.isEmpty, model.unlocked, !model.professional else { return }
                            text = draft
                            done = false
                            error = ""
                        }
                    }
            }
        }
    }
    private var tip: CoachDelivery.Prompt {
        if off || (1...2).contains(reflection.energy) { return .pause }
        if reflection.completed == true { return .progress }
        if reflection.intention == nil { return .intention }
        if report.quickReturns >= 5 { return .returnToGoal }
        if !reflection.rated { return .reflect }
        return report.focusSeconds >= 1800 ? .progress : .returnToGoal
    }
    private var reason: String {
        if off { return l("Day off", "Dia de folga") }
        if (1...2).contains(reflection.energy) { return l("Energy", "Energia") + " · \(reflection.energy)/5" }
        if reflection.completed == true { return l("Outcome marked done", "Objetivo concluído") }
        if reflection.intention == nil { return l("No outcome set", "Sem objetivo definido") }
        if report.quickReturns >= 5 { return l("Quick returns", "Voltas rápidas") + " · \(report.quickReturns)" }
        if !reflection.rated { return l("No all-day rating", "Dia ainda sem avaliação") }
        return l("Focus", "Foco") + " · " + report.focusSeconds.elapsed
    }
    private var guidance: some View {
        panel(l("A moment to reflect", "Um momento para refletir")) {
            Text(tip.text(direct: direct)).font(.title3.weight(.medium))
            hint(reason)
            if let average = review.average {
                studioValue(
                    l("Same weekday average", "Média para este dia da semana"), average.elapsed, "calendar")
                studioValue(l("Recorded", "Registrado"), report.total.elapsed, "clock")
            }
            if current {
                HStack {
                    Button(l("5 min break", "Pausa de 5 min")) {
                        model.clock.start(model, seconds: 300, rest: true)
                    }
                    if !off {
                        Button(l("Focus for 15 min", "Foco por 15 min")) { model.clock.start(model, seconds: 900) }
                    }
                }.disabled(model.clock.running || !model.canRegister)
            }
        }
    }
    private func enabled(_ topic: CoachDelivery.Prompt) -> Binding<Bool> {
        Binding(
            get: { topics & topic.bit != 0 },
            set: { value in
                if value { topics |= topic.bit } else { topics &= ~topic.bit }
            })
    }
    private var preferences: some View {
        panel(l("Coaching preferences", "Preferências de orientação")) {
            HStack {
                Picker(l("Tone", "Tom"), selection: $direct) {
                    Text(l("Questions", "Perguntas")).tag(false)
                    Text(l("Direct", "Direto")).tag(true)
                }
                Picker(l("Reminders per day", "Lembretes por dia"), selection: $limit) {
                    Text(l("Off", "Desligado")).tag(0)
                    ForEach(1...4, id: \.self) { Text(String($0)).tag($0) }
                }
            }
            if limit > 0 {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)]) {
                    ForEach(CoachDelivery.Prompt.allCases.filter { $0 != .meeting }, id: \.self) { topic in
                        Toggle(topic.label, isOn: enabled(topic)).toggleStyle(.checkbox)
                    }
                }
                MeetingCoach(model: model)
                if !notifications {
                    hint(
                        l(
                            "Enable notifications in Settings to receive reminders.",
                            "Ative as notificações em Ajustes para receber os lembretes."))
                }
                Button(
                    snooze > Date().timeIntervalSince1970
                        ? l("Resume reminders", "Retomar lembretes")
                        : l("Mute until tomorrow", "Silenciar até amanhã")
                ) {
                    snooze =
                        snooze > Date().timeIntervalSince1970
                        ? 0
                        : (Calendar.current.dateInterval(of: .day, for: .now)?.end ?? .now).timeIntervalSince1970
                }
            }
            hint(
                l(
                    "Local analysis. Reminders are at least an hour apart, during active hours on workdays. Days off stay quiet.",
                    "Análise local. Lembretes com intervalo mínimo de uma hora, dentro do horário ativo dos dias úteis. Folgas ficam em silêncio."
                ))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_MEETING"] != nil {
                    preferences
                } else {
                    intention
                    guidance
                    preferences
                }
            #else
                intention
                guidance
                preferences
            #endif
        }
        .onAppear {
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_MEETING"] != nil { limit = 2 }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_OUTCOMES"] != nil { history = true }
            #endif
            baseline = reflection
            text = reflection.intention ?? ""
            done = reflection.completed ?? false
        }
    }
}

private struct OutcomeHistoryView: View {
    let day: Date
    let plan: Routine
    let canReuse: Bool
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var window = OutcomeHistory.Window.month
    @State private var pending = false
    @State private var selected: Date?

    private func item(_ entry: OutcomeHistory.Entry) -> some View {
        let state = entry.completed ? l("Done", "Concluído") : l("Open", "Em aberto")
        let date = studioDate(entry.id)
        return HStack(spacing: 12) {
            Image(systemName: entry.completed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(entry.completed ? Color.sea : Color.quiet).font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.text).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                Text(date + " · " + state).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.padding(.vertical, 5).contentShape(Rectangle())
            .accessibilityRepresentation { Text([date, entry.text, state].joined(separator: ", ")) }
    }

    private func summary(_ data: OutcomeHistory) -> some View {
        let total = String(data.entries.count)
        let completed = String(data.completed)
        let percent = data.completion?.formatted(.percent.precision(.fractionLength(0)).locale(uiLocale))
        let title = l("\(completed) of \(total) completed", "Concluídos · \(completed) de \(total)")
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let percent { Text(percent).font(.headline.monospacedDigit()) }
            }
            Track(ratio: data.completion ?? 0, color: .sea).accessibilityHidden(true)
        }.padding(12).background(Color.control, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
    }

    var body: some View {
        let data = OutcomeHistory(plan, before: day, window: window)
        let rows = pending ? data.entries.filter { !$0.completed } : data.entries
        let choice = rows.first { $0.id == selected }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l("Past outcomes", "Objetivos anteriores"), systemImage: "clock.arrow.circlepath")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker(l("Previous days", "Dias anteriores"), selection: $window) {
                    ForEach(OutcomeHistory.Window.allCases, id: \.self) { item in
                        Text(String(item.rawValue) + l(" days", " dias")).tag(item)
                    }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 212)
            }
            hint(l("Only days with a saved outcome before ", "Só dias com objetivo salvo antes de ") + studioDate(day))
            if !data.entries.isEmpty {
                summary(data)
                Toggle(l("Open only", "Só em aberto") + " · " + String(data.open), isOn: $pending)
            }
            if rows.isEmpty {
                ContentUnavailableView(
                    data.entries.isEmpty
                        ? l("No outcomes in this period", "Nenhum objetivo neste período")
                        : l("All outcomes completed", "Todos os objetivos concluídos"),
                    systemImage: data.entries.isEmpty ? "calendar" : "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(rows, selection: $selected) { entry in item(entry) }
                    .listStyle(.inset).accessibilityLabel(l("Saved outcomes", "Objetivos salvos"))
            }
            if data.entries.isEmpty && window != .quarter {
                hint(l("Choose a longer period to look further back.", "Escolha um período maior para ver dias anteriores."))
            } else if canReuse && !rows.isEmpty {
                hint(l("The copy stays in a draft until you save. The original stays unchanged.",
                    "A cópia fica como rascunho até você salvar. O objetivo original continua igual."))
            } else if !rows.isEmpty {
                hint(l("Clear the current text to reuse a previous outcome.",
                    "Limpe o texto atual para reutilizar um objetivo anterior."))
            }
            HStack {
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Reuse", "Reutilizar")) {
                    guard let choice, canReuse else { return }
                    choose(choice.text)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(choice == nil || !canReuse)
            }
        }.padding(20).frame(width: 584, height: 510).background(Color.surface)
            .onChange(of: rows, initial: true) {
                if choice == nil { selected = rows.first?.id }
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--preview"),
                    ProcessInfo.processInfo.environment["CHRONA_OUTCOMES"] == "open" {
                    pending = true
                }
            }
            #endif
    }
}
