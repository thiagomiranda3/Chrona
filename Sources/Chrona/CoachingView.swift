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
                TextField(l("What matters today?", "O que é importante hoje?"), text: $text).textFieldStyle(
                    .roundedBorder)
                Toggle(l("Done", "Concluído"), isOn: $done).toggleStyle(.checkbox).disabled(text.isEmpty)
                Button(l("Save", "Salvar")) { save() }.disabled(
                    text.count > 180 || (text.isEmpty && baseline.intention == nil))
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            hint(
                l(
                    "Saved with this day’s personal ratings. Clear the text and save to remove.",
                    "Salvo com as avaliações pessoais deste dia. Apague o texto e salve para remover."))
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
            #endif
            baseline = reflection
            text = reflection.intention ?? ""
            done = reflection.completed ?? false
        }
    }
}
