import ChronaCore
import SwiftUI

extension WorkSuggestion.Evidence {
    fileprivate var label: String {
        switch self {
        case .recorded: l("Recorded project", "Projeto registrado")
        case .scheduled: l("Calendar block", "Bloco agendado")
        case .assigned: l("App rule", "Regra do app")
        case .history: l("Recent pattern", "Padrão recente")
        case .unknown: l("Choose a project", "Escolha o projeto")
        }
    }
}

struct WorkSuggestionsView: View {
    @ObservedObject var model: Monitor
    let range: DateInterval?
    let workspace: String?
    let client: String?
    let project: String?
    private struct Preview: Sendable {
        let key: Request
        let sheet: WorkSuggestions
        let rows: [WorkSuggestion]
    }
    @State private var preview: Preview?
    @State private var selected = [Date: WorkSuggestion]()
    @State private var editing: WorkEntry?
    @State private var confirming = false
    @State private var edge: Date?
    @State private var error = ""
    @State private var saving = false
    @State private var limit = 30

    private struct Request: Equatable, Sendable {
        let workspace, client, project: String?
        let edge: Date?
        let range: DateInterval?
        let timer: Date?
        let revision: Int
    }
    private var request: Request {
        Request(
            workspace: workspace, client: client, project: project,
            edge: edge, range: range, timer: model.workTimer?.start, revision: model.revision)
    }
    private var upper: Date { min(.now, range?.end ?? .distantFuture, model.workTimer?.start ?? .distantFuture) }
    private func load(_ key: Request) async {
        guard !Task.isCancelled, key == request else { return }
        confirming = false
        let store = model.store
        let cal = Calendar.current
        let stop = min(key.edge ?? upper, upper)
        let last = cal.startOfDay(for: stop.addingTimeInterval(-0.001))
        let start = max(
            key.range?.start ?? Date(timeIntervalSince1970: 0),
            cal.date(byAdding: .day, value: -6, to: last) ?? last)
        guard stop > start else {
            preview = nil
            selected.removeAll()
            error = l("No completed activity in this period.", "Nenhuma atividade concluída neste período.")
            return
        }
        error = ""
        let job = Task.detached(priority: .userInitiated) {
            let sheet = try store.suggestions(in: DateInterval(start: start, end: stop), calendar: cal)
            let rows = try sheet.visibleRows(workspace: key.workspace, client: key.client, project: key.project)
            return Preview(key: key, sheet: sheet, rows: rows)
        }
        do {
            let next = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled, key == request else { return }
            if !selected.isEmpty {
                // A revision can move or split rows. Never retain a changed or hidden entry.
                var kept = [Date: WorkSuggestion]()
                for row in next.rows.prefix(limit) where selected[row.id] == row { kept[row.id] = row }
                selected = kept
            }
            preview = next
        } catch {
            guard !Task.isCancelled, key == request else { return }
            preview = nil
            selected.removeAll()
            self.error = workMessage(error)
        }
    }

    private func save(_ snapshot: Preview) {
        guard snapshot.key == request, !selected.isEmpty, model.professional, model.unlocked, model.enabled,
            !model.changingHistory, !saving
        else { return }
        let sheet = snapshot.sheet
        saving = true
        let store = model.store
        let cutoff = model.workTimer?.start ?? .now
        let batch = Set(selected.keys)
        Task {
            defer { saving = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try store.accept(batch, from: sheet, before: cutoff)
                }.value
                selected.removeAll()
                model.revision += 1
            } catch { self.error = workMessage(error) }
        }
    }
    private func clock(_ date: Date) -> String {
        date.formatted(.dateTime.locale(uiLocale).hour().minute().second())
    }
    private func move(_ date: Date?) {
        edge = date
        preview = nil
        selected.removeAll()
        limit = 30
    }
    private func dates(_ sheet: WorkSuggestions) -> some View {
        let start = sheet.interval.start
        let next = Calendar.current.date(byAdding: .day, value: 7, to: edge ?? upper) ?? upper
        return HStack {
            Button {
                move(start)
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel(l("Previous week", "Semana anterior"))
            .disabled(start <= (range?.start ?? Date(timeIntervalSince1970: 0)))
            Text(studioDate(start) + " – " + studioDate(sheet.interval.end.addingTimeInterval(-0.001))).fontWeight(
                .medium)
            Button {
                move(next >= upper ? nil : next)
            } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel(l("Next week", "Próxima semana")).disabled(edge == nil)
            Spacer()
            if edge != nil { Button(l("Latest", "Mais recente")) { move(nil) } }
        }
    }
    private func line(_ row: WorkSuggestion) -> some View {
        let checked = Binding<Bool>(
            get: { selected[row.id] != nil },
            set: { state in
                selected[row.id] = state ? row : nil
            })
        return HStack(spacing: 12) {
            Toggle(row.source, isOn: checked).labelsHidden().toggleStyle(.checkbox)
                .accessibilityLabel(row.source + " · " + clock(row.start))
                .disabled(row.project.isEmpty || (selected.count >= 200 && selected[row.id] == nil))
            VStack(alignment: .leading, spacing: 3) {
                Text(row.task.map { $0 + " · " + row.project } ?? (row.project.isEmpty ? row.source : row.project))
                    .fontWeight(.medium).lineLimit(1)
                Text(row.evidence.label + (row.project.isEmpty ? "" : " · " + row.source)).foregroundStyle(
                    Color.quiet
                ).font(.caption).lineLimit(1)
            }
            Spacer()
            Text(clock(row.start) + " – " + clock(row.end)).font(.callout).foregroundStyle(Color.quiet)
            Text(row.seconds.elapsed).fontWeight(.medium).frame(minWidth: 65, alignment: .trailing)
            Button(l("Review", "Revisar")) { editing = row.draft() }
        }.monospacedDigit()
    }
    private func actions(_ snapshot: Preview) -> some View {
        let duration = selected.values.reduce(0.0) { $0 + $1.seconds }
        let summary = String(selected.count) + " · " + duration.elapsed
        return HStack {
            Button(l("Select visible projects", "Selecionar com projeto")) {
                let eligible = snapshot.rows.prefix(limit).lazy.filter { !$0.project.isEmpty }.prefix(200)
                selected = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })
            }
            Button(l("Clear", "Limpar")) { selected.removeAll() }.disabled(selected.isEmpty)
            Spacer()
            Text(summary).monospacedDigit()
            Button(l("Log selected", "Registrar seleção")) { confirming = true }
                .buttonStyle(.borderedProminent).disabled(selected.isEmpty)
                .confirmationDialog(
                    l("Add non-billable entries? ", "Adicionar lançamentos não faturáveis? ") + summary,
                    isPresented: $confirming, titleVisibility: .visible
                ) {
                    Button(l("Log selected", "Registrar seleção")) { save(snapshot) }
                }
        }
    }

    @ViewBuilder private func list(_ snapshot: Preview) -> some View {
        let rows = snapshot.rows
        dates(snapshot.sheet)
        if rows.isEmpty {
            ContentUnavailableView(
                l("No unlogged activity", "Nenhuma atividade sem registro"), systemImage: "checkmark.circle")
        } else {
            actions(snapshot)
            let records = Dictionary(grouping: rows.prefix(limit)) { Calendar.current.startOfDay(for: $0.start) }
            ForEach(records.keys.sorted(by: >), id: \.self) { day in
                Divider()
                Text(studioDate(day)).foregroundStyle(Color.sea).font(.callout.bold())
                ForEach(records[day] ?? []) { row in line(row) }
            }
            if rows.count > limit { Button(l("Show more", "Mostrar mais")) { limit += 30 } }
        }
    }

    var body: some View {
        panel(l("Suggested hours", "Sugestões de horas")) {
            hint(
                l(
                    "Review unlogged activity before the current timer. Selected hours will be non-billable.",
                    "Revise o uso de apps sem lançamento, até o início do cronômetro atual. As horas selecionadas serão registradas como não faturáveis."
                ))
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            if let preview, preview.key == request {
                list(preview)
            } else if error.isEmpty {
                ProgressView().controlSize(.small)
            }
        }.disabled(saving)
            .task(id: request) { await load(request) }
            .sheet(item: $editing) { row in
                WorkForm(model: model, original: nil, plans: preview?.sheet.plans ?? [], row: row)
            }
    }
}
