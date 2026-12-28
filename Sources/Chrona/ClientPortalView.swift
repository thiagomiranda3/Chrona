import ChronaCore
import SwiftUI
import WebKit

private struct PortalPreview: NSViewRepresentable {
    let page: String

    final class Coordinator { var last = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> WKWebView {
        let options = WKWebViewConfiguration()
        options.websiteDataStore = .nonPersistent()
        options.defaultWebpagePreferences.allowsContentJavaScript = false
        return WKWebView(frame: .zero, configuration: options)
    }
    func updateNSView(_ view: WKWebView, context: Context) {
        if context.coordinator.last != page {
            context.coordinator.last = page
            view.loadHTMLString(page, baseURL: nil)
        }
    }
}

private struct CheckoutRow: View {
    let invoice: Invoice
    let sample: Bool
    @Binding var links: [InvoiceCheckout]
    @State private var draft = ""
    @State private var confirmed = false
    @State private var reference = false

    private var existing: InvoiceCheckout? { links.first { $0.invoice.id == invoice.id } }
    private var candidate: InvoiceCheckout? { try? InvoiceCheckout(draft, for: invoice, includeReference: reference) }
    private var duplicate: Bool { links.contains { $0.url == draft } }
    private var amount: String {
        invoice.outstanding.formatted(.currency(code: invoice.currency).locale(uiLocale)) + " " + invoice.currency
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("#" + invoice.id.uuidString.prefix(8)).bold().monospacedDigit()
                Text(invoice.date, style: .date).foregroundStyle(.secondary)
                Spacer()
                Text(amount).bold().monospacedDigit()
            }
            if let existing {
                HStack {
                    Label(existing.provider, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(verbatim: existing.destination).font(.caption.monospaced()).textSelection(.enabled)
                    Spacer()
                    Button(l("Remove", "Remover")) { links.removeAll { $0 == existing } }
                }
            } else {
                TextField(
                    l("Payment link", "Link de pagamento"), text: $draft,
                    prompt: Text("https://buy.stripe.com/…  ·  https://square.link/u/…")
                )
                .textFieldStyle(.roundedBorder)
                .onChange(of: draft) { confirmed = false; reference = false }
                if duplicate {
                    hint(l("Already attached to another invoice.", "Este link já está em outra fatura."))
                } else if let candidate {
                    if candidate.provider == "Stripe" {
                        Toggle(l("Send invoice code to Stripe on click", "Enviar código da fatura ao Stripe ao clicar")
                            + " · " + invoice.checkoutReference, isOn: $reference)
                            .onChange(of: reference) { confirmed = false }
                    }
                    HStack {
                        Toggle(
                            l("I verified the recipient and amount of ", "Conferi o destinatário e o valor de ") + amount
                                + l(" in ", " no ") + candidate.provider, isOn: $confirmed)
                        Spacer()
                        Button(l("Attach", "Anexar")) {
                            links.append(candidate)
                            draft = ""
                            confirmed = false
                        }.disabled(!confirmed)
                    }
                } else if !draft.isEmpty {
                    hint(
                        l(
                            "Use a direct Stripe or Square link without additional parameters.",
                            "Use um link direto do Stripe ou Square sem parâmetros adicionais."))
                }
            }
        }
        .onAppear {
            #if DEBUG
                if sample && ProcessInfo.processInfo.environment["CHRONA_LINKS"] != nil {
                    draft = "https://buy.stripe.com/ExampleABC123"
                }
            #endif
        }.padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ClientPortalView: View {
    @ObservedObject var model: Monitor
    let statement: ClientStatement
    @State private var projects = false
    @State private var payments = false
    @State private var editing = false
    @State private var links: [InvoiceCheckout] = []
    @State private var error = ""
    @State private var page = ""
    @Environment(\.dismiss) private var dismiss

    private func render() {
        do {
            page = try statement.portal(
                portuguese: l("en", "pt") == "pt", projects: projects, payments: payments, checkouts: links,
                preview: true)
            error = ""
        } catch {
            page = ""
            self.error = workMessage(error)
        }
    }
    private func save() {
        do {
            try saveDocument("Chrona.html", type: .html) {
                guard model.professional, !model.preview, model.unlocked, model.enabled, !model.changingHistory,
                    !page.isEmpty
                else { throw BillingError.stale }
                let groups = ClientStatement.groups(try model.store.business().invoices)
                guard groups.first(where: { $0.id == statement.id })?.invoices == statement.invoices else {
                    throw BillingError.stale
                }
                let html = try statement.portal(
                    portuguese: l("en", "pt") == "pt", projects: projects, payments: payments, checkouts: links)
                return Data(html.utf8)
            }
        } catch { self.error = workMessage(error) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l("Client dashboard", "Painel do cliente"), systemImage: "doc.richtext").sectionTitle()
                Spacer()
                Toggle(l("Projects", "Projetos"), isOn: $projects)
                Toggle(l("Payment history", "Histórico de pagamentos"), isOn: $payments)
            }
            if model.unlocked && editing {
                VStack(alignment: .leading, spacing: 10) {
                    Text(statement.id.client).font(.title3.bold()).lineLimit(1)
                    hint(
                        l(
                            "Only attached links appear in this export. Verify each on the provider’s website. Chrona cannot check the recipient or amount. Disable links there after payment.",
                            "Só os links anexados entram nesta exportação. Confira cada um no site do provedor. O Chrona não verifica o destinatário nem o valor. Desative os links no provedor após o pagamento."
                        ))
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(statement.invoices.filter { !$0.paid }) { invoice in
                                CheckoutRow(
                                    invoice: invoice,
                                    sample: model.preview && statement.invoices.first?.id == invoice.id,
                                    links: $links)
                            }
                        }
                    }
                }
            } else if model.unlocked && !page.isEmpty {
                PortalPreview(page: page).clipShape(RoundedRectangle(cornerRadius: 14))
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            hint(
                l(
                    "This offline HTML includes invoices for all dates. Anyone with a copy can view it. Copies cannot be revoked.",
                    "O HTML offline inclui faturas de todas as datas. Quem tiver uma cópia poderá abri-la. Não há como revogar o acesso a cópias."
                ))
            HStack {
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
                if editing {
                    Spacer()
                    Button(l("Back to preview", "Voltar à prévia")) { editing = false }.buttonStyle(
                        .borderedProminent)
                } else {
                    if statement.outstanding > 0 {
                        Button {
                            editing = true
                        } label: {
                            Label(
                                l("Payment links", "Links de pagamento") + " (\(links.count))", systemImage: "link"
                            )
                        }.disabled(!model.unlocked)
                    }
                    Spacer()
                    Button(l("Save HTML…", "Salvar HTML…")) { save() }.buttonStyle(.borderedProminent)
                        .disabled(!model.unlocked || model.preview || page.isEmpty)
                }
            }
        }.padding(18).frame(width: 690, height: 550).background(Color(nsColor: .windowBackgroundColor))
            .onAppear {
                render()
                #if DEBUG
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_LINKS"] != nil {
                        editing = true
                    }
                #endif
            }
            .onChange(of: links) { render() }
            .onChange(of: model.unlocked) {
                if !model.unlocked {
                    links = []
                    dismiss()
                }
            }
            .onChange(of: projects) { render() }
            .onChange(of: payments) { render() }
    }
}
