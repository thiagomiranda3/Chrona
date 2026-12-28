import ChronaCore
import SwiftUI

extension WorkPlan.Repeat {
    var label: String {
        switch self {
        case .never: l("Once", "Uma vez")
        case .daily: l("Daily", "Diária")
        case .weekly: l("Weekly", "Semanal")
        case .monthly: l("Monthly", "Mensal")
        }
    }
}

@MainActor func workspacePicker(_ model: Monitor, selection: Binding<String?>) -> some View {
    Picker(l("Workspace", "Espaço"), selection: selection) {
        Text(l("All workspaces", "Todos os espaços")).tag(String?.none)
        Text(l("Default", "Padrão")).tag(Optional(""))
        ForEach(Set(model.projects.compactMap(\.workspace)).filter { !$0.isEmpty }.sorted(), id: \.self) {
            Text($0).tag(Optional($0))
        }
    }.accessibilityLabel(l("Workspace", "Espaço de trabalho"))
}

extension Monitor {
    func updateBusiness(_ old: BusinessBook, _ change: (inout BusinessBook) throws -> Void) throws {
        guard enabled, unlocked, !changingHistory, professional else { throw BillingError.stale }
        var next = old
        try change(&next)
        try store.saveBusiness(next, replacing: old)
        revision += 1
    }
}

struct PlanningView: View {
    @ObservedObject var model: Monitor
    let showTimer: () -> Void
    @State private var book = BusinessBook()
    @State private var actual = [String: Double]()
    @State private var workspace: String?
    @State private var editing: WorkPlan?
    @State private var section = 0
    private var completed: Bool { section == 1 }
    @State private var billable = false
    private var plans: [WorkPlan] {
        book.plans.filter { plan in
            plan.done == completed
                && (workspace == nil
                    || workspace == (model.projects.first { $0.id == plan.project }?.workspace ?? ""))
        }.sorted { a, b in a.priority == b.priority ? a.due < b.due : a.priority > b.priority }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if section != 3 {
                    workspacePicker(model, selection: $workspace).labelsHidden().frame(maxWidth: 165)
                }
                Picker(l("Show", "Exibir"), selection: $section) {
                    Text(l("Open", "Abertas")).tag(0)
                    Text(l("Done", "Concluídas")).tag(1)
                    Text(l("Calendar", "Calendário")).tag(2)
                    Text(l("Capacity", "Capacidade")).tag(3)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button {
                    let project =
                        workspace.map { key in model.projects.first { ($0.workspace ?? "") == key }?.id ?? "" }
                        ?? model.selectedProject
                    editing = WorkPlan("", project: project, due: .now, minutes: 60)
                } label: {
                    Label(l("New task", "Nova tarefa"), systemImage: "plus")
                }.buttonStyle(.borderedProminent)
            }
            if section == 3 { StaffingView(model: model, book: book) }
            if section == 2 {
                WorkCalendarView(model: model, book: book, workspace: workspace, editing: $editing)
            }
            if section == 0 {
                Toggle(l("Start timers as billable", "Iniciar cronômetros como faturáveis"), isOn: $billable)
                if let active = model.workTimer {
                    Button(l("Open timer · ", "Abrir cronômetro · ") + active.title, action: showTimer)
                }
            }
            if section < 2 && plans.isEmpty {
                ContentUnavailableView(
                    l("No tasks in this list", "Nenhuma tarefa nesta lista"), systemImage: "list.bullet.clipboard",
                    description: Text(
                        l("Set up workspaces in Projects.", "Defina os espaços de trabalho em Projetos."))
                ).surface()
            }
            ForEach(section >= 2 ? [] : plans) { plan in
                card(plan)
            }
        }
        .onAppear {
            #if DEBUG
                if model.preview {
                    let value = ProcessInfo.processInfo.environment["CHRONA_PLANNER"]
                    section = value == "capacity" ? 3 : value == "calendar" ? 2 : 0
                }
            #endif
        }
        .task(id: model.revision) {
            let store = model.store
            let running = model.workTimer?.id
            do {
                let result = try await Task.detached {
                    (try store.business(), try store.plannedSeconds(excluding: running))
                }.value
                guard !Task.isCancelled else { return }
                (book, actual) = result
            } catch { model.errorMessage = workMessage(error) }
        }
        .sheet(item: $editing) { plan in
            PlanEditor(model: model, book: book, draft: plan)
        }
    }

    private func card(_ plan: WorkPlan) -> some View {
        let spent = actual[plan.id] ?? 0
        let estimate = Double(plan.minutes) * 60
        let due = plan.due.formatted(.dateTime.locale(uiLocale).day().month().year())
        let late = !plan.done && plan.due < Calendar.current.startOfDay(for: .now)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.title).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(
                        [
                            plan.project, priorities[plan.priority], plan.recurrence.label,
                            late ? l("Overdue ", "Atrasada ") + due : due,
                        ].filter { !$0.isEmpty }.joined(separator: " · ")
                    )
                    .foregroundStyle(late ? Color.rose : Color.quiet).font(.callout)
                }
                Spacer()
                if plan.done {
                    Button(l("Details", "Detalhes")) { editing = plan }.accessibilityHint(plan.title)
                } else {
                    Button(l("Edit", "Editar")) { editing = plan }
                    Button(l("Start", "Iniciar")) {
                        model.beginWork(
                            plan.title, project: plan.project, billable: billable, planID: plan.id,
                            tags: plan.tags, team: plan.team, manual: true)
                        if model.workTimer != nil { showTimer() }
                    }.disabled(plan.member != nil || model.workTimer != nil || !model.canRegister)
                        .accessibilityHint(plan.title)
                }
            }
            if let notes = plan.notes, !notes.isEmpty {
                Text(verbatim: notes).lineLimit(3).textSelection(.enabled)
            }
            let labels = [book.roster.first { $0.id == plan.member }?.name, plan.team, plan.tags].compactMap { $0 }
                .filter { !$0.isEmpty }
            if !labels.isEmpty { hint(labels.joined(separator: " · ")) }
            ProgressView(value: min(spent, estimate), total: estimate)
                .tint(spent > estimate ? Color.rose : Color.sea)
                .accessibilityLabel(l("Time used", "Tempo usado"))
                .accessibilityValue(spent.elapsed + l(" of ", " de ") + estimate.elapsed)
            HStack {
                Text(
                    spent.elapsed + l(" logged · ", " registrado · ") + estimate.elapsed
                        + l(" planned", " previsto")
                ).monospacedDigit()
                Spacer()
                Text(
                    abs(spent - estimate).elapsed
                        + (spent > estimate ? l(" over", " acima") : l(" left", " restante"))
                )
                .foregroundStyle(spent > estimate ? Color.rose : Color.quiet)
            }
            ForEach(plan.steps.indices, id: \.self) { n in
                Toggle(
                    plan.steps[n],
                    isOn: Binding(
                        get: { plan.checked.contains(n) },
                        set: { checked in
                            save { book in
                                guard let i = book.plans.firstIndex(of: plan) else { throw WorkError.stale }
                                if checked {
                                    book.plans[i].checked.insert(n)
                                } else {
                                    book.plans[i].checked.remove(n)
                                }
                            }
                        })
                ).disabled(plan.done)
            }
            if !plan.done {
                Button(
                    plan.recurrence == .never
                        ? l("Complete", "Concluir") : l("Complete and schedule next", "Concluir e agendar próxima")
                ) {
                    save { try $0.finish(plan.id) }
                }.disabled(model.workTimer?.planID == plan.id || plan.checked.count != plan.steps.count)
                    .accessibilityHint(plan.title)
            }
        }.padding(18).surface()
    }
    private func save(_ change: (inout BusinessBook) throws -> Void) {
        do { try model.updateBusiness(book, change) } catch { model.errorMessage = workMessage(error) }
    }
}

private var priorities: [String] { [l("Low", "Baixa"), l("Normal", "Normal"), l("High", "Alta")] }

struct PlanEditor: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    @State var draft: WorkPlan
    @State private var steps = ""
    @State private var message = ""
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Plan a task", "Planejar tarefa")).sectionTitle()
            TextField(l("Task title", "Título da tarefa"), text: $draft.title).textFieldStyle(.roundedBorder)
                .disabled(draft.done)
            Form {
                projectPicker(model, selection: $draft.project).disabled(book.plans.contains { $0.id == draft.id })
                DatePicker(l("Due", "Prazo"), selection: $draft.due, displayedComponents: .date)
                TextField(
                    l("Estimate in minutes", "Estimativa em minutos"), value: $draft.minutes,
                    format: .number.grouping(.never))
                TextField(l("Team", "Equipe"), text: Binding(get: { draft.team ?? "" }, set: { draft.team = $0 }))
                TextField(
                    l("Tags, comma separated", "Tags, separadas por vírgula"),
                    text: Binding(get: { draft.tags ?? "" }, set: { draft.tags = $0 }))
                TextField(
                    l("Notes", "Notas"), text: Binding(get: { draft.notes ?? "" }, set: { draft.notes = $0 }),
                    axis: .vertical
                ).lineLimit(1...3)
                Picker(l("Priority", "Prioridade"), selection: $draft.priority) {
                    ForEach(priorities.indices, id: \.self) { Text(priorities[$0]).tag($0) }
                }
                Picker(l("Repeat", "Repetir"), selection: $draft.recurrence) {
                    ForEach(WorkPlan.Repeat.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }.disabled(draft.done)
            if book.roster.count > 1 {
                Picker(l("Assigned to", "Responsável"), selection: $draft.member) {
                    ForEach(book.roster) { member in
                        Text(member.displayName).tag(member.isLocal ? UUID?.none : Optional(member.id))
                    }
                }.disabled(model.workTimer?.planID == draft.id)
            }
            let label = l("Subtasks, one per line", "Subtarefas, uma por linha")
            Text(label)
            TextEditor(text: $steps).disabled(draft.done).frame(height: 70).accessibilityLabel(label)
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            HStack {
                if book.plans.contains(where: { $0.id == draft.id }) {
                    Button(l("Delete", "Apagar"), role: .destructive) { deleting = true }
                        .disabled(model.workTimer?.planID == draft.id)
                        .confirmationDialog(
                            l("Delete plan and keep logged time?", "Apagar plano e manter horas registradas?"),
                            isPresented: $deleting
                        ) {
                            Button(l("Delete", "Apagar"), role: .destructive) { save(remove: true) }
                        }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                if !draft.done || book.roster.count > 1 {
                    Button(l("Save", "Salvar")) { save(remove: false) }.keyboardShortcut(.defaultAction)
                }
            }
        }.padding(22).frame(width: 450).onAppear { steps = draft.steps.joined(separator: "\n") }
    }
    private func save(remove: Bool) {
        var item = draft
        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var normalized = WorkEntry(
            title: item.title, project: item.project, start: .now, end: .now, tags: item.tags, team: item.team)
        normalized.cleanLabels()
        item.tags = normalized.tags
        item.team = normalized.team
        item.steps = steps.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty
        }
        item.checked = draft.checked.filter {
            item.steps.indices.contains($0) && item.steps[$0] == draft.steps[$0]
        }
        do {
            try model.updateBusiness(book) { next in
                next.plans.removeAll { $0.id == item.id }
                if !remove { next.plans.append(item) }
            }
            dismiss()
        } catch { message = workMessage(error) }
    }
}
