import ChronaCore
import SwiftUI
import UserNotifications

extension Monitor {
    func goalValues() async throws -> [UUID: Double] {
        let tasks = goals.map(windowsApps.resolved)
        let metadata = apps
        let db = store
        let minutes = focus
        let job = Task.detached(priority: .utility) {
            var values = [UUID: Double]()
            var plan = Routine()
            plan.breaks = try db.timeOff()
            for period in Set(tasks.map(\.period)) {
                try Task.checkCancellation()
                let interval = Calendar.current.dateInterval(
                    of: Period(rawValue: period)?.unit ?? .day, for: Date())!
                let needsFocus = tasks.contains { $0.period == period && $0.target == "Focus" }
                let report: Report
                if needsFocus || plan.breaks?.isEmpty == false {
                    let archive = try db.dashboard(interval)
                    try Task.checkCancellation()
                    report = Report(plan.eligible(archive, in: interval), in: interval, focusMinutes: minutes)
                } else {
                    report = try db.comparison(in: interval)
                }
                for goal in tasks where goal.period == period {
                    try Task.checkCancellation()
                    values[goal.id] = goal.seconds(in: report, apps: metadata)
                }
            }
            return values
        }
        return try await withTaskCancellationHandler {
            let values = try await job.value
            try Task.checkCancellation()
            return values
        } onCancel: {
            job.cancel()
        }
    }
    func checkGoals(_ due: ReminderClock.Due) {
        Task {
            do {
                let source = store
                let resting = try await Task.detached(priority: .utility) {
                    try source.timeOff().contains { $0.contains(.now) }
                }.value
                guard canNotify && !resting else { return }
                if due.needsMenu { try await suggestCategoryBreak() }
                try await checkReminders(due)
                if due.periodic { try await renewals() }
                guard due.frequent, canNotify else { return }
                if due.needsMenu { try await coachCheckIn() }
                guard !goals.isEmpty else { return }
                let values = try await goalValues()
                guard canNotify else { return }
                for goal in goals
                where values[goal.id, default: 0] >= Double(goal.targetMinutes(on: .now, workdays: workdays)) * 60
                {
                    let key = goal.id.uuidString
                    let start = Calendar.current.dateInterval(
                        of: Period(rawValue: goal.period)?.unit ?? .day, for: Date())!.start
                    guard defaults.object(forKey: key) as? Date != start else { continue }
                    let content = UNMutableNotificationContent()
                    if hub.dual { content.subtitle = mode.title }
                    content.title =
                        goal.isLimit ? l("Limit reached", "Limite atingido") : l("Goal reached", "Meta atingida")
                    content.body =
                        needsAuth
                        ? l("Open Chrona for details.", "Abra o Chrona para ver os detalhes.")
                        : goal.displayName(apps)
                            + " · \(goal.targetMinutes(on: .now, workdays: workdays)) min"
                    guard canNotify else { return }
                    try await UNUserNotificationCenter.current().add(
                        UNNotificationRequest(identifier: key + mode.namespace, content: content, trigger: nil))
                    defaults.set(start, forKey: key)
                }
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

struct GoalsView: View {
    @ObservedObject var model: Monitor
    @State private var values = [UUID: Double]()
    @State private var resting = false
    @State private var editor: GoalDraft?
    @State private var history: Goal?
    @State private var removing: Goal?
    @State private var filter = 0

    private var list: [Goal] {
        model.goals.filter { filter == 0 || $0.isLimit == (filter == 2) }
    }

    private func linked(_ goal: Goal) -> Bool {
        !model.professional && model.rules.shortcutEnabled && model.rules.goalID == goal.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker(l("Show", "Mostrar"), selection: $filter) {
                    Text(l("All", "Tudo") + " · \(model.goals.count)").tag(0)
                    Text(l("Goals", "Metas")).tag(1)
                    Text(l("Limits", "Limites")).tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 285)
                    .accessibilityLabel(l("Show", "Mostrar"))
                Spacer()
                Button {
                    editor = GoalDraft(original: nil, limit: filter == 2)
                } label: {
                    Label(l("Add goal or limit", "Adicionar meta ou limite"), systemImage: "plus")
                }.buttonStyle(.borderedProminent)
            }
            if resting {
                Label(
                    l("Time off. Goals and reminders are paused.", "Descanso. Metas e lembretes estão suspensos."),
                    systemImage: "leaf"
                ).foregroundStyle(Color.sea)
            }
            if list.isEmpty {
                panel(l("How would you like to spend your time?", "Como você quer usar seu tempo?")) {
                    studioValue(
                        l("Goal", "Meta"), l("Reach an amount of time", "Alcançar um tempo de uso"), "flag")
                    studioValue(
                        l("Limit", "Limite"), l("Stay below a threshold", "Ficar abaixo de um tempo de uso"),
                        "hourglass", .apricot)
                    hint(
                        l(
                            "Choose an app, category, focus time or total usage. Try a daily limit in Intelligence → Simulations before saving.",
                            "Escolha um app, uma categoria, tempo de foco ou uso total. Teste um limite diário em Inteligência → Simulações antes de salvar."
                        ))
                }
            } else {
                ForEach(list) { goal in row(goal) }
            }
        }
        .sheet(item: $history) { GoalHistoryView(model: model, goal: $0) }
        .sheet(item: $editor) { draft in
            GoalEditor(model: model, draft: draft) { filter = 0 }
        }
        .alert(
            l("Remove this goal or limit?", "Remover esta meta ou limite?"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { goal in
            Button(l("Cancel", "Cancelar"), role: .cancel) {}
            Button(l("Remove", "Remover"), role: .destructive) {
                guard !linked(goal), model.enabled, model.unlocked, !model.changingHistory, !model.hub.locked
                else { return }
                model.attempt {
                    model.goals = try model.store.changeGoal(original: goal, replacement: nil, mode: model.mode)
                    model.defaults.removeObject(forKey: goal.id.uuidString)
                    model.revision += 1
                }
            }
        } message: { goal in
            Text(
                goal.displayName(model.apps) + " · \(goal.minutes) min. "
                    + l("Your activity history will stay intact.", "Seu histórico de uso será mantido."))
        }
        .task(id: model.revision) {
            do {
                let paused = try model.store.timeOff().contains { $0.contains(.now) }
                let updated = try await model.goalValues()
                guard !Task.isCancelled else { return }
                resting = paused
                values = updated
            } catch { if !Task.isCancelled { model.errorMessage = error.localizedDescription } }
        }
        #if DEBUG
            .onAppear {
                guard model.preview else { return }
                switch ProcessInfo.processInfo.environment["CHRONA_GOALS"] {
                case "new", "subjects": editor = GoalDraft(original: nil, limit: false)
                case "history": history = model.goals.first
                case "weekly": history = model.goals.first { $0.period == "week" }
                case "filtered": history = model.goals.last
                case "edit": editor = GoalDraft(original: model.goals.last, limit: true)
                default: break
                }
            }
        #endif
    }

    private func row(_ goal: Goal) -> some View {
        let current = goal.targetMinutes(on: .now, workdays: model.workdays)
        let limit = Double(current) * 60
        let time = values[goal.id, default: 0]
        let reached = time >= limit
        let name = goal.displayName(model.apps)
        let period = Period(rawValue: goal.period)?.title ?? ""
        let color: Color = goal.isLimit ? .apricot : .sea
        let type = goal.isLimit ? l("Limit", "Limite") : l("Goal", "Meta")
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: goal.isLimit ? "hourglass" : "flag.fill")
                    .foregroundStyle(color).frame(width: 32, height: 32).background(
                        color.opacity(0.13), in: Circle()
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.headline).lineLimit(2).help(name)
                    Text(type + " · " + period).font(.callout).foregroundStyle(Color.quiet)
                }.accessibilityElement(children: .combine)
                Spacer()
                Button(l("History", "Histórico")) { history = goal }
                    .accessibilityLabel(l("History", "Histórico") + " · " + name)
                Button(l("Edit", "Editar")) { editor = GoalDraft(original: goal, limit: goal.isLimit) }
                    .accessibilityLabel(l("Edit", "Editar") + " · " + name).disabled(linked(goal))
                Button {
                    removing = goal
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel(l("Remove", "Remover") + " · " + name).disabled(linked(goal))
            }
            Track(ratio: min(1, time / max(1, limit)), color: color).accessibilityHidden(true)
            HStack {
                Text(time.elapsed + " / " + limit.elapsed).font(.headline).monospacedDigit()
                Spacer()
                if reached {
                    Text(goal.isLimit ? l("Limit reached", "Limite atingido") : l("Goal reached", "Meta atingida"))
                        .foregroundStyle(color).bold()
                } else {
                    Text((limit - time).elapsed + l(" remaining", " restantes")).foregroundStyle(Color.quiet)
                }
            }.accessibilityElement(children: .combine)
            if let rest = goal.restDayMinutes {
                hint(
                    l("Workdays", "Dias de trabalho") + " · \(goal.minutes) min     " + l("Days off", "Folgas")
                        + " · \(rest) min")
            }
            if linked(goal) {
                Label(
                    l(
                        "Linked to a shortcut. Disconnect it in Rules before editing.",
                        "Vinculada a um atalho. Desconecte em Regras antes de editar."), systemImage: "link"
                )
                .font(.callout).foregroundStyle(Color.quiet)
            }
        }.padding(18).surface()
    }
}

extension Monitor {
    func checkReminders(_ due: ReminderClock.Due) async throws {
        let cal = Calendar.current
        let now = Date()
        let center = UNUserNotificationCenter.current()
        if due.periodic, defaults.bool(forKey: "weekly"), let week = cal.dateInterval(of: .weekOfYear, for: now),
            defaults.object(forKey: "lastWeekly") as? Date != week.start,
            let previous = cal.dateInterval(of: .weekOfYear, for: week.start.addingTimeInterval(-1))
        {
            let db = store
            let minutes = focus
            let (report, weekPlan) = try await Task.detached(priority: .utility) {
                let input = try db.dashboard(previous)
                let visible = input.apps.filter { !$0.ignored && $0.id != Confidential.id }
                let report = Report(
                    Archive(apps: visible, sessions: input.sessions), in: previous, focusMinutes: minutes)
                let summary =
                    db.mode == .personal
                    ? try WeeklyPlan(plan: db.routine(), report: report, date: previous.start) : nil
                return (report, summary)
            }.value
            if enabled && report.total > 0 {
                let content = UNMutableNotificationContent()
                if hub.dual { content.subtitle = mode.title }
                content.title = l("Last week in Chrona", "Semana anterior no Chrona")
                content.body =
                    needsAuth
                    ? l("Open Chrona for details.", "Abra o Chrona para ver os detalhes.")
                    : report.total.elapsed + " · " + Page.focus.title + " " + report.focusSeconds.elapsed
                        + " · \(report.apps.count) apps"
                if !needsAuth, let weekPlan, weekPlan.due > 0 {
                    content.body +=
                        " · " + l("On plan ", "No plano ") + weekPlan.matched.elapsed + " / "
                        + weekPlan.due.elapsed
                }
                guard canNotify, defaults.bool(forKey: "weekly") else { return }
                try await center.add(
                    UNNotificationRequest(identifier: "weekly" + mode.namespace, content: content, trigger: nil))
            }
            defaults.set(week.start, forKey: "lastWeekly")
        }
        guard due.frequent, canNotify else { return }
        if !professional, enabled, active != nil, defaults.bool(forKey: "restReminder"),
            let bedtime = defaults.object(forKey: "bedtime") as? Int,
            let target = WindDown.reminder(
                at: now, bedtime: bedtime, last: defaults.object(forKey: "lastRest") as? Date)
        {
            let content = UNMutableNotificationContent()
            content.title = l("Time to wind down", "Hora de desacelerar")
            if !needsAuth {
                content.body = l(
                    "Your bedtime is approaching. Wrap up when ready.",
                    "Seu horário de dormir está chegando. Encerre quando puder.")
            }
            guard canNotify else { return }
            try await center.add(
                UNNotificationRequest(identifier: "windDown" + mode.namespace, content: content, trigger: nil))
            defaults.set(target, forKey: "lastRest")
            return
        }
        guard due.needsMenu else { return }
        let minutes = defaults.integer(forKey: "breakMinutes")
        let hour = cal.component(.hour, from: now)
        let last = defaults.object(forKey: "lastBreak") as? Date ?? .distantPast
        let schedule = WorkSchedule(
            workdays: workdays, start: defaults.integer(forKey: "startHour"),
            end: defaults.integer(forKey: "endHour"))
        if enabled, minutes > 0, schedule.contains(weekday: cal.component(.weekday, from: now), hour: hour),
            active != nil
        {
            if today.breakDue(minutes: minutes, now: now, last: last) {
                let content = UNMutableNotificationContent()
                if hub.dual { content.subtitle = mode.title }
                content.title = l("Time for a break", "Hora de uma pausa")
                content.body =
                    needsAuth ? "" : l("You’ve been active for ", "Você está em atividade há ") + "\(minutes) min."
                guard canNotify else { return }
                try await center.add(
                    UNNotificationRequest(identifier: "break" + mode.namespace, content: content, trigger: nil))
                defaults.set(now, forKey: "lastBreak")
            }
        }
    }
}
