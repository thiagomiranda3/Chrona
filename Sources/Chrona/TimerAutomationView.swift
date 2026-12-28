import ChronaCore
import SwiftUI

extension TimerAutomation.Event {
    var label: String {
        self == .started ? l("Start timer", "Iniciar cronômetro") : l("Stop and save", "Parar e salvar")
    }
}

extension TimerAutomation.Input {
    fileprivate var label: String {
        switch self {
        case .none: l("No input", "Sem dados")
        case .totals: l("Duration and billable status", "Duração e status faturável")
        case .task: l("Also task and project", "Incluir tarefa e projeto")
        }
    }
}

extension Monitor {
    func clearTimerAutomations() {
        clearEvents()
        defaults.removeObject(forKey: "foregroundTimers")
        pendingBrowser = nil
        foregroundRules = []
        suppressedApp = nil
        defaults.removeObject(forKey: "timerAutomations")
        timerAutomations = []
        timerAutomationStatus = ""
    }

    func changeTimerAutomation(_ grant: TimerAutomation, authorize: Bool) throws {
        guard enabled, professional, !preview, !hub.locked, unlocked, !changingHistory, grant.valid else {
            throw HistoryError.disabled
        }
        var next = timerAutomations.filter { $0.event != grant.event }
        if authorize {
            guard grant.project == nil || projects.contains(where: { $0.id == grant.project }) else {
                throw WorkError.stale
            }
            next.append(grant)
        } else if !timerAutomations.contains(grant) {
            throw WorkError.stale
        }
        defaults.set(try JSONEncoder().encode(next), forKey: "timerAutomations")
        timerAutomations = next
        timerAutomationStatus = ""
    }

    func runTimerShortcut(_ event: TimerAutomation.Event, row: WorkEntry, manual: Bool) {
        guard manual, professional, !preview, canRegister, !hub.locked, !changingHistory, !needsAuth || unlocked,
            let grant = timerAutomations.first(where: { $0.event == event }),
            grant.accepts(row, at: event, manual: manual),
            grant.project == nil || projects.contains(where: { $0.id == grant.project })
        else { return }
        guard runningAutomations.insert(event).inserted else {
            timerAutomationStatus = l(
                "Skipped while shortcut was running.", "Ignorado enquanto o atalho estava em execução.")
            return
        }
        Task {
            defer { runningAutomations.remove(event) }
            guard timerAutomations.contains(grant), canRegister, !changingHistory, !hub.locked,
                !needsAuth || unlocked
            else { return }
            do {
                let payload = try grant.payload(row)
                try store.auditTimerAutomation(grant)
                timerAutomationStatus = l("Running", "Executando") + " · " + grant.name
                _ = try await Task.detached(priority: .utility) {
                    try MacShortcut.invoke(grant.name, input: payload)
                }.value
                if timerAutomations.contains(grant) {
                    timerAutomationStatus = l("Completed", "Concluído") + " · " + grant.name
                }
            } catch {
                if timerAutomations.contains(grant) {
                    timerAutomationStatus = l("Shortcut failed", "Falha no atalho") + " · " + grant.name
                }
            }
        }
    }
}

struct TimerAutomationView: View {
    @ObservedObject var model: Monitor
    @State private var expanded = false
    @State private var event = TimerAutomation.Event.saved
    @State private var input = TimerAutomation.Input.none
    @State private var project: String?
    @State private var name = ""
    @State private var request: TimerAutomation?
    @State private var names = [String]()
    @State private var message = ""
    private var draft: TimerAutomation? {
        try? TimerAutomation(event: event, name: name, input: input, project: project)
    }
    private var example: String {
        guard input != .none else { return l("No data is passed to the shortcut.", "O atalho não recebe dados.") }
        let date = Date(timeIntervalSince1970: 0)
        let row = WorkEntry(
            title: l("Example", "Exemplo"), project: "Demo", start: date,
            end: date.addingTimeInterval(event == .started ? 0 : 900), timed: true, billable: false)
        guard let bytes = try? TimerAutomation(event: event, name: "Preview", input: input).payload(row) else {
            return ""
        }
        return String(decoding: bytes, as: UTF8.self)
    }
    var body: some View {
        Section(l("Timer shortcuts", "Atalhos do cronômetro")) {
            ForEach(model.timerAutomations) { grant in
                HStack {
                    VStack(alignment: .leading) {
                        Text(grant.event.label + " → " + grant.name)
                        hint((grant.project ?? l("All projects", "Todos os projetos")) + " · " + grant.input.label)
                    }
                    Spacer()
                    Button(l("Revoke", "Revogar"), role: .destructive) { update(grant, false) }
                }
            }
            DisclosureGroup(l("Connect an Apple shortcut", "Conectar um Atalho da Apple"), isExpanded: $expanded) {
                fields
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            if !model.timerAutomationStatus.isEmpty { hint(model.timerAutomationStatus) }
        }
        .confirmationDialog(
            l("Authorize this action?", "Autorizar esta ação?"),
            isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
            titleVisibility: .visible, presenting: request
        ) { grant in
            Button(l("Authorize", "Autorizar")) { update(grant, true) }
        } message: { grant in
            Text(confirmation(grant))
        }
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_TRIGGER"] != nil {
                    expanded = true
                    name = l("Review my day", "Revisar meu dia")
                    input = .totals
                }
            }
        #endif
    }

    private func confirmation(_ grant: TimerAutomation) -> String {
        let target = grant.project ?? l("All projects", "Todos os projetos")
        let warning = l(
            "Replaces the existing action for this event. The shortcut may use other services and share data.",
            "Substitui a ação deste evento. O atalho pode usar outros serviços e compartilhar dados.")
        return [grant.event.label + " → " + grant.name, target, grant.input.label, warning].joined(separator: "\n")
    }

    @ViewBuilder private var fields: some View {
        hint(
            l(
                "Run on manual timer actions in Chrona. Browser commands and automatic stops are excluded. A shortcut can share its input with other services.",
                "Execute em ações manuais no Chrona. Comandos do navegador e paradas automáticas ficam de fora. O atalho pode compartilhar dados com outros serviços."
            ))
        Picker(l("When", "Quando"), selection: $event) {
            ForEach(TimerAutomation.Event.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        Picker(l("Project", "Projeto"), selection: $project) {
            Text(l("All projects", "Todos os projetos")).tag(String?.none)
            ForEach(model.projects) { Text($0.id).tag(Optional($0.id)) }
        }
        HStack {
            TextField(l("Shortcut name", "Nome do atalho"), text: $name)
            if names.isEmpty {
                Button(l("List…", "Listar…")) { Task { await list() } }.disabled(model.preview)
            } else {
                Menu(l("Choose", "Escolher")) {
                    ForEach(names, id: \.self) { item in Button(item) { name = item } }
                }
                .fixedSize()
            }
        }
        Picker(l("Input", "Entrada"), selection: $input) {
            ForEach(TimerAutomation.Input.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        if input != .none { hint(l("Example input", "Exemplo de entrada")) }
        Text(example).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        Button(l("Review authorization…", "Revisar autorização…")) { request = draft }
            .disabled(model.preview || draft == nil || model.changingHistory)
    }

    private func update(_ grant: TimerAutomation, _ authorize: Bool) {
        do {
            try model.changeTimerAutomation(grant, authorize: authorize)
            message = ""
            expanded = false
            names = []
            name = ""
            input = .none
            project = nil
        } catch { message = workMessage(error) }
    }
    private func list() async {
        guard !model.preview, model.unlocked, model.enabled else { return }
        do {
            let result = try await Task.detached(priority: .utility) { try MacShortcut.invoke(nil) }.value
            guard model.unlocked, model.enabled else { return }
            names = Set(result).sorted()
            message = names.isEmpty ? l("No shortcuts available.", "Nenhum atalho disponível.") : ""
        } catch { message = l("Cannot list shortcuts.", "Não foi possível listar os atalhos.") }
    }
}
