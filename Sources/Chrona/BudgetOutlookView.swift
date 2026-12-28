import ChronaCore
import SwiftUI

/// Refresh with the Professional ledger. No separate timer or background permission.
struct BudgetOutlookView: View {
    @ObservedObject var model: Monitor
    let projects: [Project]
    let warningsOnly: Bool
    @State private var forecast: [BudgetOutlook] = []
    @State private var expanded = false
    @State private var failed = false

    private struct Key: Equatable {
        let revision: Int
        let projects: [Project]
        let timer: String?
    }
    private var request: Key {
        Key(
            revision: model.revision, projects: projects.filter { ($0.budget ?? 0) > 0 },
            timer: model.workTimer?.id)
    }

    private func reload(_ key: Key) async {
        guard !Task.isCancelled, key == request else { return }
        forecast = []
        failed = false
        guard !key.projects.isEmpty else { return }
        let store = model.store
        do {
            let rows = try await store.budgetOutlook(projects: key.projects, excluding: key.timer)
            guard !Task.isCancelled, key == request else { return }
            forecast = warningsOnly ? rows.filter { $0.status != .within && $0.status != .missingRate } : rows
        } catch {
            if !Task.isCancelled, key == request { failed = true }
        }
    }

    private func money(_ amount: Decimal) -> String {
        amount.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD").locale(uiLocale))
    }
    private func state(_ row: BudgetOutlook) -> String {
        switch row.status {
        case .missingRate: l("Set a project rate", "Defina a tarifa do projeto")
        case .exceeded: l("Limit reached", "Limite atingido")
        case .risk: l("At risk", "Em risco")
        case .close: l("Near limit", "Perto do limite")
        case .within: l("Within budget", "Dentro do orçamento")
        }
    }
    private func row(_ value: BudgetOutlook) -> some View {
        let severe = value.status == .risk || value.status == .exceeded
        let color: Color = severe ? .rose : value.status == .within ? .sea : .quiet
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(value.id).font(.headline).lineLimit(1)
                Spacer()
                Text(state(value)).foregroundStyle(color).fontWeight(.medium)
            }
            if let hours = value.availableHours {
                Track(ratio: NSDecimalNumber(decimal: value.projected / value.budget).doubleValue, color: color)
                    .accessibilityHidden(true)
                Text(
                    [
                        l("Logged ", "Registrado ") + money(value.actual),
                        l("Projected ", "Projetado ") + money(value.projected),
                        l("Budget ", "Orçamento ") + money(value.budget),
                    ].joined(separator: "  ·  ")
                )
                .font(.callout).monospacedDigit()
                if let date = value.crossing {
                    hint(
                        l("First block reaching the limit starts ", "Primeiro bloco a atingir o limite começa em ")
                            + date.formatted(.dateTime.locale(uiLocale).day().month().hour().minute()))
                } else if value.status != .exceeded {
                    hint(
                        hours.formatted(.number.precision(.fractionLength(0...2)).locale(uiLocale))
                            + l(
                                " billable hours left before future work.",
                                " h faturáveis disponíveis antes do trabalho futuro."))
                }
            }
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder private var summary: some View {
        hint(
            l(
                "All saved billable time on this Mac, plus the next 30 days if every open local block is billable. Uses current rates. Excludes running timers and other people.",
                "Soma o histórico faturável deste Mac aos próximos 30 dias se todos os blocos locais em aberto forem faturáveis. Usa tarifas atuais e exclui cronômetros ativos e outras pessoas."
            ))
        ForEach(forecast) { value in row(value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !forecast.isEmpty {
                if warningsOnly {
                    DisclosureGroup(isExpanded: $expanded) {
                        VStack(alignment: .leading, spacing: 12) { summary }.padding(.top, 8)
                    } label: {
                        Label(
                            l("Budget alerts", "Alertas de orçamento") + " (\(forecast.count))",
                            systemImage: "exclamationmark.triangle"
                        ).font(.headline)
                    }.padding(14).surface()
                } else {
                    panel(l("Budget outlook · next 30 days", "Projeção de orçamento · próximos 30 dias")) {
                        summary
                    }
                }
            } else if failed {
                hint(l("Budget outlook unavailable.", "Projeção de orçamento indisponível."))
            }
        }.task(id: request) { await reload(request) }
    }
}
