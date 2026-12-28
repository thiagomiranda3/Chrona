import ChronaCore
import SwiftUI

struct XeroDraftView: View {
    @ObservedObject var model: Monitor
    let invoice: Invoice
    let terms: Int
    @Environment(\.dismiss) private var dismiss
    @State private var tenant = ""
    @State private var contact = ""
    @State private var token = ""
    @State private var review: XeroDraft?
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    @State private var finished = false

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked && !model.changingHistory
            && !model.preview
    }

    private var candidate: XeroDraft? {
        try? XeroDraft(invoice: invoice, tenant: tenant, contact: contact, terms: terms)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(l("Xero invoice draft", "Rascunho de fatura no Xero"), systemImage: "doc.badge.plus")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(verbatim: "api.xero.com").font(.callout.monospaced()).foregroundStyle(Color.quiet)
            HStack {
                Text(verbatim: invoice.client).fontWeight(.medium)
                Spacer()
                Text(
                    verbatim: invoice.currency + " "
                        + invoice.total.formatted(.number.locale(uiLocale).precision(.fractionLength(2)))
                ).bold()
                    .monospacedDigit()
            }
            Text(verbatim: invoice.accountingNumber).font(.callout.monospaced())
            Divider()
            if let review {
                LabeledContent(l("Tenant", "Organização"), value: review.tenant.uuidString)
                LabeledContent(l("Contact", "Contato"), value: review.contact.uuidString)
                LabeledContent(
                    l("Issue and due dates", "Emissão e vencimento"), value: review.issued + " → " + review.due)
                hint(
                    l(
                        "Chrona checks the active contact name and invoice number, then sends the IDs, dates, currency, number and one tax-inclusive line for the full amount. No task details or email.",
                        "O Chrona verifica o nome do contato ativo e o número da fatura. Depois envia IDs, datas, moeda, número e uma linha pelo valor integral com impostos incluídos. Sem dados de tarefas ou e-mail."
                    ))
                Text(
                    l(
                        "Review the draft, account and taxes in Xero before approving.",
                        "Revise o rascunho, a conta e os impostos no Xero antes de aprovar.")
                ).fontWeight(.medium)
            } else {
                hint(
                    l(
                        "Use an existing contact with exactly the same name. Provide a temporary Xero access token with invoice management and contact read access. Chrona clears it after one attempt.",
                        "Use um contato existente com nome idêntico. Informe um token temporário do Xero com gestão de faturas e leitura de contatos. O Chrona limpa o token após uma tentativa."
                    ))
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Text(l("Tenant ID", "ID da organização")).accessibilityHidden(true)
                        TextField("", text: $tenant).accessibilityLabel(l("Tenant ID", "ID da organização"))
                    }
                    GridRow {
                        Text(l("Contact ID", "ID do contato")).accessibilityHidden(true)
                        TextField("", text: $contact).accessibilityLabel(l("Contact ID", "ID do contato"))
                    }
                    GridRow {
                        Text(l("OAuth access token", "Token de acesso OAuth")).accessibilityHidden(true)
                        SecureField("", text: $token).accessibilityLabel(
                            l("OAuth access token", "Token de acesso OAuth"))
                    }
                }
                hint(
                    l(
                        "Review is local. No request is made until you choose Create draft in Xero.",
                        "A revisão é local. Só haverá conexão ao escolher Criar rascunho no Xero."))
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.ink).textSelection(.enabled) }
            Divider()
            HStack {
                Button(
                    pending != nil
                        ? l("Stop waiting", "Parar de aguardar")
                        : (finished ? l("Done", "Concluir") : l("Cancel", "Cancelar"))
                ) {
                    if let pending {
                        pending.cancel()
                        self.pending = nil
                        finished = true
                        message = l(
                            "A request already sent cannot be recalled. Check this number in Xero before trying again.",
                            "Não é possível desfazer uma solicitação enviada. Confira este número no Xero antes de tentar novamente."
                        )
                    } else {
                        clear()
                        dismiss()
                    }
                }.keyboardShortcut(.cancelAction)
                Spacer()
                if pending != nil {
                    ProgressView().controlSize(.small)
                    Text(l("Checking Xero…", "Consultando o Xero…"))
                } else if !finished {
                    if let review {
                        Button(l("Back", "Voltar")) {
                            self.review = nil
                            message = ""
                        }
                        Button(l("Create draft in Xero", "Criar rascunho no Xero")) { start(review) }
                            .disabled(!allowed || token.isEmpty).buttonStyle(.borderedProminent)
                    } else {
                        Button(l("Review", "Revisar")) { review = candidate }
                            .disabled(!allowed || candidate == nil || token.isEmpty)
                    }
                }
            }
        }.textFieldStyle(.roundedBorder)
            .padding(20).frame(width: 545).fixedSize(horizontal: false, vertical: true).background(Color.surface)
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
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_ACCOUNT"] == "draftReview" {
                        tenant = UUID().uuidString
                        contact = UUID().uuidString
                        review = candidate
                    }
                }
            #endif
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        token = ""
        tenant = ""
        contact = ""
        review = nil
    }

    private func start(_ draft: XeroDraft) {
        guard allowed, !finished, pending == nil, !token.isEmpty else { return }
        let key = token
        token = ""
        pending = Task {
            defer { pending = nil }
            guard allowed, !Task.isCancelled else { return }
            do {
                let id = try await draft.create(in: model.store, token: key)
                guard allowed, !Task.isCancelled else { return }
                message = l("Draft created in Xero", "Rascunho criado no Xero") + " · " + id.uuidString
            } catch {
                guard allowed, !Task.isCancelled else { return }
                switch error {
                case XeroDraft.Failure.contact:
                    message = l(
                        "Check the active contact and client name. Nothing was created.",
                        "Confira o contato ativo e o nome do cliente. Nada foi criado.")
                case XeroDraft.Failure.duplicate:
                    message = l(
                        "That number already exists in Xero. No draft was sent.",
                        "Esse número já existe no Xero. Nenhum rascunho foi enviado.")
                case XeroDraft.Failure.uncertain:
                    message = l(
                        "Could not confirm creation. Look up this number in Xero before trying again.",
                        "Não foi possível confirmar a criação. Confira este número no Xero antes de tentar novamente."
                    )
                default:
                    message = l(
                        "Checks failed. Review permissions, IDs and invoice details. No draft was sent.",
                        "Falha nas verificações. Confira permissões, IDs e dados da fatura. Nenhum rascunho foi enviado."
                    )
                }
            }
            finished = true
        }
    }
}
