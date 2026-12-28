import ChronaCore
import SwiftUI

struct LinearDirectoryView: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var query = ""
    @State private var response: LinearDirectory?
    @State private var selected = Set<String>()
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    private var allowed: Bool {
        model.professional && model.unlocked && model.enabled && !model.changingHistory
            && !model.hub.locked && !model.preview
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(l("People from Linear", "Pessoas do Linear"), systemImage: "person.2")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let response {
                review(response)
            } else {
                hint(
                    l(
                        "Use a read-only personal key. Checking sends it and page cursors to api.linear.app. Chrona reads the workspace name, display names, IDs and account status. No local roster or time entries are sent.",
                        "Use uma chave pessoal de leitura. A consulta envia a chave e os cursores de página para api.linear.app e lê o espaço, nomes de exibição, IDs e estado das contas. A equipe e as horas locais ficam no Mac."
                    ))
                SecureField(l("Personal API key", "Chave pessoal da API"), text: $token)
                    .accessibilityLabel(l("Personal API key", "Chave pessoal da API"))
                    .textFieldStyle(.roundedBorder).disabled(pending != nil)
                hint(
                    l(
                        "The key is discarded after this check. Review the names before saving. Guests, apps and your own account are excluded.",
                        "A chave é descartada após a consulta. Revise os nomes antes de salvar. Convidados, apps e sua conta ficam de fora."
                    ))
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Button(l("Cancel", "Cancelar")) {
                    clear()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                Spacer()
                if let response {
                    Text("\(selected.count) / \(response.remaining)").monospacedDigit()
                        .accessibilityLabel(
                            l(
                                "\(selected.count) selected, \(response.remaining) slots",
                                "\(selected.count) selecionados, \(response.remaining) vagas"))
                    Button(l("Add selected", "Adicionar seleção")) { save(response) }
                        .buttonStyle(.borderedProminent).disabled(selected.isEmpty || !allowed)
                } else if pending != nil {
                    ProgressView().controlSize(.small)
                } else {
                    Button(l("Check names", "Consultar nomes")) { check() }
                        .buttonStyle(.borderedProminent).disabled(!allowed || token.isEmpty)
                }
            }
        }.padding(20).frame(width: 510).background(Color.surface)
            .onChange(of: allowed) {
                if !allowed {
                    clear()
                    dismiss()
                }
            }.onDisappear { clear() }
            #if DEBUG
                .onAppear {
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_DIRECTORY"] == "review" {
                        response = .preview(roster: book.roster)
                    }
                }
            #endif
    }

    @ViewBuilder private func review(_ directory: LinearDirectory) -> some View {
        let rows = directory.rows.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        Text(verbatim: directory.workspace).font(.headline).lineLimit(2).help(directory.workspace)
        TextField(l("Find a person", "Buscar pessoa"), text: $query).textFieldStyle(.roundedBorder)
            .accessibilityLabel(l("Find a person", "Buscar pessoa"))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if rows.isEmpty {
                    Text(l("No matching people.", "Nenhuma pessoa encontrada."))
                }
                ForEach(rows) { row in
                    HStack {
                        Toggle(isOn: choice(row.id)) {
                            Text(verbatim: row.name).fixedSize(horizontal: false, vertical: true)
                        }
                        .disabled(
                            row.status != .available
                                || (selected.count >= directory.remaining && !selected.contains(row.id)))
                        Spacer()
                        if row.status != .available {
                            Text(
                                row.status == .existing
                                    ? l("Already added", "Já adicionada") : l("Name conflict", "Nome repetido")
                            )
                            .foregroundStyle(.secondary).fixedSize()
                        }
                    }
                }
            }.padding(6)
        }.frame(height: 176)
        hint(
            l(
                "Saves selected names and hashed IDs locally. Each starts at 8 hours Monday through Friday. Edit capacity after adding. No invitations or access rights.",
                "Salva nomes selecionados e hashes dos IDs no Mac. A capacidade inicial é de 8 h por dia útil, de segunda a sexta. Você pode ajustá-la depois. Sem convites ou permissões."
            ))
    }
    private func choice(_ id: String) -> Binding<Bool> {
        Binding(
            get: { selected.contains(id) },
            set: { on in
                if on { selected.insert(id) } else { selected.remove(id) }
            })
    }
    private func clear() {
        pending?.cancel()
        pending = nil
        token = ""
        response = nil
        selected.removeAll()
        query = ""
    }
    private func check() {
        guard allowed, pending == nil, !token.isEmpty else { return }
        let key = token
        token = ""
        message = ""
        pending = Task {
            defer { pending = nil }
            guard allowed, !Task.isCancelled else { return }
            do {
                let result = try await LinearDirectory.read(in: model.store, token: key)
                guard allowed, !Task.isCancelled else { return }
                response = result
            } catch {
                guard allowed, !Task.isCancelled else { return }
                message = l(
                    "Unable to load the directory. Check the key, connection and roster.",
                    "Não foi possível carregar a lista. Confira a chave, a conexão e a equipe.")
            }
        }
    }
    private func save(_ directory: LinearDirectory) {
        guard allowed, pending == nil, !selected.isEmpty else { return }
        do {
            try model.updateBusiness(book) { try directory.add(selected, to: &$0) }
            dismiss()
        } catch {
            message = l(
                "The roster could not be updated. Reopen and check again.",
                "Não foi possível atualizar a equipe. Reabra e consulte novamente.")
        }
    }
}
