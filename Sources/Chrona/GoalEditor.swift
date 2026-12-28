import ChronaCore
import SwiftUI

struct GoalDraft: Identifiable {
    let id = UUID()
    let original: Goal?
    var limit: Bool
}

struct GoalEditor: View {
    @ObservedObject var model: Monitor
    let draft: GoalDraft
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    @State private var target: String
    @State private var period: Period
    @State private var limit: Bool
    @State private var amount: String
    @State private var flexible: Bool
    @State private var rest: String
    @State private var message = ""

    init(model: Monitor, draft: GoalDraft, saved: @escaping () -> Void) {
        self.model = model
        self.draft = draft
        self.saved = saved
        let original = draft.original
        _target = State(initialValue: original?.target ?? "Total")
        _period = State(initialValue: Period(rawValue: original?.period ?? "day") ?? .day)
        _limit = State(initialValue: draft.limit)
        _amount = State(initialValue: String(original?.minutes ?? 60))
        _flexible = State(initialValue: original?.restDayMinutes != nil)
        _rest = State(initialValue: String(original?.restDayMinutes ?? 30))
    }

    private var allowed: Bool {
        guard model.enabled, model.unlocked, !model.changingHistory, !model.hub.locked else { return false }
        if let goal = draft.original, !model.professional, model.rules.shortcutEnabled,
            model.rules.goalID == goal.id
        {
            return false
        }
        return (1...maximum).contains(Int(amount) ?? 0)
            && (period != .day || !flexible || (1...1440).contains(Int(rest) ?? 0))
    }

    private var maximum: Int { period == .day ? 1440 : period == .week ? 10080 : 44640 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let title =
                draft.original == nil
                ? l("Add goal or limit", "Adicionar meta ou limite")
                : (limit ? l("Edit limit", "Editar limite") : l("Edit goal", "Editar meta"))
            Label(title, systemImage: limit ? "hourglass" : "flag").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let original = draft.original {
                Text(model.mode.title + " · " + original.displayName(model.apps) + " · " + period.title)
                    .font(.headline).foregroundStyle(model.mode.color)
            } else {
                Picker(l("Type", "Tipo"), selection: $limit) {
                    Text(l("Goal", "Meta")).tag(false)
                    Text(l("Limit", "Limite")).tag(true)
                }.pickerStyle(.segmented)
                HStack {
                    Text(l("Target", "Alvo"))
                    Spacer()
                    let name =
                        target == "Focus" ? Page.focus.title : model.apps[target]?.name ?? categoryName(target)
                    Text(name).font(.headline).lineLimit(1).help(name)
                    Button(l("Choose…", "Escolher…")) { choosing = true }
                        .accessibilityLabel(l("Choose target", "Escolher alvo")).accessibilityValue(name)
                }
                Picker(l("Period", "Período"), selection: $period) {
                    ForEach([Period.day, .week, .month], id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
            }
            input(
                flexible && period == .day ? l("Workdays", "Dias de trabalho") : l("Duration", "Duração"),
                $amount, maximum)
            if period == .day {
                Toggle(l("Different duration on days off", "Duração diferente nas folgas"), isOn: $flexible)
                if flexible { input(l("Days off", "Folgas"), $rest, 1440) }
            }
            hint(
                limit
                    ? l(
                        "A limit warns you at the threshold if notifications are enabled. Apps stay available.",
                        "O limite avisa quando o tempo é atingido se as notificações estiverem ativas. Os apps continuam disponíveis."
                    )
                    : l(
                        "Aim to reach this amount in each period. Scheduled time off pauses reminders.",
                        "Tente atingir esse tempo a cada período. Descansos programados pausam os lembretes."))
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Save", "Salvar"), action: save).disabled(!allowed).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 460).background(Color.page)
            .sheet(isPresented: $choosing) {
                GoalSubjects(model: model, target: $target)
            }
            #if DEBUG
                .onAppear {
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_GOALS"] == "subjects" {
                        choosing = true
                    }
                }
            #endif
    }

    private func input(_ label: String, _ text: Binding<String>, _ bound: Int) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(label)
                Spacer()
                TextField("", text: text).accessibilityLabel(label + l(" in minutes", " em minutos")).frame(
                    width: 85)
                Text("min")
            }
            if !(1...bound).contains(Int(text.wrappedValue) ?? 0) {
                hint(l("Use 1 to \(bound) minutes.", "Use de 1 a \(bound) minutos."))
            }
        }
    }

    private func save() {
        guard allowed, let minutes = Int(amount) else { return }
        var next = draft.original ?? Goal(target, minutes: minutes, period: period.rawValue, isLimit: limit)
        next.minutes = minutes
        next.restDayMinutes = flexible && period == .day ? Int(rest) : nil
        do {
            model.goals = try model.store.changeGoal(original: draft.original, replacement: next, mode: model.mode)
            saved()
            dismiss()
            model.revision += 1
        } catch Store.GoalChangeError.duplicate {
            message = l("This already exists. Edit it in Goals.", "Este item já existe. Edite em Metas.")
        } catch {
            message = l(
                "Could not save. Reopen Goals and retry.", "Não foi possível salvar. Reabra Metas e tente de novo."
            )
        }
    }
}

private struct GoalSubjects: View {
    @ObservedObject var model: Monitor
    @Binding var target: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selected: String?
    @State private var choices = [Item]()

    private struct Item: Identifiable {
        let id: String
        let name: String
        let kind: String
    }

    private var visible: [Item] {
        let phrase = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { return choices }
        return choices.filter {
            $0.name.localizedStandardContains(phrase) || $0.id.localizedStandardContains(phrase)
        }
    }

    var body: some View {
        let rows = visible
        VStack(alignment: .leading, spacing: 12) {
            Text(l("Choose target", "Escolher alvo")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            TextField(l("Search apps or categories", "Buscar apps ou categorias"), text: $search)
                .accessibilityLabel(l("Search apps or categories", "Buscar apps ou categorias"))
            if rows.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                List(rows, selection: $selected) { item in
                    HStack {
                        Text(item.name).lineLimit(1)
                        Spacer()
                        Text(item.kind).font(.callout).foregroundStyle(.secondary)
                    }.padding(.vertical, 3).tag(item.id).help(item.id).accessibilityElement(children: .combine)
                }.listStyle(.inset)
            }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Choose", "Escolher")) {
                    guard let selected, rows.contains(where: { $0.id == selected }) else { return }
                    target = selected
                    dismiss()
                }.disabled(!rows.contains(where: { $0.id == selected })).keyboardShortcut(.defaultAction)
            }
        }.padding(18).frame(width: 410, height: 420).background(Color.page)
            .onAppear {
                let apps = model.apps.values.filter { !$0.ignored && $0.id != Confidential.id }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                let categories = Set(apps.map(\.category)).subtracting(["Total", "Focus"]).subtracting(
                    model.apps.keys)
                var items = [
                    Item(id: "Total", name: "Total", kind: ""),
                    Item(id: "Focus", name: Page.focus.title, kind: ""),
                ]
                items += categories.sorted().map {
                    Item(id: $0, name: categoryName($0), kind: l("Category", "Categoria"))
                }
                items += apps.filter { !["Total", "Focus"].contains($0.id) }.map {
                    Item(id: $0.id, name: $0.name, kind: "App")
                }
                choices = items
                selected = target
            }
    }
}
