import ChronaCore
import SwiftUI

struct PlanEstimateView: View {
    let plans: [WorkPlan]
    let projects: [Project]
    let seconds: [String: Double]
    let completed: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var clients = false
    @State private var expanded = Set<String>()

    var body: some View {
        let groups = PlanEstimate.groups(plans, projects: projects, seconds: seconds, byClient: clients)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    completed ? l("Completed tasks", "Tarefas concluídas") : l("Open tasks", "Tarefas abertas"),
                    systemImage: "chart.bar.xaxis"
                ).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker(l("Group by", "Agrupar por"), selection: $clients) {
                    Text(l("Project", "Projeto")).tag(false)
                    Text(l("Client", "Cliente")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            hint(
                l(
                    "Current list · Tasks on this Mac · All linked time except the running timer",
                    "Lista atual · Tarefas deste Mac · Todo o tempo vinculado, exceto o cronômetro em uso"))
            if groups.isEmpty {
                ContentUnavailableView(
                    l("No local tasks in this list", "Nenhuma tarefa local nesta lista"),
                    systemImage: "checklist")
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(groups) { group in summary(group) }
                    }.padding(3)
                }.id(clients)
            }
            HStack(alignment: .center, spacing: 18) {
                hint(
                    completed
                        ? l(
                            "Mean error averages the absolute difference per task. Tasks with no time are excluded from all calculations.",
                            "O erro médio usa a diferença absoluta por tarefa. Tarefas sem registros ficam fora dos cálculos."
                        )
                        : l(
                            "Remaining time adds what is left on each task. Extra time on other tasks does not reduce it.",
                            "O tempo restante soma o que falta em cada tarefa. Horas extras em outras tarefas não reduzem esse total."
                        ))
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 612, height: 482).background(Color.page)
            .onChange(of: clients) { expanded = [] }
            #if DEBUG
                .onAppear {
                    if ProcessInfo.processInfo.arguments.contains("--preview") {
                        if completed {
                            clients = true
                        } else if let first = groups.first {
                            expanded.insert(first.id)
                        }
                    }
                }
            #endif
    }

    private func summary(_ group: PlanEstimate) -> some View {
        let measured = group.tasks.count - group.missing
        let hasEstimate = !completed || measured > 0
        let name = clients ? l("No client", "Sem cliente") : l("No project", "Sem projeto")
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: group.id.isEmpty ? name : group.id).font(.headline).accessibilityAddTraits(
                    .isHeader)
                Spacer()
                if group.over > 0 {
                    Text(l("Over estimate · \(group.over)", "Acima da previsão · \(group.over)"))
                        .foregroundStyle(Color.rose).font(.callout)
                }
                if group.missing > 0 {
                    Text(l("No time · \(group.missing)", "Sem registro · \(group.missing)"))
                        .foregroundStyle(Color.quiet).font(.callout)
                }
            }
            if hasEstimate {
                HStack(spacing: 10) {
                    metric(l("Estimated", "Previsto"), group.estimated)
                    metric(l("Logged", "Registrado"), group.logged)
                    metric(l("Overrun", "Excedente"), group.overrun)
                    if completed {
                        metric(l("Mean error", "Erro médio"), group.absoluteError / Double(max(1, measured)))
                    } else {
                        metric(l("Remaining", "Restante"), group.remaining)
                    }
                }
            }
            let disclosure = Binding(
                get: { expanded.contains(group.id) },
                set: { show in
                    if show { expanded.insert(group.id) } else { expanded.remove(group.id) }
                })
            DisclosureGroup(l("Tasks", "Tarefas") + " (\(group.tasks.count))", isExpanded: disclosure) {
                LazyVStack(spacing: 4) {
                    ForEach(group.tasks) { task in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(verbatim: task.title)
                                if clients && !task.project.isEmpty { hint(task.project) }
                            }
                            Spacer()
                            let estimate = Double(task.minutes) * 60
                            let actual = seconds[task.id] ?? 0
                            let color = actual > estimate ? Color.rose : Color.sea
                            Track(ratio: actual / max(1, estimate), color: color)
                                .frame(width: 90).accessibilityHidden(true)
                            Text(
                                (actual > 0 ? actual.elapsed : l("Unlogged", "Sem registro")) + l(" of ", " de ")
                                    + estimate.elapsed
                            )
                            .foregroundStyle(actual > estimate ? Color.rose : Color.primary).monospacedDigit()
                            .fixedSize()
                        }.padding(.top, 5).accessibilityElement(children: .combine)
                    }
                }
            }
        }.padding(14).surface()
    }

    private func metric(_ label: String, _ duration: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            Text(duration.elapsed).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
