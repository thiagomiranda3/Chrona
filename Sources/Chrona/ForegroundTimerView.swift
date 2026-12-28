import ChronaCore
import SwiftUI

extension Monitor {
    func acceptsForegroundRule(_ rule: ForegroundTimerRule) -> Bool {
        rule.accepts(apps[rule.id], projects: projects)
            && !(defaults.stringArray(forKey: "privateApps") ?? []).contains(rule.id)
    }

    func changeForegroundRule(_ rule: ForegroundTimerRule, remove: Bool) throws {
        guard enabled, professional, !preview, !hub.locked, unlocked, !changingHistory else {
            throw HistoryError.disabled
        }
        var next = foregroundRules
        if remove {
            guard let index = next.firstIndex(of: rule) else { throw WorkError.stale }
            next.remove(at: index)
        } else {
            guard acceptsForegroundRule(rule), !next.contains(where: { $0.id == rule.id }) else {
                throw WorkError.stale
            }
            next.append(rule)
        }
        defaults.set(try JSONEncoder().encode(next), forKey: "foregroundTimers")
        foregroundRules = next
        if remove, timedApp == rule.id { saveTimer() }
        sample()
    }

    /// Share the tracker's input and idle boundaries, including a return between samples.
    func followForeground(
        _ app: AppInfo?, current: Session?, closed: Session?, checkpoint: Session?, at now: Date
    ) {
        if suppressedApp != app?.id { suppressedApp = nil }
        let rule = foregroundRules.first { $0.id == current?.app && $0.id != suppressedApp }
        let eligible = rule?.accepts(app, projects: projects) == true
        if let timedApp {
            if !eligible || timedApp != current?.app || closed?.reason == "idle" {
                saveTimer(at: closed?.end ?? now)
            } else {
                if let checkpoint { saveTimer(at: checkpoint.end, finish: false) }
                return
            }
        }
        guard workTimer == nil, let rule, eligible, let current else { return }
        let start = closed?.reason == "idle" || active == nil ? current.start : now
        beginWork(rule.title, project: rule.project, at: start)
        if workTimer != nil { timedApp = rule.id }
    }
}

struct ForegroundTimerView: View {
    @ObservedObject var model: Monitor
    @State private var expanded = false
    @State private var app = ""
    @State private var project = ""
    @State private var title = ""
    @State private var message = ""

    private var choices: [AppInfo] {
        let hidden = Set(model.defaults.stringArray(forKey: "privateApps") ?? [])
        let used = Set(model.foregroundRules.map(\.id))
        return model.apps.values.filter {
            !$0.ignored && $0.id != Confidential.id && !hidden.contains($0.id) && !used.contains($0.id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Section(l("Timers by app", "Cronômetros por app")) {
            ForEach(model.foregroundRules) { rule in
                HStack {
                    VStack(alignment: .leading) {
                        Text((model.apps[rule.id]?.name ?? rule.id) + " → " + rule.title)
                        hint(rule.project.isEmpty ? l("No project", "Sem projeto") : rule.project)
                        if !model.acceptsForegroundRule(rule) {
                            hint(l("Paused · Check app and project", "Em pausa · Verifique o app e o projeto"))
                        }
                    }
                    Spacer()
                    Button(l("Remove", "Remover"), role: .destructive) { update(rule, remove: true) }
                        .disabled(model.preview || model.changingHistory)
                }
            }
            Button {
                message = ""
                expanded = true
            } label: {
                Label(l("New automatic timer…", "Novo cronômetro automático…"), systemImage: "plus")
            }
            if !expanded && !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
        }
        .sheet(isPresented: $expanded) {
            VStack(alignment: .leading, spacing: 16) {
                Label(l("Timer by app", "Cronômetro por app"), systemImage: "timer")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                fields
                if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            }.padding(24).frame(width: 475).fixedSize(horizontal: false, vertical: true)
        }
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_AUTO_TIMER"] != nil {
                    expanded = true
                    app = choices.first?.id ?? ""
                    title = l("Design review", "Revisão de design")
                }
            }
        #endif
    }

    @ViewBuilder private var fields: some View {
        let rule = ForegroundTimerRule(app: app, title: title, project: project)
        hint(
            l(
                "Record non-billable time while the app is in front. Switching apps or going idle ends the entry. Other timers take priority. After a manual stop, switch away and back to restart.",
                "Registra tempo não faturável enquanto o app estiver em primeiro plano. Trocar de app ou ficar inativo encerra o registro. Outros cronômetros têm prioridade. Se parar manualmente, saia do app e volte para reiniciar."
            ))
        Form {
            Picker(l("App", "App"), selection: $app) {
                Text(l("Choose an app", "Escolha um app")).tag("")
                ForEach(choices) { item in Text(item.name).tag(item.id) }
            }
            if !app.isEmpty { hint(app) }
            Picker(l("Project", "Projeto"), selection: $project) {
                Text(l("No project", "Sem projeto")).tag("")
                ForEach(model.projects) { item in Text(item.id).tag(item.id) }
            }
            TextField(l("Task name", "Nome da tarefa"), text: $title)
                .accessibilityLabel(l("Task name", "Nome da tarefa"))
        }.textFieldStyle(.roundedBorder)
        HStack {
            Spacer()
            Button(l("Cancel", "Cancelar")) {
                expanded = false
                message = ""
            }.keyboardShortcut(.cancelAction)
            Button(l("Enable timer", "Ativar cronômetro")) { update(rule, remove: false) }
                .keyboardShortcut(.defaultAction)
                .disabled(model.preview || model.changingHistory || !model.acceptsForegroundRule(rule))
        }
    }

    private func update(_ rule: ForegroundTimerRule, remove: Bool) {
        do {
            try model.changeForegroundRule(rule, remove: remove)
            message = ""
            if !remove {
                expanded = false
                app = ""
                project = ""
                title = ""
            }
        } catch { message = workMessage(error) }
    }
}
