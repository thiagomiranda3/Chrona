import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

extension InvoiceComparison.Status {
    fileprivate var title: String {
        switch self {
        case .equal: l("Balances match", "Saldos iguais")
        case .different: l("Balances differ", "Saldos diferentes")
        case .missing: l("Missing from response", "Ausente na resposta")
        case .ambiguous: l("Duplicate number", "Número duplicado")
        case .client: l("Check customer", "Confira o cliente")
        case .currency: l("Check currency", "Confira a moeda")
        case .total: l("Check invoice total", "Confira o total da fatura")
        case .unsupported: l("Check status or amounts", "Confira a situação ou os valores")
        }
    }
}

struct InvoiceComparisonView: View {
    let request: InvoiceComparison
    @ObservedObject var model: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var account = ""
    @State private var token = ""
    @State private var online = false
    @State private var pending: Task<Void, Never>?
    @State private var result: [InvoiceComparison.Item]?
    @State private var error = ""
    private var allowed: Bool {
        model.enabled && model.professional && model.unlocked && !model.preview && !model.changingHistory
            && !model.hub.locked
    }
    private var xero: Bool { request.format == .xero }
    private var accountTitle: String {
        xero ? l("Tenant ID", "ID da organização") : l("Company ID (realm ID)", "ID da empresa (realm ID)")
    }
    private func money(_ amount: Decimal) -> String {
        amount.formatted(.currency(code: request.invoices.first?.currency ?? "").locale(uiLocale))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(l("Compare balances", "Comparar saldos"), systemImage: "arrow.left.arrow.right")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(request.format.rawValue + " · " + (request.invoices.first?.client ?? "")).lineLimit(1)
            if let result {
                results(result)
            } else {
                options.disabled(pending != nil)
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Button(result == nil ? l("Cancel", "Cancelar") : l("Done", "Concluir")) {
                    clear()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                Spacer()
                if pending != nil { ProgressView().controlSize(.small) }
                if result == nil {
                    if online {
                        Button(l("Send codes and compare", "Enviar códigos e comparar")) { start(file: nil) }
                            .disabled(!allowed || pending != nil || account.isEmpty || token.isEmpty)
                    } else {
                        Button(l("Choose JSON…", "Escolher JSON…"), action: choose)
                            .disabled(!allowed || pending != nil)
                    }
                }
            }
        }.padding(20).frame(width: 550, height: 480)
            .onChange(of: allowed) {
                if !allowed {
                    clear()
                    dismiss()
                }
            }
            .onDisappear { clear() }
            #if DEBUG
                .onAppear {
                    if model.preview, let page = ProcessInfo.processInfo.environment["CHRONA_ACCOUNT"] {
                        if page == "results" {
                            let entries = request.invoices.map { bill in
                                [
                                    "DocNumber": bill.accountingNumber, "Balance": 0, "TotalAmt": bill.total,
                                    "CustomerRef": ["name": bill.client], "CurrencyRef": ["value": bill.currency],
                                ] as [String: Any]
                            }
                            if let json = try? JSONSerialization.data(withJSONObject: [
                                "QueryResponse": ["Invoice": entries]
                            ]) {
                                result = try? request.compare(json)
                            }
                        } else {
                            online = page == "xero" || page == "quickBooks"
                        }
                    }
                }
            #endif
    }
    @ViewBuilder private var options: some View {
        Picker(l("Source", "Origem"), selection: $online) {
            Text(l("JSON file", "Arquivo JSON")).tag(false)
            Text(l("Connect once", "Conectar uma vez")).tag(true)
        }.pickerStyle(.segmented).onChange(of: online) { clear() }
        List(request.invoices) { bill in
            HStack {
                Text(bill.accountingNumber).font(.body.monospaced())
                Spacer()
                Text(l("Open", "Em aberto") + " · " + money(bill.outstanding)).monospacedDigit()
            }.accessibilityElement(children: .combine)
        }.listStyle(.inset).accessibilityLabel(l("Selected invoices", "Faturas selecionadas"))
        if online {
            Text(xero ? "api.xero.com" : "quickbooks.api.intuit.com").font(.body.monospaced())
            hint(
                l(
                    "Send only the displayed invoice codes, account ID and temporary OAuth access token to this service. The token is never saved. No invoices or payments will change.",
                    "Envie a este serviço apenas os códigos das faturas acima, o ID da conta e o token temporário de acesso OAuth. O token não será salvo. Faturas e pagamentos permanecem iguais."
                ))
            TextField(accountTitle, text: $account).accessibilityLabel(accountTitle)
            SecureField(l("OAuth access token", "Token de acesso OAuth"), text: $token)
                .accessibilityLabel(l("OAuth access token", "Token de acesso OAuth"))
        } else {
            hint(
                l(
                    "Choose a JSON response for just these invoice codes, up to 2 MB. Chrona compares balances locally. File contents are unverified. No invoices or payments will change.",
                    "Escolha uma resposta JSON só com esses códigos, de até 2 MB. A comparação é local. O arquivo não é autenticado. Faturas e pagamentos permanecem iguais."
                ))
        }
    }
    @ViewBuilder private func results(_ items: [InvoiceComparison.Item]) -> some View {
        Text(
            (online ? request.format.rawValue : l("Local file", "Arquivo local")) + " · "
                + l("Matches", "Saldos iguais") + " \(items.filter { $0.status == .equal }.count) / \(items.count)"
        ).font(.headline)
        List(items) { item in
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(item.invoice.accountingNumber).font(.body.monospaced())
                    Spacer()
                    Text(item.status.title).foregroundStyle(item.status == .equal ? Color.sea : Color.ink)
                }
                HStack {
                    Text("Chrona · " + money(item.invoice.outstanding))
                    Spacer()
                    if let balance = item.balance { Text(request.format.rawValue + " · " + money(balance)) }
                }.monospacedDigit().foregroundStyle(.secondary)
            }.padding(.vertical, 4).accessibilityElement(children: .combine)
        }.listStyle(.inset).accessibilityLabel(l("Balances", "Saldos"))
        hint(
            l(
                "Check payments, credits and refunds in the original account. This snapshot leaves the ledger untouched.",
                "Confira pagamentos, créditos e estornos na conta original. Esta consulta mantém os lançamentos intactos."
            ))
    }
    private func clear() {
        pending?.cancel()
        pending = nil
        account = ""
        token = ""
        error = ""
        result = nil
    }
    private func choose() {
        guard allowed && pending == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let file = panel.url else { return }
        start(file: file)
    }
    private func start(file: URL?) {
        guard allowed, pending == nil, online == (file == nil) else { return }
        error = ""
        pending = Task { [token, account] in
            defer { pending = nil }
            do {
                try Task.checkCancellation()
                guard allowed else { return }
                try model.store.validateComparison(request, requesting: file == nil)
                let rows: [InvoiceComparison.Item]
                if let file {
                    let job = Task.detached(priority: .utility) { [request] in try request.compare(file: file) }
                    rows = try await withTaskCancellationHandler {
                        try await job.value
                    } onCancel: {
                        job.cancel()
                    }
                } else {
                    rows = try await request.read(account: account, token: token)
                }
                guard allowed && !Task.isCancelled else { return }
                try model.store.validateComparison(request, requesting: false)
                result = rows
            } catch {
                guard !Task.isCancelled && allowed else { return }
                switch error {
                case BillingError.stale:
                    self.error = l("Reopen the statement to refresh.", "Reabra o extrato para atualizar.")
                case PlanConnection.Issue.denied, PlanConnection.Issue.invalid:
                    self.error = l(
                        "Check the account ID and token permissions.",
                        "Confira o ID da conta e as permissões do token.")
                case PlanConnection.Issue.limited:
                    self.error = l("Try again later.", "Tente novamente mais tarde.")
                default:
                    self.error = l(
                        "Check the response format, size and selected codes.",
                        "Confira o formato, o tamanho e os códigos selecionados.")
                }
            }
        }
        token = ""
        account = ""
    }
}
