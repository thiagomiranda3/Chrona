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
    @State private var preview: WorkSuggestions?
    @State private var selected = Set<Date>()
    @State private var editing: WorkEntry?
    @State private var confirming = false
    @State private var edge: Date?
    @State private var error = ""
    @State private var saving = false
    @State private var limit = 30

    private struct Request: Equatable {
        let edge: Date?
        let range: DateInterval?
        let timer: Date?
        let revision: Int
    }
    private var request: Request {
        Request(edge: edge, range: range, timer: model.workTimer?.start, revision: model.revision)
    }
    private var upper: Date { min(.now, range?.end ?? .distantFuture, model.workTimer?.start ?? .distantFuture) }
    private func load(_ key: Request) async {
        let store = model.store
        let cal = Calendar.current
        let stop = min(key.edge ?? upper, upper)
        let last = cal.startOfDay(for: stop.addingTimeInterval(-0.001))
        let start = max(
            key.range?.start ?? Date(timeIntervalSince1970: 0),
            cal.date(byAdding: .day, value: -6, to: last) ?? last)
        guard stop > start else {
            preview = nil
            error = l("No completed activity in this period.", "Nenhuma atividade concluída neste período.")
            return
        }
        let end = stop
        error = ""
        do {
            let next = try await Task.detached(priority: .userInitiated) {
                try store.suggestions(in: DateInterval(start: start, end: end), calendar: cal)
            }.value
            guard !Task.isCancelled else { return }
            let fresh = Dictionary(uniqueKeysWithValues: next.rows.map { ($0.id, $0) })
            let kept = preview?.rows.filter { selected.contains($0.id) && fresh[$0.id] == $0 } ?? []
            selected = Set(kept.map(\.id))
            preview = next
        } catch {
            if !Task.isCancelled {
                preview = nil
                self.error = workMessage(error)
            }
        }
    }

    private func filtered(_ sheet: WorkSuggestions) -> [WorkSuggestion] {
        let valid = Set(
            sheet.projects.filter { item in
                (workspace == nil || (item.workspace ?? "") == workspace)
                    && (client == nil || item.client == client)
                    && (project == nil || item.id == project)
            }.map(\.id))
        return sheet.rows.reversed().filter { row in
            valid.contains(row.project)
                || (row.project.isEmpty && workspace == nil && client == nil && project == nil)
        }
    }
    private func save(_ sheet: WorkSuggestions) {
        guard model.professional, model.unlocked, model.enabled, !model.changingHistory, !saving else { return }
        saving = true
        let store = model.store
        let cutoff = model.workTimer?.start ?? .now
        let batch = selected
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
            get: { selected.contains(row.id) },
            set: { state in
                if state { selected.insert(row.id) } else { selected.remove(row.id) }
            })
        return HStack(spacing: 12) {
            Toggle(row.source, isOn: checked).labelsHidden().toggleStyle(.checkbox)
                .accessibilityLabel(row.source + " · " + clock(row.start))
                .disabled(row.project.isEmpty || (selected.count >= 200 && !selected.contains(row.id)))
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
    private func actions(_ rows: [WorkSuggestion], _ sheet: WorkSuggestions) -> some View {
        let picked = rows.filter { selected.contains($0.id) }
        let duration = picked.reduce(0.0) { $0 + $1.seconds }
        let summary = String(picked.count) + " · " + duration.elapsed
        return HStack {
            Button(l("Select visible projects", "Selecionar com projeto")) {
                selected = Set(rows.prefix(limit).filter { !$0.project.isEmpty }.prefix(200).map(\.id))
            }
            Button(l("Clear", "Limpar")) { selected.removeAll() }.disabled(picked.isEmpty)
            Spacer()
            Text(summary).monospacedDigit()
            Button(l("Log selected", "Registrar seleção")) { confirming = true }
                .buttonStyle(.borderedProminent).disabled(picked.isEmpty || picked.count != selected.count)
                .confirmationDialog(
                    l("Add non-billable entries? ", "Adicionar lançamentos não faturáveis? ") + summary,
                    isPresented: $confirming, titleVisibility: .visible
                ) {
                    Button(l("Log selected", "Registrar seleção")) { save(sheet) }
                }
        }
    }

    @ViewBuilder private func list(_ sheet: WorkSuggestions) -> some View {
        let rows = filtered(sheet)
        dates(sheet)
        if rows.isEmpty {
            ContentUnavailableView(
                l("No unlogged activity", "Nenhuma atividade sem registro"), systemImage: "checkmark.circle")
        } else {
            actions(rows, sheet)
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
            if let preview { list(preview) } else if error.isEmpty { ProgressView().controlSize(.small) }
        }.disabled(saving)
            .task(id: request) { await load(request) }
            .sheet(item: $editing) { row in
                WorkForm(model: model, original: nil, plans: preview?.plans ?? [], row: row)
            }
    }
}
