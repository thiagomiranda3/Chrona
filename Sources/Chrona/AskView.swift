import ChronaCore
import SwiftUI

private func askRange(_ period: DateInterval) -> String {
    if period.start == Date(timeIntervalSince1970: 0) {
        return l("All retained history", "Todo o histórico disponível")
    }
    let last = max(period.start, period.end.addingTimeInterval(-0.001))
    let first = studioDate(period.start)
    return Calendar.current.isDate(period.start, inSameDayAs: last) ? first : first + " – " + studioDate(last)
}

struct AskView: View {
    @ObservedObject var model: Monitor
    private struct Answer: Identifiable {
        let id = UUID()
        let question: String
        let context: HistoryQuestion
        let prior: DateInterval?
        let message: String
        let values: [(String, String)]
        var shares: [Double] = []
    }
    @State private var text = ""
    @State private var request = ""
    @State private var requestID: UUID?
    @State private var answers = [Answer]()
    @State private var error = ""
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
    private func ask(_ value: String) {
        let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        error = ""
        request = input
        requestID = UUID()
        text = ""
        focused = true
    }
    private func clear() {
        requestID = nil
        request = ""
        answers = []
        error = ""
        text = ""
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel(l("Ask about app activity", "Consulte a atividade dos apps")) {
                HStack {
                    TextField(l("Time in Safari yesterday", "Quanto tempo no Safari ontem?"), text: $text)
                        .accessibilityLabel(l("Question about app time", "Pergunta sobre o tempo em apps"))
                        .textFieldStyle(.roundedBorder).focused($focused).onSubmit { ask(text) }
                    Button(l("Ask", "Perguntar")) { ask(text) }.disabled(text.isEmpty)
                    if !answers.isEmpty || requestID != nil || !error.isEmpty {
                        Button(l("Clear", "Limpar")) { clear() }
                    }
                }
                if requestID != nil { ProgressView().controlSize(.small) }
                if !error.isEmpty { hint(error) }
                if answers.isEmpty {
                    hint(
                        l(
                            "Try a date (YYYY-MM-DD), a year, last 7, 30 or 90 days, or all time. Private and ignored apps are excluded.",
                            "Use uma data (AAAA-MM-DD), um ano, últimos 7, 30 ou 90 dias ou todo o histórico. Apps privados e ignorados ficam de fora."
                        ))
                    ForEach(examples, id: \.self) { example in
                        Button(example) { ask(example) }.buttonStyle(.link)
                    }
                } else {
                    HStack {
                        ForEach(
                            [
                                l("And yesterday?", "E ontem?"), l("Last 30 days", "Últimos 30 dias"),
                                l("All time", "Todo o histórico"), l("Top apps", "Apps mais usados"),
                            ], id: \.self
                        ) { example in
                            Button(example) { ask(example) }.controlSize(.small)
                        }
                    }
                    hint(
                        l(
                            "Keep the subject or the dates. Only the last five answers stay here, until you leave.",
                            "Mantenha o assunto ou as datas. As cinco últimas respostas ficam aqui até você sair.")
                    )
                }
            }
            ForEach(answers) { answer in
                panel(answer.question) {
                    hint(answer.message)
                    ForEach(answer.values.indices, id: \.self) { i in
                        HStack(spacing:14) {
                            if i > 0 && answer.shares.indices.contains(i-1) {
                                Text(answer.values[i].0).lineLimit(1).frame(width:130,alignment:.leading)
                                Track(ratio:answer.shares[i-1],color:.sea).accessibilityHidden(true)
                                Text(answer.shares[i-1].formatted(.percent.precision(.fractionLength(0)).locale(uiLocale))).foregroundStyle(Color.quiet).frame(width:46,alignment:.trailing)
                            } else {
                                Text(answer.values[i].0)
                                Spacer()
                            }
                            Text(answer.values[i].1).fontWeight(.medium).frame(minWidth:76,alignment:.trailing)
                        }.monospacedDigit().accessibilityElement(children:.combine)
                    }
                    HistorySources(
                        store: model.store, range: answer.context.range, filter: answer.context.subject.filter)
                    if let prior = answer.prior {
                        HistorySources(store: model.store, range: prior, filter: answer.context.subject.filter)
                    }
                }
            }
        }
        .task {
            focused = true
            #if DEBUG
                if model.preview, let input = ProcessInfo.processInfo.environment["CHRONA_ASK"] {
                    try? await Task.sleep(for: .milliseconds(100))
                    ask(input == "demo" ? examples[1] : input)
                }
            #endif
        }
        .onChange(of: model.apps) { _, _ in clear() }
        .onChange(of: model.unlocked) { _, _ in clear() }
        .onChange(of: model.changingHistory) { _, _ in clear() }
        .onDisappear { clear() }
        .task(id: requestID) { [id = requestID] in
            guard let id, requestID == id, model.unlocked else { return }
            let input = request
            defer { if requestID == id { requestID = nil } }
            do {
                let answer = try await reply(input)
                guard id == requestID, !Task.isCancelled, model.unlocked else { return }
                if let answer {
                    answers = [answer] + answers.prefix(4)
                } else {
                    text = input
                    error = l(
                        "Use an exact app or category name, or try a different period.",
                        "Use o nome exato do app ou da categoria ou tente outro período.")
                }
            } catch {
                if !Task.isCancelled && id == requestID { self.error = error.localizedDescription }
            }
        }
    }

    private func reply(_ input: String) async throws -> Answer? {
        let db = model.store
        let apps = Array(model.apps.values)
        let aliases = Dictionary(uniqueKeysWithValues: Set(apps.map(\.category)).map { ($0, categoryName($0)) })
        if let comparison = HistoryComparison(input, apps: apps, aliases: aliases) {
            let task = Task.detached { try comparison.totals(db) }
            let (a, b) = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            return compare(input, comparison, a, b)
        }
        guard let question = HistoryQuestion(input, apps: apps, previous: answers.first?.context, aliases: aliases)
        else { return nil }
        let task = Task.detached {
            try db.comparison(in: question.range, filter: question.subject.filter, visibleOnly: true)
        }
        let report = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        let total = report.total > 0 ? report.total.elapsed : l("No records", "Sem registros")
        var rows = [("Total", total)]
        var shares = [Double]()
        switch question.subject {
        case .app(let id): rows = [(model.apps[id]?.name ?? id, total)]
        case .category(let key): rows = [(categoryName(key), total)]
        case .categories:
            let items = ranking(report.categories).prefix(10)
            shares = items.map { $0.value / report.total }
            rows += items.map { (categoryName($0.key), $0.value.elapsed) }
        case .applications:
            let items = ranking(report.apps).prefix(10)
            shares = items.map { $0.value / report.total }
            rows += items.map { (model.apps[$0.key]?.name ?? $0.key, $0.value.elapsed) }
        case .total: break
        }
        return Answer(
            question: input, context: question, prior: nil, message: askRange(question.range), values: rows,shares:shares)
    }

    private func compare(_ input: String, _ comparison: HistoryComparison, _ a: Double?, _ b: Double?) -> Answer {
        let absent = l("No records", "Sem registros")
        var rows = [
            (askRange(comparison.current), a?.elapsed ?? absent),
            (askRange(comparison.prior), b?.elapsed ?? absent),
        ]
        var message = l(
            "A period has no recorded activity. A trend cannot be determined.",
            "Um dos períodos ficou sem atividade registrada. Não há dados para comparar.")
        if let a, let b {
            let delta = a - b
            let sign = delta < 0 ? "−" : delta > 0 ? "+" : ""
            var difference = sign + abs(delta).elapsed
            if b > 0 {
                difference +=
                    " (" + sign
                    + (abs(delta) / b).formatted(.percent.precision(.fractionLength(0...1)).locale(uiLocale)) + ")"
            }
            rows.append((l("Change", "Variação"), difference))
            message = l(
                "Matched periods through the same local cutoff. Only recorded use counts.",
                "Períodos comparados até o mesmo horário local. Só conta o uso registrado.")
        }
        let context = HistoryQuestion(range: comparison.current, filter: comparison.filter)
        return Answer(question: input, context: context, prior: comparison.prior, message: message, values: rows)
    }
}

struct HistorySources: View {
    let store: Store
    let range: DateInterval
    let filter: UsageFilter?
    @State private var expanded = false
    @State private var before: Date?
    @State private var rows = [HistoryEvidence]()
    @State private var busy = false
    @State private var more = false
    @State private var error = ""
    var body: some View {
        DisclosureGroup(l("Source records", "Registros usados") + " · " + askRange(range), isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows) { row in
                    HStack {
                        Text(row.name).lineLimit(1)
                        Spacer()
                        Text(row.start.formatted(.dateTime.locale(uiLocale).day().month().year().hour().minute()))
                            .foregroundStyle(Color.quiet)
                        Text(row.end.timeIntervalSince(row.start).elapsed)
                    }.monospacedDigit()
                }
                if busy {
                    ProgressView().controlSize(.small)
                } else if !error.isEmpty {
                    hint(error)
                } else if rows.isEmpty {
                    hint(l("No records", "Sem registros"))
                } else if more {
                    Button(l("Show older", "Ver anteriores")) { before = rows.last?.start }
                }
            }.padding(.top, 8)
                .task(id: before) {
                    guard expanded else { return }
                    busy = true
                    defer { busy = false }
                    let db = store
                    let end = before
                    do {
                        let task = Task.detached { [range, filter] in
                            try db.evidence(in: range, filter: filter, before: end)
                        }
                        let page = try await withTaskCancellationHandler {
                            try await task.value
                        } onCancel: {
                            task.cancel()
                        }
                        guard !Task.isCancelled else { return }
                        if end == nil { rows = [] }
                        rows += page
                        more = page.count == 25
                    } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
                }
        }.onChange(of: expanded) { _, open in
            if !open {
                rows = []
                before = nil
                error = ""
                more = false
            }
        }
    }
}
