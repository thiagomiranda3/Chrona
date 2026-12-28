import ChronaCore
import SwiftUI

struct TimesheetDetail: Identifiable {
    let id = UUID()
    let sheet: Timesheet
    let source: Timesheet.Source
    let period: String

    var title: String {
        switch source {
        case .day(let day): day.id.formatted(.dateTime.locale(uiLocale).weekday(.wide).day().month(.wide).year())
        case .project(let name): name.isEmpty ? l("No project", "Sem projeto") : name
        }
    }
}

struct TimesheetEntriesView: View {
    let detail: TimesheetDetail
    @Environment(\.dismiss) private var dismiss
    @State private var billing = Timesheet.Billing.all
    @State private var result: Timesheet.Breakdown?
    @State private var loaded: Timesheet.Billing?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l("Time entries", "Lançamentos"), systemImage: "clock").sectionTitle()
                Spacer()
                Text(detail.period).foregroundStyle(.secondary)
            }
            Text(detail.title).font(.title2.bold()).lineLimit(2).textSelection(.enabled)
            Picker(l("Billing", "Cobrança"), selection: $billing) {
                Text(l("All", "Todos")).tag(Timesheet.Billing.all)
                Text(l("Billable", "Faturáveis")).tag(Timesheet.Billing.billable)
                Text(l("Non-billable", "Não faturáveis")).tag(Timesheet.Billing.nonbillable)
            }.pickerStyle(.segmented).labelsHidden()
                .accessibilityLabel(l("Billing", "Cobrança"))
            if let result, loaded == billing {
                HStack {
                    Text(l("Entries", "Lançamentos") + " · \(result.entries.count)")
                    Spacer()
                    Text(result.seconds.preciseElapsed).monospacedDigit().fontWeight(.semibold)
                }
                if result.entries.isEmpty {
                    ContentUnavailableView(
                        l("No matching entries", "Nenhum lançamento encontrado"), systemImage: "clock")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(result.entries) { entry in
                                Divider()
                                entryView(entry)
                            }
                        }.padding(.trailing, 10)
                    }.id(billing)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                hint(l("Only time inside the selection is shown.", "Só aparece o tempo dentro da seleção."))
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22).frame(width: 580, height: 480).background(Color(nsColor: .windowBackgroundColor))
        .task(id: billing) { [billing] in
            let job = Task.detached(priority: .userInitiated) { [detail] in
                try detail.sheet.breakdown(detail.source, billing: billing)
            }
            let data = await withTaskCancellationHandler {
                try? await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled else { return }
            result = data
            loaded = billing
        }
    }

    private func entryView(_ row: WorkEntry) -> some View {
        let project = row.project.isEmpty ? l("No project", "Sem projeto") : row.project
        let source = row.timed ? l("Timer", "Cronômetro") : l("Manual", "Manual")
        let charge = row.billable == true ? l("Billable", "Faturável") : l("Non-billable", "Não faturável")
        let labels = ([row.team ?? ""] + row.labels.map { "#" + $0 }).filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                Text(row.title.isEmpty ? project : row.title).font(.headline)
                Spacer()
                Text(row.seconds.preciseElapsed).monospacedDigit().foregroundStyle(Color.sea).fixedSize()
            }
            Text(interval(row)).monospacedDigit()
            Text([project, source, charge].joined(separator: " · ")).foregroundStyle(.secondary)
            if !labels.isEmpty { Text(labels.joined(separator: "  ")).foregroundStyle(.secondary) }
        }.textSelection(.enabled).accessibilityElement(children: .combine)
    }

    private func interval(_ row: WorkEntry) -> String {
        let calendar = Calendar.current
        let clock = Date.FormatStyle.dateTime.locale(uiLocale).hour().minute().second()
        let dated = clock.day().month().year()
        let last = calendar.isDate(row.start, inSameDayAs: row.end) ? clock : dated
        if calendar.timeZone.secondsFromGMT(for: row.start) != calendar.timeZone.secondsFromGMT(for: row.end) {
            return row.start.formatted(dated.timeZone(.iso8601(.long))) + " – "
                + row.end.formatted(last.timeZone(.iso8601(.long)))
        }
        return row.start.formatted(dated) + " – " + row.end.formatted(last)
    }
}
