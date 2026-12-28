import ChronaCore
import SwiftUI

struct RulesView: View {
    @ObservedObject var model: Monitor
    @State private var draft = PersonalRules()
    @State private var section = 0
    @State private var approve = false
    @State private var feedback = ""
    @State private var samples = [String]()
    @State private var recap: LocalRecap?
    @State private var checking = false
    @State private var preview = ""
    private var visible: [AppInfo] {
        let hidden = model.inventoryExclusions
        return model.apps.values.filter { !hidden.contains($0.id) }.sorted { $0.name < $1.name }
    }
    private var categories: [String] {
        Set(visible.map(\.category)).sorted { categoryName($0) < categoryName($1) }
    }
    private var boards: [String] { model.savedBoards.map(\.id) }
    private var goals: [Goal] {
        let options = Set(visible.map(\.id) + categories + ["Total", "Focus"])
        let apps = visible
        return model.goals.filter { goal in
            if let selection = goal.selection { return apps.contains(where: selection.includes) }
            return options.contains(goal.target)
        }
    }
    private func title(_ goal: Goal) -> String {
        let target = goal.displayName(model.apps)
        return target + " · \(goal.minutes) min · " + (Period(rawValue: goal.period)?.title ?? "")
    }
    private var selectedGoal: Goal? { goals.first { $0.id == draft.goalID } }
    private var changedShortcut: Bool {
        draft.shortcutEnabled
            && (!model.rules.shortcutEnabled || draft.shortcut != model.rules.shortcut
                || draft.goalID != model.rules.goalID)
    }
    private var valid: Bool {
        draft.valid && (!draft.launch || visible.contains { $0.id == draft.app })
            && (!draft.suggestBreak || categories.contains(draft.category))
            && (!draft.displays
                || (boards.contains(draft.external)
                    && (draft.internalBoard.isEmpty || boards.contains(draft.internalBoard))))
            && (!draft.shortcutEnabled || selectedGoal != nil)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker(l("Rules", "Regras"), selection: $section) {
                    Text(l("Focus & breaks", "Foco e pausas")).tag(0)
                    Text(l("Displays", "Telas")).tag(1)
                    Text(l("Shortcuts", "Atalhos")).tag(2)
                    Text(l("Report", "Relatório")).tag(3)
                    Text(l("Reminders", "Lembretes")).tag(4)
                }.pickerStyle(.segmented).labelsHidden()
                Spacer()
                if section != 4 {
                    Button(l("Reset", "Reverter")) { draft = model.rules }.disabled(model.rules == draft)
                    Button(l("Save", "Salvar")) { if changedShortcut { approve = true } else { save() } }
                        .disabled(!valid || model.rules == draft)
                }
            }
            if !valid && section != 4 {
                hint(
                    l(
                        "Choose the missing settings or turn off the affected rules before saving.",
                        "Complete as opções ou desative as regras incompletas antes de salvar."))
            }
            if !feedback.isEmpty { hint(feedback) }
            if !model.ruleStatus.isEmpty { hint(model.ruleStatus) }
            switch section {
            case 1: displayFields
            case 2: shortcutFields
            case 3: reportFields
            case 4: SmartReminderView(model: model)
            default: focusFields
            }
            if !preview.isEmpty {
                Label(preview, systemImage: "checkmark.circle").foregroundStyle(Color.sea)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if section != 4 {
                hint(
                    l(
                        "Tests simulate triggers without changing your Mac. Save to apply rules. Pauses, private hours and exclusions still apply.",
                        "Os testes simulam gatilhos sem alterar o Mac. Salve para aplicar as regras. Pausas, horários privados e exclusões continuam valendo."
                    ))
            }
        }
        .onAppear {
            draft = model.rules
            loadRecap()
            #if DEBUG
                if model.preview { section = Int(ProcessInfo.processInfo.environment["CHRONA_RULES"] ?? "") ?? 0 }
            #endif
        }
        .onChange(of: model.revision) { _, _ in loadRecap() }
        .onChange(of: model.ruleStatus) { _, _ in loadRecap() }
        .onChange(of: section) { _, _ in preview = "" }
        .onChange(of: draft) { _, _ in
            preview = ""
            feedback = ""
        }
        .confirmationDialog(
            l("Allow automatic execution?", "Permitir execução automática?"), isPresented: $approve
        ) {
            Button(l("Allow and save", "Permitir e salvar")) { save(approved: true) }
            Button(l("Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            let name = selectedGoal.map(title) ?? ""
            Text(
                l(
                    "Run “\(draft.shortcut)” when \(name) is reached. No history is passed. The shortcut can act on files and services using its own permissions.",
                    "Executar “\(draft.shortcut)” ao atingir \(name). Nenhum histórico será enviado. O atalho pode agir em arquivos e serviços com as permissões dele."
                ))
        }
    }

    private func loadRecap() {
        do { recap = try model.store.localRecap() } catch { feedback = error.localizedDescription }
    }
    private func save(approved: Bool = false) {
        guard valid else { return }
        do {
            try model.configure(draft, approveShortcut: approved)
            loadRecap()
            feedback = l("Rules saved.", "Regras salvas.")
        } catch { feedback = error.localizedDescription }
    }
    @ViewBuilder private var focusFields: some View {
        panel(l("Start focus on launch", "Iniciar foco ao abrir")) {
            HStack {
                Toggle(l("Enable", "Ativar"), isOn: $draft.launch)
                Picker(l("App", "App"), selection: $draft.app) {
                    Text(l("Choose app", "Escolher app")).tag("")
                    ForEach(visible) { app in Text(app.name).tag(app.id) }
                }.labelsHidden()
                Stepper("\(draft.focusMinutes) min", value: $draft.focusMinutes, in: 1...240)
                Button(l("Test", "Testar")) {
                    guard let app = model.apps[draft.app] else { return }
                    var sample = draft
                    sample.launch = true
                    preview =
                        sample.beginsFocus(on: app, excluded: model.inventoryExclusions, busy: model.clock.running)
                        ? l(
                            "Opening \(app.name) would start \(draft.focusMinutes) minutes of focus.",
                            "Abrir \(app.name) iniciaria \(draft.focusMinutes) minutos de foco.")
                        : l(
                            "An existing timer or exclusion prevents starting.",
                            "Um timer ou exclusão impede o início.")
                }.disabled(draft.app.isEmpty)
            }
            hint(
                l(
                    "Only a new launch qualifies. Switching windows never restarts a timer.",
                    "Só vale uma nova abertura. Trocar de janela não reinicia o timer."))
        }
        panel(l("Suggest a break", "Sugerir uma pausa")) {
            HStack {
                Toggle(l("Enable", "Ativar"), isOn: $draft.suggestBreak)
                Picker(l("Category", "Categoria"), selection: $draft.category) {
                    Text(l("Choose category", "Escolher categoria")).tag("")
                    ForEach(categories, id: \.self) { key in Text(categoryName(key)).tag(key) }
                }.labelsHidden()
                Stepper("\(draft.breakMinutes) min", value: $draft.breakMinutes, in: 1...1440)
                Button(l("Test", "Testar")) {
                    var sample = draft
                    sample.suggestBreak = true
                    if sample.dueForBreak(
                        seconds: Double(sample.breakMinutes * 60), current: sample.category, now: .now, last: nil)
                    {
                        preview =
                            categoryName(sample.category) + " · \(sample.breakMinutes) min · "
                            + l("Time for a pause?", "Que tal uma pausa?")
                    }
                }.disabled(draft.category.isEmpty)
            }
            hint(
                l(
                    "Once a day while using this category. Enable notifications in Settings.",
                    "Uma vez por dia durante o uso da categoria. Ative as notificações nos Ajustes."))
        }
        panel(l("Meetings", "Reuniões")) {
            HStack {
                Toggle(l("Silence Chrona reminders", "Silenciar lembretes do Chrona"), isOn: $draft.quiet)
                Spacer()
                Button(l("Test", "Testar")) {
                    var sample = draft
                    sample.quiet = true
                    if sample.silence(category: "Meetings", presence: nil)
                        && !sample.silence(category: nil, presence: nil)
                    {
                        preview = l(
                            "Muted during the meeting. Restored when it ends.",
                            "Silenciados durante a reunião e retomados ao final.")
                    }
                }
            }
            hint(
                l(
                    "While a Meetings app is in front or a possible call is detected with media detection enabled.",
                    "Enquanto um app de Reuniões estiver em primeiro plano ou houver indício de chamada com a detecção de mídia ativa."
                ))
        }
    }

    private var displayFields: some View {
        panel(l("External display", "Tela externa")) {
            Toggle(
                l("Switch saved layouts automatically", "Alternar painéis salvos automaticamente"),
                isOn: $draft.displays)
            Picker(l("Connected", "Conectada"), selection: $draft.external) {
                Text(l("Choose a layout", "Escolher painel")).tag("")
                ForEach(boards, id: \.self) { Text($0).tag($0) }
            }
            Picker(l("Disconnected", "Desconectada"), selection: $draft.internalBoard) {
                Text(l("Keep the current layout", "Manter painel atual")).tag("")
                ForEach(boards, id: \.self) { Text($0).tag($0) }
            }
            hint(
                l(
                    "Save named layouts in Overview. The matching layout also applies at startup.",
                    "Salve painéis com nome na Visão geral. O painel correspondente também será aplicado ao iniciar."
                ))
            Button(l("Simulate connection", "Simular conexão")) {
                var sample = draft
                sample.displays = true
                preview =
                    l("Connected", "Conectada") + " · " + (sample.layout(connected: true, prior: false) ?? "—")
            }.disabled(!boards.contains(draft.external))
        }
    }

    private var shortcutFields: some View {
        panel(l("When a goal is reached", "Ao atingir uma meta")) {
            Toggle(l("Run an Apple shortcut", "Executar um Atalho da Apple"), isOn: $draft.shortcutEnabled)
            Picker(l("Goal", "Meta"), selection: $draft.goalID) {
                Text(l("Choose goal", "Escolha uma meta")).tag(nil as UUID?)
                ForEach(goals) { goal in Text(title(goal)).tag(Optional(goal.id)) }
            }
            HStack {
                TextField(l("Exact shortcut name", "Nome exato do atalho"), text: $draft.shortcut).textFieldStyle(
                    .roundedBorder)
                if !samples.isEmpty {
                    Menu(l("Choose", "Escolher")) {
                        ForEach(samples, id: \.self) { name in Button(name) { draft.shortcut = name } }
                    }.fixedSize()
                }
                Button(l("List shortcuts", "Listar atalhos")) {
                    Task { await readNames() }
                }.disabled(checking || model.preview)
            }
            hint(
                l(
                    "Enter the exact name or request names from Shortcuts. Saves a local permission for this pair. Runs at most once per period, during eligible use. An already reached goal waits for the next period. No activity data is passed.",
                    "Informe o nome exato ou solicite a lista ao app Atalhos. A permissão fica neste Mac e vale só para esse par. Executa no máximo uma vez por período durante o uso permitido. Metas já atingidas aguardam o próximo período. Nenhum dado de uso é enviado."
                ))
            Button(l("Simulate goal", "Simular meta")) {
                let now = Date()
                let base = RuleThreshold(period: now, reached: false)
                if base.advance(period: now, reached: true).trigger, let goal = selectedGoal {
                    preview = title(goal) + " → " + draft.shortcut + l(" · Test only", " · Só simulação")
                }
            }.disabled(selectedGoal == nil || !PersonalRules.safeName(draft.shortcut))
        }
    }
    private func readNames() async {
        guard !model.preview, model.unlocked, !checking else { return }
        checking = true
        defer { checking = false }
        do {
            let names = try await Task.detached(priority: .userInitiated) { try MacShortcut.invoke(nil) }.value
            guard model.unlocked else { return }
            samples = Array(Set(names)).sorted()
            feedback = l("Shortcuts found", "Atalhos encontrados") + " · \(samples.count)"
        } catch { feedback = error.localizedDescription }
    }

    @ViewBuilder private var reportFields: some View {
        panel(l("Seven-day local report", "Relatório local de sete dias")) {
            Toggle(l("Prepare every week", "Preparar toda semana"), isOn: $draft.scheduled)
            HStack {
                Picker(l("Day", "Dia"), selection: $draft.weekday) {
                    ForEach(1...7, id: \.self) { n in Text(uiLocale.calendar.weekdaySymbols[n - 1]).tag(n) }
                }
                Picker(l("Hour", "Hora"), selection: $draft.hour) {
                    ForEach(0..<24, id: \.self) { n in Text(String(format: "%02d:00", n)).tag(n) }
                }.frame(width: 155)
            }
            hint(
                l(
                    "The next eligible use after this time generates a local summary of seven complete days. Only the latest is kept. Turning off or rescheduling clears it.",
                    "O próximo uso permitido após esse horário gera um resumo de sete dias completos. Só o mais recente é mantido. Desativar ou reagendar apaga esse resumo."
                ))
            Button(l("Simulate schedule", "Simular agendamento")) {
                var sample = draft
                sample.scheduled = true
                if let slot = sample.scheduleDate(now: .now),
                    let day = Calendar.current.date(byAdding: .day, value: -7, to: slot)
                {
                    preview =
                        l("Last scheduled window", "Último intervalo previsto") + " · " + studioDate(day) + " – "
                        + studioDate(slot.addingTimeInterval(-1))
                }
            }
        }
        if let recap {
            panel(studioDate(recap.range.start) + " – " + studioDate(recap.range.end.addingTimeInterval(-1))) {
                studioValue("\(recap.applications) apps", recap.seconds.elapsed, "clock")
                ForEach(ranking(recap.categories), id: \.key) { item in
                    studioValue(categoryName(item.key), item.value.elapsed, "circle.fill", shade(item.key))
                }
                Button(l("Save report…", "Salvar relatório…")) { export(recap) }
            }
        }
    }

    private func export(_ data: LocalRecap) {
        let chooser = NSSavePanel()
        chooser.nameFieldStringValue = "Chrona.txt"
        guard chooser.runModal() == .OK, model.unlocked, let url = chooser.url else { return }
        let period = studioDate(data.range.start) + " – " + studioDate(data.range.end.addingTimeInterval(-1))
        let lines =
            ["Chrona · " + period, "Total · " + data.seconds.elapsed, "\(data.applications) apps", ""]
            + ranking(data.categories).map { categoryName($0.key) + " · " + $0.value.elapsed }
        model.attempt { try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) }
    }
}
