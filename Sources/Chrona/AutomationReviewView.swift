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
        .task(id: expanded ? revision : nil) {
            review = nil
            limit = 5
            guard expanded else { return }
            let task = Task.detached(priority: .userInitiated) { [sheet] in
                try AutomationReview(sheet: sheet)
            }
            let result = await withTaskCancellationHandler {
                try? await task.value
            } onCancel: {
                task.cancel()
            }
            if !Task.isCancelled { review = result }
        }
        #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.environment["CHRONA_AUTOMATE"] == "1" { expanded = true }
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
