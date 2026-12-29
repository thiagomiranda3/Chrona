import ChronaCore
import SwiftUI

extension Practice.Kind {
    fileprivate var title: String {
        switch self {
        case .learning: l("Learning", "Estudos")
        case .hobby: l("Hobby", "Hobby")
        case .goal: l("Goal", "Meta")
        }
    }
    fileprivate var symbol: String {
        switch self {
        case .learning: "graduationcap"
        case .hobby: "paintpalette"
        case .goal: "flag"
        }
    }
}

struct PracticeView: View {
    @ObservedObject var model: Monitor
    let plan: Routine
    let day: Date
    let log: (Habit) -> Void
    let schedule: (Habit) -> Void
    let save: (Routine) throws -> Void
    @State private var kind: Practice.Kind?
    @State private var editor: Habit?
    @State private var results: [PracticeProgress]?
    @State private var error = ""
    private struct Request: Equatable {
        var revision: Int
        var day: Int
        var plan: Routine
    }
    private var request: Request { .init(revision: model.revision, day: Habit.key(day), plan: plan) }

    private var tools: some View {
        HStack {
            Picker(l("Type", "Tipo"), selection: $kind) {
                Text(l("All", "Tudo")).tag(Practice.Kind?.none)
                ForEach(Practice.Kind.allCases, id: \.self) { choice in
                    Text(choice.title).tag(Optional(choice))
                }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 370)
            Spacer()
            Menu {
                ForEach(Practice.Kind.allCases, id: \.self) { choice in
                    Button {
                        var habit = Habit("", start: day)
                        habit.practice = Practice(choice)
                        editor = habit
                    } label: {
                        Label(choice.title, systemImage: choice.symbol)
                    }
                }
                let available = plan.habits.filter { $0.practice == nil }
                if !available.isEmpty {
                    Menu(l("Use a habit", "Usar um hábito")) {
                        ForEach(available) { habit in Button(habit.name) { editor = habit } }
                    }
                }
            } label: {
                Label(l("Add goal", "Adicionar meta"), systemImage: "plus")
            }.fixedSize()
        }
    }

    private func load(_ key: Request) async {
        let db = model.store
        let date = day
        let work = Task.detached(priority: .userInitiated) { try db.practiceProgress(key.plan, on: date) }
        do {
            let result = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard key == request, !Task.isCancelled else { return }
            results = result
            error = ""
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_PRACTICE"] == "edit" {
                    editor = plan.habits.first
                }
            #endif
        } catch is CancellationError { return } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func forecast(_ value: PracticeProgress) -> String {
        if value.remaining == 0 { return l("Reached", "Concluída") }
        if value.dailyPace == nil { return l("Needs 3 active days", "Requer 3 dias ativos") }
        return value.forecast.map(studioDate) ?? l("Beyond this period", "Após este período")
    }

    private func card(_ habit: Habit, _ item: Practice, _ value: PracticeProgress) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: item.kind.symbol).font(.title2).foregroundStyle(Color.sea)
                VStack(alignment: .leading, spacing: 3) {
                    Text(habit.name).sectionTitle()
                    Text(
                        item.kind.title + " · " + studioDate(value.range.start) + " – "
                            + studioDate(value.range.end.addingTimeInterval(-1))
                    )
                    .font(.caption).foregroundStyle(Color.quiet)
                }
                Spacer()
                Button(l("Edit", "Editar")) { editor = habit }
                Button(l("Schedule", "Agendar")) { schedule(habit) }
                Button(l("Check in", "Registrar")) { log(habit) }
                    .disabled(Habit.key(day) < habit.started || Habit.key(day) > Habit.key(.now))
                    .buttonStyle(.borderedProminent)
            }
            HStack {
                Text(value.credited.elapsed + " / \(item.hours)h").font(.title3.bold()).monospacedDigit()
                Spacer()
                Label(forecast(value), systemImage: "calendar").foregroundStyle(Color.quiet)
            }
            Track(ratio: value.credited / value.target, color: .sea)
            HStack {
                Label(l("Manual", "Manual") + " · " + value.manual.elapsed, systemImage: "pencil")
                Spacer()
                Label(l("Apps", "Apps") + " · " + value.tracked.elapsed, systemImage: "macbook")
                Spacer()
                Label(l("Remaining", "Restam") + " · " + value.remaining.elapsed, systemImage: "hourglass")
            }.font(.callout)
            if !item.steps.isEmpty {
                Divider()
                ForEach(item.steps.sorted { $0.hours < $1.hours }) { step in
                    let reached = value.credited >= Double(step.hours) * 3600
                    HStack {
                        Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(reached ? Color.sea : Color.quiet)
                            .accessibilityLabel(reached ? l("Reached", "Concluída") : l("Pending", "Pendente"))
                        Text(step.name)
                        Spacer()
                        Text("\(step.hours)h").monospacedDigit()
                    }.accessibilityElement(children: .combine)
                }
            }
            hint(
                item.addOffline
                    ? l("Offline check-ins are added to app time.", "Registros offline somam ao tempo dos apps.")
                    : l(
                        "Uses the higher of manual and app time each day.",
                        "Usa o maior tempo entre o registro manual e os apps a cada dia."))
            if let pace = value.dailyPace {
                hint(
                    l("Estimate based on ", "Estimativa baseada em ") + "\(value.sampleDays)"
                        + l(" complete days · ", " dias completos · ") + pace.elapsed + l(" per day", " por dia"))
            }
        }.padding(18).surface()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            tools
            if !error.isEmpty {
                Text(error).foregroundStyle(Color.rose)
            } else if let results {
                let items = plan.habits.filter { $0.practice != nil && (kind == nil || $0.practice?.kind == kind) }
                if items.isEmpty {
                    ContentUnavailableView(
                        l("Plan something to learn or practice", "Planeje algo para aprender ou praticar"),
                        systemImage: "graduationcap",
                        description: Text(
                            l(
                                "Add a goal or reuse a habit. Practice time stays separate from the app ledger.",
                                "Adicione uma meta ou use um hábito. O tempo de prática fica separado do registro dos apps."
                            )))
                }
                ForEach(items) { habit in
                    if let item = habit.practice, let result = results.first(where: { $0.id == habit.id }) {
                        card(habit, item, result)
                    }
                }
                if !items.isEmpty {
                    hint(
                        l(
                            "Through the selected day. Forecasts use up to 28 complete days. Rest days and planned time off are excluded.",
                            "Até o dia escolhido. Previsões usam até 28 dias completos. Dias de descanso e férias ficam de fora."
                        ))
                }
            } else {
                ProgressView()
            }
        }.task(id: request) { await load(request) }
            .sheet(item: $editor) { habit in
                PracticeEditor(model: model, plan: plan, habit: habit) { next in
                    try save(next)
                    kind = nil
                }
            }
    }
}

private struct PracticeEditor: View {
    @ObservedObject var model: Monitor
    let plan: Routine
    @State var habit: Habit
    let save: (Routine) throws -> Void
    @State private var draft = Practice()
    @State private var search = ""
    @State private var failure = ""
    @State private var removing = false
    @Environment(\.dismiss) private var dismiss
    private var apps: [AppInfo] {
        model.reportApps.filter {
            !$0.ignored && $0.id != Confidential.id
                && (search.isEmpty || $0.name.localizedStandardContains(search))
        }
        .sorted { a, b in a.name.localizedStandardCompare(b.name) == .orderedAscending }
    }
    private var alreadySaved: Bool {
        plan.habits.contains { $0.id == habit.id && $0.practice != nil }
    }

    private func persist(_ remove: Bool) {
        var next = plan
        var value = habit
        value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        value.practice = remove ? nil : draft
        if let index = next.habits.firstIndex(where: { $0.id == value.id }) {
            if remove { next.habits[index].practice = nil } else { next.habits[index] = value }
        } else {
            next.habits.append(value)
        }
        do {
            try save(next)
            dismiss()
        } catch { failure = l("Check your goal and try again.", "Confira a meta e tente novamente.") }
    }

    private var appPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(l("Related applications", "Apps relacionados")).font(.headline)
                Spacer()
                Text("\(draft.apps.count) / 24").foregroundStyle(Color.quiet)
                Button(l("Clear", "Limpar")) { draft.apps.removeAll() }.disabled(draft.apps.isEmpty)
            }
            TextField(l("Find an app", "Buscar app"), text: $search)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(apps) { app in
                        Toggle(
                            app.name,
                            isOn: Binding(
                                get: { draft.apps.contains(app.id) },
                                set: { value in
                                    if value { draft.apps.insert(app.id) } else { draft.apps.remove(app.id) }
                                })
                        ).disabled(draft.apps.count >= 24 && !draft.apps.contains(app.id))
                    }
                }
            }.frame(height: 100)
            Toggle(
                l("Manual check-ins are additional offline time", "Registros manuais são tempo offline adicional"),
                isOn: $draft.addOffline)
            hint(
                l(
                    "Leave off to avoid counting the same minutes twice.",
                    "Deixe desativado para evitar contar os mesmos minutos duas vezes."))
        }
    }

    private var milestones: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(l("Milestones", "Etapas")).font(.headline)
                Spacer()
                Button(l("Add step", "Adicionar etapa")) {
                    let last = draft.steps.map(\.hours).max() ?? 0
                    draft.steps.append(.init("", hours: min(max(1, draft.hours), max(1, min(10000, last) + 1))))
                }.disabled(draft.steps.count >= 30)
            }
            ForEach($draft.steps) { $item in
                HStack {
                    TextField(l("Step name", "Nome da etapa"), text: $item.name)
                    TextField(l("Hours", "Horas"), value: $item.hours, format: .number.grouping(.never)).frame(
                        width: 60)
                    Text("h")
                    Button {
                        draft.steps.removeAll { $0.id == item.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .accessibilityLabel(l("Remove step", "Remover etapa"))
                }
            }
            hint(
                l(
                    "Set a distinct cumulative hour mark for each step, up to the goal.",
                    "Use um total de horas diferente para cada etapa, até o limite da meta."))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(l("Practice goal", "Meta de prática")).font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TextField(l("Goal or habit name", "Nome da meta ou hábito"), text: $habit.name)
                    Picker(l("Type", "Tipo"), selection: $draft.kind) {
                        ForEach(Practice.Kind.allCases, id: \.self) { item in Text(item.title).tag(item) }
                    }.pickerStyle(.segmented)
                    HStack {
                        TextField(l("Hours", "Horas"), value: $draft.hours, format: .number.grouping(.never))
                            .frame(width: 70)
                        Text(l("hours per", "horas por"))
                        Picker(l("Period", "Período"), selection: $draft.period) {
                            Text(l("Quarter", "Trimestre")).tag(Practice.Period.quarter)
                            Text(l("Year", "Ano")).tag(Practice.Period.year)
                        }.pickerStyle(.segmented).labelsHidden()
                    }
                    hint(
                        l(
                            "Uses the linked habit's check-ins from its start date and the same target each period.",
                            "Usa os registros do hábito desde a data de início e repete a meta a cada período."))
                    milestones
                    Divider()
                    appPicker
                }.padding(4).textFieldStyle(.roundedBorder)
            }.frame(height: 415)
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            HStack {
                if alreadySaved {
                    Button(l("Remove goal…", "Remover meta…"), role: .destructive) { removing = true }
                        .confirmationDialog(
                            l(
                                "Remove the goal and keep your habit and check-ins?",
                                "Remover a meta e manter o hábito e os registros?"), isPresented: $removing,
                            titleVisibility: .visible
                        ) {
                            Button(l("Remove", "Remover"), role: .destructive) { persist(true) }
                        }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) { persist(false) }.keyboardShortcut(.defaultAction)
                    .disabled(
                        !draft.valid || habit.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || habit.name.count > 120)
            }
        }.padding(22).frame(width: 490).background(Color.page).foregroundStyle(.primary).onAppear {
            draft = habit.practice ?? Practice()
            draft.apps = Set(draft.apps.map(model.windowsApps.representative))
        }
    }
}
