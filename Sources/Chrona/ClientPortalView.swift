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
    private var candidate: InvoiceCheckout? {
        try? InvoiceCheckout(draft, for: invoice, includeReference: reference)
    }
    private var duplicate: Bool { links.contains { $0.url == draft } }
    private var amount: String {
        invoice.outstanding.formatted(.currency(code: invoice.currency).locale(uiLocale)) + " " + invoice.currency
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("#" + invoice.id.uuidString.prefix(8)).bold().monospacedDigit()
                Text(invoice.date.formatted(.dateTime.day().month().year().locale(uiLocale))).foregroundStyle(
                    .secondary)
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
                .accessibilityLabel(
                    l("Payment link for invoice ", "Link de pagamento da fatura ")
                        + invoice.id.uuidString.prefix(8)
                )
                .onChange(of: draft) {
                    confirmed = false
                    reference = false
                }
                if duplicate {
                    hint(l("Already attached to another invoice.", "Este link já está em outra fatura."))
                } else if let candidate {
                    if candidate.provider == "Stripe" {
                        Toggle(
                            l(
                                "Send invoice code to Stripe on click",
                                "Enviar código da fatura ao Stripe ao clicar")
                                + " · " + invoice.checkoutReference, isOn: $reference
                        )
                        .onChange(of: reference) { confirmed = false }
                    }
                    HStack {
                        Toggle(
                            l("I verified the recipient and amount of ", "Conferi o destinatário e o valor de ")
                                + amount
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
    @State private var temporary = false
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
                    Button(l("Temporary view…", "Visualização temporária…")) { temporary = true }
                        .disabled(!model.unlocked || page.isEmpty)
                    Button(l("Save HTML…", "Salvar HTML…")) { save() }.buttonStyle(.borderedProminent)
                        .disabled(!model.unlocked || model.preview || page.isEmpty)
                }
            }
        }.padding(18).frame(width: 690, height: 550).background(Color(nsColor: .windowBackgroundColor))
            .sheet(isPresented: $temporary) {
                TemporaryStatementView(model: model, statement: statement, projects: projects, payments: payments)
            }
            .onAppear {
                render()
                #if DEBUG
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_TEMP"] != nil {
                        temporary = true
                    }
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

private struct TemporaryStatementView: View {
    @ObservedObject var model: Monitor
    let statement: ClientStatement
    let projects: Bool
    let payments: Bool
    @StateObject private var portal = TemporaryPortal()
    @State private var minutes = 5
    @State private var failure = ""
    @State private var opened = false
    @State private var remote = false
    @State private var host = ""
    @State private var port = "53080"
    @State private var confirmed = false
    @State private var copied = false
    private var route: PortalProxy? {
        guard let number = UInt16(port) else { return nil }
        return try? PortalProxy(host: host, port: number)
    }
    private var canStart: Bool {
        allowed && (!remote || (confirmed && route != nil))
    }
    @Environment(\.dismiss) private var dismiss

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked && !model.changingHistory
            && !model.preview
    }

    private func start() {
        guard canStart, !portal.active else { return }
        do {
            let current = ClientStatement.groups(try model.store.business().invoices)
            guard current.first(where: { $0.id == statement.id })?.invoices == statement.invoices else {
                throw BillingError.stale
            }
            failure = ""
            copied = false
            if remote { try model.store.auditPortal(projects: projects, payments: payments) }
            try portal.start(
                statement: statement, portuguese: l("en", "pt") == "pt", projects: projects,
                payments: payments, seconds: minutes * 60, proxy: remote ? route : nil)
            model.temporaryPortal = portal
            opened = true
            confirmed = false
        } catch { failure = workMessage(error) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Temporary view", "Visualização temporária"), systemImage: "clock.badge.checkmark")
                .sectionTitle()
            Text(statement.id.client + " · " + statement.id.currency).font(.title3.bold())
            Text(
                [
                    l("All invoice dates", "Faturas de todas as datas"),
                    projects ? l("Projects", "Projetos") : "",
                    payments ? l("Payment history", "Histórico de pagamentos") : "",
                ].filter { !$0.isEmpty }.joined(separator: " · "))
            if !portal.active {
                Picker(l("Access", "Acesso"), selection: $remote) {
                    Text(l("This Mac", "Neste Mac")).tag(false)
                    Text(l("My HTTPS proxy", "Meu proxy HTTPS")).tag(true)
                }.pickerStyle(.segmented)
                    .onChange(of: remote) { confirmed = false }
            }
            if remote {
                if !portal.active { proxySetup }
                hint(
                    l(
                        "Anyone with the link can read this snapshot without payment links. Your server must enforce HTTPS and prevent caching and URL logging.",
                        "Quem tiver o link poderá ler o extrato sem links de pagamento. Seu servidor precisa exigir HTTPS e impedir cache e registro de URLs."
                    ))
            } else {
                hint(
                    l(
                        "This Mac only. Opens a read-only snapshot in a browser without payment links. Anyone with its address on this Mac can open it while active.",
                        "Somente neste Mac. Abre uma cópia para leitura no navegador, sem links de pagamento. Quem tiver o endereço neste Mac pode abri-la enquanto estiver ativa."
                    ))
            }
            hint(
                l(
                    "Closing this window, locking Chrona or revoking the link prevents new loads. Open tabs, browser history and saved copies can remain.",
                    "Fechar esta janela, bloquear o Chrona ou revogar o link impede novas consultas. Abas abertas, histórico do navegador e cópias salvas podem permanecer."
                ))
            if let expires = portal.expires {
                Label(
                    l("Expires at ", "Expira às ")
                        + expires.formatted(.dateTime.locale(uiLocale).hour().minute().second()),
                    systemImage: "hourglass")
                if remote, let url = portal.url {
                    Text(verbatim: url.absoluteString).font(.caption.monospaced()).textSelection(.enabled)
                    hint(
                        l(
                            "Chrona cannot verify the proxy. Check the address before sharing.",
                            "O Chrona não verifica o proxy. Confira o endereço antes de compartilhar."))
                }
                HStack {
                    Button(l("Revoke now", "Revogar agora"), role: .destructive) { portal.stop() }
                    Spacer()
                    if remote {
                        Button(copied ? l("Copied", "Copiado") : l("Copy link", "Copiar link")) {
                            guard allowed, let url = portal.url, expires > .now else { return }
                            let board = NSPasteboard.general
                            board.prepareForNewContents(with: .currentHostOnly)
                            copied = board.setString(url.absoluteString, forType: .string)
                        }.disabled(!allowed || portal.url == nil)
                    }
                    Button(l("Open in browser", "Abrir no navegador")) {
                        if allowed, let url = portal.url, expires > .now { NSWorkspace.shared.open(url) }
                    }.disabled(!allowed || portal.url == nil).buttonStyle(.borderedProminent)
                }
            } else {
                Picker(l("Duration", "Duração"), selection: $minutes) {
                    ForEach([5, 15, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
                }.pickerStyle(.segmented)
                if portal.failed {
                    Text(l("Local view unavailable.", "Visualização local indisponível.")).foregroundStyle(
                        Color.rose)
                } else if !failure.isEmpty {
                    Text(failure).foregroundStyle(Color.rose)
                } else if opened {
                    Text(l("Access ended.", "Acesso encerrado.")).foregroundStyle(Color.quiet)
                }
                HStack {
                    Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(
                        remote
                            ? l("Start sharing", "Iniciar compartilhamento")
                            : l("Start local view", "Iniciar visualização local"), action: start
                    )
                    .disabled(!canStart).buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(22).frame(width: 496).background(Color.page)
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_TEMP"] == "proxy" {
                    remote = true
                    host = "clients.example.org"
                }
            }
        #endif
        .onChange(of: allowed) { if !allowed { portal.stop() } }
        .onChange(of: statement.invoices) { portal.stop() }
        .onDisappear { portal.stop() }
    }

    @ViewBuilder private var proxySetup: some View {
        HStack {
            TextField(l("Domain", "Domínio"), text: $host, prompt: Text("clients.example.org"))
                .accessibilityLabel(l("Proxy domain", "Domínio do proxy"))
                .onChange(of: host) { confirmed = false }
            TextField(l("Local port", "Porta local"), text: $port).frame(width: 147)
                .accessibilityLabel(l("Local port", "Porta local"))
                .onChange(of: port) { confirmed = false }
        }.textFieldStyle(.roundedBorder)
        if let route {
            Text(verbatim: "https://" + route.host + " → 127.0.0.1:\(route.port)")
                .font(.caption.monospaced()).lineLimit(2)
        } else {
            hint(
                l(
                    "Enter a domain without a path and a local port from 49152 to 65535.",
                    "Informe o domínio sem caminho e uma porta local de 49152 a 65535."))
        }
        Toggle(
            l(
                "I configured this proxy on this Mac and authorize sharing this statement.",
                "Configurei este proxy neste Mac e autorizo compartilhar o extrato."), isOn: $confirmed
        )
        .disabled(route == nil)
    }
}
