import ChronaCore
import SwiftUI

func workMessage(_ error: Error) -> String {
    switch error {
    case BillingError.locked:
        l("Void the invoice before editing billed time.", "Cancele a fatura antes de editar horas faturadas.")
    case BillingError.invalid: l("Check the fields and amounts.", "Confira os campos e valores.")
    case BillingError.stale: l("Records changed. Reopen this page.", "Os dados mudaram. Reabra a página.")
    case WorkError.overlap:
        l("Another task already occupies this time.", "Já existe uma tarefa neste horário.")
    case WorkError.invalid:
        l("Check the title and the start and end times.", "Confira o título e os horários de início e fim.")
    case WorkError.stale:
        l("The entry changed. Reopen it to edit.", "O lançamento mudou. Abra-o novamente para editar.")
    default: error.localizedDescription
    }
}

struct TasksView: View {
    @ObservedObject var model: Monitor
    let report: Report
    let range: DateInterval?
    let revision: Int?
    private struct Scope: Equatable {
        let range: DateInterval?
        let running: String?
    }
    private struct Request: Equatable {
        let revision: Int?
        let scope: Scope
    }
    private var request: Request {
        Request(revision: revision, scope: Scope(range: range, running: model.workTimer?.id))
    }
    @State private var loaded: Scope?
    @State private var savedDraft: WorkEntry?
    @State private var failed = false
    private var ready: Bool { revision != nil && loaded == request.scope }
    @State private var title = ""
    @State private var tags = ""
    @State private var team = ""
    @State private var runningDraft: WorkEntry?
    @State private var billable = false
    @State private var plans = [WorkPlan]()
    @State private var project = ""
    @State private var editing: WorkEntry?
    @State private var sharing: WorkEntry?
    @State private var sending: WorkEntry?
    @State private var loggingIssue: WorkEntry?
    @State private var rows = [WorkEntry]()
    private var entries: [WorkEntry] { ready ? rows : [] }
    @State private var summary: WorkSummary?
    @State private var limit = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel(l("Task timer", "Cronômetro de tarefa")) {
                if let active = model.workTimer {
                    HStack(spacing: 12) {
                        Image(systemName: "timer").font(.title2).foregroundStyle(Color.lilac)
                        VStack(alignment: .leading) {
                            Text(active.title).font(.headline).lineLimit(2)
                            WorkLabelLine(entry: active)
                            if active.billable == true { Text(l("Billable", "Faturável")).font(.callout) }
                            if !active.project.isEmpty { Text(active.project).foregroundStyle(Color.quiet) }
                        }
                        Spacer()
                        Text(active.start, style: .timer).font(.title2.monospacedDigit())
                        Button(l("Edit", "Editar")) { runningDraft = active }
                        Button(l("Stop and save", "Parar e salvar")) { model.saveTimer(manual: true) }
                            .buttonStyle(.borderedProminent)
                    }
                    hint(
                        l(
                            "Counts idle time. Stops on pause, lock, sleep, private hours or quit.",
                            "Inclui inatividade. Para ao pausar, bloquear, suspender, entrar em horário privado ou sair."
                        ))
                } else {
                    HStack {
                        TextField(l("What are you working on?", "Em que está trabalhando?"), text: $title)
                            .accessibilityLabel(l("Timer task", "Tarefa do cronômetro"))
                            .textFieldStyle(.roundedBorder)
                        projectPicker(model, selection: $project).labelsHidden()
                        Button {
                            model.beginWork(title, project: project, billable: billable, tags: tags, team: team, manual: true)
                            if model.workTimer != nil {
                                title = ""
                                tags = ""
                                team = ""
                            }
                        } label: {
                            Label(l("Start", "Iniciar"), systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(
                            !model.canRegister || title.count > 200)
                    }
                    HStack {
                        Toggle(l("Billable", "Faturável"), isOn: $billable)
                        WorkLabels(tags: $tags, team: $team)
                    }
                    if !model.canRegister {
                        hint(
                            l(
                                "Resume tracking during allowed hours to start.",
                                "Retome o registro em horário permitido para iniciar."))
                    } else {
                        hint(
                            l(
                                "Start without a title and edit the task while the timer runs.",
                                "Inicie sem título e edite a tarefa com o cronômetro em andamento."))
                    }
                }
            }
            ForEach(model.idleReviews) { review in
                IdleDecision(model: model, review: review)
            }
            if ready, let summary {
                HStack {
                    stat(l("Saved tasks", "Tarefas salvas"), summary.taskSeconds.elapsed, "checkmark.circle")
                    stat(l("Also in apps", "Também em apps"), summary.overlap.elapsed, "square.on.square")
                    stat(l("Combined time", "Tempo combinado"), summary.combined.elapsed, "clock")
                }
            }
            CalendarMatching(model: model, project: project, editing: $editing)
            HStack {
                Text(l("Time entries", "Lançamentos")).sectionTitle()
                Spacer()
                Button {
                    let now = min(model.workTimer?.start ?? Date(), Date())
                    let end = min(now, range?.end ?? now)
                    editing = WorkEntry(
                        title: title, project: project, start: end.addingTimeInterval(-1800), end: end,
                        billable: billable, tags: tags, team: team)
                } label: {
                    Label(l("Add time", "Adicionar tempo"), systemImage: "plus")
                }
            }
            hint(
                l(
                    "Combined time counts recorded app activity and saved tasks once, even when they overlap. Running tasks appear after you stop them.",
                    "O total conta a atividade dos apps e as tarefas salvas uma só vez, mesmo quando coincidem. Tarefas em andamento entram ao parar."
                ))
            if failed {
                hint(l("Could not load saved tasks.", "Não foi possível carregar as tarefas salvas."))
            } else if !ready {
                ProgressView(l("Loading saved tasks…", "Carregando tarefas salvas…")).controlSize(.small)
            } else if entries.isEmpty {
                ContentUnavailableView(
                    l("No saved tasks in this period", "Nenhuma tarefa salva no período"),
                    systemImage: "checklist"
                ).frame(minHeight: 115).surface()
            }
            ForEach(entries.prefix(limit)) { entry in
                HStack {
                    Button {
                        savedDraft = entry
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: entry.timed ? "timer" : "square.and.pencil").foregroundStyle(
                                Color.lilac
                            )
                            .accessibilityLabel(entry.timed ? l("Timed", "Cronometrado") : l("Manual", "Manual"))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.title).fontWeight(.semibold).lineLimit(2)
                                WorkLabelLine(entry: entry)
                                Text(displayDate(entry.start) + " – " + displayDate(entry.end))
                                    .font(.callout).foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            if entry.billable == true {
                                Image(systemName: "banknote").accessibilityLabel(l("Billable", "Faturável"))
                            }
                            Text(entry.project).lineLimit(1).foregroundStyle(Color.quiet)
                            Text((entry.clipped(to: range)?.seconds ?? 0).elapsed).monospacedDigit()
                            Image(systemName: "chevron.right").foregroundStyle(Color.quiet)
                        }.padding(14).surface()
                    }.buttonStyle(.plain).accessibilityHint(l("Edit time entry", "Editar lançamento"))
                    Button {
                        model.beginWork(
                            entry.title, project: entry.project, billable: entry.billable == true,
                            planID: entry.planID, tags: entry.tags, team: entry.team, manual: true)
                    } label: {
                        Image(systemName: "play.circle").font(.title2)
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.sea)
                    .disabled(!model.canRegister || model.workTimer != nil)
                    .accessibilityLabel(
                        l("Start another timer for ", "Iniciar outro cronômetro para ") + entry.title
                    )
                    .help(l("Resume as a new entry", "Retomar em novo lançamento"))
                    Menu {
                        Button(l("Review for ClickUp…", "Revisar para o ClickUp…")) { sending = entry }
                        Button(l("Review for GitLab…", "Revisar para o GitLab…")) { loggingIssue = entry }
                        Button(l("Review for Zapier…", "Revisar para o Zapier…")) { sharing = entry }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help(l("Share time entry", "Compartilhar lançamento"))
                    .accessibilityLabel(l("Share time entry · ", "Compartilhar lançamento · ") + entry.title)
                }
            }
            if entries.count > limit {
                Button(l("Show more", "Mostrar mais")) { limit += 40 }
            }
        }
        .onAppear { project = model.selectedProject }
        .task(id: request) { await load(request) }
        .sheet(item: $sharing) { row in ZapierEntryView(model: model, item: .time(row)) }
        .sheet(item: $loggingIssue) { row in GitLabTimeView(model: model, entry: row) }
        .sheet(item: $sending) { row in ClickUpTimeView(model: model, entry: row) }
        .sheet(item: $runningDraft) { row in RunningTaskEditor(model: model, row: row) }
        .sheet(item: $editing) { row in
            WorkForm(model: model, original: nil, plans: plans, row: row)
        }
        .sheet(item: $savedDraft) { row in
            WorkForm(model: model, original: row, plans: plans, row: row)
        }
    }

    private func load(_ key: Request) async {
        guard !Task.isCancelled else { return }
        failed = false
        guard key.revision != nil else { return }
        do {
            let result = try await model.store.taskSnapshot(
                report: report, range: key.scope.range, running: key.scope.running)
            guard !Task.isCancelled, key == request else { return }
            if loaded != key.scope { limit = 40 }
            loaded = key.scope
            rows = result.entries
            summary = result.summary
            plans = result.plans
            #if DEBUG
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_ZAP"] != nil {
                    sharing = rows.first
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_SEND_TIME"] != nil {
                    sending = rows.first
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_GL_TIME"] != nil {
                    loggingIssue = rows.first
                }
            #endif
        } catch {
            guard !Task.isCancelled, key == request else { return }
            loaded = nil
            failed = true
            model.errorMessage = error.localizedDescription
        }
    }
}

@MainActor func projectPicker(_ model: Monitor, selection: Binding<String>) -> some View {
    Picker(l("Project", "Projeto"), selection: selection) {
        Text(l("No project", "Sem projeto")).tag("")
        ForEach(model.projects) { Text($0.id).tag($0.id) }
    }.frame(maxWidth: 200)
}

struct WorkForm: View {
    @ObservedObject var model: Monitor
    let original: WorkEntry?
    let plans: [WorkPlan]
    @State var row: WorkEntry
    @State private var deleting = false
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? l("Add time", "Adicionar tempo") : l("Edit time", "Editar lançamento"))
                .sectionTitle()
            WorkLabelFields(row: $row)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text(l("Project", "Projeto"))
                    projectPicker(model, selection: $row.project).labelsHidden().disabled(row.planID != nil)
                }
                GridRow {
                    Text(l("Start", "Início"))
                    SessionTime(label: l("Start", "Início"), value: $row.start).fixedSize()
                }
                GridRow {
                    Text(l("End", "Fim"))
                    SessionTime(label: l("End", "Fim"), value: $row.end).fixedSize()
                }
                GridRow {
                    Text(l("Duration", "Duração"))
                    Text(max(0, row.seconds).elapsed).monospacedDigit()
                }
            }
            HStack {
                let label = l("Plan", "Plano")
                let none = l("None", "Nenhum")
                let current = plans.first { $0.id == row.planID }
                let selected = current.map { $0.title + " · " + $0.project }
                    ?? (row.planID == nil ? none : l("Deleted plan", "Plano apagado"))
                Text(label).accessibilityHidden(true)
                Menu {
                    Picker(label, selection: $row.planID) {
                        Text(none).tag(String?.none)
                        ForEach(plans.filter { (!$0.done && $0.member == nil) || $0.id == row.planID }) { plan in
                            Text(plan.title + " · " + plan.project).tag(Optional(plan.id))
                        }
                        if let id = row.planID, current == nil {
                            Text(selected).tag(Optional(id))
                        }
                    }.pickerStyle(.inline)
                } label: {
                    HStack {
                        Text(selected).lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption)
                    }.foregroundStyle(Color.ink)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Color.control, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel(label).accessibilityValue(selected).help(selected)
            }.onChange(of: row.planID) {
                if let plan = plans.first(where: { $0.id == row.planID }) {
                    row.project = plan.project
                    if row.title.isEmpty { row.title = plan.title }
                }
            }
            Toggle(
                l("Billable", "Faturável"),
                isOn: Binding(get: { row.billable == true }, set: { row.billable = $0 }))
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            HStack {
                if let original {
                    Button(l("Delete", "Apagar"), role: .destructive) { deleting = true }
                        .confirmationDialog(
                            l("Delete this entry?", "Apagar este lançamento?"), isPresented: $deleting
                        ) {
                            Button(l("Delete", "Apagar"), role: .destructive) {
                                change { try model.store.deleteWork(original) }
                            }
                        }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) {
                    change {
                        if let running = model.workTimer, row.end > running.start { throw WorkError.overlap }
                        row.title = row.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        row.cleanLabels()
                        try model.store.saveWork(row, replacing: original)
                    }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 460).background(Color.surface).environment(\.locale, uiLocale)
    }
    private func change(_ body: () throws -> Void) {
        guard model.enabled, model.unlocked, !model.changingHistory else { return }
        do {
            try body()
            model.revision += 1
            dismiss()
        } catch { self.error = workMessage(error) }
    }
}

private struct IdleDecision: View {
    @ObservedObject var model: Monitor
    let review: IdleReview
    @State private var confirm = false
    var body: some View {
        panel(l("Idle time included", "Tempo inativo incluído")) {
            Text(review.entry.title + " · " + displayDate(review.entry.start)).font(.headline)
            Text(
                review.seconds.elapsed
                    + l(
                        " without input. Keep it for meetings or offline work, or remove it from this task.",
                        " sem interação. Mantenha esse tempo para reuniões ou trabalho offline, ou retire-o da tarefa."
                    ))
            DisclosureGroup(l("Intervals", "Intervalos")) {
                ForEach(review.idle, id: \.start) { span in
                    Text(displayDate(span.start) + " – " + displayDate(span.end)).font(.callout)
                }
            }
            HStack {
                Button(l("Keep time", "Manter tempo")) { model.resolveIdle(review, discard: false) }
                Button(l("Remove idle time…", "Retirar inatividade…")) { confirm = true }
            }
        }.alert(l("Remove idle time?", "Retirar tempo inativo?"), isPresented: $confirm) {
            Button(l("Remove", "Retirar"), role: .destructive) { model.resolveIdle(review, discard: true) }
            Button(l("Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            Text(
                review.remaining.isEmpty
                    ? l("This will delete the entire entry.", "Todo o lançamento será apagado.")
                    : l(
                        "Only the active intervals will remain. App tracking is unchanged.",
                        "Só os intervalos ativos serão mantidos. O registro de apps fica intacto."))
        }
    }
}

private struct WorkLabels: View {
    @Binding var tags: String
    @Binding var team: String
    var body: some View {
        HStack {
            TextField(l("Team", "Equipe"), text: $team)
                .accessibilityLabel(l("Team", "Equipe")).frame(maxWidth: 170)
            TextField(l("Tags, comma separated", "Etiquetas separadas por vírgulas"), text: $tags)
                .accessibilityLabel(l("Tags, comma separated", "Etiquetas separadas por vírgulas"))
        }.textFieldStyle(.roundedBorder)
    }
}

private struct WorkLabelFields: View {
    @Binding var row: WorkEntry
    private func field(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(Color.quiet).accessibilityHidden(true)
            TextField("", text: text).textFieldStyle(.roundedBorder).accessibilityLabel(label)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            field(l("Task", "Tarefa"), text: $row.title)
            HStack {
                field(l("Team", "Equipe"), text: Binding(get: { row.team ?? "" }, set: { row.team = $0 }))
                    .frame(maxWidth: 145)
                field(l("Tags, comma separated", "Etiquetas separadas por vírgulas"),
                    text: Binding(get: { row.tags ?? "" }, set: { row.tags = $0 }))
            }
        }
        if !row.validLabels {
            hint(
                l(
                    "Up to 20 tags of 60 characters and one team of 80 characters.",
                    "Até 20 etiquetas de 60 caracteres e uma equipe de 80 caracteres."))
        }
    }
}

private struct WorkLabelLine: View {
    let entry: WorkEntry
    var body: some View {
        let names = [entry.team, entry.tags].compactMap { $0 }.joined(separator: " · ")
        if !names.isEmpty {
            Label(names, systemImage: "tag").lineLimit(1).font(.caption).foregroundStyle(Color.sea).help(names)
        }
    }
}

private struct RunningTaskEditor: View {
    @ObservedObject var model: Monitor
    @State var row: WorkEntry
    @State private var failure = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Edit running task", "Editar tarefa em andamento"), systemImage: "timer").font(.title2.bold())
            WorkLabelFields(row: $row)
            HStack {
                projectPicker(model, selection: $row.project).disabled(row.planID != nil)
                Spacer()
                Toggle(
                    l("Billable", "Faturável"),
                    isOn: Binding(get: { row.billable == true }, set: { row.billable = $0 }))
            }
            hint(
                l(
                    "Changes apply to the entire task. The timer keeps running.",
                    "As alterações valem para a tarefa inteira. O cronômetro continua em andamento."))
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            HStack {
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) {
                    do {
                        try model.updateRunningTask(row)
                        dismiss()
                    } catch { failure = workMessage(error) }
                }.keyboardShortcut(.defaultAction).disabled(
                    !row.validLabels || row.title.isEmpty || row.title.count > 200)
            }
        }.padding(22).frame(width: 465).background(Color.surface)
    }
}
