import ChronaCore
import SwiftUI

private let profitCurrency = Locale.current.currency?.identifier ?? "USD"

private struct RateEdit: Identifiable {
    let book: BusinessBook
    let member: StaffMember
    var id: UUID { member.id }
}

private struct RateForm: View {
    @ObservedObject var model: Monitor
    let edit: RateEdit
    @State private var cost = ""
    @State private var billing = ""
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss

    private func parse(_ text: String) throws -> Decimal? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let value = Invoice.paymentAmount(text, locale: uiLocale), value <= 1_000_000_000 else {
            throw BillingError.invalid
        }
        return value
    }

    private func save() {
        do {
            var member = edit.member
            member.hourlyCost = try parse(cost)
            member.billingRate = member.isLocal ? nil : try parse(billing)
            try model.updateBusiness(edit.book) { try $0.configure(member) }
            dismiss()
        } catch { self.error = workMessage(error) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(edit.member.displayName + " · " + profitCurrency).sectionTitle()
            Form {
                TextField(l("Cost per hour", "Custo por hora"), text: $cost)
                if !edit.member.isLocal {
                    TextField(l("Billable rate", "Tarifa faturável"), text: $billing)
                }
            }
            hint(
                l(
                    "Include non-billable work in your cost estimate. Enter up to two decimals without grouping. Blank means unknown. Zero means no cost or revenue.",
                    "Inclua o trabalho não faturável na estimativa de custo. Use até duas casas decimais, sem separar milhares. Vazio indica valor desconhecido. Zero indica ausência de custo ou receita."
                ))
            hint(
                edit.member.isLocal
                    ? l(
                        "Project rates set local revenue. Current costs apply to every period and are included in full Professional backups.",
                        "As tarifas dos projetos definem a receita local. Custos atuais valem para todos os períodos e entram no backup completo do Profissional."
                    )
                    : l(
                        "These rates estimate approved totals across all projects. They apply to all periods and are included in full Professional backups.",
                        "As tarifas estimam os totais aprovados de todos os projetos. Valem para todos os períodos e entram no backup completo do Profissional."
                    ))
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Save", "Salvar")) { save() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 450).background(Color.page)
            .onAppear {
                let style = Decimal.FormatStyle().locale(uiLocale).grouping(.never)
                cost = edit.member.hourlyCost?.formatted(style) ?? ""
                billing = edit.member.billingRate?.formatted(style) ?? ""
            }
    }
}

extension ProfitReport.Group {
    fileprivate var title: String {
        switch self {
        case .client: l("Client", "Cliente")
        case .project: l("Project", "Projeto")
        case .task: l("Task title", "Título da tarefa")
        case .tag: l("First tag", "Primeira tag")
        case .team: l("Team", "Equipe")
        case .person: l("Person", "Pessoa")
        }
    }
}

struct ProfitView: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let sheet: Timesheet
    let revision: UUID
    let projects: [Project]
    @State private var feeEdit: FeeEdit?
    @State private var even = false
    @State private var group = ProfitReport.Group.client
    @State private var edit: RateEdit?
    @State private var report: ProfitReport?
    @State private var limit = 10

    private struct Key: Equatable {
        let group: ProfitReport.Group
        let revision: UUID
        let even: Bool
    }

    private func name(_ row: ProfitReport.Row) -> String {
        switch row.id {
        case .unattributed: return l("Unallocated fee", "Receita sem atribuição")
        case .expenses: return l("Project expenses", "Despesas dos projetos")
        case .member(StaffMember.local): return l("This Mac", "Este Mac")
        default: return row.label.isEmpty ? l("Unassigned", "Sem atribuição") : row.label
        }
    }

    private func amount(_ value: Decimal?) -> String {
        value?.formatted(.currency(code: profitCurrency).locale(uiLocale)) ?? "—"
    }

    private func detail(_ row: ProfitReport.Row, total: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(total ? l("Total", "Total") : name(row)).lineLimit(1).help(name(row))
                Spacer()
                Text(amount(row.profit)).foregroundStyle((row.profit ?? 0) < 0 ? Color.rose : Color.ink)
                Text(row.margin?.formatted(.percent.precision(.fractionLength(1)).locale(uiLocale)) ?? "—")
                    .foregroundStyle(Color.quiet)
            }.font(.system(size: total ? 16 : 14, weight: .semibold))
            Text(
                [
                    row.seconds.elapsed,
                    l("Revenue ", "Receita ") + amount(row.revenue),
                    l("Labor ", "Trabalho ") + amount(row.labor),
                    l("Expenses ", "Despesas ") + amount(row.expenses),
                ].joined(separator: "   ·   ")
            )
            .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }.monospacedDigit().accessibilityElement(children: .combine)
    }

    private var filters: some View {
        HStack {
            Picker(l("Group by", "Agrupar por"), selection: $group) {
                ForEach(ProfitReport.Group.allCases, id: \.self) { item in Text(item.title).tag(item) }
            }.fixedSize()
            Spacer()
            Menu {
                ForEach(projects) { project in
                    Button {
                        feeEdit = FeeEdit(book: book, project: project)
                    } label: {
                        if let saved = book.fixedFees?.first(where: { $0.project == project.id }) {
                            Text(
                                project.id + " · "
                                    + saved.amount.formatted(.currency(code: saved.currency).locale(uiLocale)))
                        } else {
                            Text(project.id)
                        }
                    }
                }
            } label: {
                Text(l("Fixed fee", "Preço fechado"))
            }.fixedSize().disabled(projects.isEmpty)
            Menu {
                ForEach(book.roster) { member in
                    Button(member.displayName) { edit = RateEdit(book: book, member: member) }
                }
            } label: {
                Label(l("Hourly rates", "Tarifas por hora"), systemImage: "slider.horizontal.3")
            }.fixedSize()
        }
    }

    @ViewBuilder private func feeInfo(_ report: ProfitReport) -> some View {
        if report.feeCount > 0 {
            if group == .tag || group == .task || group == .team {
                Picker(l("Split fixed fees", "Dividir preço fechado"), selection: $even) {
                    Text(l("By time", "Por tempo")).tag(false)
                    Text(l("Evenly", "Igualmente")).tag(true)
                }.fixedSize()
            }
            hint(
                l(
                    "Fixed fees are spread over contract days. Hourly totals and invoices stay unchanged.",
                    "Preços fechados são distribuídos pelos dias do contrato. Os totais por hora e as faturas continuam iguais."
                ))
            if report.raisedFee {
                hint(l("Higher invoiced totals are included.", "Totais faturados acima do preço foram incluídos."))
            }
            if report.currencyMismatch {
                Text(
                    l(
                        "A fee uses a different currency. Review it before estimating profit.",
                        "Um preço está em outra moeda. Revise-o antes de estimar o lucro.")
                ).foregroundStyle(Color.rose)
            }
        }
    }

    private var note: String {
        switch group {
        case .person:
            return sheet.fullScope
                ? l(
                    "Includes imported approved daily totals by date. Other people use their own rates. Expenses belong to this Mac.",
                    "Inclui totais diários aprovados por data. As outras pessoas usam tarifas próprias. Despesas são deste Mac."
                )
                : l(
                    "Clear all filters to include approved daily totals from other people.",
                    "Limpe os filtros para incluir os totais diários aprovados de outras pessoas.")
        case .tag:
            return l(
                "Only the first tag counts. Project expenses appear separately.",
                "Só a primeira tag entra na conta. Despesas dos projetos aparecem à parte.")
        case .task, .team:
            return l(
                "Matching labels are combined. Project expenses appear separately.",
                "Nomes iguais são agrupados. Despesas dos projetos aparecem à parte.")
        default:
            return l(
                "Estimated profit uses current rates and all logged labor, including non-billable hours.",
                "O lucro estimado usa tarifas atuais e inclui o custo de todas as horas, inclusive as não faturáveis."
            )
        }
    }

    var body: some View {
        panel(l("Profit and margin", "Lucro e margem")) {
            filters
            hint(note)
            if let report {
                feeInfo(report)
                if report.rows.isEmpty {
                    hint(l("No time or expenses in this period.", "Sem horas ou despesas neste período."))
                } else {
                    if report.total.profit == nil && !report.currencyMismatch {
                        hint(
                            l(
                                "Missing rates. Set costs above and billable rates in Projects. A dash indicates an unavailable estimate.",
                                "Faltam tarifas. Defina os custos acima e os valores faturáveis em Projetos. Um traço indica uma estimativa indisponível."
                            ))
                    }
                    detail(report.total, total: true)
                    Divider()
                    ForEach(report.rows.prefix(limit)) { row in detail(row) }
                    if limit < report.rows.count {
                        Button(l("Show more", "Ver mais")) { limit += 20 }
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }.task(id: Key(group: group, revision: revision, even: even)) {
            report = nil
            limit = 10
            let roster = book.roster
            let choice = group
            let split = even
            let code = profitCurrency
            let snapshot = sheet
            let result = await Task.detached(priority: .userInitiated) {
                ProfitReport(sheet: snapshot, roster: roster, group: choice, currency: code, even: split)
            }.value
            if !Task.isCancelled { report = result }
        }
        .sheet(item: $feeEdit) { FixedFeeForm(model: model, edit: $0, currency: profitCurrency) }
        .sheet(item: $edit) { row in RateForm(model: model, edit: row) }
        #if DEBUG
            .onAppear {
                if model.preview, let code = ProcessInfo.processInfo.environment["CHRONA_PROFIT"] {
                    group = ProfitReport.Group(rawValue: code) ?? .client
                    if code == "fee", let project = projects.first(where: { $0.id == "Atlas" }) {
                        feeEdit = FeeEdit(book: book, project: project)
                    }
                    if code == "rate" { edit = RateEdit(book: book, member: book.roster[0]) }
                }
            }
        #endif
    }
}
