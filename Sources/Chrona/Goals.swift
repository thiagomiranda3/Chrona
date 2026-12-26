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
                guard !goals.isEmpty else { return }
                let values = try await goalValues()
                for goal in goals where values[goal.id, default: 0] >= Double(goal.minutes) * 60 {
                    let key = goal.id.uuidString
                    let start = Calendar.current.dateInterval(
                        of: Period(rawValue: goal.period)?.unit ?? .day, for: Date())!.start
                    guard defaults.object(forKey: key) as? Date != start else { continue }
                    let content = UNMutableNotificationContent()
                    content.title =
                        goal.isLimit ? l("Limit reached", "Limite atingido") : l("Goal reached", "Meta atingida")
                    content.body =
                        needsAuth
                        ? l("Open Chrona for details.", "Abra o Chrona para ver os detalhes.")
                        : (apps[goal.target]?.name ?? goal.target) + " · \(goal.minutes) min"
                    try await UNUserNotificationCenter.current().add(
                        UNNotificationRequest(identifier: key, content: content, trigger: nil))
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

struct ProjectView: View {
    @ObservedObject var model: Monitor
    let data: Report
    @State var name = ""
    @State var client = ""
    @State var rate = 0.0
    var body: some View {
        panel(l("Time by project", "Tempo por projeto")) {
            Picker(l("Active project", "Projeto ativo"), selection: $model.selectedProject) {
                Text(l("Automatic", "Automático")).tag("")
                ForEach(model.projects) { Text($0.id).tag($0.id) }
            }.onChange(of: model.selectedProject) { model.sample() }
            HStack {
                TextField(l("Name", "Nome"), text: $name)
                TextField(l("Client", "Cliente"), text: $client)
                Text(l("Hourly rate", "Valor/hora"))
                TextField("0", value: $rate, format: .number).frame(width: 70)
                Button(l("Create", "Criar")) {
                    model.projects.append(Project(name, client: client, rate: rate))
                    model.attempt { try model.store.set("projects", model.projects) }
                    name = ""
                    client = ""
                    rate = 0
                }.disabled(
                    name.trimmingCharacters(in: .whitespaces).isEmpty || model.projects.contains { $0.id == name }
                        || rate < 0)
            }
            ForEach(model.projects) { project in
                let seconds = data.projects[project.id, default: 0]
                HStack {
                    Text(project.id).bold()
                    Text(project.client).foregroundStyle(.secondary)
                    Spacer()
                    Text(seconds.elapsed)
                    Text(
                        (project.rate * seconds / 3600).formatted(
                            .currency(code: Locale.current.currency?.identifier ?? "USD")))
                }
            }
            Text(l("Unassigned", "Sem projeto") + " · " + data.projects["", default: 0].elapsed)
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
            if report.total > 0 {
                let content = UNMutableNotificationContent()
                content.title = l("Last week in Chrona", "Semana anterior no Chrona")
                content.body =
                    needsAuth
                    ? l("Open Chrona for details.", "Abra o Chrona para ver os detalhes.")
                    : report.total.elapsed + " · " + Page.focus.title + " " + report.focusSeconds.elapsed
                        + " · \(report.apps.count) apps"
                try await center.add(UNNotificationRequest(identifier: "weekly", content: content, trigger: nil))
            }
            defaults.set(week.start, forKey: "lastWeekly")
        }
        let minutes = defaults.integer(forKey: "breakMinutes")
        let hour = cal.component(.hour, from: now)
        let last = defaults.object(forKey: "lastBreak") as? Date ?? .distantPast
        let schedule = WorkSchedule(
            workdays: workdays, start: defaults.integer(forKey: "startHour"),
            end: defaults.integer(forKey: "endHour"))
        if minutes > 0, schedule.contains(weekday: cal.component(.weekday, from: now), hour: hour),
            let end = today.sessions.last?.end, now.timeIntervalSince(end) < 65
        {
            var from = end
            for row in today.sessions.reversed() {
                if from.timeIntervalSince(row.end) >= Double(idleMinutes) * 60 { break }
                from = row.start
            }
            if now.timeIntervalSince(max(last, from)) >= Double(minutes) * 60 {
                let content = UNMutableNotificationContent()
                content.title = l("Time for a break", "Hora de uma pausa")
                content.body =
                    needsAuth ? "" : l("You’ve been active for ", "Você está em atividade há ") + "\(minutes) min."
                try await center.add(UNNotificationRequest(identifier: "break", content: content, trigger: nil))
                defaults.set(now, forKey: "lastBreak")
            }
        }
    }
    func checkForUpdates() {
        guard defaults.bool(forKey: "updates"), !preview,
            Date().timeIntervalSince(defaults.object(forKey: "updateChecked") as? Date ?? .distantPast) >= 86400
        else { return }
        defaults.set(Date(), forKey: "updateChecked")
        Task {
            do {
                let url = URL(string: "https://api.github.com/repos/thiagomiranda3/Chrona/releases/latest")!
                let (data, response) = try await URLSession.shared.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                    let release = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                    let tag = release["tag_name"] as? String, tag.hasPrefix("v"),
                    let installed = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
                else { return }
                if installed.compare(String(tag.dropFirst()), options: .numeric) == .orderedAscending {
                    availableVersion = tag
                }
            } catch { /* Retry on the next daily check. */  }
        }
    }
}
