import ChronaCore
import SwiftUI

func workMessage(_ error: Error) -> String {
    switch error {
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
    let revision: Int
    @State private var title = ""
    @State private var project = ""
    @State private var editing: WorkEntry?
    @State private var entries = [WorkEntry]()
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
                            if !active.project.isEmpty { Text(active.project).foregroundStyle(Color.quiet) }
                        }
                        Spacer()
                        Text(active.start, style: .timer).font(.title2.monospacedDigit())
                        Button(l("Stop and save", "Parar e salvar")) { model.saveTimer() }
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
                            .textFieldStyle(.roundedBorder)
                        projectPicker(model, selection: $project)
                        Button {
                            model.beginWork(title, project: project)
                            if model.workTimer != nil { title = "" }
                        } label: {
                            Label(l("Start", "Iniciar"), systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(
                            !model.canRegister || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || title.count > 200)
                    }
                    if !model.canRegister {
                        hint(
                            l(
                                "Resume tracking during allowed hours to start.",
                                "Retome o registro em horário permitido para iniciar."))
                    } else {
                        hint(
                            l(
                                "Start now, or add earlier work without changing app activity.",
                                "Inicie agora ou registre trabalho anterior sem alterar a atividade dos apps."))
                    }
                }
            }
            if let summary {
                HStack {
                    stat(l("Saved tasks", "Tarefas salvas"), summary.taskSeconds.elapsed, "checkmark.circle")
                    stat(l("Also in apps", "Também em apps"), summary.overlap.elapsed, "square.on.square")
                    stat(l("Combined time", "Tempo combinado"), summary.combined.elapsed, "clock")
                }
            }
            HStack {
                Text(l("Time entries", "Lançamentos")).sectionTitle()
                Spacer()
                Button {
                    let now = min(model.workTimer?.start ?? Date(), Date())
                    let end = min(now, range?.end ?? now)
                    editing = WorkEntry(
                        title: title, project: project, start: end.addingTimeInterval(-1800), end: end)
                } label: {
                    Label(l("Add time", "Adicionar tempo"), systemImage: "plus")
                }
            }
            hint(
                l(
                    "Combined time counts recorded app activity and saved tasks once, even when they overlap. Running tasks appear after you stop them.",
                    "O total conta a atividade dos apps e as tarefas salvas uma só vez, mesmo quando coincidem. Tarefas em andamento entram ao parar."
                ))
            if entries.isEmpty {
                ContentUnavailableView(
                    l("No saved tasks in this period", "Nenhuma tarefa salva no período"),
                    systemImage: "checklist"
                ).frame(minHeight: 115).surface()
            }
            ForEach(entries.prefix(limit)) { entry in
                Button {
                    editing = entry
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: entry.timed ? "timer" : "square.and.pencil").foregroundStyle(Color.lilac)
                            .accessibilityLabel(entry.timed ? l("Timed", "Cronometrado") : l("Manual", "Manual"))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).fontWeight(.semibold).lineLimit(2)
                            Text(displayDate(entry.start) + " – " + displayDate(entry.end))
                                .font(.callout).foregroundStyle(Color.quiet)
                        }
                        Spacer()
                        Text(entry.project).lineLimit(1).foregroundStyle(Color.quiet)
                        Text((entry.clipped(to: range)?.seconds ?? 0).elapsed).monospacedDigit()
                        Image(systemName: "chevron.right").foregroundStyle(Color.quiet)
                    }.padding(14).surface()
                }.buttonStyle(.plain).accessibilityHint(l("Edit time entry", "Editar lançamento"))
            }
            if entries.count > limit {
                Button(l("Show more", "Mostrar mais")) { limit += 40 }
            }
        }
        .onAppear { project = model.selectedProject }
        .task(id: revision) {
            let db = model.store
            let running = model.workTimer?.id
            do {
                let result = try await Task.detached {
                    let rows = try db.workEntries(in: range).filter { $0.id != running }
                    return (Array(rows.reversed()), WorkSummary(entries: rows, report: report, range: range))
                }.value
                guard !Task.isCancelled else { return }
                entries = result.0
                summary = result.1
                limit = 40
            } catch { model.errorMessage = error.localizedDescription }
        }
        .sheet(item: $editing) { row in
            WorkForm(model: model, original: entries.first { $0.id == row.id }, row: row)
        }
    }
}

@MainActor private func projectPicker(_ model: Monitor, selection: Binding<String>) -> some View {
    Picker(l("Project", "Projeto"), selection: selection) {
        Text(l("No project", "Sem projeto")).tag("")
        ForEach(model.projects) { Text($0.id).tag($0.id) }
    }.labelsHidden().frame(maxWidth: 170)
}

private struct WorkForm: View {
    @ObservedObject var model: Monitor
    let original: WorkEntry?
    @State var row: WorkEntry
    @State private var deleting = false
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? l("Add time", "Adicionar tempo") : l("Edit time", "Editar lançamento"))
                .sectionTitle()
            TextField(l("Task", "Tarefa"), text: $row.title).textFieldStyle(.roundedBorder)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text(l("Project", "Projeto"))
                    projectPicker(model, selection: $row.project)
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
                        try model.store.saveWork(row, replacing: original)
                    }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 420)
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
