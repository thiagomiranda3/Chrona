import ChronaCore
import SwiftUI

private func askRange(_ period: DateInterval) -> String {
    if period.start == Date(timeIntervalSince1970: 0) {
        return l("All retained history", "Todo o histórico disponível")
    }
    let last = max(period.start, period.end.addingTimeInterval(-0.001))
    let first = studioDate(period.start)
    let calendar = Calendar.current
    if calendar.dateInterval(of: .day, for: period.start) == period { return first }
    if period.duration <= 48 * 3600 {
        func time(_ date: Date) -> String {
            date.formatted(.dateTime.locale(uiLocale).hour().minute().timeZone(.specificName(.short)))
        }
        let endDate = calendar.isDate(period.start, inSameDayAs: period.end) ? "" : studioDate(period.end) + " · "
        return first + " · " + time(period.start) + " – " + endDate + time(period.end)
    }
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
        var details: [HistoryQuestion.Subject] = []
    }
    @State private var datesVisible = false
    @State private var text = ""
    @State private var request = ""
    @State private var requestID: UUID?
    @State private var selection: HistoryQuestion?
    @State private var answers = [Answer]()
    @State private var error = ""
    @FocusState private var focused: Bool
    private var examples: [String] {
        [
            l("How long did I use my Mac today?", "Quanto tempo usei o Mac hoje?"),
            l("Top apps yesterday evening", "Apps mais usados ontem à noite"),
            l("Total last 24 hours", "Tempo total nas últimas 24 horas"),
            l("Top apps last week", "Quais apps mais usei na semana passada?"),
            l("Top categories this month", "Categorias mais usadas neste mês"),
            l("Top tags last week", "Etiquetas mais usadas na semana passada"),
            l("Compare this week vs last week", "Compare esta semana vs semana passada"),
            l(
                "Am I using social media more than three months ago?",
                "Estou usando redes sociais mais do que há três meses?"),
        ]
            + (model.professional || !model.projects.isEmpty
                ? [
                    l("Top projects last week", "Projetos mais usados na semana passada"),
                ] : [])
    }
    private func ask(_ value: String, selected: HistoryQuestion? = nil) {
        let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        error = ""
        request = input
        selection = selected
        datesVisible = false
        requestID = UUID()
        text = ""
        focused = true
    }
    private func clear() {
        datesVisible = false
        requestID = nil
        selection = nil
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
                    Toggle(isOn: $datesVisible) {
                        Label(l("Choose dates", "Escolher datas"), systemImage: "calendar")
                    }.toggleStyle(.button).labelStyle(.iconOnly)
                        .help(l("Choose dates", "Escolher datas"))
                    Button(l("Ask", "Perguntar")) { ask(text) }.disabled(text.isEmpty)
                    if !answers.isEmpty || requestID != nil || !error.isEmpty {
                        Button(l("Clear", "Limpar")) { clear() }
                    }
                }
                if datesVisible {
                    QuestionDates { interval in
                        let subject = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let base = subject.isEmpty && answers.isEmpty ? "Total" : subject
                        text = base.isEmpty ? interval : base + " " + interval
                        datesVisible = false
                        focused = true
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
                    if !model.projects.isEmpty {
                        hint(l("Combine an app, tag or category with a project, like “Safari in project Design today”.",
                               "Combine app, etiqueta ou categoria com projeto, como “Safari no projeto Design hoje”."))
                    }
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
                        if i > 0, answer.details.indices.contains(i - 1) {
                            Button {
                                let selected = HistoryQuestion(
                                    range: answer.context.range, subject: answer.details[i - 1])
                                ask(answer.values[i].0, selected: selected)
                            } label: {
                                answerRow(answer, index: i)
                            }
                            .buttonStyle(HoverButton(radius: 6))
                            .accessibilityHint(
                                l(
                                    "Inspect this item for the same period.",
                                    "Ver este item no mesmo período."))
                        } else {
                            answerRow(answer, index: i)
                        }
                    }
                    if answer.context.range.duration > 3600 {
                        chart(answer.context, compares: answer.prior != nil)
                    }
                    if let prior = answer.prior, prior.duration > 3600 {
                        chart(HistoryQuestion(range: prior, subject: answer.context.subject), compares: true)
                    }
                    HistorySources(
                        store: model.store, range: answer.context.range, filter: answer.context.subject.filter,
                        project: answer.context.subject.projectID)
                    if let prior = answer.prior {
                        HistorySources(
                            store: model.store, range: prior, filter: answer.context.subject.filter,
                            project: answer.context.subject.projectID)
                    }
                }
            }
        }
        .task {
            focused = true
            #if DEBUG
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_ASK_DATES"] != nil {
                    try? await Task.sleep(for: .milliseconds(100))
                    datesVisible = true
                } else if model.preview, let input = ProcessInfo.processInfo.environment["CHRONA_ASK"] {
                    try? await Task.sleep(for: .milliseconds(100))
                    ask(input == "demo" ? examples[1] : input)
                }
            #endif
        }
        .onChange(of: model.apps) { _, _ in clear() }
        .onChange(of: model.projects) { _, _ in clear() }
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
                        "Try an app, category, “tag” or “project” followed by a name, or a different period.",
                        "Tente um app, categoria, “etiqueta” ou “projeto” seguido do nome ou outro período.")
                }
            } catch {
                if !Task.isCancelled && id == requestID { self.error = error.localizedDescription }
            }
        }
    }

    private func chart(_ context: HistoryQuestion, compares: Bool) -> some View {
        AnswerChart(store: model.store, question: context, preview: model.preview, compares: compares) { span in
            let label: String
            switch context.subject {
            case .applications: label = l("Apps", "Apps")
            case .categories: label = l("Categories", "Categorias")
            case .tags: label = l("Tags", "Etiquetas")
            case .projects: label = l("Projects", "Projetos")
            default: label = l("Selected period", "Período selecionado")
            }
            ask(label, selected: HistoryQuestion(range: span, subject: context.subject))
        }
    }

    private func answerRow(_ answer: Answer, index: Int) -> some View {
        let pair = answer.values[index]
        return HStack(spacing: 12) {
            if index > 0, answer.shares.indices.contains(index - 1) {
                let share = answer.shares[index - 1]
                Text(pair.0).lineLimit(1).frame(width: 130, alignment: .leading)
                Track(ratio: share, color: .sea).accessibilityHidden(true)
                Text(share.formatted(.percent.precision(.fractionLength(0)).locale(uiLocale)))
                    .foregroundStyle(Color.quiet).frame(width: 46, alignment: .trailing)
            } else {
                Text(pair.0)
                Spacer()
            }
            Text(pair.1).fontWeight(.medium).frame(minWidth: 76, alignment: .trailing)
            if index > 0, answer.details.indices.contains(index - 1) {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
                    .accessibilityHidden(true)
            }
        }.monospacedDigit().padding(.vertical, 3).contentShape(Rectangle())
            .accessibilityElement(children: .combine)
    }

    private func reply(_ input: String) async throws -> Answer? {
        let db = model.store
        let apps = Array(model.apps.values)
        let aliases = Dictionary(uniqueKeysWithValues: Set(apps.map(\.category)).map { ($0, categoryName($0)) })
        if selection == nil,
            let comparison = HistoryComparison(input, apps: apps, projects: model.projects, aliases: aliases)
        {
            let task = Task.detached { try comparison.totals(db) }
            let (a, b) = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            return compare(input, comparison, a, b)
        }
        guard
            let question = selection
                ?? HistoryQuestion(
                    input, apps: apps, projects: model.projects, previous: answers.first?.context, aliases: aliases
                )
        else { return nil }
        let task = Task.detached {
            try db.comparison(
                in: question.range, filter: question.subject.filter, visibleOnly: true,
                includeTags: question.subject == .tags, includeProjects: question.subject == .projects,
                project: question.subject.projectID)
        }
        let report = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        let total = report.total > 0 ? report.total.elapsed : l("No records", "Sem registros")
        var rows = [("Total", total)]
        var shares = [Double]()
        var links = [HistoryQuestion.Subject]()
        var message = askRange(question.range)
        func label(_ project: String) -> String {
            project.isEmpty ? l("No project", "Sem projeto") : l("Project", "Projeto") + " · " + project
        }
        if question.subject == .projects || question.subject.projectID != nil {
            message +=
                " · "
                + l(
                    "Foreground app time only. Task timers are excluded.",
                    "Só o uso de apps em primeiro plano. Cronômetros de tarefas ficam de fora.")
        }
        switch question.subject {
        case .projects:
            let items = ranking(report.projects).prefix(10)
            shares = items.map { $0.value / report.total }
            links = items.map { .project($0.key) }
            rows += items.map { ($0.key.isEmpty ? l("No project", "Sem projeto") : $0.key, $0.value.elapsed) }
        case .appInProject(let id, let key):
            rows = [(label(key) + " · " + (model.apps[id]?.name ?? id), total)]
        case .project, .tag, .category, .applications, .tagInProject, .categoryInProject:
            if case .project(let key) = question.subject {
                rows = [(label(key), total)]
            } else if case .tagInProject(let tag, let key) = question.subject {
                rows = [(label(key) + " · " + l("Tag", "Etiqueta") + " · " + tag, total)]
            } else if case .categoryInProject(let name, let key) = question.subject {
                rows = [(label(key) + " · " + categoryName(name), total)]
            } else if case .tag(let tag) = question.subject {
                rows = [(l("Tag", "Etiqueta") + " · " + tag, total)]
            } else if case .category(let key) = question.subject {
                rows = [(categoryName(key), total)]
            }
            let items = ranking(report.apps).prefix(10)
            shares = items.map { $0.value / report.total }
            links = items.map { item in
                if let key = question.subject.projectID { return .appInProject(item.key, key) }
                return .app(item.key)
            }
            rows += items.map { (model.apps[$0.key]?.name ?? $0.key, $0.value.elapsed) }
        case .tags:
            let items = ranking(report.tags).prefix(10)
            links = items.map { .tag($0.key) }
            shares = items.map { $0.value / report.total }
            rows = [(l("All visible activity", "Toda a atividade visível"), total)]
            rows += items.map { ($0.key, $0.value.elapsed) }
            message +=
                " · "
                + (items.isEmpty
                    ? l("No tagged activity.", "Sem atividade com etiquetas.")
                    : l(
                        "Shares use all visible activity. Apps can have several tags.",
                        "As porcentagens usam toda a atividade visível. Um app pode ter várias etiquetas."))
        case .app(let id): rows = [(model.apps[id]?.name ?? id, total)]
        case .categories:
            let items = ranking(report.categories).prefix(10)
            links = items.map { .category($0.key) }
            shares = items.map { $0.value / report.total }
            rows += items.map { (categoryName($0.key), $0.value.elapsed) }
        case .total: break
        }
        return Answer(
            question: input, context: question, prior: nil, message: message, values: rows, shares: shares,
            details: links)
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
        if comparison.project != nil {
            message += " " + l("Task timers are excluded.", "Cronômetros de tarefas ficam de fora.")
        }
        let context = HistoryQuestion(
            range: comparison.current, filter: comparison.filter, project: comparison.project)
        return Answer(question: input, context: context, prior: comparison.prior, message: message, values: rows)
    }
}

private struct QuestionDates: View {
    let insert: (String) -> Void
    @State private var first = Calendar.current.date(byAdding: .day, value: -6, to: .now) ?? .now
    @State private var last = Date.now

    var body: some View {
        let calendar = Calendar.current
        let valid = calendar.startOfDay(for: first) <= calendar.startOfDay(for: last)
        let limits = Date(timeIntervalSince1970: 0)...Date.now
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                DatePicker(l("From", "De"), selection: $first, in: limits, displayedComponents: .date)
                DatePicker(l("Through", "Até"), selection: $last, in: limits, displayedComponents: .date)
                Spacer()
                Button(l("Insert dates", "Inserir datas")) {
                    let a = StaffMember.dayKey(first)
                    let b = StaffMember.dayKey(last)
                    insert(a == b ? a : l("from \(a) to \(b)", "de \(a) até \(b)"))
                }.disabled(!valid)
            }
            hint(valid
                ? l("Includes both days. Insert after a subject without dates, then review your question.",
                    "Inclui os dois dias. Insira após um assunto sem datas e revise a pergunta.")
                : l("Choose an end date on or after the first day.",
                    "A data final deve ser igual ou posterior à inicial."))
        }
    }
}

struct HistorySources: View {
    let store: Store
    let range: DateInterval
    let filter: UsageFilter?
    var project: String? = nil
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
                        let task = Task.detached { [range, filter, project] in
                            try db.evidence(in: range, filter: filter, before: end, project: project)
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

private struct AnswerChart: View {
    let store: Store
    let question: HistoryQuestion
    let preview: Bool
    let compares: Bool
    let open: (DateInterval) -> Void
    @State private var expanded = false
    @State private var series: HistorySeries?
    @State private var failed = false

    var body: some View {
        DisclosureGroup(
            l("Usage over time", "Uso ao longo do tempo") + (compares ? " · " + askRange(question.range) : ""),
            isExpanded: $expanded
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let series {
                    if let peak = series.bins.max(by: { $0.total < $1.total }), peak.total > 0 {
                        let range = DateInterval(start: peak.start, end: peak.end)
                        Button {
                            open(range)
                        } label: {
                            Label(
                                l("Peak", "Pico") + " · " + askRange(range) + " · " + peak.total.elapsed,
                                systemImage: "chart.bar.fill")
                        }.buttonStyle(.link)
                        UsagePlot(bins: series.bins, stacked: true, aggregation: series.unit) { span in
                            if span != question.range { open(span) }
                        }.frame(height: 152)
                        AnswerLegend(bins: series.bins)
                        hint(
                            l(
                                "Click a bar, drag or use Shift and arrows. Return opens a selection. Empty bars have no matching records.",
                                "Clique, arraste ou use Shift e as setas. Return abre a seleção. Barras vazias indicam ausência de registros correspondentes."
                            ))
                    } else {
                        hint(l("No matching records", "Sem registros correspondentes"))
                    }
                } else if failed {
                    hint(l("Unable to load the chart.", "Não foi possível carregar o gráfico."))
                } else {
                    ProgressView().controlSize(.small)
                }
            }.padding(.top, 10)
        }
        .task(id: expanded) {
            guard expanded else {
                series = nil
                return
            }
            failed = false
            let task = Task.detached(priority: .userInitiated) { [store, question] in
                try HistorySeries(store: store, question: question)
            }
            do {
                let value = try await withTaskCancellationHandler {
                    try await task.value
                } onCancel: {
                    task.cancel()
                }
                if !Task.isCancelled { series = value }
            } catch { if !Task.isCancelled { failed = true } }
        }
        #if DEBUG
            .onAppear {
                if preview && ProcessInfo.processInfo.environment["CHRONA_ASK_CHART"] == "1" { expanded = true }
            }
        #endif
    }
}

private struct AnswerLegend: View {
    let bins: [TimeBin]
    @State private var all = false

    var body: some View {
        let categories = ranking(
            bins.reduce(into: [String: Double]()) { totals, bin in
                for (category, seconds) in bin.values { totals[category, default: 0] += seconds }
            })
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 16)], alignment: .leading, spacing: 7) {
            ForEach(categories.prefix(all ? categories.count : 3), id: \.key) { item in
                HStack(spacing: 6) {
                    Circle().fill(shade(item.key)).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(categoryName(item.key)).lineLimit(2)
                    Spacer(minLength: 0)
                    Text(item.value.elapsed).monospacedDigit().foregroundStyle(Color.quiet)
                }.font(.caption).accessibilityElement(children: .combine)
            }
        }
        if categories.count > 3 {
            Button(
                all
                    ? l("Show less", "Mostrar menos")
                    : l("All categories", "Todas as categorias") + " · " + String(categories.count)
            ) { all.toggle() }
            .buttonStyle(.link).font(.caption)
        }
    }
}
