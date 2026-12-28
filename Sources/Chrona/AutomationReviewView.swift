import ChronaCore
import SwiftUI

struct AutomationReviewView: View {
    let sheet: Timesheet
    let revision: UUID
    @State private var review: AutomationReview?
    @State private var percent = 25
    @State private var setup = 15
    @State private var limit = 5
    @State private var expanded = false
    @State private var comparison: AutomationReview.Candidate?

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if let review {
                details(review)
            } else {
                ProgressView()
            }
        } label: {
            Label(l("What could I automate?", "O que posso automatizar?"), systemImage: "wand.and.stars")
                .font(.headline)
        }
        .padding(14).surface()
        .sheet(item: $comparison) { item in
            AutomationComparisonView(item: item, setup: setup, percent: percent)
        }
        .task(id: expanded ? revision : nil) {
            review = nil
            limit = 5
            guard expanded else {
                comparison = nil
                return
            }
            let task = Task.detached(priority: .userInitiated) { [sheet] in
                try AutomationReview(sheet: sheet)
            }
            let result = await withTaskCancellationHandler {
                try? await task.value
            } onCancel: {
                task.cancel()
            }
            guard !Task.isCancelled else { return }
            if let current = comparison, result?.candidates.contains(current) != true { comparison = nil }
            review = result
            #if DEBUG
                if ProcessInfo.processInfo.environment["CHRONA_AUTOMATE"] == "compare" {
                    comparison = result?.candidates.first { $0.dates.count >= 4 }
                }
            #endif
        }
        #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.environment["CHRONA_AUTOMATE"] != nil { expanded = true }
            }
        #endif
    }

    private func details(_ report: AutomationReview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            hint(
                l(
                    "Same task, project and team on at least three days. Try a longer period to find more.",
                    "Mesma tarefa, projeto e equipe em pelo menos três dias. Amplie o período para encontrar mais."
                ))
            if report.candidates.isEmpty {
                Text(l("No repeated tasks in this selection.", "Sem tarefas repetidas nesta seleção."))
            } else {
                HStack {
                    Picker(l("Time saved", "Economia"), selection: $percent) {
                        ForEach([10, 25, 50, 75], id: \.self) { Text("\($0)%").tag($0) }
                    }.fixedSize()
                    Spacer()
                    Stepper(value: $setup, in: 0...240, step: 5) {
                        Text(l("Setup per task", "Preparo por tarefa") + " · \(setup) min")
                    }.fixedSize()
                }
                hint(
                    l(
                        "Simulation for this period, after setup. No changes are made.",
                        "Simulação para o período, descontado o preparo. Nada será alterado."))
                ForEach(report.candidates.prefix(limit)) { candidate in
                    Divider()
                    row(candidate)
                }
                if report.candidates.count > limit {
                    Button(l("Show more", "Mostrar mais")) { limit += 5 }
                }
            }
        }.padding(.top, 10)
    }

    private func row(_ item: AutomationReview.Candidate) -> some View {
        let delta = item.netSeconds(percent: percent, setupMinutes: setup)
        let label = delta < 0 ? l("Extra time", "Tempo extra") : l("Net saving", "Economia líquida")
        let summary = [
            item.id.project, item.team, "\(item.dates.count)" + l(" days", " dias"), item.seconds.elapsed,
        ]
        .filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                Text(item.title).fontWeight(.medium).textSelection(.enabled)
                Spacer()
                Text(label + " · " + abs(delta).preciseElapsed)
                    .foregroundStyle(delta < 0 ? Color.secondary : Color.sea).monospacedDigit().fixedSize()
            }
            hint(summary)
            Text(advice(item.suggestion)).fixedSize(horizontal: false, vertical: true)
            if item.dates.count >= 4 {
                Button(l("Compare before and after", "Comparar antes e depois")) { comparison = item }
                    .accessibilityLabel(
                        l("Compare before and after", "Comparar antes e depois") + " · " + item.title)
            }
            DisclosureGroup(l("Recorded days", "Dias registrados")) {
                Text(
                    item.dates.map { $0.formatted(.dateTime.locale(uiLocale).day().month().year()) }
                        .joined(separator: " · ")
                ).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func advice(_ kind: AutomationReview.Suggestion) -> String {
        switch kind {
        case .reports:
            l(
                "For client hours, schedule a local CSV in Timesheet → Export.",
                "Para horas por cliente, agende um CSV local em Folha de horas → Exportar.")
        case .schedule:
            l(
                "Compare meetings with recorded time before adding calendar entries.",
                "Compare as reuniões com o tempo registrado antes de importar eventos.")
        case .shortcut:
            l(
                "Try a timer shortcut for this project in Settings → Integrations.",
                "Experimente um atalho do cronômetro para o projeto em Ajustes → Integrações.")
        case .recurrence:
            l(
                "Create a recurring task in Planning to reuse the same details.",
                "Crie uma tarefa recorrente em Planejamento para reutilizar os detalhes.")
        }
    }
}

private struct AutomationComparisonView: View {
    let item: AutomationReview.Candidate
    let setup, percent: Int
    @State private var split: Int
    @Environment(\.dismiss) private var dismiss

    init(item: AutomationReview.Candidate, setup: Int, percent: Int) {
        self.item = item
        self.setup = setup
        self.percent = percent
        _split = State(initialValue: item.dates.count / 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.title2.bold()).lineLimit(2).accessibilityAddTraits(.isHeader)
                    Text([item.id.project, item.team].filter { !$0.isEmpty }.joined(separator: " · "))
                        .lineLimit(1).foregroundStyle(Color.quiet)
                }
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let result = item.compare(firstAfter: split) {
                Stepper(value: $split, in: 2...(item.dates.count - 2)) {
                    Text(l("First day after the change", "Primeiro dia após a mudança") + " · " + date(split))
                }.disabled(item.dates.count == 4)
                if item.dates.count > 14 {
                    Slider(
                        value: Binding(get: { Double(split) }, set: { split = Int($0.rounded()) }),
                        in: 2...Double(item.dates.count - 2), step: 1
                    )
                    .accessibilityLabel(l("First day after the change", "Primeiro dia após a mudança"))
                    .accessibilityValue(date(split))
                }
                HStack(spacing: 12) {
                    sample(l("Before", "Antes"), result.before, 0, split - 1)
                    sample(l("After", "Depois"), result.after, split, item.dates.count - 1)
                }
                difference(result)
                Text(
                    l(
                        "Entries use their start date within this selection. Each side needs two recorded dates. Changes in workload or task complexity may also explain the difference.",
                        "Vale a data de início de cada lançamento no período selecionado. São necessários dois dias com registros de cada lado. A carga e a complexidade do trabalho também podem explicar a diferença."
                    )
                ).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(20).frame(width: 566).background(Color.page)
    }

    private func date(_ index: Int) -> String {
        item.dates[index].formatted(.dateTime.locale(uiLocale).day(.twoDigits).month(.twoDigits).year())
    }

    private func sample(_ title: String, _ sample: AutomationReview.Segment, _ first: Int, _ last: Int)
        -> some View
    {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(date(first) + " – " + date(last)).foregroundStyle(Color.quiet)
            Text(sample.perEntry.preciseElapsed).font(.title2.bold()).monospacedDigit()
            Text(l("Average per entry", "Média por lançamento")).foregroundStyle(Color.quiet)
            Divider()
            Text("\(sample.entries)" + l(" entries", " lançamentos") + " · " + sample.seconds.preciseElapsed)
        }.padding(13).surface().accessibilityElement(children: .combine)
    }

    private func difference(_ result: AutomationReview.Comparison) -> some View {
        let net = result.difference(setupMinutes: setup)
        let rate = abs(result.reduction).formatted(.percent.precision(.fractionLength(1)).locale(uiLocale))
        let comparison =
            result.reduction >= 0
            ? l("less per entry", "a menos por lançamento") : l("more per entry", "a mais por lançamento")
        let label =
            net >= 0
            ? l("Estimated saving", "Economia estimada") : l("Estimated extra time", "Tempo extra estimado")
        return VStack(alignment: .leading, spacing: 6) {
            Text(rate + " " + comparison + " · " + l("Scenario", "Cenário") + " \(percent)%").font(.headline)
            Text(label + " · " + abs(net).preciseElapsed).font(.title3.bold())
                .foregroundStyle(net > 0 ? Color.sea : Color.ink)
            Text(
                l(
                    "Difference in average time × \(result.after.entries) later entries, minus \(setup) min of setup.",
                    "Diferença entre médias × \(result.after.entries) lançamentos posteriores, menos \(setup) min de preparo."
                )
            ).font(.callout).foregroundStyle(Color.quiet)
        }.padding(13).surface().accessibilityElement(children: .combine)
    }
}
