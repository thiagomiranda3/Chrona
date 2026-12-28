import ChronaCore
import SwiftUI

extension ReadScope {
    var label: String {
        switch self {
        case .totals: l("Usage totals", "Totais de uso")
        case .applications: l("App names and IDs", "Nomes e IDs de apps")
        case .calendar: l("Dates, weekdays and hours", "Datas, dias da semana e horas")
        case .categories: l("Category names", "Nomes das categorias")
        }
    }
}

struct ClientSettings: View {
    @ObservedObject var model: Monitor
    @State private var grants = [LocalGrant]()
    @State private var log = [AccessEvent]()
    @State private var name = ""
    @State private var scopes: Set<ReadScope> = [.totals]
    @State private var days = 7
    @State private var lifetime = 30
    @State private var key = ""
    @State private var creating = false
    @State private var reveal = false
    @State private var message = ""
    @State private var confirming = false
    func refresh() {
        model.attempt {
            grants = try model.store.clients()
            log = try model.store.accesses()
        }
    }
    func revoke(_ id: UUID?) {
        model.attempt {
            try model.store.revoke(id)
            key = ""
            reveal = false
            refresh()
        }
    }
    var body: some View {
        Section(l("Local API & extensions", "API local e extensões")) {
            HStack {
                Label(model.mode.title, systemImage: model.mode.symbol)
                Spacer()
                Button(l("New permission…", "Nova permissão…")) { creating.toggle() }
                    .disabled(!key.isEmpty || model.preview)
            }
            hint(
                l(
                    "Excludes ignored and anonymous apps. A key lets any holder query this mode, even when the dashboard is locked or Chrona is closed. Keep it private. Extensions run outside Chrona and can forward results.",
                    "Exclui apps ignorados e anônimos. Quem tiver a chave pode consultar este modo mesmo com o painel bloqueado ou o Chrona fechado. Guarde a chave. Extensões externas podem enviar os resultados a terceiros."
                ))
            if creating { composer }
            if !key.isEmpty {
                Toggle(l("Reveal key once", "Exibir a chave agora"), isOn: $reveal)
                if reveal { Text(key).font(.caption.monospaced()).textSelection(.enabled) }
                Button(l("I saved the key · hide permanently", "Guardei a chave · ocultar de vez")) {
                    reveal = false
                    key = ""
                }
            }
            ForEach(grants) { grant in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(grant.name).bold()
                        Spacer()
                        Button(l("Revoke", "Revogar"), role: .destructive) { revoke(grant.id) }
                    }
                    Text(grant.scopes.map(\.label).sorted().joined(separator: " · ")).font(.caption)
                    hint(
                        "\(grant.days)" + l(" days of history · Expires ", " dias de histórico · Expira em ")
                            + grant.expires.formatted())
                }
            }
            if !grants.isEmpty {
                Button(l("Revoke all keys…", "Revogar todas as chaves…"), role: .destructive) { confirming = true }
                    .confirmationDialog(
                        l("Revoke all keys for this mode?", "Revogar todas as chaves deste modo?"),
                        isPresented: $confirming, titleVisibility: .visible
                    ) {
                        Button(l("Revoke all", "Revogar todas"), role: .destructive) { revoke(nil) }
                    }
            }
            DisclosureGroup(l("Command line", "Linha de comando")) {
                Text(
                    Bundle.main.bundleURL.appending(path: "Contents/Helpers/chrona-mcp").path + " --cli total"
                        + (model.professional ? " --professional" : "")
                )
                .textSelection(.enabled).font(.caption.monospaced())
                hint(
                    l(
                        "Supply the key via standard input. Use --cli --help to see options.",
                        "Forneça a chave pela entrada padrão. Use --cli --help para ver as opções."))
            }
            DisclosureGroup(l("Access log", "Registro de acessos") + " · \(log.count)") {
                HStack {
                    Button(l("Refresh", "Atualizar")) { refresh() }
                    Button(l("Clear log", "Limpar registro"), role: .destructive) {
                        model.attempt {
                            try model.store.set("access.v1", [AccessEvent]())
                            refresh()
                        }
                    }.disabled(log.isEmpty)
                }
                ForEach(log) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.client + " · " + entry.operation + " · " + entry.date.formatted())
                        hint(entry.permissions.joined(separator: " · "))
                    }
                }
            }
        }
        .onAppear {
            refresh()
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_CLIENT"] == "1" { creating = true }
            #endif
        }.onDisappear {
            key = ""
            reveal = false
        }
    }
    @ViewBuilder var composer: some View {
        TextField(l("Extension name", "Nome da extensão"), text: $name)
        ForEach(ReadScope.allCases, id: \.rawValue) { scope in
            Toggle(
                scope.label,
                isOn: Binding(
                    get: { scopes.contains(scope) },
                    set: { value in
                        if value { scopes.insert(scope) } else { scopes.remove(scope) }
                    })
            ).disabled(scope == .totals)
        }
        Picker(l("History window", "Histórico disponível"), selection: $days) {
            ForEach([1, 7, 30, 90, 365, 3650], id: \.self) { Text("\($0)" + ($0 == 1 ? l(" day", " dia") : l(" days", " dias"))).tag($0) }
        }
        Picker(l("Key expires in", "A chave expira em"), selection: $lifetime) {
            ForEach([1, 7, 30, 90, 365], id: \.self) { Text("\($0)" + ($0 == 1 ? l(" day", " dia") : l(" days", " dias"))).tag($0) }
        }
        Button(l("Authorize and create key", "Autorizar e criar chave")) {
            do {
                key = try model.store.grant(name, scopes: scopes, days: days, lifetime: lifetime)
                name = ""
                scopes = [.totals]
                days = 7
                lifetime = 30
                creating = false
                message = ""
                refresh()
            } catch {
                message = l(
                    "Choose a unique name with up to 60 characters. Limit of 50 active keys.",
                    "Escolha um nome único de até 60 caracteres. Limite de 50 chaves ativas.")
            }
        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.preview)
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
    }
}
