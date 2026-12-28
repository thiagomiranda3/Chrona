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
    }
}

extension Monitor {
    func updateBusiness(
        _ old: BusinessBook, fileEdit: PlanFileEdit? = nil, _ change: (inout BusinessBook) throws -> Void
    ) throws {
        guard enabled, unlocked, !changingHistory, professional else { throw BillingError.stale }
        var next = old
        try change(&next)
        try store.saveBusiness(next, replacing: old, fileEdit: fileEdit)
        revision += 1
    }
}

struct PlanningView: View {
    @ObservedObject var model: Monitor
    let showTimer: () -> Void
    @State private var book = BusinessBook()
    @State private var actual = [String: Double]()
    @State private var workspace: String?
    @State private var importing = false
    @State private var loadedRevision: Int?
    @State private var editing: WorkPlan?
    @State private var issue: WorkPlan?
    @State private var externalTask: TaskDraft?
    @State private var sharing: WorkPlan?
    @State private var calendarFile: WorkPlan?
    @State private var gitHubIssue: WorkPlan?
    @State private var gitLabIssue: WorkPlan?
    @State private var section = 0
    @State private var query = ""
    @State private var estimates = false
    @State private var order = WorkPlan.Order.priority
    private var completed: Bool { section == 1 }
    @State private var billable = false
    private var plans: [WorkPlan] {
        WorkPlan.search(book.plans, projects: model.projects, completed: completed,
                        workspace: workspace, query: query, order: order, display: { $0.displayed })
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
            let visiblePlans = section < 2 ? plans : []
            if section < 2 {
                HStack {
                    TextField(
                        l("Find tasks, clients or fields", "Buscar tarefas, clientes ou campos"), text: $query
                    )
                    .accessibilityLabel(l("Search tasks", "Buscar tarefas"))
                    .textFieldStyle(.roundedBorder)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain).accessibilityLabel(l("Clear search", "Limpar busca"))
                    }
                    Button { estimates = true } label: {
                        Label(l("Estimates", "Estimativas"), systemImage: "chart.bar.xaxis")
                    }.disabled(loadedRevision != model.revision || visiblePlans.isEmpty)
                    Picker(l("Sort by", "Ordenar por"), selection: $order) {
                        Text(l("Priority", "Prioridade")).tag(WorkPlan.Order.priority)
                        Text(l("Due date", "Prazo")).tag(WorkPlan.Order.due)
                        Text(l("Project", "Projeto")).tag(WorkPlan.Order.project)
                        Text(l("Client", "Cliente")).tag(WorkPlan.Order.client)
                    }.fixedSize()
                }
            }
            if section == 0 {
                BudgetOutlookView(model: model, projects: model.projects.filter {
                    workspace == nil || workspace == ($0.workspace ?? "")
                }, warningsOnly: true)
                HStack {
                    Toggle(l("Start timers as billable", "Iniciar cronômetros como faturáveis"), isOn: $billable)
                    Spacer()
                    Button { importing = true } label: {
                        if model.planWatch?.changed == true {
                            Label(l("Review changes…", "Revisar alterações…"), systemImage: "arrow.triangle.2.circlepath")
                        } else {
                            Label(l("Import…", "Importar…"), systemImage: "tray.and.arrow.down")
                        }
                    }.disabled(loadedRevision != model.revision)
                }
                if let active = model.workTimer {
                    Button(l("Open timer · ", "Abrir cronômetro · ") + active.title, action: showTimer)
                }
            }
            if section < 2 && visiblePlans.isEmpty {
                ContentUnavailableView(
                    l("No tasks in this list", "Nenhuma tarefa nesta lista"), systemImage: "list.bullet.clipboard",
                    description: Text(
                        query.isEmpty
                            ? l("Set up workspaces in Projects.", "Defina os espaços de trabalho em Projetos.")
                            : l("Try another search.", "Experimente outra busca."))
                ).surface()
            }
            ForEach(visiblePlans) { plan in
                card(plan)
            }
        }
        .onAppear {
            #if DEBUG
                if model.preview {
                    let value = ProcessInfo.processInfo.environment["CHRONA_PLANNER"]
                    section = value == "capacity" ? 3 : value == "calendar" ? 2 : value == "accuracy" ? 1 : 0
                }
            #endif
        }
        .task(id: model.revision) { [revision = model.revision] in
            let store = model.store
            let running = model.workTimer?.id
            do {
                let result = try await store.planningSnapshot(excluding: running)
                guard !Task.isCancelled, revision == model.revision else { return }
                (book, actual) = result
                loadedRevision = revision
                #if DEBUG
                    if model.preview, ["estimates", "accuracy"].contains(ProcessInfo.processInfo.environment["CHRONA_PLANNER"] ?? "") {
                        estimates = true
                    }
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "intake" {
                        importing = true
                    }
                    if model.preview, let task = book.plans.first,
                        let key = ProcessInfo.processInfo.environment["CHRONA_TASK_DESTINATION"] {
                        let source: PlanImport.Source
                        if key.hasPrefix("asana") { source = .asana }
                        else if key.hasPrefix("todoist") { source = .todoist }
                        else if key.hasPrefix("notion") { source = .notion }
                        else { source = .clickup }
                        externalTask = TaskDraft(plan: task, source: source)
                    }
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "calendarFile" {
                        calendarFile = book.plans.first
                    }
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_ZAP"] != nil {
                        sharing = book.plans.first
                    }
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_GL_ISSUE"] != nil {
                        gitLabIssue = book.plans.first
                    }
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_GH_ISSUE"] != nil {
                        gitHubIssue = book.plans.first
                    }
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_NEW_ISSUE"] != nil {
                        issue = book.plans.first
                    }
                    if model.preview,
                        ["fields", "details", "files"].contains(
                            ProcessInfo.processInfo.environment["CHRONA_PLANNER"] ?? "")
                    {
                        editing = book.plans.first
                    }
                #endif
            } catch {
                guard !Task.isCancelled, revision == model.revision else { return }
                model.errorMessage = workMessage(error)
            }
        }
        .sheet(isPresented: $estimates) {
            PlanEstimateView(plans: plans, projects: model.projects, seconds: actual, completed: completed)
        }
        .sheet(isPresented: $importing) { PlanImportView(model: model, book: book) }
        .sheet(item: $calendarFile) { plan in PlanCalendarExport(model: model, plan: plan) }
        .sheet(item: $sharing) { plan in ZapierEntryView(model: model, item: .plan(plan)) }
        .sheet(item: $externalTask) { TaskDestinationView(model: model, draft: $0) }
        .sheet(item: $gitHubIssue) { plan in RepositoryIssueView(gitLab: false, model: model, plan: plan) }
        .sheet(item: $gitLabIssue) { plan in RepositoryIssueView(gitLab: true, model: model, plan: plan) }
        .sheet(item: $issue) { plan in LinearIssueView(model: model, plan: plan) }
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
                Menu {
                    Button(l("Export to Calendar…", "Exportar para o Calendário…")) { calendarFile = plan }
                    Button(l("Review for Zapier…", "Revisar para o Zapier…")) { sharing = plan }
                } label: {
                    Label(l("Share task", "Compartilhar tarefa"), systemImage: "square.and.arrow.up")
                        .labelStyle(.iconOnly)
                }.fixedSize().accessibilityHint(plan.title)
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
            if let fields = plan.fields, !fields.isEmpty {
                DisclosureGroup(l("Custom fields", "Campos personalizados") + " (\(fields.count))") {
                    ForEach(fields) { field in
                        LabeledContent(field.name, value: field.displayed).textSelection(.enabled)
                    }
                }
            }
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
                    plan.done && spent == 0 ? l("No linked time", "Sem registro vinculado") :
                    abs(spent - estimate).elapsed
                        + (spent > estimate ? l(" over", " acima") : plan.done ? l(" under", " abaixo") : l(" left", " restante"))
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
                HStack {
                    Button(
                        plan.recurrence == .never
                            ? l("Complete", "Concluir") : l("Complete and schedule next", "Concluir e agendar próxima")
                    ) {
                        save { try $0.finish(plan.id) }
                    }.disabled(model.workTimer?.planID == plan.id || plan.checked.count != plan.steps.count)
                        .accessibilityHint(plan.title)
                    if plan.sourceKey == nil {
                        Spacer()
                        Menu(l("Create issue", "Criar issue")) {
                            Button("Asana…") { externalTask = TaskDraft(plan: plan, source: .asana) }
                            Button("Notion…") { externalTask = TaskDraft(plan: plan, source: .notion) }
                            Button("Todoist…") { externalTask = TaskDraft(plan: plan, source: .todoist) }
                            Button("ClickUp…") { externalTask = TaskDraft(plan: plan, source: .clickup) }
                            Button("GitHub…") { gitHubIssue = plan }
                            Button("GitLab…") { gitLabIssue = plan }
                            Button("Linear…") { issue = plan }
                        }.fixedSize().accessibilityHint(plan.title)
                    }
                }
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
    @State private var tab = 0
    @State private var fields = [PlanField]()
    @State private var savedFiles: [PlanFile]?
    @State private var files = [PlanFile]()
    init(model: Monitor, book: BusinessBook, draft: WorkPlan) {
        self.model = model
        self.book = book
        _draft = State(initialValue: draft)
        _fields = State(initialValue: draft.fields ?? [])
        _steps = State(initialValue: draft.steps.joined(separator: "\n"))
        #if DEBUG
            if model.preview, ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "fields" {
                _tab = State(initialValue: 1)
            } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "files" {
                _tab = State(initialValue: 2)
            }
        #endif
    }
    @State private var steps = ""
    @State private var message = ""
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Plan a task", "Planejar tarefa")).sectionTitle()
            TextField(l("Task title", "Título da tarefa"), text: $draft.title).textFieldStyle(.roundedBorder)
                .accessibilityLabel(l("Task title", "Título da tarefa")).disabled(draft.done)
            HStack(spacing: 4) {
                pane(0, l("Details", "Detalhes"), "checklist")
                pane(1, l("Fields", "Campos") + " (\(fields.count))", "list.bullet.rectangle")
                pane(2, l("Files", "Arquivos") + " (\(files.count))", "paperclip")
            }.padding(4).background(Color.control, in: RoundedRectangle(cornerRadius: 12))
            if tab == 2 {
                if savedFiles != nil {
                    PlanFilesView(model: model, files: $files, readOnly: draft.done)
                } else if message.isEmpty {
                    ProgressView()
                }
            } else if tab == 1 {
                PlanFieldsView(fields: $fields, readOnly: draft.done)
            } else {
                ScrollView {
                    details.padding(3)
                }
            }
            Spacer(minLength: 0)
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            controls
        }.padding(20).frame(width: 510, height: 570).background(Color.page)
            .task {
                guard savedFiles == nil else { return }
                let store = model.store
                let id = draft.id
                do {
                    let links = try await Task.detached { try store.planFiles(for: id) }.value
                    guard !Task.isCancelled, model.unlocked else { return }
                    savedFiles = links
                    files = links
                } catch {
                    message = l("Could not load file links.", "Não foi possível carregar os vínculos.")
                }
            }
    }
    private func pane(_ id: Int, _ title: String, _ symbol: String) -> some View {
        Button {
            tab = id
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: tab == id ? .semibold : .regular))
                .foregroundStyle(tab == id ? Color.sea : Color.quiet)
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(tab == id ? Color.surface : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(HoverButton()).accessibilityAddTraits(tab == id ? .isSelected : [])
    }
    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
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
        }
    }
    private var controls: some View {
        HStack {
            if book.plans.contains(where: { $0.id == draft.id }) {
                Button(l("Delete", "Apagar"), role: .destructive) { deleting = true }
                    .disabled(model.workTimer?.planID == draft.id)
                    .confirmationDialog(
                        l(
                            "Delete task and links? Files and logged time stay.",
                            "Apagar tarefa e vínculos? Arquivos e horas serão mantidos."),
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
    }
    private func save(remove: Bool) {
        guard remove || PlanField.valid(fields) else {
            tab = 1
            message = l(
                "Check names, choices and values. Use unique names and up to 6 decimals.",
                "Confira nomes, opções e valores. Use nomes únicos e até 6 casas decimais.")
            return
        }
        var item = draft
        item.fields = fields.isEmpty ? nil : fields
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
            var edit: PlanFileEdit?
            if !remove, let savedFiles, savedFiles != files {
                edit = PlanFileEdit(planID: draft.id, replacing: savedFiles, with: files)
            }
            try model.updateBusiness(book, fileEdit: edit) { next in
                next.plans.removeAll { $0.id == item.id }
                if !remove { next.plans.append(item) }
            }
            dismiss()
        } catch { message = workMessage(error) }
    }
}
