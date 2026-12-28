import ChronaCore
import SwiftUI

extension Report.JourneyOrder {
    fileprivate var title: String {
        switch self {
        case .duration: l("Most time", "Mais tempo")
        case .first: l("First recorded", "Primeiro registro")
        case .recent: l("Last recorded", "Último registro")
        case .activeDays: l("Active days", "Dias ativos")
        case .returns: l("Most returns", "Mais retornos")
        case .absence: l("Longest gap", "Maior pausa")
        case .streak: l("Longest streak", "Maior sequência")
        }
    }
}

struct JourneyView: View {
    @ObservedObject var model: Monitor
    let report: Report
    let series: [TimeBin]
    let profile: (String) -> Void
    let explore: (String) -> Void
    let select: (String, DateInterval) -> Void

    @State private var order = Report.JourneyOrder.duration
    @State private var query = ""

    private var orderMenu: some View {
        let prompt = l("Sort by", "Ordenar por")
        return Menu {
            Picker(prompt, selection: $order) {
                ForEach(Report.JourneyOrder.allCases, id: \.self) { item in
                    Text(item.title).tag(item)
                }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.arrow.down")
                Text(order.title).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 3)
                Image(systemName: "chevron.down").font(.caption)
            }.foregroundStyle(Color.ink)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .padding(.horizontal, 10).padding(.vertical, 5).frame(width: 198)
            .background(Color.control, in: RoundedRectangle(cornerRadius: 7))
            .accessibilityLabel(prompt).accessibilityValue(order.title).help(prompt)
    }

    var body: some View {
        let rows = report.journeyIDs(order: order, query: query, apps: model.apps, categoryLabel: categoryName)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                let prompt = l("App, category or tag", "App, categoria ou tag")
                TextField(prompt, text: $query).textFieldStyle(.roundedBorder).accessibilityLabel(prompt)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain).accessibilityLabel(l("Clear search", "Limpar busca"))
                }
                Text("\(rows.count)/\(report.journeys.count)").monospacedDigit().foregroundStyle(Color.quiet)
                Spacer(minLength: 12)
                orderMenu
            }
            hint(
                l(
                    "Each chart uses its own scale. A return follows at least one full day without recorded use of the app.",
                    "Cada gráfico tem sua própria escala. Um retorno indica pelo menos um dia inteiro sem uso registrado do app."
                ))
            if rows.isEmpty {
                Text(l("No apps found in this period.", "Nenhum app encontrado neste período."))
                    .foregroundStyle(Color.quiet).padding(.vertical, 16)
            }
            LazyVStack(spacing: 14) {
                ForEach(rows, id: \.self) { id in
                    if let journey = report.journeys[id] {
                        JourneyCard(
                            model: model, id: id, journey: journey, pattern: report.journeyPatterns[id],
                            series: series,
                            profile: { profile(id) }, explore: { explore(id) }, select: { select(id, $0) })
                    }
                }
            }
        }
        #if DEBUG
            .onAppear {
                if model.preview, let value = ProcessInfo.processInfo.environment["CHRONA_JOURNEY"] {
                    order = Report.JourneyOrder(rawValue: value) ?? .duration
                    query = ProcessInfo.processInfo.environment["CHRONA_JOURNEY_SEARCH"] ?? ""
                }
            }
        #endif
    }
}

private struct JourneyCard: View {
    @ObservedObject var model: Monitor
    let id: String
    let journey: Journey
    let pattern: JourneyPattern?
    let series: [TimeBin]
    let profile: () -> Void
    let explore: () -> Void
    let select: (DateInterval) -> Void
    @State private var expanded = false
    @State private var showingValues = false

    private var name: String { model.apps[id]?.name ?? id }
    private var category: String { model.apps[id]?.category ?? AppInfo.otherApps }
    private var aggregation: Calendar.Component? {
        series.allSatisfy { $0.end.timeIntervalSince($0.start) <= 25 * 3600 } ? .day : nil
    }
    private var values: [TimeBin] { series.map { $0.journeyValue(for: id, category: category) } }

    private func metric(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(Color.quiet).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            Text(String(value)).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func milestone(_ title: String, date: Date, ending: Bool = false) -> some View {
        let text = title + " · " + displayDate(date)
        return Button(text) { open(ending ? max(journey.first, date.addingTimeInterval(-0.001)) : date) }
            .buttonStyle(.plain).font(.callout).foregroundStyle(Color.quiet).lineLimit(1)
            .minimumScaleFactor(0.8).help(text)
            .accessibilityHint(l("Open in Timeline", "Abrir na linha do tempo") + " · " + name)
    }

    private func dateSpan(_ streak: JourneyPattern.Streak) -> String {
        let style = Date.FormatStyle().locale(uiLocale).day().month(.abbreviated).year()
        let start = streak.start.formatted(style)
        return streak.days == 1 ? start : start + " – " + streak.last.formatted(style)
    }

    private func streakButton(_ title: String, streak: JourneyPattern.Streak) -> some View {
        let days = streak.days == 1 ? l("1 day", "1 dia") : String(streak.days) + l(" days", " dias")
        let span = dateSpan(streak)
        return Button {
            if let range = streak.interval() { select(range) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(title).fontWeight(.medium)
                    Text("· " + days).monospacedDigit()
                    Image(systemName: "arrow.up.right").font(.caption)
                }
                Text(span).font(.callout).foregroundStyle(Color.quiet)
            }.lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10).background(Color.control, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain)
            .accessibilityLabel(title + " · " + days + " · " + span)
            .accessibilityHint(l("Open in Timeline", "Abrir na linha do tempo") + " · " + name)
    }

    private func open(_ date: Date) {
        if let span = Calendar.current.dateInterval(of: .day, for: date) { select(span) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AppGlyph(id: id, model: model, size: 27)
                Text(name).sectionTitle().lineLimit(1).help(id)
                Text(journey.seconds.elapsed).monospacedDigit().foregroundStyle(Color.quiet)
                Spacer()
                Button(l("Values", "Valores")) { showingValues = true }.accessibilityHint(name)
                Button(l("Profile", "Perfil"), action: profile).accessibilityHint(name)
                Button(l("Explore", "Explorar"), action: explore).accessibilityHint(name)
            }
            HStack {
                milestone(l("First", "Início"), date: journey.first)
                Spacer()
                milestone(l("Last", "Último uso"), date: journey.last, ending: true)
            }
            UsagePlot(
                bins: values, stacked: false, plotTint: shade(category), aggregation: aggregation, choose: select
            )
            .frame(height: 118)
            .accessibilityLabel(l("Activity", "Atividade") + " · " + name)
            .help(
                l(
                    "Select a bar or drag across a period to open Timeline.",
                    "Selecione uma barra ou arraste sobre um período para abrir a linha do tempo."))
            HStack {
                metric(l("Active days", "Dias ativos"), journey.days)
                metric(l("Sessions", "Sessões"), journey.visits)
                metric(l("Returns", "Retornos"), journey.gaps.count)
                metric(l("Longest gap (days)", "Maior pausa (dias)"), journey.longestAbsence)
                metric(l("Days since use", "Dias sem uso"), journey.daysSinceUse)
            }
            if let pattern {
                HStack(spacing: 10) {
                    streakButton(l("Longest streak", "Maior sequência"), streak: pattern.best)
                    if pattern.latest != pattern.best {
                        streakButton(l("Latest streak", "Última sequência"), streak: pattern.latest)
                    }
                }
            }
            if !journey.gaps.isEmpty {
                DisclosureGroup(l("Return dates", "Datas de retorno"), isExpanded: $expanded) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(journey.gaps.reversed(), id: \.self) { date in
                            Button {
                                open(date)
                            } label: {
                                HStack {
                                    Text(displayDate(date))
                                    Spacer()
                                    if let days = pattern?.skipped[date] {
                                        let suffix =
                                            days == 1
                                            ? l(" day away", " dia sem uso")
                                            : l(" days away", " dias sem uso")
                                        Text(String(days) + suffix).monospacedDigit().foregroundStyle(Color.quiet)
                                    }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityHint(name)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(18).surface()
            .sheet(isPresented: $showingValues) {
                IntervalValues(title: name, bins: values) { span, _ in select(span) }
            }
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_JOURNEY_RETURNS"] == "1" {
                        expanded = true
                    }
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_JOURNEY_VALUES"] == "1"
                        && id == "com.apple.Safari"
                    {
                        showingValues = true
                    }
                }
            #endif
    }
}

struct IntervalCategoryMenu: View {
    let categories: Set<String>
    @Binding var category: String?

    init(bins: [TimeBin], category: Binding<String?>) {
        self.init(categories: Set(bins.flatMap { $0.values.keys }), category: category)
    }

    init(categories: Set<String>, category: Binding<String?>) {
        self.categories = categories
        _category = category
    }

    private var names: [String] {
        categories.sorted {
            categoryName($0).localizedStandardCompare(categoryName($1)) == .orderedAscending
        }
    }
    var body: some View {
        let prompt = l("Category", "Categoria")
        let all = l("All categories", "Todas as categorias")
        let choice = category.map(categoryName) ?? all
        return Menu {
            Picker(prompt, selection: $category) {
                Text(all).tag(String?.none)
                ForEach(names, id: \.self) { item in
                    Text(categoryName(item)).tag(Optional(item))
                }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Text(choice).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 3)
                Image(systemName: "chevron.down").font(.caption)
            }.foregroundStyle(Color.ink)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .padding(.horizontal, 10).padding(.vertical, 5).frame(width: 205)
            .background(Color.control, in: RoundedRectangle(cornerRadius: 7))
            .accessibilityLabel(prompt).accessibilityValue(choice).help(choice)
    }
}

struct IntervalValues: View {
    let title: String
    let bins: [TimeBin]
    var categories = false
    let choose: (DateInterval, String?) -> Void
    @State private var category: String?
    @State private var selection: Date?
    @State private var activeOnly = false
    @Environment(\.dismiss) private var dismiss

    private func date(_ value: Date) -> String {
        value.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).year())
    }
    private func period(_ bin: TimeBin) -> String {
        let end = DateInterval(start: bin.start, end: bin.end).displayEnd
        let first = date(bin.start)
        if Calendar.current.isDate(bin.start, inSameDayAs: end) { return first }
        return first + " – " + date(end)
    }

    var body: some View {
        let rows = activeOnly ? bins.filter { $0.duration(in: category) > 0 } : bins
        let selected = rows.first { $0.start == selection }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(title, systemImage: "list.bullet.rectangle")
                    .font(.title2.bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
                if categories {
                    Spacer()
                    IntervalCategoryMenu(bins: bins, category: $category)
                        .onChange(of: category) { selection = bins.last(where: { $0.duration(in: category) > 0 })?.start }
                }
            }
            Toggle(l("Only intervals with activity", "Só intervalos com atividade"), isOn: $activeOnly)
                .onChange(of: activeOnly) {
                    if selected == nil { selection = rows.last?.start }
                }
            List(rows.reversed(), selection: $selection) { row in
                HStack {
                    Text(period(row)).fontWeight(.medium)
                    Spacer()
                    if row.duration(in: category) > 0 {
                        Text(row.duration(in: category).preciseElapsed).monospacedDigit()
                    } else if categories && row.total > 0 {
                        Text("0s").monospacedDigit()
                    } else {
                        Text(l("No record", "Sem registro")).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 3).accessibilityElement(children: .combine)
            }.listStyle(.inset).accessibilityLabel(l("Chart values", "Valores do gráfico"))
            hint(
                l(
                    "Times are shown as hours, minutes and seconds or milliseconds.",
                    "Durações em horas, minutos e segundos ou milissegundos."))
            HStack {
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Open in Timeline", "Abrir na linha do tempo")) {
                    guard let selected else { return }
                    dismiss()
                    choose(DateInterval(start: selected.start, end: selected.end), category)
                }.disabled(selected == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 540, height: 460).background(Color.surface)
            .onAppear {
                #if DEBUG
                if categories, ProcessInfo.processInfo.arguments.contains("--preview"),
                    let pick = ProcessInfo.processInfo.environment["CHRONA_VALUE_CATEGORY"],
                    bins.contains(where: { $0.values[pick] != nil }) {
                    category = pick
                }
                #endif
                selection = bins.last(where: { $0.duration(in: category) > 0 })?.start
            }
    }
}
