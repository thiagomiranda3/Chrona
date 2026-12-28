import ChronaCore
import SwiftUI

struct QuickBooksInvoiceView: View {
    @ObservedObject var model: Monitor
    let invoice: Invoice
    let terms: Int
    @Environment(\.dismiss) private var dismiss
    @State private var environment = QuickBooksInvoice.Environment.sandbox
    @State private var account = ""
    @State private var customer = ""
    @State private var service = ""
    @State private var token = ""
    @State private var review: QuickBooksInvoice.Review?
    @State private var previewing = false
    @State private var consent = false
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    @State private var finished = false

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked && !model.changingHistory
            && !model.preview
    }
    private var draft: QuickBooksInvoice? {
        try? QuickBooksInvoice(
            invoice, environment: environment, account: account,
            customer: customer, item: service, terms: terms)
    }
    private var live: Bool { environment == .production }
    private var checking: Bool { review == nil && !previewing }
    private var uncertain: String {
        l(
            "Check this number in QuickBooks before retrying. The invoice may already exist.",
            "Confira este número no QuickBooks antes de tentar novamente. A fatura pode já existir.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("QuickBooks Online", systemImage: "doc.badge.plus")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(live ? l("Live company", "Empresa real") : l("Sandbox", "Ambiente de testes"))
                    .fontWeight(.semibold).foregroundStyle(live ? Color.rose : Color.sea)
            }
            Text(verbatim: environment.host).font(.callout.monospaced()).foregroundStyle(.secondary)
            HStack {
                Text(verbatim: invoice.client).font(.headline).lineLimit(2).help(invoice.client)
                Spacer()
                Text("USD " + invoice.total.formatted(.number.locale(uiLocale).precision(.fractionLength(2))))
                    .monospacedDigit().bold().fixedSize()
            }
            Text(verbatim: invoice.accountingNumber).font(.callout.monospaced()).textSelection(.enabled)
            Divider()
            if checking {
                fields.disabled(finished || pending != nil)
            } else if let draft {
                ScrollView {
                    confirmation(draft).frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
                }
            }
            if !message.isEmpty { Text(message).textSelection(.enabled) }
            Spacer(minLength: 0)
            Divider()
            controls
        }.padding(20).frame(width: 556, height: 460).background(Color.surface)
            .textFieldStyle(.roundedBorder)
            .interactiveDismissDisabled(pending != nil)
            .onChange(of: allowed) {
                if !allowed {
                    clear()
                    dismiss()
                }
            }
            .onDisappear { clear() }
            #if DEBUG
                .onAppear {
                    guard model.preview, ProcessInfo.processInfo.environment["CHRONA_ACCOUNT"] == "booksReview"
                    else { return }
                    account = "100"
                    customer = "2"
                    service = "3"
                    previewing = true
                }
            #endif
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 11) {
            Picker(l("Environment", "Ambiente"), selection: $environment) {
                Text(l("Sandbox", "Testes")).tag(QuickBooksInvoice.Environment.sandbox)
                Text(l("Live company", "Empresa real")).tag(QuickBooksInvoice.Environment.production)
            }.pickerStyle(.segmented).onChange(of: environment) {
                account = ""
                customer = ""
                service = ""
                token = ""
                message = ""
                consent = false
            }
            Grid(alignment: .leading, verticalSpacing: 8) {
                field(l("Company ID", "ID da empresa"), $account)
                field(l("Customer ID", "ID do cliente"), $customer)
                field(l("Service item ID", "ID do serviço"), $service)
                GridRow {
                    Text(l("OAuth access token", "Token de acesso OAuth")).accessibilityHidden(true)
                    SecureField("", text: $token).accessibilityLabel(
                        l("OAuth access token", "Token de acesso OAuth"))
                }
            }
            hint(
                l(
                    "US companies with custom numbers and sales tax off. Check sends IDs, invoice number and token to verify settings, customer, service and duplicates. The token is not saved.",
                    "Empresas dos EUA com numeração personalizada e imposto sobre vendas desativado. A consulta envia IDs, número da fatura e token para conferir configurações, cliente, serviço e duplicatas. O token não é salvo."
                ))
        }
    }

    private func field(_ name: String, _ text: Binding<String>) -> some View {
        GridRow {
            Text(name).accessibilityHidden(true)
            TextField("", text: text).accessibilityLabel(name)
        }
    }

    private func confirmation(_ draft: QuickBooksInvoice) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            LabeledContent(l("Company", "Empresa"), value: (review?.company ?? "Example") + " · " + account)
            LabeledContent(l("Customer ID", "ID do cliente"), value: customer)
            LabeledContent(l("Service", "Serviço"), value: (review?.service ?? "Design") + " · " + service)
            LabeledContent(l("Issued and due", "Emissão e vencimento"), value: draft.issued + " → " + draft.due)
            hint(
                l(
                    "One service line for the full amount. Sends IDs including a request ID, dates, number, currency and amount. No email or payment request. Check company automations before creating.",
                    "Uma linha pelo total do serviço. Envia IDs, inclusive o da solicitação, datas, número, moeda e valor. Sem solicitação de e-mail ou pagamento. Confira as automações da empresa antes de criar."
                ))
            if !finished {
                Toggle(
                    live
                        ? l(
                            "I want to create a real invoice with an outstanding balance.",
                            "Quero criar uma fatura real com saldo a receber.")
                        : l("Create a test invoice only.", "Criar apenas uma fatura de teste."),
                    isOn: $consent
                ).disabled(pending != nil)
            }
        }
    }

    private var controls: some View {
        HStack {
            Button(
                pending != nil
                    ? l("Stop waiting", "Parar de aguardar")
                    : (finished ? l("Done", "Concluir") : l("Cancel", "Cancelar"))
            ) {
                if let pending {
                    pending.cancel()
                    self.pending = nil
                    token = ""
                    finished = true
                    message = checking ? l("Check canceled.", "Consulta cancelada.") : uncertain
                } else {
                    clear()
                    dismiss()
                }
            }.keyboardShortcut(.cancelAction)
            Spacer()
            if pending != nil {
                ProgressView().controlSize(.small)
            } else if !finished {
                if !checking {
                    Button(l("Back", "Voltar")) {
                        review = nil
                        previewing = false
                        consent = false
                        message = ""
                    }
                }
                Button(
                    checking
                        ? l("Check in QuickBooks", "Conferir no QuickBooks")
                        : (live
                            ? l("Create live invoice", "Criar fatura real")
                            : l("Create test invoice", "Criar fatura de teste"))
                ) { run() }
                .disabled(!allowed || draft == nil || token.isEmpty || (!checking && !consent))
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        token = ""
        review = nil
        consent = false
    }

    private func run() {
        guard allowed, !finished, pending == nil, let draft, !token.isEmpty,
            checking || (consent && review != nil)
        else { return }
        let key = token
        let approval = review
        message = ""
        if approval != nil { token = "" }
        pending = Task {
            defer { pending = nil }
            guard allowed, !Task.isCancelled else { return }
            do {
                if let approval {
                    let id = try await draft.create(in: model.store, token: key, confirmed: approval)
                    guard allowed, !Task.isCancelled else { return }
                    message = l("Created in QuickBooks", "Criada no QuickBooks") + " · " + id
                    finished = true
                } else {
                    let summary = try await draft.review(in: model.store, token: key)
                    guard allowed, !Task.isCancelled else { return }
                    review = summary
                }
            } catch {
                guard allowed, !Task.isCancelled else { return }
                finished = approval != nil
                switch error {
                case QuickBooksInvoice.Failure.uncertain: message = uncertain
                case QuickBooksInvoice.Failure.duplicate:
                    message = l("Number already in use.", "Número já utilizado.")
                case QuickBooksInvoice.Failure.settings:
                    message = l("Incompatible company settings.", "Configurações incompatíveis.")
                case QuickBooksInvoice.Failure.destination:
                    message = l("Check the company, customer and service.", "Confira empresa, cliente e serviço.")
                case BillingError.stale: message = workMessage(error)
                default:
                    message = l(
                        "Check IDs, token and access. No invoice was created.",
                        "Confira IDs, token e acesso. Nenhuma fatura foi criada.")
                }
            }
        }
    }
}
