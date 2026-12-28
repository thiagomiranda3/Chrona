import ChronaCore
import CryptoKit
import Security
import SwiftUI
import UniformTypeIdentifiers

private enum ReviewIdentity {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: ownID + ".professional.review",
            kSecAttrAccount as String: "local.v1", kSecAttrSynchronizable as String: false,
        ]
    }

    static func key(create: Bool = false) throws -> Curve25519.Signing.PrivateKey {
        var fields = query
        fields[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(fields as CFDictionary, &result)
        if code == errSecItemNotFound && create {
            let key = Curve25519.Signing.PrivateKey()
            var item = query
            item[kSecValueData as String] = key.rawRepresentation
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw HistoryError.disabled }
            return key
        }
        guard code == errSecSuccess, let bytes = result as? Data else { throw HistoryError.disabled }
        return try Curve25519.Signing.PrivateKey(rawRepresentation: bytes)
    }

    static func delete(_ identity: Data) throws {
        guard try key().publicKey.rawRepresentation == identity,
            SecItemDelete(query as CFDictionary) == errSecSuccess
        else { throw HistoryError.disabled }
    }
}

extension ReviewContact.Role {
    fileprivate var label: String {
        self == .approver ? l("Approver", "Aprovador") : l("Contributor", "Colaborador")
    }
}

struct SignedReviewView: View {
    @ObservedObject var model: Monitor
    let sheet: Timesheet
    let heading: String
    let workspace: String?
    @State private var identity: Data?
    @State private var contacts = [ReviewContact]()
    @State private var name = ""
    @State private var code = ""
    @State private var role: ReviewContact.Role = .contributor
    @State private var verified = false
    @State private var deleting = false
    @State private var received: SignedReview?
    @State private var source: ReviewContact?
    @State private var error = ""
    @State private var draft: SheetReview?
    @State private var managing = false

    private var available: Bool {
        model.professional && model.enabled && model.unlocked && !model.preview && !model.changingHistory
    }
    private var people: [ReviewContact] { contacts.filter { $0.workspace == workspace } }
    private var space: String {
        guard let workspace else { return l("All workspaces", "Todos os espaços") }
        return workspace.isEmpty ? l("Default", "Padrão") : workspace
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            hint(
                l(
                    "Exchange files privately. Signatures protect the workspace, title and daily totals for 30 days. Anyone with the file can read it.",
                    "Troque os arquivos em particular. As assinaturas vinculam espaço, título e totais diários por 30 dias. Qualquer pessoa com o arquivo pode lê-lo."
                ))
            if workspace == nil {
                Label(
                    l("Select one workspace above to continue.", "Selecione um espaço acima para continuar."),
                    systemImage: "building.2")
            } else if let identity {
                HStack {
                    Button(l("Open signed file…", "Abrir arquivo assinado…")) { open(identity) }
                    Spacer()
                    Text(space).fontWeight(.medium)
                }
                if let received, let source {
                    incoming(received, source)
                } else {
                    requests
                }
                Divider()
                DisclosureGroup(
                    l("Identity and contacts", "Identidade e contatos") + " · \(people.count)",
                    isExpanded: $managing
                ) {
                    addressBook(identity)
                }
            } else {
                hint(
                    l(
                        "Chrona stores a signing key in this Mac’s Keychain. Verify each other’s public keys independently before granting access.",
                        "O Chrona guarda uma chave de assinatura nas Chaves deste Mac. Confira as chaves públicas por outro canal antes de autorizar."
                    ))
                Button(l("Create or load identity", "Criar ou carregar identidade")) {
                    attempt {
                        identity = try ReviewIdentity.key(create: true).publicKey.rawRepresentation
                        managing = people.isEmpty
                    }
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
        }
        .disabled(!available)
        .onAppear {
            if available { attempt {} }
            #if DEBUG
                if model.preview {
                    identity = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
                    managing = true
                }
            #endif
        }
        .confirmationDialog(
            l(
                "Delete this signing key permanently? You will lose access to previous requests.",
                "Apagar esta chave de assinatura para sempre? Você perderá o acesso aos pedidos anteriores."),
            isPresented: $deleting, titleVisibility: .visible
        ) {
            Button(l("Delete key", "Apagar chave"), role: .destructive) {
                attempt {
                    guard let identity else { return }
                    try ReviewIdentity.delete(identity)
                    self.identity = nil
                    clear()
                }
            }
        }
    }

    private func addressBook(_ identity: Data) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(l("Your public key", "Sua chave pública")).fontWeight(.medium)
            Text(identity.base64EncodedString()).font(.system(.caption, design: .monospaced)).textSelection(
                .enabled)
            ForEach(people) { person in
                HStack {
                    VStack(alignment: .leading) {
                        Text(person.name + " · " + person.role.label)
                        Text(person.key.base64EncodedString()).font(.caption).textSelection(.enabled)
                    }
                    Spacer()
                    Button(l("Revoke", "Revogar"), role: .destructive) {
                        attempt {
                            try model.store.authorizeReview(person, removing: true)
                            clear()
                        }
                    }
                }
            }
            HStack {
                TextField(l("Contact name", "Nome do contato"), text: $name)
                Picker(l("Role", "Função"), selection: $role) {
                    Text(ReviewContact.Role.contributor.label).tag(ReviewContact.Role.contributor)
                    Text(ReviewContact.Role.approver.label).tag(ReviewContact.Role.approver)
                }.fixedSize()
            }
            TextField(l("Their public key", "Chave pública do contato"), text: $code)
            Toggle(
                l("I verified the full key with this person", "Conferi a chave completa com esta pessoa"),
                isOn: $verified
            )
            .onChange(of: code) { verified = false }.onChange(of: name) { verified = false }.onChange(of: role) {
                verified = false
            }
            HStack {
                Button(l("Authorize", "Autorizar") + " · " + space) {
                    attempt {
                        guard verified, let workspace else { throw HistoryError.invalid }
                        let contact = try ReviewContact(workspace: workspace, name: name, role: role, code: code)
                        guard contact.key != identity else { throw HistoryError.invalid }
                        try model.store.authorizeReview(contact)
                        verified = false
                        code = ""
                        name = ""
                        managing = false
                    }
                }.disabled(!verified || name.isEmpty || code.isEmpty)
                Spacer()
                Button(l("Delete my key…", "Apagar minha chave…"), role: .destructive) { deleting = true }
            }
        }.padding(.top, 6).textFieldStyle(.roundedBorder)
    }

    @ViewBuilder private var requests: some View {
        if let draft {
            details(draft)
            HStack {
                Menu(l("Sign request for…", "Assinar pedido para…")) {
                    ForEach(people.filter { $0.role == .approver }) { contact in
                        Button(contact.name) {
                            save { key in try model.store.requestReview(draft, from: contact, key: key) }
                        }
                    }
                }.fixedSize()
                Button(l("Cancel", "Cancelar")) { clear() }
            }
        } else if people.contains(where: { $0.role == .approver }) {
            Button(l("Preview totals for signature", "Conferir totais para assinar")) {
                attempt { draft = try SheetReview(sheet, title: heading) }
            }.disabled(sheet.rows.isEmpty)
        } else {
            hint(
                l(
                    "Add an approver to request a decision. Add a contributor to review their hours.",
                    "Adicione um aprovador para solicitar uma decisão. Adicione um colaborador para revisar suas horas."
                ))
        }
    }

    private func details(_ sheet: SheetReview) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sheet.title).font(.headline)
            hint(l("Date · total · billable", "Data · total · faturável"))
            ScrollView {
                LazyVStack(alignment: .leading) {
                    ForEach(sheet.days, id: \.date) { day in
                        let total = Double(day.milliseconds) / 1000
                        let billable = Double(day.billable) / 1000
                        Text("\(day.date)  ·  \(total.preciseElapsed)  ·  \(billable.preciseElapsed)")
                            .monospacedDigit()
                    }
                }
            }.frame(height: min(150, CGFloat(sheet.days.count * 24)))
        }
    }

    @ViewBuilder private func incoming(_ item: SignedReview, _ person: ReviewContact) -> some View {
        Label(person.name + " · " + displayDate(item.created), systemImage: "checkmark.seal")
        details(item.sheet)
        if item.decision == .pending {
            HStack {
                Button(l("Sign approval…", "Assinar aprovação…")) { reply(item, .approved) }
                Button(l("Request changes…", "Pedir ajustes…")) { reply(item, .changes) }
            }
        } else {
            if (try? SheetReview(sheet, title: heading).matches(item.sheet)) != true {
                Text(
                    l(
                        "These totals or title differ from your current selection.",
                        "Os totais ou o título divergem da seleção atual.")
                ).foregroundStyle(Color.rose)
            }
            Text(
                item.decision == .approved
                    ? l("Approved as shown", "Aprovado conforme exibido")
                    : l("Changes requested", "Ajustes solicitados"))
        }
        Button(l("Close review", "Fechar revisão")) { clear() }
    }

    private func clear() {
        draft = nil
        received = nil
        source = nil
        error = ""
    }

    private func attempt(_ action: () throws -> Void) {
        guard available else { return }
        error = ""
        do {
            try action()
            contacts = try model.store.reviewContacts()
        } catch {
            self.error = l(
                "Unable to continue. Check the keys, workspace, role and request date.",
                "Não foi possível continuar. Confira as chaves, o espaço, a função e a data do pedido.")
        }
    }

    private func open(_ identity: Data) {
        guard available else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        clear()
        attempt {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let review = try SignedReview.read(file.read(upToCount: 1_500_001) ?? Data())
            guard review.workspace == workspace else { throw HistoryError.invalid }
            source = try model.store.reviewSource(review, own: identity)
            try model.store.audit(.signedReview)
            received = review
        }
    }

    private func reply(_ item: SignedReview, _ decision: SheetReview.Decision) {
        save { key in try model.store.signReview(item, as: decision, key: key) }
    }

    private func save(_ make: (Curve25519.Signing.PrivateKey) throws -> SignedReview) {
        attempt {
            try saveDocument("Chrona-Signed.json", type: .json) {
                guard available else { throw HistoryError.disabled }
                let key = try ReviewIdentity.key()
                guard key.publicKey.rawRepresentation == identity, available else { throw HistoryError.disabled }
                let review = try make(key)
                guard review.workspace == workspace else { throw HistoryError.invalid }
                try model.store.audit(.signedReview)
                return try review.data
            }
        }
    }
}
