import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

struct AccountingView: View {
    @ObservedObject var model: Monitor
    let statement: ClientStatement
    @Environment(\.dismiss) private var dismiss
    @State private var format = AccountingBatch.Format.quickBooks
    @State private var monthFirst = true
    @State private var template: Data?
    @State private var terms = 30
    @State private var selection = Set<UUID>()
    @State private var error = ""
    @State private var comparing = false
    @State private var draft: Invoice?
    private var selected: [Invoice] { statement.invoices.filter { selection.contains($0.id) } }

    private func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url, model.enabled, model.unlocked else { return }
        template = nil
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: 8192) ?? Data()
            let header = Data(data.prefix { $0 != 13 && $0 != 10 })
            _ = try AccountingBatch.columns(header)
            template = header
            error = ""
        } catch {
            self.error = l(
                "Choose a customer invoice CSV template from Xero.",
                "Escolha o modelo CSV de faturas de clientes do Xero.")
        }
    }
    private func make() throws -> AccountingBatch {
        try AccountingBatch(
            statement: statement, selection: selection, format: format, template: template, dueDays: terms,
            monthFirst: monthFirst)
    }
    private func save() {
        do {
            let batch = try make()
            try saveDocument("Chrona-Invoices.csv", type: .commaSeparatedText) {
                guard model.professional, model.enabled, model.unlocked, !model.changingHistory else {
                    throw BillingError.stale
                }
                let groups = ClientStatement.groups(try model.store.business().invoices)
                guard groups.first(where: { $0.id == statement.id })?.invoices == statement.invoices else {
                    throw BillingError.stale
                }
                return Data(batch.csv.utf8)
            }
        } catch AccountingBatch.Failure.unsafeName {
            error = l(
                "Check the client name and currency. Leading spreadsheet operators are blocked.",
                "Confira o nome do cliente e a moeda. Operadores de planilha no início são bloqueados.")
        } catch { self.error = workMessage(error) }
    }
    private func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: statement.id.currency).locale(uiLocale))
    }
    @ViewBuilder private var options: some View {
        HStack {
            Picker(l("Format", "Formato"), selection: $format) {
                ForEach(AccountingBatch.Format.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
            Spacer()
            Picker(l("Dates", "Datas"), selection: $monthFirst) {
                Text("MM/DD/YYYY").tag(true)
                Text("DD/MM/YYYY").tag(false)
            }.frame(width: 190)
        }
        HStack {
            Stepper(l("Due in days", "Prazo em dias") + " · \(terms)", value: $terms, in: 0...365)
            Spacer()
            if format == .xero {
                if template != nil { Image(systemName: "checkmark.circle").foregroundStyle(Color.sea) }
                Button(l("Load Xero template…", "Carregar modelo Xero…")) { load() }
            }
        }
        if format == .xero {
            hint(
                l(
                    "Only the header is used. Complete account and tax fields in Xero.",
                    "Só o cabeçalho será usado. Complete os campos de conta e impostos no Xero."))
        } else {
            hint(
                l(
                    "For QuickBooks Online US without sales tax. Check the customer's currency in QuickBooks.",
                    "Para QuickBooks Online dos EUA sem imposto sobre vendas. Confira a moeda do cliente no QuickBooks."
                ))
        }
    }
    private func line(_ invoice: Invoice) -> some View {
        let checked = Binding<Bool>(
            get: { selection.contains(invoice.id) },
            set: { on in
                if on { selection.insert(invoice.id) } else { selection.remove(invoice.id) }
            })
        let code = String(invoice.id.uuidString.prefix(8))
        return HStack {
            Toggle("#" + code, isOn: checked).toggleStyle(.checkbox)
                .disabled(selection.count >= 100 && !checked.wrappedValue)
            Text(studioDate(invoice.date))
            if invoice.received > 0 {
                Text(invoice.paid ? l("Paid", "Paga") : l("Partial", "Parcial")).foregroundStyle(Color.quiet)
            }
            Spacer()
            Text(money(invoice.total)).monospacedDigit()
        }
    }
    var body: some View {
        let total = statement.invoices.filter { selection.contains($0.id) }.reduce(Decimal.zero) { $0 + $1.total }
        VStack(alignment: .leading, spacing: 12) {
            Label(l("Accounting", "Contabilidade"), systemImage: "tablecells").sectionTitle()
            Text(statement.id.client + " · " + statement.id.currency).font(.headline).lineLimit(1)
            options
            HStack {
                Button(l("Select first 100", "Selecionar até 100")) {
                    selection = Set(statement.invoices.prefix(100).map(\.id))
                }
                Button(l("Clear", "Limpar")) { selection.removeAll() }
                Spacer()
                Text("\(selection.count) · " + money(total)).monospacedDigit().fontWeight(.medium)
            }
            List(statement.invoices) { item in line(item) }.frame(minHeight: 100)
            hint(
                l(
                    "Includes the client name, invoice numbers, dates and full amounts. Payments are excluded. Check for duplicates before importing.",
                    "Inclui cliente, números de fatura, datas e valores integrais. Pagamentos ficam de fora. Verifique duplicatas antes de importar."
                ))
            if format == .xero {
                HStack {
                    Button(l("Prepare Xero draft…","Preparar rascunho no Xero…")) { draft = selected.first }
                        .disabled(selected.count != 1 || selected.first?.received != 0)
                    hint(l("Select one unpaid invoice.", "Selecione uma fatura sem pagamentos."))
                }
            } else {
                HStack {
                    Button(l("Review in QuickBooks…", "Revisar no QuickBooks…")) { draft = selected.first }
                        .disabled(selected.count != 1 || selected.first?.received != 0 || statement.id.currency != "USD")
                    hint(l("One unpaid USD invoice.", "Uma fatura em USD sem pagamentos."))
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Compare balances…", "Comparar saldos…")) { comparing = true }
                    .help(l("Select up to 20 invoices", "Selecione até 20 faturas"))
                    .disabled(!(1...20).contains(selection.count))
                Button(l("Save CSV…", "Salvar CSV…")) { save() }.buttonStyle(.borderedProminent)
                    .disabled(selection.isEmpty || (format == .xero && template == nil))
            }
        }.padding(20).frame(width: 540, height: 525)
            .onChange(of: format) { error = "" }
            .sheet(item:$draft) { invoice in
                if format == .xero {
                    XeroDraftView(model:model,invoice:invoice,terms:terms)
                } else {
                    QuickBooksInvoiceView(model: model, invoice: invoice, terms: terms)
                }
            }
            .sheet(isPresented: $comparing) {
                if let request = try? InvoiceComparison(format: format, invoices: selected) {
                    InvoiceComparisonView(request: request, model: model)
                } else {
                    Text(l("Check the invoice selection.", "Confira a seleção de faturas.")).padding()
                    Button(l("Close","Fechar")) { comparing = false }.keyboardShortcut(.cancelAction).padding()
                }
            }
            #if DEBUG
                .onAppear {
                    if model.preview, let name = ProcessInfo.processInfo.environment["CHRONA_ACCOUNT"] {
                        selection = Set(statement.invoices.prefix(20).map(\.id))
                        let prepare = name == "draftReview" || name == "xeroDraft"
                        format = name == "xero" || prepare ? .xero : .quickBooks
                        if prepare || ["booksPost", "booksReview"].contains(name) { draft = statement.invoices.first }
                        else { comparing = name != "export" }
                    }
                }
            #endif
    }
}
