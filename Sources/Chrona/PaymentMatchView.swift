import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

struct PaymentMatchView: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let scope: Set<UUID>
    @State private var pending: PaymentMatch?
    @State private var message = ""
    @State private var reading = false
    @State private var lookup = false

    private var allowed: Bool {
        model.enabled && model.professional && model.unlocked && !model.hub.locked && !model.changingHistory
            && !model.preview
    }

    private func choose() {
        guard allowed && !reading else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.message = l(
            "Choose a Stripe Checkout payment event. Chrona reads the file locally.",
            "Escolha um evento de pagamento do Stripe Checkout. A leitura é local.")
        guard panel.runModal() == .OK, allowed, let url = panel.url else { return }
        reading = true
        message = ""
        Task {
            defer { reading = false }
            do {
                let candidate = try await Task.detached(priority: .userInitiated) { [book, scope] in
                    let info = try url.resourceValues(forKeys: [
                        .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
                    ])
                    guard info.isRegularFile == true, info.isSymbolicLink == false,
                        let size = info.fileSize, size <= PaymentMatch.limit
                    else { throw PaymentMatch.Issue.unsupported }
                    let input = try FileHandle(forReadingFrom: url)
                    defer { try? input.close() }
                    guard let data = try input.read(upToCount: PaymentMatch.limit + 1), data.count == size else {
                        throw PaymentMatch.Issue.unsupported
                    }
                    return try PaymentMatch(data: data, book: book, scope: scope)
                }.value
                if allowed { pending = candidate }
            } catch { message = Self.failure(error) }
        }
    }

    fileprivate static func failure(_ error: Error) -> String {
        switch error {
        case PaymentMatch.Issue.noMatch:
            l("No unique invoice in this selection.", "Nenhuma fatura única nesta seleção.")
        case PaymentMatch.Issue.currency:
            l("Unsupported or mismatched currency.", "Moeda incompatível ou não aceita.")
        case PaymentMatch.Issue.balance:
            l("Already paid or over the balance.", "Fatura paga ou valor acima do saldo.")
        case PaymentMatch.Issue.duplicate:
            l("This payment is already recorded.", "Este pagamento já foi registrado.")
        default:
            l(
                "Use a paid one-time Checkout event in live mode, up to 1 MiB.",
                "Use um evento de pagamento único do Checkout já pago em produção, de até 1 MiB.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(l("Match Stripe JSON…", "Conferir JSON do Stripe…"), action: choose)
                Button(l("Find via Stripe CLI…", "Buscar pela Stripe CLI…")) { lookup = true }
            }.disabled(!allowed || reading)
            if !message.isEmpty { hint(message) }
        }
        .sheet(isPresented: $lookup) { StripeLookupView(model: model, book: book, scope: scope) }
        .sheet(item: $pending) { match in
            MatchConfirmation(model: model, book: book, match: match)
        }
        #if DEBUG
            .onAppear {
                let fixture = ProcessInfo.processInfo.environment["CHRONA_MATCH"]
                if model.preview, fixture == "cli" || fixture == "missing" {
                    lookup = true
                } else if model.preview, fixture != nil,
                    let invoice = book.invoices.first
                {
                    let demo = """
                        {"object":"event","livemode":true,"created":\(Int(Date.now.timeIntervalSince1970)),
                         "type":"checkout.session.completed","data":{"object":{"object":"checkout.session",
                         "livemode":true,"mode":"payment","amount_total":1250,"currency":"brl",
                         "payment_intent":"pi_Sample000000","client_reference_id":"\(invoice.checkoutReference)",
                         "payment_status":"paid"}}}
                        """
                    pending = try? PaymentMatch(data: Data(demo.utf8), book: book, scope: scope)
                }
            }
        #endif
    }
}

private struct StripeLookupView: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let scope: Set<UUID>
    @Environment(\.dismiss) private var dismiss
    @State private var event = ""
    @State private var tool: URL?
    @State private var pending: Task<Void, Never>?
    @State private var match: PaymentMatch?
    @State private var problem = ""

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked
            && !model.changingHistory && !model.preview
    }

    private func lookup() {
        guard allowed, pending == nil, let tool, StripeEventRead.valid(event) else { return }
        problem = ""
        let identifier = event
        pending = Task {
            defer { pending = nil }
            guard allowed, !Task.isCancelled else { return }
            model.logUse(.stripeEvent)
            do {
                let suggestion = try await StripeEventRead.fetch(
                    identifier, approved: tool, book: book, scope: scope)
                guard allowed, !Task.isCancelled else { return }
                event = ""
                match = suggestion
            } catch {
                guard allowed, !Task.isCancelled else { return }
                switch error {
                case StripeEventRead.Failure.timeout:
                    problem = l("The request timed out.", "A consulta excedeu o tempo limite.")
                case is PaymentMatch.Issue:
                    problem = PaymentMatchView.failure(error)
                default:
                    problem = l(
                        "Check the event ID, CLI login and live event access. You can also use a JSON file.",
                        "Confira o ID, o login na CLI e o acesso aos eventos em produção. Você também pode usar um arquivo JSON."
                    )
                }
            }
        }
    }

    var body: some View {
        Group {
            if let match {
                MatchConfirmation(model: model, book: book, match: match, fromCLI: true)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Label(l("Find a Stripe payment", "Buscar pagamento no Stripe"), systemImage: "magnifyingglass")
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    hint(
                        l(
                            "Read one live event through the Stripe CLI on this Mac. Verify the program and its default account before continuing. Chrona sends only the event ID to the CLI.",
                            "Consulte um evento de produção pela Stripe CLI deste Mac. Confira o programa e a conta padrão antes de continuar. O Chrona envia à CLI apenas o ID do evento."
                        ))
                    if let tool {
                        Text(tool.path).font(.callout.monospaced()).textSelection(.enabled)
                        Divider()
                        Text(l("Checkout event ID", "ID do evento do Checkout")).font(.headline)
                            .accessibilityHidden(true)
                        TextField("evt_…", text: $event).textFieldStyle(.roundedBorder)
                            .accessibilityLabel(l("Checkout event ID", "ID do evento do Checkout"))
                            .disabled(pending != nil)
                        hint(
                            l(
                                "Review the result before recording a local payment. This lookup makes no changes to Stripe.",
                                "Revise o resultado antes de registrar o pagamento local. A consulta não altera o Stripe."
                            ))
                    } else {
                        Text(l("Stripe CLI unavailable", "Stripe CLI indisponível")).font(.headline)
                        hint(
                            l(
                                "Install and sign in to the official Stripe CLI separately, or choose a JSON file instead. Chrona looks in /opt/homebrew/bin and /usr/local/bin.",
                                "Instale a Stripe CLI oficial e faça login separadamente ou escolha um arquivo JSON. O Chrona busca em /opt/homebrew/bin e /usr/local/bin."
                            ))
                    }
                    if !problem.isEmpty { Text(problem).foregroundStyle(Color.rose) }
                    HStack {
                        Button(l("Cancel", "Cancelar")) {
                            pending?.cancel()
                            dismiss()
                        }.keyboardShortcut(.cancelAction)
                        Spacer()
                        if pending != nil { ProgressView().controlSize(.small) }
                        if tool != nil {
                            Button(l("Read live event", "Consultar em produção"), action: lookup)
                                .disabled(!allowed || pending != nil || !StripeEventRead.valid(event))
                        }
                    }
                }.padding(22).frame(width: 470).background(Color.surface)
            }
        }
        .onAppear {
            if !model.preview { tool = StripeEventRead.executable }
            #if DEBUG
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_MATCH"] == "cli" {
                    tool = URL(fileURLWithPath: "/opt/homebrew/bin/stripe")
                }
            #endif
        }
        .onDisappear {
            pending?.cancel()
            event = ""
        }
        .onChange(of: allowed) {
            if !allowed {
                pending?.cancel()
                dismiss()
            }
        }
    }
}

private struct MatchConfirmation: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let match: PaymentMatch
    var fromCLI = false
    @State private var checked = false
    @State private var problem = ""
    @Environment(\.dismiss) private var dismiss
    private func money(_ amount: Decimal) -> String {
        amount.formatted(.currency(code: match.invoice.currency).locale(uiLocale))
    }
    private func confirm() {
        guard checked, model.enabled, model.professional, model.unlocked, !model.hub.locked,
            !model.changingHistory, !model.preview
        else { return }
        do {
            try model.updateBusiness(book) { try $0.confirm(match) }
            dismiss()
        } catch { problem = workMessage(error) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Review Stripe payment", "Conferir pagamento do Stripe")).sectionTitle()
            Text(match.invoice.client + " · #" + match.invoice.id.uuidString.prefix(8)).font(.headline)
            LabeledContent(l("Event", "Evento"), value: studioDate(match.date) + " · …" + match.suffix)
            LabeledContent(l("Outstanding", "Saldo em aberto"), value: money(match.invoice.outstanding))
            LabeledContent(l("Payment", "Pagamento"), value: money(match.amount)).font(.headline)
            LabeledContent(l("Remaining", "Restante"), value: money(match.invoice.outstanding - match.amount))
            Divider()
            hint(
                fromCLI
                    ? l(
                        "Read through Stripe CLI. Check the live account, recipient, currency, amount, refunds and manual entries. Only the local ledger will change.",
                        "Consulta pela Stripe CLI. Confira a conta em produção, destinatário, moeda, valor, reembolsos e lançamentos manuais. Apenas o registro local será alterado."
                    )
                    : l(
                        "This file is unverified. Check the account, invoice, amount, currency and any refunds in Stripe. Check for manual entries before saving. This action records a local payment only.",
                        "O arquivo não foi autenticado. Confira conta, fatura, valor, moeda e reembolsos no Stripe. Verifique lançamentos manuais antes de salvar. Esta ação só registra um pagamento local."
                    ))
            Toggle(
                l("I checked Stripe and the local ledger", "Conferi o Stripe e os lançamentos locais"),
                isOn: $checked)
            if !problem.isEmpty { Text(problem).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Record payment", "Registrar pagamento"), action: confirm)
                    .disabled(!checked || model.preview).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 480).background(Color.page)
    }
}
