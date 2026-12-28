import ChronaCore
import SwiftUI

extension GoalSelection {
    @MainActor func displayName(_ apps: [String: AppInfo]) -> String {
        guard !filters.isEmpty else { return l("All visible apps", "Todos os apps visíveis") }
        return filters.map { filter in
            switch filter {
            case .app(let id): return apps[id]?.name ?? id
            case .category(let id): return categoryName(id)
            case .tag(let name): return "#" + name
            }
        }.joined(separator: " ∩ ")
    }
}

extension Goal {
    @MainActor func displayName(_ apps: [String: AppInfo]) -> String {
        if let selection { return selection.displayName(apps) }
        if target == "Focus" { return Page.focus.title }
        return apps[target]?.name ?? categoryName(target)
    }
}

struct ScenarioLimitView: View {
    @ObservedObject var model: Monitor
    let selection: GoalSelection
    let result: UsageScenario
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var restInput: String
    private var minutes: Int { Int(input) ?? 0 }
    private var rest: Int { Int(restInput) ?? 0 }
    @State private var flexible = false
    @State private var error = ""

    init(model: Monitor, selection: GoalSelection, result: UsageScenario, minutes: Int) {
        self.model = model
        self.selection = selection
        self.result = result
        _input = State(initialValue: String(minutes))
        _restInput = State(initialValue: String(minutes))
    }

    private var duplicate: Bool { model.goals.contains(where: selection.conflicts) }
    private var allowed: Bool {
        model.enabled && model.unlocked && !model.changingHistory && !model.hub.locked && !duplicate
            && (1...1440).contains(minutes) && (!flexible || (1...1440).contains(rest))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(l("Review daily limit", "Revisar limite diário"), systemImage: "hourglass")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Label(model.mode.title + " · " + selection.displayName(model.apps), systemImage: model.mode.symbol)
                .foregroundStyle(model.mode.color).font(.headline).lineLimit(3)
            hint(
                l(
                    "Only visible apps matching all filters count. Changes to tags and categories affect this limit.",
                    "Só entram apps visíveis que atendem a todos os filtros. Mudanças nas etiquetas e categorias afetam este limite."
                ))
            if duplicate {
                hint(
                    l(
                        "A daily limit already exists for this selection. Review it in Goals.",
                        "Esta seleção já tem um limite diário. Confira em Metas."))
            } else {
                field(
                    flexible ? l("Workdays", "Dias de trabalho") : l("Every day", "Todos os dias"), value: $input
                )
                Toggle(l("Different limit on days off", "Limite diferente nas folgas"), isOn: $flexible)
                if flexible {
                    field(l("Days off", "Folgas"), value: $restInput)
                    let names = model.workdays.sorted().filter { (1...7).contains($0) }
                        .map { uiLocale.calendar.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
                    hint(l("Workdays · ", "Dias de trabalho · ") + (names.isEmpty ? "—" : names))
                }
                if allowed {
                    let hits = result.reached(
                        minutes: minutes, rest: flexible ? rest : nil, workdays: model.workdays)
                    studioValue(
                        l("Days at or above limit", "Dias no limite ou acima"), "\(hits) / \(result.days.count)",
                        "calendar")
                } else if !(1...1440).contains(minutes) || (flexible && !(1...1440).contains(rest)) {
                    hint(l("Use 1 to 1,440 minutes.", "Use de 1 a 1.440 minutos."))
                }
                hint(
                    l(
                        "Starts today. Existing notification settings apply. Apps stay available. Manage this limit in Goals.",
                        "Vale a partir de hoje e segue os ajustes de notificação atuais. Os apps continuam disponíveis. Gerencie o limite em Metas."
                    ))
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Save limit", "Salvar limite"), action: save).disabled(!allowed)
            }
        }.padding(22).frame(width: 488).background(Color.page)
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_LIMIT"] != nil {
                        flexible = true
                        restInput = "60"
                    }
                }
            #endif
    }

    private func field(_ title: String, value: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("", text: value)
                .accessibilityLabel(title + l(" in minutes", " em minutos")).frame(width: 65)
            Text("min")
            Stepper(
                title,
                value: Binding(
                    get: { Int(value.wrappedValue) ?? 0 },
                    set: { value.wrappedValue = String($0) }
                ), in: 1...1440, step: 5
            ).labelsHidden().accessibilityLabel(title)
        }
    }

    private func save() {
        guard allowed, !model.preview else { return }
        do {
            let goals = try model.store.saveDailyLimit(
                selection: selection, minutes: minutes,
                rest: flexible ? rest : nil, mode: model.mode)
            model.goals = goals
            dismiss()
            model.revision += 1
        } catch {
            self.error = l(
                "Could not add this limit. Check Goals and the filters.",
                "Não foi possível adicionar o limite. Confira as metas e os filtros.")
        }
    }
}
