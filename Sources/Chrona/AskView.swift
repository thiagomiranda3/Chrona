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
}
