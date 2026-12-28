import ChronaCore
import SwiftUI

struct BlockSelection: Identifiable {
    let id = UUID()
    let day: Date
    let blocks: [WorkCalendar.Slice]
}

struct WorkBlockReviewView: View {
    @ObservedObject var model: Monitor
    let selection: BlockSelection
    let plans: [WorkPlan]
    @Environment(\.dismiss) private var dismiss
    @State private var result: WorkBlockReview?
    @State private var selected = Set<Date>()
    @State private var editing: WorkEntry?
    @State private var error = ""
    @State private var saving = false
    @State private var refresh = UUID()
    #if DEBUG
        static var previewReady = false
    #endif
    private struct Request: Equatable {
        let revision: Int
        let refresh: UUID
        let timer: Date?
    }
    private var request: Request {
        Request(revision: model.revision, refresh: refresh, timer: model.workTimer?.start)
    }
    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked && !model.changingHistory
    }

    private func load(_ key: Request) async {
        error = ""
        result = nil
        selected.removeAll()
        do {
            let review = try await model.store.reviewBlocks(
                day: selection.day, blocks: selection.blocks, before: key.timer ?? Date())
            guard !Task.isCancelled, request == key else { return }
            result = review
            #if DEBUG
                if model.preview { Self.previewReady = true }
            #endif
        } catch {
            if !Task.isCancelled { self.error = workMessage(error) }
        }
    }

    private func save(_ review: WorkBlockReview) {
        guard allowed, !saving, !selected.isEmpty else { return }
        saving = true
        let store = model.store
        let rows = selected
        let cutoff = model.workTimer?.start ?? .now
        Task {
            defer { saving = false }
            guard allowed, model.store === store else { return }
            do {
                try await store.logBlocks(rows, from: review, before: cutoff)
                guard model.store === store else { return }
                model.revision += 1
                dismiss()
            } catch { self.error = workMessage(error) }
        }
    }

    private func interval(_ row: WorkEntry) -> String {
        var format = Date.FormatStyle.dateTime.locale(uiLocale).hour().minute().second()
        let zone = Calendar.current.timeZone
        if zone.secondsFromGMT(for: row.start) != zone.secondsFromGMT(for: row.end) {
            format = format.timeZone(.specificName(.short))
        }
        let suffix = Calendar.current.isDate(row.end, inSameDayAs: row.start) ? "" : " +1"
        return row.start.formatted(format) + " – " + row.end.formatted(format) + suffix
    }

    private func gap(_ item: WorkBlockReview.Gap) -> some View {
        let row = item.entry
        let chosen = selected.contains(item.id)
        let project = row.project.isEmpty ? l("No project", "Sem projeto") : row.project
        let time = interval(row)
        let summary = [row.title, project, time, row.seconds.preciseElapsed].joined(separator: ", ")
        return HStack(spacing: 10) {
            Toggle(
                isOn: Binding(
                    get: { chosen },
                    set: { if $0 { selected.insert(item.id) } else { selected.remove(item.id) } }
                )
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.title).fontWeight(.medium).lineLimit(1)
                    Text(project).font(.callout).foregroundStyle(Color.quiet).lineLimit(1)
                    Text(time).font(.caption).monospacedDigit()
                }
            }.accessibilityLabel(summary)
                .disabled(!chosen && selected.count >= 200)
            Spacer()
            Text(row.seconds.preciseElapsed).monospacedDigit().accessibilityHidden(true)
            Button(l("Edit", "Editar")) { editing = row }
                .accessibilityHint(
                    l("Review and save this entry separately.", "Revisar e salvar este lançamento separadamente."))
        }.padding(.vertical, 5)
    }

    @ViewBuilder private func contents(_ review: WorkBlockReview) -> some View {
        let all = Set(review.rows.prefix(200).map(\.id))
        let total = review.rows.filter { selected.contains($0.id) }.reduce(0.0) { $0 + $1.entry.seconds }
        if all.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle").font(.largeTitle).foregroundStyle(Color.sea)
                    .accessibilityHidden(true)
                Text(l("No open intervals", "Sem intervalos disponíveis")).font(.headline)
                hint(l("All eligible time is already covered or has not elapsed.",
                       "O tempo disponível já foi registrado ou ainda não passou."))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack {
                Text(l("Available", "Disponível") + " · " + review.available.preciseElapsed)
                    .monospacedDigit().foregroundStyle(Color.sea)
                Spacer()
                Button(
                    selected.isEmpty
                        ? (review.rows.count > 200
                            ? l("Select first 200", "Selecionar primeiros 200")
                            : l("Select all", "Selecionar tudo")) : l("Clear selection", "Limpar seleção")
                ) {
                    selected = selected.isEmpty ? all : []
                }
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(review.rows) { row in
                        gap(row)
                        Divider()
                    }
                }.padding(.horizontal, 10)
            }.background(Color.control.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityLabel(l("Available intervals", "Intervalos disponíveis"))
            HStack {
                Text(
                    l("Selected", "Selecionado") + " · " + String(selected.count) + " · "
                        + (total == 0 ? "00:00:00" : total.preciseElapsed)
                )
                .font(.headline).monospacedDigit()
                Spacer()
                Text(l("Non-billable", "Não faturável")).foregroundStyle(Color.quiet)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(l("Review scheduled time", "Revisar tempo agendado"), systemImage: "calendar.badge.clock")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(studioDate(selection.day)).font(.headline)
            hint(
                l(
                    "Select only time you worked. This excludes other people’s blocks, existing entries across all workspaces, the running timer and future time. Edit saves one entry separately.",
                    "Marque apenas o tempo trabalhado. Ficam de fora blocos de outras pessoas, lançamentos de todos os espaços, o cronômetro ativo e horários futuros. Editar permite salvar um trecho separadamente."
                ))
            if let result {
                contents(result)
            } else if error.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            }
            if !error.isEmpty {
                Text(error).foregroundStyle(Color.rose).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Refresh", "Atualizar")) { refresh = UUID() }
                    .disabled(!selected.isEmpty || (result == nil && error.isEmpty))
                    .help(
                        l(
                            "With no selection, check for newly available time.",
                            "Sem seleção, confira se há novos intervalos disponíveis."))
                Spacer()
                if let result, !result.rows.isEmpty {
                    Button(l("Save selected", "Salvar selecionados")) { save(result) }
                        .buttonStyle(.borderedProminent).disabled(selected.isEmpty || saving || !allowed)
                }
            }
        }.padding(20).frame(width: 535, height: 510).background(Color.surface)
            .disabled(saving).interactiveDismissDisabled(saving)
            .task(id: request) { await load(request) }
            .sheet(item: $editing) { row in WorkForm(model: model, original: nil, plans: plans, row: row) }
    }
}
