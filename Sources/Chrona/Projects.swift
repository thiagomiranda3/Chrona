import ChronaCore
import SwiftUI

struct ProjectView: View {
    @ObservedObject var model: Monitor
    let data: Report
    @State private var clients = false
    @State private var editing: Project?
    private var currency: String { Locale.current.currency?.identifier ?? "USD" }
    private func amount(_ value: Double) -> String { value.formatted(.currency(code: currency).locale(uiLocale)) }
    var body: some View {
        let totals = ProjectBreakdown(times: data.projects, projects: model.projects)
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                stat(l("Assigned", "Em projetos"), totals.assigned.elapsed, "folder")
                stat(l("Unassigned", "Sem projeto"), totals.unassigned.elapsed, "tray")
                stat(l("Estimated value", "Valor estimado"), amount(totals.estimate), "banknote")
            }
            HStack(spacing: 14) {
                Image(systemName: "scope").font(.title2).foregroundStyle(Color.lilac)
                VStack(alignment: .leading, spacing: 4) {
                    Text(l("Active project", "Projeto ativo")).fontWeight(.semibold)
                    Text(l("Applies to new app activity.", "Vale para as próximas atividades nos apps.")).font(
                        .callout
                    ).foregroundStyle(Color.quiet)
                }
                Spacer()
                if !model.projects.isEmpty {
                    ActiveProjectPicker(model: model, clock: model.clock).labelsHidden().frame(width: 160)
                }
                Button {
                    editing = Project("", client: "", rate: 0)
                } label: {
                    Label(l("New project", "Novo projeto"), systemImage: "plus").fontWeight(.semibold).padding(
                        .horizontal, 12
                    ).padding(.vertical, 9).foregroundStyle(Color.white).background(
                        Color(hex: 0x6944c1), in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(.plain)
            }.padding(18).surface()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(l("Time and value", "Tempo e valor")).sectionTitle()
                    Spacer()
                    Picker(l("Group by", "Agrupar por"), selection: $clients) {
                        Text(l("Projects", "Projetos")).tag(false)
                        Text(l("Clients", "Clientes")).tag(true)
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                let rows = clients ? totals.byClient : totals.byProject
                if rows.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "folder.badge.plus").font(.largeTitle).foregroundStyle(Color.lilac)
                        Text(l("Create your first project", "Crie seu primeiro projeto")).font(.headline)
                        Text(
                            l(
                                "Choose a project here or assign apps to it in Applications.",
                                "Selecione o projeto aqui ou associe apps a ele em Aplicativos.")
                        ).foregroundStyle(Color.quiet)
                    }.frame(maxWidth: .infinity).padding(.vertical, 20)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    let project = model.projects.first { $0.id == row.id }
                    let detail =
                        clients
                        ? (row.count == 1
                            ? l("1 project", "1 projeto") : "\(row.count) " + l("projects", "projetos"))
                        : [project?.workspace, project?.client].compactMap { $0 }.filter { !$0.isEmpty }.joined(
                            separator: " · ")
                    HStack(spacing: 15) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.id.isEmpty ? l("No client", "Sem cliente") : row.id).fontWeight(.semibold)
                            if !detail.isEmpty { Text(detail).foregroundStyle(Color.quiet).font(.callout) }
                        }.lineLimit(1).frame(width: 145, alignment: .leading)
                        Track(ratio: row.seconds / max(1, data.total), color: palette[index % palette.count])
                            .accessibilityHidden(true)
                        Text(row.seconds.elapsed).frame(width: 86, alignment: .trailing)
                        Text(amount(row.estimate)).frame(width: 118, alignment: .trailing).lineLimit(1)
                            .minimumScaleFactor(0.65)
                        if !clients {
                            Button {
                                editing = project ?? Project(row.id, client: "", rate: 0)
                            } label: {
                                Image(systemName: "pencil").foregroundStyle(Color.quiet).frame(
                                    width: 24, height: 24)
                            }.buttonStyle(HoverButton()).accessibilityLabel(l("Edit ", "Editar ") + row.id)
                        }
                    }.monospacedDigit()
                }
                Divider()
                Text(
                    l(
                        "Estimates use current hourly rates and the selected period’s app time.",
                        "A estimativa usa os valores por hora atuais e o tempo de uso dos apps no período selecionado."
                    )
                ).font(.callout).foregroundStyle(Color.quiet)
            }.padding(20).surface()
        }
        #if DEBUG
            .onAppear {
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_CLIENTS"] == "1" { clients = true }
            }
        #endif
        .sheet(item: $editing) { project in ProjectForm(model: model, original: project) }
    }
}

struct ProjectDraft: Identifiable {
    let id = UUID()
    let name: String

    init?(_ raw: String) {
        guard raw.utf8.count <= 1024, !raw.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
        }) else { return nil }
        let value = raw.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, value.count <= 120 else { return nil }
        name = value
    }
}

struct ProjectForm: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var model: Monitor
    let original: Project
    var draft: ProjectDraft? = nil
    private var allowed: Bool {
        guard let draft else { return true }
        return model.projectDraft?.id == draft.id && model.acceptsProjectDraft
    }
    @State private var name = ""
    @State private var client = ""
    @State private var rate = ""
    @State private var workspace = ""
    @State private var budget = ""
    var budgetValue: Double? {
        budget.isEmpty ? 0 : try? Double(budget, format: .number.locale(uiLocale), lenient: false)
    }
    var validBudget: Bool { budgetValue?.isFinite == true && (budgetValue ?? 0) >= 0 }
    @State private var failure = ""
    var id: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var amount: Double? { rate.isEmpty ? 0 : try? Double(rate, format: .number.locale(uiLocale), lenient: false) }
    var duplicate: Bool {
        original.id.isEmpty && model.projects.contains { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(original.id.isEmpty ? l("New project", "Novo projeto") : l("Edit project", "Editar projeto"))
                .sectionTitle()
            if draft != nil {
                Label(l("Suggested by Shortcuts", "Sugestão do Atalhos"), systemImage: "square.stack.3d.up")
                    .font(.headline).foregroundStyle(Color.lilac)
                hint(allowed
                    ? l("Review the name before saving in Professional. No timer will start.",
                        "Confira o nome antes de salvar no Profissional. O cronômetro ficará como está.")
                    : l("Permission unavailable. Cancel this draft.",
                        "Permissão indisponível. Cancele esta sugestão."))
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text(l("Name", "Nome"))
                    TextField(l("Project", "Projeto"), text: $name)
                        .accessibilityLabel(l("Project name", "Nome do projeto")).disabled(!original.id.isEmpty)
                }
                GridRow {
                    Text(l("Client", "Cliente"))
                    TextField(l("Optional", "Opcional"), text: $client).accessibilityLabel(l("Client", "Cliente"))
                }
                GridRow {
                    Text(
                        l("Hourly rate", "Valor por hora") + " · " + (Locale.current.currency?.identifier ?? "USD")
                    )
                    TextField("0", text: $rate).accessibilityLabel(l("Hourly rate", "Valor por hora"))
                }
                if model.professional {
                    GridRow {
                        Text(l("Workspace", "Espaço de trabalho"))
                        TextField(l("Default", "Padrão"), text: $workspace)
                            .accessibilityLabel(l("Workspace", "Espaço de trabalho"))
                    }
                    GridRow {
                        Text(l("Billing budget", "Orçamento"))
                        TextField(l("Optional", "Opcional"), text: $budget)
                            .accessibilityLabel(l("Billing budget", "Orçamento"))
                    }
                }
            }.textFieldStyle(.roundedBorder)
            if duplicate {
                Text(l("This project already exists.", "Este projeto já existe.")).foregroundStyle(Color.rose)
            }
            if !validBudget || amount?.isFinite != true || (amount ?? 0) < 0 {
                Text(l("Use positive values or zero.", "Use valores positivos ou zero.")).foregroundStyle(
                    Color.rose)
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            HStack {
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) {
                    guard allowed, !id.isEmpty, !duplicate, let amount, amount.isFinite, amount >= 0, validBudget, model.enabled, model.unlocked,
                        !model.changingHistory
                    else {
                        return
                    }
                    let next =
                        model.projects.filter { $0.id != id } + [
                            Project(
                                id, client: client.trimmingCharacters(in: .whitespacesAndNewlines), rate: amount,
                                workspace: workspace.isEmpty
                                    ? nil : workspace.trimmingCharacters(in: .whitespacesAndNewlines),
                                budget: budgetValue == 0 ? nil : budgetValue)
                        ]
                    do {
                        try model.store.set("projects", next)
                        model.projects = next
                        model.revision += 1
                        dismiss()
                    } catch { failure = error.localizedDescription }
                }.keyboardShortcut(draft == nil ? .defaultAction : nil).disabled(
                    !allowed || !validBudget || id.isEmpty || duplicate || amount?.isFinite != true || (amount ?? 0) < 0
                        || model.changingHistory)
            }
        }.padding(25).frame(width: 430).onAppear {
            name = draft?.name ?? original.id
            client = original.client
            workspace = original.workspace ?? ""
            budget = original.budget?.formatted(.number.locale(uiLocale).grouping(.never)) ?? ""
            rate =
                original.rate == 0
                ? ""
                : original.rate.formatted(
                    .number.locale(uiLocale).grouping(.never).precision(.fractionLength(0...8)))
        }
    }
}
