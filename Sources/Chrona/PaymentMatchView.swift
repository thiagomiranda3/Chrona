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

    private var allowed: Bool {
        model.enabled && model.professional && model.unlocked && !model.changingHistory && !model.preview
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
            } catch { message = failure(error) }
        }
    }

    private func failure(_ error: Error) -> String {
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
                "Choose a paid live Checkout event in JSON, up to 1 MB.",
                "Escolha um evento pago do Checkout em produção, em JSON de até 1 MB.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(l("Match Stripe event…", "Conferir evento do Stripe…"), action: choose)
                .disabled(!allowed || reading)
            if !message.isEmpty { hint(message) }
        }
        .sheet(item: $pending) { match in
            MatchConfirmation(model: model, book: book, match: match)
        }
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_MATCH"] != nil,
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

private struct MatchConfirmation: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let match: PaymentMatch
    @State private var checked = false
    @State private var problem = ""
    @Environment(\.dismiss) private var dismiss
    private func money(_ amount: Decimal) -> String {
        amount.formatted(.currency(code: match.invoice.currency).locale(uiLocale))
    }
    private func confirm() {
        guard checked && !model.preview else { return }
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
                l(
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
