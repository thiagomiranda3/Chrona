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
                            model: model, id: id, journey: journey, series: series,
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
    let series: [TimeBin]
    let profile: () -> Void
    let explore: () -> Void
    let select: (DateInterval) -> Void
    @State private var expanded = false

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
            if !journey.gaps.isEmpty {
                DisclosureGroup(l("Return dates", "Datas de retorno"), isExpanded: $expanded) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(journey.gaps.reversed(), id: \.self) { date in
                            Button(displayDate(date)) { open(date) }.buttonStyle(.link).accessibilityHint(name)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(18).surface()
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_JOURNEY_RETURNS"] == "1" {
                        expanded = true
                    }
                }
            #endif
    }
}
