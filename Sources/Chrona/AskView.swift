import ChronaCore
import SwiftUI

struct AskView: View {
    @ObservedObject var model: Monitor
    @State private var text = ""
    @State private var request: String?
    @State private var result = [(String, String)]()
    @State private var message = ""
    @FocusState private var focused: Bool
    private var examples: [String] {
        [
            l("How long did I use my Mac today?", "Quanto tempo usei o Mac hoje?"),
            l("Top apps last week", "Quais apps mais usei na semana passada?"),
            l("Top categories this month", "Categorias mais usadas neste mês"),
            l("Compare this week vs last week", "Compare esta semana vs semana passada"),
            l(
                "Am I using social media more than three months ago?",
                "Estou usando redes sociais mais do que há três meses?"),
        ]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel(l("Ask about app activity", "Consulte a atividade dos apps")) {
                HStack {
                    TextField(l("Time in Safari yesterday", "Quanto tempo no Safari ontem?"), text: $text)
                        .accessibilityLabel(l("Question about app time", "Pergunta sobre o tempo em apps"))
                        .textFieldStyle(.roundedBorder).focused($focused).onSubmit { request = text }
                    Button(l("Ask", "Perguntar")) { request = text }.disabled(text.isEmpty)
                }
                hint(
                    l(
                        "Use today, yesterday, this or last week or month. Questions stay on this Mac.",
                        "Use hoje, ontem, esta semana, semana passada, este mês ou mês passado. A consulta fica neste Mac."
                    ))
                ForEach(examples, id: \.self) { example in
                    Button(example) {
                        text = example
                        request = example
                    }.buttonStyle(.link)
                }
            }
            if let request {
                panel(request) {
                    Text(message).foregroundStyle(Color.quiet)
                    ForEach(result.indices, id: \.self) { i in
                        LabeledContent(result[i].0, value: result[i].1).monospacedDigit()
                    }
                }
            }
        }
        .onAppear { focused = true }
        .task(id: request) {
            result = []
            guard let request else { return }
            let db = model.store
            let apps = Array(model.apps.values)
            let aliases = Dictionary(
                uniqueKeysWithValues: Set(apps.map(\.category)).map { ($0, categoryName($0)) })
            if let comparison = HistoryComparison(request, apps: apps, aliases: aliases) {
                await compare(comparison, db: db)
                return
            }
            guard let question = HistoryQuestion(request, apps: Array(model.apps.values)) else {
                message = l(
                    "Try an example or use one exact app name and one period.",
                    "Use um exemplo ou o nome exato de um app e um período.")
                return
            }
            message = ""
            do {
                let report = try await Task.detached {
                    let filter: UsageFilter? = if case .app(let id) = question.subject { .app(id) } else { nil }
                    return try db.comparison(in: question.range, filter: filter)
                }.value
                guard !Task.isCancelled else { return }
                let style = Date.FormatStyle.dateTime.locale(uiLocale).day().month().year()
                message =
                    question.range.start.formatted(style) + " – "
                    + question.range.end.addingTimeInterval(-1).formatted(style)
                result = [("Total", report.total.elapsed)]
                switch question.subject {
                case .app(let id): result = [(model.apps[id]?.name ?? id, report.total.elapsed)]
                case .categories:
                    result += ranking(report.categories).prefix(10).map {
                        (categoryName($0.key), $0.value.elapsed)
                    }
                case .applications:
                    result += ranking(report.apps).prefix(10).map {
                        (model.apps[$0.key]?.name ?? $0.key, $0.value.elapsed)
                    }
                case .total: break
                }
            } catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }

    private func compare(_ comparison: HistoryComparison, db: Store) async {
        message = ""
        do {
            let (a, b) = try await Task.detached { try comparison.totals(db) }.value
            guard !Task.isCancelled, model.unlocked else { return }
            func label(_ range: DateInterval) -> String {
                let style = Date.FormatStyle.dateTime.locale(uiLocale).day().month(.abbreviated).year()
                let last = range.end.addingTimeInterval(-0.001)
                if Calendar.current.isDate(range.start, inSameDayAs: last) { return range.start.formatted(style) }
                return range.start.formatted(style) + " – " + last.formatted(style)
            }
            let absent = l("No records", "Sem registros")
            result = [
                (label(comparison.current), a?.elapsed ?? absent), (label(comparison.prior), b?.elapsed ?? absent),
            ]
            guard let a, let b else {
                message = l(
                    "A period has no recorded activity. A trend cannot be determined.",
                    "Um dos períodos ficou sem atividade registrada. Não há dados para comparar.")
                return
            }
            let delta = a - b
            let sign = delta < 0 ? "−" : delta > 0 ? "+" : ""
            var difference = sign + abs(delta).elapsed
            if b > 0 {
                difference +=
                    " (" + sign
                    + (abs(delta) / b).formatted(.percent.precision(.fractionLength(0...1)).locale(uiLocale)) + ")"
            }
            result.append((l("Change", "Variação"), difference))
            message = l(
                "Matched calendar periods through the same local cutoff. Only recorded use counts.",
                "Períodos comparados até o mesmo horário local. Só conta o uso registrado.")
        } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }
}
