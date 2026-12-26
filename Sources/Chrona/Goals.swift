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
            for period in Set(tasks.map(\.period)) {
                let interval = Calendar.current.dateInterval(
                    of: Period(rawValue: period)?.unit ?? .day, for: Date())!
                let report = Report(try db.history(interval), in: interval, focusMinutes: minutes)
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
    func checkGoals() {
        Task {
            do {
                try await checkReminders()
                try await renewals()
                guard !goals.isEmpty else { return }
                let values = try await goalValues()
                guard enabled else { return }
                for goal in goals where values[goal.id, default: 0] >= Double(goal.minutes) * 60 {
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
                        : (apps[goal.target]?.name ?? goal.target) + " · \(goal.minutes) min"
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
    @State var values = [UUID: Double]()
    var body: some View {
        panel(l("Current goals", "Metas atuais")) {
            HStack {
                Picker("", selection: $target) {
                    Text("Total").tag("Total")
                    Text(Page.focus.title).tag("Focus")
                    ForEach(Set(model.apps.values.map(\.category)).sorted(), id: \.self) { Text($0) }
                    ForEach(model.apps.values.sorted { $0.name < $1.name }) { Text($0.name).tag($0.id) }
                }.labelsHidden()
                Picker("", selection: $period) {
                    ForEach([Period.day, .week, .month], id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden()
                TextField("min", value: $minutes, format: .number).frame(width: 60)
                Text("min")
                Toggle(l("Limit", "Limite"), isOn: $limit)
                Button(l("Add", "Adicionar")) {
                    model.goals.append(Goal(target, minutes: minutes, period: period.rawValue, isLimit: limit))
                    save()
                }.disabled(minutes < 1 || minutes > 44640)
            }
            ForEach(model.goals) { goal in
                HStack {
                    Text(
                        (model.apps[goal.target]?.name ?? goal.target) + " · "
                            + (Period(rawValue: goal.period)?.title ?? ""))
                    Spacer()
                    Text(values[goal.id, default: 0].elapsed + " / \(goal.minutes) min")
                    Button {
                        model.goals.removeAll { $0.id == goal.id }
                        save()
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                ProgressView(value: min(1, values[goal.id, default: 0] / max(1, Double(goal.minutes) * 60))).tint(
                    goal.isLimit ? .orange : .teal)
            }
        }.task(id: model.revision) {
            do { values = try await model.goalValues() } catch { model.errorMessage = error.localizedDescription }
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
    func checkReminders() async throws {
        let cal = Calendar.current
        let now = Date()
        let center = UNUserNotificationCenter.current()
        if defaults.bool(forKey: "weekly"), let week = cal.dateInterval(of: .weekOfYear, for: now),
            defaults.object(forKey: "lastWeekly") as? Date != week.start,
            let previous = cal.dateInterval(of: .weekOfYear, for: week.start.addingTimeInterval(-1))
        {
            let db = store
            let minutes = focus
            let report = try await Task.detached(priority: .utility) {
                Report(try db.history(previous), in: previous, focusMinutes: minutes)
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
                try await center.add(
                    UNNotificationRequest(identifier: "weekly" + mode.namespace, content: content, trigger: nil))
            }
            defaults.set(week.start, forKey: "lastWeekly")
        }
        let minutes = defaults.integer(forKey: "breakMinutes")
        let hour = cal.component(.hour, from: now)
        let last = defaults.object(forKey: "lastBreak") as? Date ?? .distantPast
        let schedule = WorkSchedule(
            workdays: workdays, start: defaults.integer(forKey: "startHour"),
            end: defaults.integer(forKey: "endHour"))
        if enabled, minutes > 0, schedule.contains(weekday: cal.component(.weekday, from: now), hour: hour),
            let end = today.sessions.last?.end, now.timeIntervalSince(end) < 65
        {
            var from = end
            for row in today.sessions.reversed() {
                if from.timeIntervalSince(row.end) >= Double(idleMinutes) * 60 { break }
                from = row.start
            }
            if now.timeIntervalSince(max(last, from)) >= Double(minutes) * 60 {
                let content = UNMutableNotificationContent()
                if hub.dual { content.subtitle = mode.title }
                content.title = l("Time for a break", "Hora de uma pausa")
                content.body =
                    needsAuth ? "" : l("You’ve been active for ", "Você está em atividade há ") + "\(minutes) min."
                try await center.add(
                    UNNotificationRequest(identifier: "break" + mode.namespace, content: content, trigger: nil))
                defaults.set(now, forKey: "lastBreak")
            }
        }
    }
}
