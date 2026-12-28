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

struct ClientPortalView: View {
    @ObservedObject var model: Monitor
    let statement: ClientStatement
    @State private var projects = false
    @State private var payments = false
    @State private var error = ""
    @State private var page = ""
    @Environment(\.dismiss) private var dismiss

    private func render() {
        do {
            page = try statement.portal(portuguese: l("en", "pt") == "pt", projects: projects, payments: payments)
            error = ""
        } catch {
            page = ""
            self.error = workMessage(error)
        }
    }
    private func save() {
        do {
            try saveDocument("Chrona.html", type: .html) {
                guard model.professional, model.unlocked, model.enabled, !model.changingHistory, !page.isEmpty
                else { throw BillingError.stale }
                let groups = ClientStatement.groups(try model.store.business().invoices)
                guard groups.first(where: { $0.id == statement.id })?.invoices == statement.invoices else {
                    throw BillingError.stale
                }
                return Data(page.utf8)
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
            if model.unlocked && !page.isEmpty {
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
                Spacer()
                Button(l("Save HTML…", "Salvar HTML…")) { save() }.buttonStyle(.borderedProminent)
                    .disabled(!model.unlocked || page.isEmpty)
            }
        }.padding(18).frame(width: 690, height: 550)
            .onAppear { render() }
            .onChange(of: projects) { render() }
            .onChange(of: payments) { render() }
    }
}
