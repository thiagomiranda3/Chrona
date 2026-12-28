import ChronaCore
import SwiftUI
import UserNotifications

extension Monitor {
    func goalValues() async throws -> [UUID: Double] {
        let tasks = goals
        let db = store
        let minutes = focus
        return try await Task.detached(priority: .utility) {
            var values = [UUID: Double]()
            var plan = Routine()
            plan.breaks = try db.timeOff()
            for period in Set(tasks.map(\.period)) {
                let interval = Calendar.current.dateInterval(
                    of: Period(rawValue: period)?.unit ?? .day, for: Date())!
                let needsFocus = tasks.contains { $0.period == period && $0.target == "Focus" }
                let report: Report
                if needsFocus || plan.breaks?.isEmpty == false {
                    let archive = try db.dashboard(interval)
                    report = Report(plan.eligible(archive, in: interval), in: interval, focusMinutes: minutes)
                } else {
                    report = try db.comparison(in: interval)
                }
                for goal in tasks where goal.period == period {
                    switch goal.target {
                    case "Total": values[goal.id] = report.total
                    case "Focus": values[goal.id] = report.focusSeconds
                    default: values[goal.id] = report.apps[goal.target] ?? report.categories[goal.target] ?? 0
                    }
                }
            }
            return values
        }.value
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
                        : (apps[goal.target]?.name ?? goal.target)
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
    @State var target = "Total"
    @State var minutes = 60
    @State var period = Period.day
    @State var limit = false
    @State private var flexible = false
    @State private var restMinutes = 30
    @State var values = [UUID: Double]()
    @State private var resting = false
    var body: some View {
        panel(l("Current goals", "Metas atuais")) {
            if resting {
                Label(
                    l("Time off. Goals and reminders are paused.", "Descanso. Metas e lembretes estão suspensos."),
                    systemImage: "leaf"
                )
                .foregroundStyle(Color.sea)
            }
            HStack {
                Picker(l("Goal target", "Alvo da meta"), selection: $target) {
                    Text("Total").tag("Total")
                    Text(Page.focus.title).tag("Focus")
                    ForEach(Set(model.apps.values.map(\.category)).sorted(), id: \.self) { Text($0) }
                    ForEach(model.apps.values.sorted { $0.name < $1.name }) { Text($0.name).tag($0.id) }
                }.labelsHidden()
                Picker(l("Goal period", "Período da meta"), selection: $period) {
                    ForEach([Period.day, .week, .month], id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden()
                TextField("min", value: $minutes, format: .number)
                    .accessibilityLabel(l("Minutes", "Minutos")).frame(width: 60)
                Text("min")
                Toggle(l("Limit", "Limite"), isOn: $limit)
                Button(l("Add", "Adicionar")) {
                    var goal = Goal(target, minutes: minutes, period: period.rawValue, isLimit: limit)
                    if flexible && period == .day { goal.restDayMinutes = restMinutes }
                    model.goals.append(goal)
                    save()
                }.disabled(minutes < 1 || minutes > (period == .day ? 1440 : 44640))
            }
            if period == .day {
                HStack {
                    Toggle(l("Different target on days off", "Meta diferente nas folgas"), isOn: $flexible)
                    if flexible {
                        Stepper("\(restMinutes) min", value: $restMinutes, in: 1...1440, step: 5)
                    }
                }
                if flexible {
                    Text(
                        l(
                            "The first target applies to your configured workdays.",
                            "A primeira meta vale para os dias de trabalho configurados.")
                    ).font(.caption).foregroundStyle(Color.quiet)
                }
            }
            ForEach(model.goals) { goal in
                let current = goal.targetMinutes(on: .now, workdays: model.workdays)
                if let rest = goal.restDayMinutes {
                    Text(
                        l("Workdays", "Dias úteis") + " · \(goal.minutes) min   " + l("Days off", "Folgas")
                            + " · \(rest) min"
                    )
                    .font(.caption).foregroundStyle(Color.quiet)
                }
                HStack {
                    Text(
                        (model.apps[goal.target]?.name ?? goal.target) + " · "
                            + (Period(rawValue: goal.period)?.title ?? ""))
                    Spacer()
                    Text(values[goal.id, default: 0].elapsed + " / \(current) min")
                    Button {
                        model.goals.removeAll { $0.id == goal.id }
                        save()
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                ProgressView(value: min(1, values[goal.id, default: 0] / max(1, Double(current) * 60))).tint(
                    goal.isLimit ? .orange : .teal)
            }
        }.task(id: model.revision) {
            do {
                resting = try model.store.timeOff().contains { $0.contains(.now) }
                values = try await model.goalValues()
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
    func save() {
        model.attempt {
            try model.store.set("goals", model.goals)
            model.revision += 1
        }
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
