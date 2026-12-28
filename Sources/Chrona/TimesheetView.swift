import ChronaCore
import SwiftUI

private var currencyCode: String { Locale.current.currency?.identifier ?? "USD" }
private func money(_ value: Decimal, _ code: String = currencyCode) -> String {
    value.formatted(.currency(code: code).locale(uiLocale))
}

struct TimesheetView: View {
    @ObservedObject var model: Monitor
    let range: DateInterval?
    let dateTitle: String
    @Environment(\.colorScheme) private var scheme
    @State private var workspace: String?
    @State private var client: String?
    @State private var project: String?
    @State private var section = 0
    @State private var tag: String?
    @State private var team: String?
    private var filterHours: Bool { section == 0 || section == 3 }
    @State private var book = BusinessBook()
    @State private var snapshot: Timesheet?
    @State private var reportRevision = UUID()
    @State private var loaded: Selection?
    @State private var detail: TimesheetDetail?
    @State private var adding = false
    @State private var importing = false
    @State private var receipt: WorkCSV.Receipt?
    @State private var quickEntry: WorkEntry?
    @State private var invoice: Invoice?
    @State private var payment: Invoice?
    @State private var limit = 31
    private struct Selection: Hashable {
        let range: DateInterval?
        let workspace, client, project, running, team, tag: String?

    }
    private struct RefreshKey: Equatable {
        let selection: Selection
        let revision: Int
        let drafting: Bool
        let projects: [Project]
    }
    private var refreshKey: RefreshKey {
        RefreshKey(selection: selection, revision: model.revision, drafting: section == 4, projects: model.projects)
    }
    private var selection: Selection {
        Selection(
            range: range, workspace: workspace, client: client, project: project, running: model.workTimer?.id,
            team: filterHours ? team : nil, tag: filterHours ? tag : nil)
    }
    private var projects: [Project] {
        model.projects.filter {
            (workspace == nil || ($0.workspace ?? "") == workspace) && (client == nil || $0.client == client)
        }
    }
    private var clients: [String] {
        Set(model.projects.filter { workspace == nil || ($0.workspace ?? "") == workspace }.map(\.client)).sorted()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                workspacePicker(model, selection: $workspace).onChange(of: workspace) {
                    client = model.preview && ProcessInfo.processInfo.environment["CHRONA_REPORTS"] != nil ? "Orbit Studio" : nil
                    project = nil
                }
                Picker(l("Client", "Cliente"), selection: $client) {
                    Text(l("All clients", "Todos os clientes")).tag(String?.none)
                    ForEach(clients, id: \.self) { name in
                        Text(name.isEmpty ? l("No client", "Sem cliente") : name).tag(Optional(name))
                    }
                }.accessibilityLabel(l("Client", "Cliente")).onChange(of: client) { project = nil }
                Picker(l("Project", "Projeto"), selection: $project) {
                    Text(l("All projects", "Todos os projetos")).tag(String?.none)
                    ForEach(projects) { Text($0.id).tag(Optional($0.id)) }
                }.accessibilityLabel(l("Project", "Projeto"))
            }.id(scheme).id(snapshot != nil)
            HStack {
                Picker(l("View", "Visualização"), selection: $section) {
                    Text(l("Hours", "Horas")).tag(0)
                    Text(l("Drafts", "Rascunhos")).tag(4)
                    Text(l("Financials", "Financeiro")).tag(1)
                    Text(l("Invoices", "Faturas")).tag(2)
                    Text(l("Export", "Exportar")).tag(3)
                }.pickerStyle(.segmented).labelsHidden().accessibilityLabel(
                    l("Timesheet section", "Seção da folha de horas"))
                Button { importing = true } label: {
                    Label(l("Import time", "Importar horas"), systemImage: "square.and.arrow.down")
                }.labelStyle(.iconOnly).help(l("Import time from CSV", "Importar horas de CSV"))
                Button {
                    let now = min(model.workTimer?.start ?? .now, .now)
                    let end = min(now, range?.end ?? now)
                    quickEntry = WorkEntry(
                        title: "", project: project ?? (projects.count == 1 ? projects[0].id : ""),
                        start: max(range?.start ?? .distantPast, end.addingTimeInterval(-1800)), end: end,
                        tags: filterHours ? tag : nil, team: filterHours ? team : nil)
                } label: {
                    Label(l("Add time", "Adicionar tempo"), systemImage: "plus")
                }
                .disabled((range?.start ?? .distantPast) >= (model.workTimer?.start ?? .now))
            }
            if let receipt {
                WorkCSVNotice(model: model, receipt: receipt) { self.receipt = nil }
            }
            if section == 4 {
                WorkSuggestionsView(
                    model: model, range: range, workspace: workspace, client: client, project: project
                )
                .id(selection)
            } else if let sheet = snapshot, loaded == selection {
                if filterHours && (!sheet.teams.isEmpty || !sheet.tags.isEmpty || team != nil || tag != nil) {
                    labelFilters(sheet)
                }
                switch section {
                case 1: financials(sheet)
                case 2: billing(sheet)
                case 3:
                    PeriodicReportView(model: model, workspace: workspace, client: client, project: project,
                                       filtered: team != nil || tag != nil)
                    WorkExport(model: model, sheet: sheet, period: dateTitle, workspace: workspace)
                default: hours(sheet)
                }
            } else {
                ProgressView()
            }
        }
        .task(id: refreshKey) { [key = refreshKey] in
            if !key.drafting { await refresh(key) }
        }
        #if DEBUG
            .onAppear {
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_WORK_UNDO"] != nil {
                    Task { @MainActor in
                        let text = "Task,Start Date,Start Time,Duration\nCalendar,2021-09-01,09:00,00:30:00\nReview,2021-09-01,10:00,01:45:00"
                        guard let file = try? WorkCSV(Data(text.utf8)),
                            let batch = try? await model.store.reviewCSV(file, options: WorkCSV.Options()) else { return }
                        receipt = try? await model.store.importCSV([2, 3], from: batch)
                    }
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_WORK_CSV"] != nil {
                    importing = true
                }
                if model.preview, let raw = ProcessInfo.processInfo.environment["CHRONA_SHEET"], let tab = Int(raw)
                {
                    section = tab
                    if tab == 2 || tab == 3 { workspace = "Studio" }
                }
            }
        #endif
        .onChange(of: refreshKey) { detail = nil }
        .onChange(of: model.unlocked) { detail = nil; receipt = nil }
        .onChange(of: model.changingHistory) { detail = nil; receipt = nil }
        .onDisappear { receipt = nil }
        .sheet(isPresented: $importing) {
            WorkCSVView(model: model) { receipt = $0 }
        }
        .sheet(item: $detail) { item in
            TimesheetEntriesView(detail: item)
        }
        .sheet(item: $quickEntry) { row in
            WorkForm(model: model, original: nil, plans: book.plans, row: row)
        }
        .sheet(isPresented: $adding) {
            ExpenseForm(
                model: model, book: book, projects: projects.filter { project == nil || $0.id == project },
                date: min(Date(), range?.end.addingTimeInterval(-1) ?? Date()))
        }
        .sheet(item: $payment) { item in
            CollectPayment(model: model, invoice: item, book: book)
        }
        .sheet(item: $invoice) { draft in
            VStack(alignment: .leading, spacing: 16) {
                Text(l("Create local invoice", "Criar fatura local")).sectionTitle()
                Text(draft.client + " · " + money(draft.total, draft.currency)).font(.title2)
                List(draft.lines, id: \.project) { item in
                    LabeledContent(
                        item.project + " · " + item.seconds.preciseElapsed,
                        value: money(item.amount, draft.currency))
                }
                hint(
                    l(
                        "Billed entries are locked until you void the invoice. Nothing will be sent.",
                        "Os lançamentos ficam bloqueados até cancelar a fatura. Nada será enviado."))
                HStack {
                    Button(l("Cancel", "Cancelar")) { invoice = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(l("Create", "Criar")) {
                        invoice = nil
                        save { try $0.issue(draft) }
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(22).frame(width: 440, height: 360)
        }
    }
    private func labelFilters(_ sheet: Timesheet) -> some View {
        HStack {
            Picker(l("Team", "Equipe"), selection: $team) {
                Text(l("All teams", "Todas as equipes")).tag(String?.none)
                ForEach(sheet.teams, id: \.self) { item in Text(item).tag(Optional(item)) }
                if let team, !sheet.teams.contains(team) { Text(team).tag(Optional(team)) }
            }
            Picker(l("Tag", "Etiqueta"), selection: $tag) {
                Text(l("All tags", "Todas as etiquetas")).tag(String?.none)
                ForEach(sheet.tags, id: \.self) { item in Text(item).tag(Optional(item)) }
                if let tag, !sheet.tags.contains(tag) { Text(tag).tag(Optional(tag)) }
            }
            if team != nil || tag != nil {
                Button(l("Reset", "Redefinir")) {
                    team = nil
                    tag = nil
                }
            }
        }
    }
    private func refresh(_ request: RefreshKey) async {
        let db = model.store
        let key = request.selection
        let job = Task.detached(priority: .userInitiated) {
            try await db.timesheetSnapshot(
                projects: request.projects, range: key.range, running: key.running,
                workspace: key.workspace, client: key.client, project: key.project, team: key.team, tag: key.tag)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: { job.cancel() }
            guard !Task.isCancelled, request == refreshKey, model.unlocked, !model.changingHistory else { return }
            (book, snapshot) = result
            reportRevision = UUID()
            loaded = key
            limit = 31
            #if DEBUG
                if model.preview, let mode = ProcessInfo.processInfo.environment["CHRONA_ENTRIES"] {
                    if mode == "day", let day = result.1.days.max(by: { $0.seconds < $1.seconds }) {
                        detail = TimesheetDetail(sheet: result.1, source: .day(day), period: dateTitle)
                    } else if mode == "project", let item = result.1.balances.max(by: { $0.seconds < $1.seconds }) {
                        detail = TimesheetDetail(sheet: result.1, source: .project(item.id), period: dateTitle)
                    }
                }
            #endif
        } catch {
            guard !Task.isCancelled, request == refreshKey, model.unlocked, !model.changingHistory else { return }
            model.errorMessage = workMessage(error)
        }
    }
    @ViewBuilder private func hours(_ sheet: Timesheet) -> some View {
        HStack {
            stat(l("Logged", "Registrado"), sheet.seconds.elapsed, "clock")
            stat(l("Billable", "Faturável"), sheet.billable.elapsed, "banknote")
            stat(
                l("Non-billable", "Não faturável"), max(0, sheet.seconds - sheet.billable).elapsed,
                "clock.badge.xmark")
        }
        AutomationReviewView(sheet: sheet, revision: reportRevision)
        panel(l("Daily hours", "Horas por dia")) {
            hint(
                l(
                    "Select a day or project to see saved entries. The bar shows the billable share.",
                    "Escolha um dia ou projeto para ver os lançamentos salvos. A barra mostra a parte faturável."))
            if sheet.days.isEmpty {
                ContentUnavailableView(l("No logged time", "Nenhum tempo registrado"), systemImage: "clock")
            }
            ForEach(sheet.days.prefix(limit)) { day in
                Button {
                    detail = TimesheetDetail(sheet: sheet, source: .day(day), period: dateTitle)
                } label: {
                    HStack {
                        Text(day.id.formatted(.dateTime.locale(uiLocale).weekday().month().day().year())).frame(
                            width: 172, alignment: .leading)
                        Track(ratio: day.billable / max(day.seconds, 0.001), color: Color.sea).accessibilityHidden(
                            true)
                        Text(day.billable.elapsed).foregroundStyle(Color.sea).frame(width: 106, alignment: .trailing)
                            .accessibilityLabel(l("Billable ", "Faturável ") + day.billable.elapsed)
                        Text(day.seconds.elapsed).frame(width: 106, alignment: .trailing).accessibilityLabel(
                            "Total " + day.seconds.elapsed)
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }.contentShape(Rectangle()).monospacedDigit().accessibilityElement(children: .combine)
                }.buttonStyle(.plain).accessibilityHint(l("Show entries", "Ver lançamentos"))
            }
            if sheet.days.count > limit { Button(l("Show more", "Mostrar mais")) { limit += 31 } }
        }
        panel(l("By project", "Por projeto")) {
            ForEach(sheet.balances) { item in
                Button {
                    detail = TimesheetDetail(sheet: sheet, source: .project(item.id), period: dateTitle)
                } label: {
                    HStack {
                        Text(item.id.isEmpty ? l("No project", "Sem projeto") : item.id)
                        Spacer()
                        Text(item.seconds.elapsed).monospacedDigit()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }.contentShape(Rectangle()).accessibilityElement(children: .combine)
                }.buttonStyle(.plain).disabled(item.seconds == 0)
                    .accessibilityHint(l("Show entries", "Ver lançamentos"))
            }
        }
    }
    @ViewBuilder private func financials(_ sheet: Timesheet) -> some View {
        HStack {
            stat(l("Billable value", "Valor faturável"), money(sheet.value), "banknote")
            stat(l("Expenses", "Despesas"), money(sheet.cost), "creditcard")
            stat(l("After expenses", "Após despesas"), money(sheet.value - sheet.cost), "chart.line.uptrend.xyaxis")
        }
        ProfitView(model: model, book: book, sheet: sheet, revision: reportRevision,
                   projects: projects.filter { project == nil || $0.id == project })
        BudgetOutlookView(model: model, projects: projects.filter { project == nil || $0.id == project }, warningsOnly: false)
        panel(l("Project budgets · selected period", "Orçamentos · período selecionado")) {
            hint(
                l(
                    "Selected period at current rates, less expenses. Set a billing budget in Projects. Use All time for lifetime totals.",
                    "Período selecionado com valores atuais, descontando despesas. Defina o orçamento em Projetos. Escolha Tudo para ver o acumulado."
                ))
            ForEach(sheet.balances) { item in
                VStack(alignment: .leading, spacing: 7) {
                    LabeledContent(item.id.isEmpty ? l("No project", "Sem projeto") : item.id, value: item.client)
                        .font(.headline)
                    Text(
                        item.billable.elapsed + "  ·  " + money(item.value) + " − " + money(item.cost) + " = "
                            + money(item.margin)
                    ).monospacedDigit()
                    if let budget = item.budget, budget > 0 {
                        let ratio = NSDecimalNumber(decimal: item.value).doubleValue / budget
                        ProgressView(value: min(1, ratio)).tint(ratio > 1 ? Color.rose : Color.sea)
                            .accessibilityHidden(true)
                        Text(
                            ratio.formatted(.percent.precision(.fractionLength(1)).locale(uiLocale))
                                + l(" of ", " de ") + money(Decimal(budget)))
                    }
                }.accessibilityElement(children: .combine)
            }
        }
        panel(l("Expenses", "Despesas")) {
            Button(l("Add expense", "Adicionar despesa")) { adding = true }.disabled(projects.isEmpty)
            ForEach(sheet.expenses) { item in
                HStack {
                    Text(item.date, style: .date)
                    Text(item.project + " · " + item.title)
                    Spacer()
                    Text(money(item.amount))
                    RemoveRecord(title: item.title) { save { $0.expenses.removeAll { $0.id == item.id } } }
                }
            }
        }
    }
    @ViewBuilder private func billing(_ sheet: Timesheet) -> some View {
        panel(l("New invoice", "Nova fatura")) {
            hint(
                l(
                    "Choose one client and workspace. Only complete, unbilled tasks at positive rates can be invoiced.",
                    "Selecione um cliente e um espaço. Só entram tarefas faturáveis inteiras, sem fatura e com valor por hora positivo."
                ))
            if sheet.partial {
                Text(
                    l(
                        "Expand the period to include tasks crossing its boundaries.",
                        "Amplie o período para incluir as tarefas que cruzam suas datas."))
            }
            let draft = try? Invoice(entries: sheet.pending, projects: model.projects, currency: currencyCode)
            Button(l("Review invoice", "Revisar fatura") + " · " + money(draft?.total ?? 0)) { invoice = draft }
                .disabled(draft == nil || sheet.partial || client == nil || workspace == nil)
        }
        if !sheet.pending.isEmpty { unbilled(sheet) }
        let items = book.invoices.reversed().filter { item in
            (client == nil || item.client == client) && (workspace == nil || item.workspace == workspace)
                && (project == nil || item.lines.contains { $0.project == project })
        }
        if items.contains(where: { !$0.paid }) {
            PaymentMatchView(model: model, book: book, scope: Set(items.map(\.id))).id(selection)
        }
        if !items.isEmpty && project == nil {
            panel(l("Client statements · all dates", "Extratos por cliente · todas as datas")) {
                ForEach(ClientStatement.groups(items)) { row in StatementView(model: model, statement: row) }
            }
        }
        panel(l("Saved invoices · all dates", "Faturas salvas · todas as datas")) {
            if items.isEmpty { hint(l("No invoices for this selection.", "Nenhuma fatura para esta seleção.")) }
            ForEach(items) { item in
                InvoiceDetails(
                    item: item, pay: { payment = item }, pdf: { export(item) },
                    remove: { id in
                        save { try $0.removePayment(id, from: item.id) }
                    }, void: { save { $0.voidInvoice(item.id) } })
            }
        }
    }
    private func unbilled(_ sheet: Timesheet) -> some View {
        let groups = Dictionary(grouping: sheet.pending, by: \.project)
        return panel(l("Unbilled work", "Trabalho a faturar")) {
            hint(
                l(
                    "Complete entries in this period. Preview a project to review its client and amount.",
                    "Lançamentos inteiros do período. Confira o cliente e o valor na prévia de cada projeto."))
            ForEach(groups.keys.sorted(), id: \.self) { key in
                let rows = groups[key] ?? []
                let draft = try? Invoice(entries: rows, projects: model.projects, currency: currencyCode)
                HStack {
                    VStack(alignment: .leading) {
                        Text(key.isEmpty ? l("No project", "Sem projeto") : key).font(.headline)
                        Text(draft?.client ?? l("Check client and rate", "Confira o cliente e a tarifa"))
                            .foregroundStyle(Color.quiet)
                    }
                    Spacer()
                    Text(rows.reduce(0.0) { $0 + $1.seconds }.preciseElapsed)
                    Button(l("Review", "Revisar") + " · " + money(draft?.total ?? 0)) { invoice = draft }.disabled(
                        draft == nil)
                }
            }
        }
    }
    private func save(_ change: (inout BusinessBook) throws -> Void) {
        do { try model.updateBusiness(book, change) } catch { model.errorMessage = workMessage(error) }
    }
    private func export(_ item: Invoice) {
        let id = String(item.id.uuidString.prefix(8))
        do {
            try saveDocument("Chrona-" + id + ".pdf", type: .pdf) {
                var lines = item.lines.map { line in
                    line.project + " · " + line.seconds.preciseElapsed + " · " + money(line.rate, item.currency)
                        + "/h · " + money(line.amount, item.currency)
                }
                lines.append(
                    "Total  " + money(item.total, item.currency) + (item.paid ? l(" · Paid", " · Paga") : ""))
                if item.received > 0 {
                    lines.append(l("Received", "Recebido") + "  " + money(item.received, item.currency))
                    lines.append(l("Outstanding", "Em aberto") + "  " + money(item.outstanding, item.currency))
                }
                return try workPDF(
                    l("Invoice ", "Fatura ") + id, subtitle: displayDate(item.date) + "  ·  " + item.client,
                    lines: lines)
            }
        } catch { model.errorMessage = error.localizedDescription }
    }
}

private struct RemoveRecord: View {
    let title: String
    let remove: () -> Void
    @State private var confirming = false
    var body: some View {
        Button(role: .destructive) {
            confirming = true
        } label: {
            Image(systemName: "trash")
        }
        .accessibilityLabel(l("Remove ", "Remover ") + title)
        .confirmationDialog(title, isPresented: $confirming) {
            Button(l("Remove", "Remover"), role: .destructive, action: remove)
        }
    }
}

private struct ExpenseForm: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let projects: [Project]
    @State var date: Date
    @State private var title = ""
    @State private var project = ""
    @State private var amount = ""
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(l("Add expense", "Adicionar despesa")).sectionTitle()
            TextField(l("Description", "Descrição"), text: $title)
            Picker(l("Project", "Projeto"), selection: $project) {
                ForEach(projects) { Text($0.id).tag($0.id) }
            }
            DatePicker(l("Date", "Data"), selection: $date, displayedComponents: .date)
            TextField(l("Amount", "Valor") + " · " + currencyCode, text: $amount)
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Save", "Salvar")) {
                    do {
                        let number = try Decimal(amount, format: .number.locale(uiLocale), lenient: false)
                        try model.updateBusiness(book) {
                            $0.expenses.append(Expense(title, project: project, date: date, amount: number))
                        }
                        dismiss()
                    } catch { self.error = workMessage(error) }
                }.keyboardShortcut(.defaultAction)
            }
        }.textFieldStyle(.roundedBorder).padding(22).frame(width: 400)
            .onAppear { project = projects.first?.id ?? "" }
    }
}

private struct CollectPayment: View {
    @ObservedObject var model: Monitor
    let invoice: Invoice
    let book: BusinessBook
    @State private var amount = ""
    @State private var date = Date()
    @State private var failure = ""
    @Environment(\.dismiss) private var dismiss
    private var value: Decimal? { Invoice.paymentAmount(amount, locale: uiLocale) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(l("Record payment", "Registrar pagamento")).sectionTitle()
            Text(invoice.client + " · " + String(invoice.id.uuidString.prefix(8))).font(.headline)
            LabeledContent(l("Outstanding", "Em aberto"), value: money(invoice.outstanding, invoice.currency))
            DatePicker(
                l("Received on", "Recebido em"), selection: $date, in: ...Date(), displayedComponents: .date)
            HStack {
                TextField(invoice.currency, text: $amount)
                Button(l("Full balance", "Saldo total")) {
                    amount = invoice.outstanding.formatted(.number.grouping(.never).locale(uiLocale))
                }
            }
            if let value, value > 0 && value <= invoice.outstanding {
                LabeledContent(
                    l("New balance", "Novo saldo"), value: money(invoice.outstanding - value, invoice.currency))
            } else {
                hint(
                    l(
                        "Use an amount up to the balance without grouping separators.",
                        "Digite um valor até o saldo, sem separadores de milhar."))
            }
            hint(
                l(
                    "Local record only. This does not charge the client.",
                    "Registro local. Nenhuma cobrança será enviada."))
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Save", "Salvar")) {
                    guard let value else { return }
                    do {
                        try model.updateBusiness(book) {
                            try $0.recordPayment(invoice.id, amount: value, date: date)
                        }
                        dismiss()
                    } catch { failure = workMessage(error) }
                }.disabled((value ?? 0) <= 0 || (value ?? 0) > invoice.outstanding).keyboardShortcut(
                    .defaultAction)
            }
        }.padding(24).frame(width: 450)
    }
}

private struct InvoiceDetails: View {
    let item: Invoice
    let pay: () -> Void
    let pdf: () -> Void
    let remove: (UUID) -> Void
    let void: () -> Void
    private var code: String { String(item.id.uuidString.prefix(8)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Text(item.client + " · " + money(item.total, item.currency)).font(.headline)
                    Text(code + " · " + displayDate(item.date)).foregroundStyle(Color.quiet)
                }
                Spacer()
                if item.paid {
                    Label(l("Paid", "Paga"), systemImage: "checkmark.circle").foregroundStyle(Color.sea)
                } else {
                    Button(l("Payment", "Pagamento"), action: pay)
                }
                Button("PDF", action: pdf).accessibilityLabel(l("Export invoice ", "Exportar fatura ") + code)
                RemoveRecord(
                    title: l("Void invoice and remove its payments ", "Cancelar fatura e apagar seus pagamentos ")
                        + code, remove: void)
            }
            HStack {
                Text(l("Received", "Recebido") + " · " + money(item.received, item.currency))
                Spacer()
                Text(l("Outstanding", "Em aberto") + " · " + money(item.outstanding, item.currency)).bold()
            }.monospacedDigit()
            if let payments = item.payments {
                DisclosureGroup(l("Payments", "Pagamentos") + " · \(payments.count)") {
                    ForEach(payments) { row in
                        HStack {
                            Text(studioDate(row.date))
                            if row.imported { Text("Stripe").foregroundStyle(Color.quiet) }
                            Spacer()
                            Text(money(row.amount, item.currency))
                            RemoveRecord(
                                title: l("Remove payment ", "Excluir pagamento ")
                                    + money(row.amount, item.currency)
                            ) { remove(row.id) }
                        }.padding(.vertical, 3)
                    }
                }
            }
            Divider()
        }
    }
}

private struct StatementView: View {
    @ObservedObject var model: Monitor
    @State private var portal = false
    @State private var accounting = false
    let statement: ClientStatement
    @State private var failure = ""
    private var currency: String { statement.id.currency }
    private var title: String { l("Client statement", "Extrato do cliente") }
    private var name: String {
        [statement.id.client, statement.id.workspace, currency].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private func amount(_ value: Decimal) -> String { money(value, currency) }
    private var totals: [String] {
        [
            l("Billed", "Faturado") + "  " + amount(statement.billed),
            l("Received", "Recebido") + "  " + amount(statement.received),
            l("Outstanding", "Em aberto") + "  " + amount(statement.outstanding),
        ]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name).fontWeight(.medium)
                Spacer()
                Button(l("Accounting…", "Contabilidade…")) { accounting = true }
                    .sheet(isPresented: $accounting) { AccountingView(model: model, statement: statement) }
                Button(l("Dashboard…", "Painel…")) { portal = true }
                    .sheet(isPresented: $portal) { ClientPortalView(model: model, statement: statement) }
                    #if DEBUG
                    .onAppear {
                        let env = ProcessInfo.processInfo.environment
                        if model.preview && env["CHRONA_ACCOUNT"] != nil { accounting = true }
                        if model.preview && (env["CHRONA_TEMP"] != nil || (env["CHRONA_LINKS"] != nil && env["CHRONA_SNAPSHOT"] == nil)) {
                            portal = true
                        }
                    }
                    #endif
                Button(l("Statement PDF", "Extrato PDF")) { export() }
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    ForEach(totals, id: \.self) { text in
                        Text(text)
                        Spacer()
                    }
                }
                VStack(alignment: .leading) { ForEach(totals, id: \.self) { Text($0) } }
            }.font(.callout).monospacedDigit()
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
        }
    }
    private func export() {
        do {
            try saveDocument("Chrona-Statement.pdf", type: .pdf) {
                var lines = [String]()
                for item in statement.invoices {
                    let id = String(item.id.uuidString.prefix(8))
                    lines.append(id + " · " + studioDate(item.date) + " · " + amount(item.total))
                    for payment in item.payments ?? [] {
                        lines.append(
                            "   " + l("Received", "Recebido") + " · " + studioDate(payment.date) + " · "
                                + amount(payment.amount))
                    }
                    if item.paid && item.payments == nil {
                        lines.append("   " + l("Paid", "Paga") + " · " + amount(item.total))
                    }
                    lines.append("   " + l("Outstanding", "Em aberto") + " · " + amount(item.outstanding))
                }
                return try workPDF(title, subtitle: name, lines: lines + totals)
            }
        } catch { failure = error.localizedDescription }
    }
}
