import ChronaCore
import SwiftUI

struct RatingPeriod: View {
    @Binding var period: Int
    var body: some View {
        Picker(l("Period", "Período"), selection: $period) {
            Text(l("All day", "Dia todo")).tag(0)
            Text(l("Morning", "Manhã")).tag(1)
            Text(l("Afternoon", "Tarde")).tag(2)
            Text(l("Evening", "Noite")).tag(3)
        }.pickerStyle(.segmented).labelsHidden()
    }
}

extension RatingHistory.Metric {
    fileprivate var title: String {
        switch self {
        case .quality: l("Time well spent", "Tempo bem gasto")
        case .mood: l("Mood", "Humor")
        case .energy: l("Energy", "Energia")
        }
    }
    fileprivate var color: Color {
        switch self {
        case .quality: .sea
        case .mood: .lilac
        case .energy: .sky
        }
    }
}

struct RatingHistoryView: View {
    @ObservedObject var model: Monitor
    @State private var activity = false
    let plan: Routine
    let day: Date
    @State var period: Int
    let inspect: (Date, Int) -> Void
    @State private var window = OutcomeHistory.Window.month
    @State private var previous = false
    @Environment(\.dismiss) private var dismiss

    private func summary(_ value: RatingHistory.Summary) -> String {
        guard let mean = value.average else { return "–" }
        return mean.formatted(.number.precision(.fractionLength(1)).locale(uiLocale))
            + " · \(value.count)" + (value.count == 1 ? l(" day", " dia") : l(" days", " dias"))
    }

    private func card(_ metric: RatingHistory.Metric, data: RatingHistory) -> some View {
        let days = previous ? data.prior : data.days
        let current = summary(data.summary(metric, previous: previous))
        let other =
            (previous ? l("Current", "Atual") : l("Previous", "Anterior")) + " · "
            + summary(data.summary(metric, previous: !previous))
        return VStack(alignment: .leading, spacing: 6) {
            Text(metric.title).foregroundStyle(metric.color).fontWeight(.semibold)
            Text(current).font(.headline.monospacedDigit())
            Text(other).font(.caption).foregroundStyle(Color.quiet)
            Canvas { context, size in
                let pitch = size.width / CGFloat(max(1, days.count))
                for (i, entry) in days.reversed().enumerated() {
                    let score = entry[metric]
                    let height = score.map { size.height * CGFloat($0) / 5 } ?? 1
                    let width = min(11, max(1, pitch * 0.76))
                    let box = CGRect(
                        x: (CGFloat(i) + 0.5) * pitch - width / 2, y: size.height - height,
                        width: width, height: height)
                    context.fill(
                        Path(roundedRect: box, cornerRadius: min(2, width / 3)),
                        with: .color(score == nil ? Color.faint : metric.color))
                }
            }.frame(height: 38).accessibilityHidden(true)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(Color.page, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
            .accessibilityLabel([metric.title, current, other].joined(separator: ", "))
    }

    private func row(_ entry: RatingHistory.Day) -> some View {
        let date = entry.id.formatted(.dateTime.weekday().day().month().year().locale(uiLocale))
        let metrics = RatingHistory.Metric.allCases
        let ratings = metrics.map { metric in
            metric.title + " " + (entry[metric].map { "\($0)/5" } ?? l("Not rated", "Sem nota"))
        }
        return Button {
            dismiss()
            inspect(entry.id, period)
        } label: {
            HStack {
                Text(date).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(metrics, id: \.self) { metric in
                    let value = entry[metric]
                    HStack(spacing: 3) {
                        ForEach(1...5, id: \.self) { step in
                            Circle().fill(step <= (value ?? 0) ? metric.color : Color.control)
                                .frame(width: 8, height: 8)
                        }
                        Text(value.map(String.init) ?? "–").fontWeight(.medium).frame(width: 18)
                    }.frame(width: 111)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
            }.padding(.horizontal, 6).frame(minHeight: 34).contentShape(Rectangle())
        }.buttonStyle(HoverButton())
            .accessibilityLabel(([date] + ratings).joined(separator: ", "))
            .help(l("Open Daily review", "Abrir Revisão diária"))
    }

    var body: some View {
        let data = RatingHistory(plan, through: day, period: period, window: window)
        let days = previous ? data.prior : data.days
        let rated = days.filter(\.rated)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l("Rating history", "Histórico de avaliações"), systemImage: "chart.bar")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    activity.toggle()
                } label: {
                    Text(
                        activity
                            ? l("Show ratings", "Ver avaliações") : l("Compare activity", "Comparar atividade"))
                }
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 16) {
                RatingPeriod(period: $period)
                Picker(l("Days", "Dias"), selection: $window) {
                    ForEach(OutcomeHistory.Window.allCases, id: \.self) { w in
                        Text("\(w.rawValue)" + l(" days", " dias")).tag(w)
                    }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 218)
            }
            HStack {
                if let start = days.last?.id, let end = days.first?.id {
                    Text((start..<end).formatted(.interval.year().month(.abbreviated).day().locale(uiLocale)))
                        .fontWeight(.semibold)
                }
                Spacer()
                Picker(l("Range", "Intervalo"), selection: $previous) {
                    Text(l("Previous", "Anterior")).tag(true)
                    Text(l("Current", "Atual")).tag(false)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 218)
            }
            if activity {
                RatingActivityView(model: model, day: day, period: period, window: window, previous: previous)
            } else {
                HStack(spacing: 10) {
                    ForEach(RatingHistory.Metric.allCases, id: \.self) { metric in card(metric, data: data) }
                }
                hint(
                    l(
                        "Averages use only the days rated for each measure, from 1 to 5. Gaps mean no rating.",
                        "As médias usam apenas os dias com nota de 1 a 5 em cada item. Lacunas indicam dias sem nota."
                    )
                )
                if rated.isEmpty {
                    ContentUnavailableView(
                        l("No ratings in this period", "Sem avaliações neste período"),
                        systemImage: "chart.bar",
                        description: Text(
                            l(
                                "Try another time of day or range.",
                                "Escolha outro horário ou intervalo."))
                    ).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2, pinnedViews: [.sectionHeaders]) {
                            Section {
                                ForEach(rated) { value in
                                    row(value)
                                    Divider()
                                }
                            } header: {
                                HStack {
                                    Text(l("Date", "Data")).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(l("Time well spent", "Tempo bem gasto")).frame(width: 111)
                                    Text(l("Mood", "Humor")).frame(width: 111)
                                    Text(l("Energy", "Energia")).frame(width: 111)
                                    Image(systemName: "chevron.right").font(.caption).hidden()
                                }.padding(.horizontal, 6).font(.callout.weight(.medium)).foregroundStyle(
                                    Color.quiet
                                )
                                .padding(.vertical, 5).background(Color.surface)
                            }
                        }
                    }.id("\(window.rawValue)-\(period)-\(previous)")
                }
            }
        }.padding(20).frame(width: 644, height: 534).background(Color.surface)
            #if DEBUG
                .onAppear {
                    if model.preview,
                        ProcessInfo.processInfo.environment["CHRONA_RATINGS"]?.hasPrefix("activity") == true
                    {
                        activity = true
                    }
                }
            #endif
    }
}

private struct RatingActivityView: View {
    @ObservedObject var model: Monitor
    let day: Date
    let period: Int
    let window: OutcomeHistory.Window
    let previous: Bool
    @State private var metric = RatingHistory.Metric.quality
    @State private var result: RatingActivity?
    @State private var loaded: Request?
    @State private var failure = false

    private struct Request: Hashable {
        let date: Date
        let part: Int
        let size: Int
        let previous: Bool
        let revision: Int
    }

    private func duration(_ time: Double?) -> String {
        guard let time else { return "–" }
        if time == 0 { return "0s" }
        return time < 1 ? "<1s" : time.elapsed
    }

    private func group(_ level: RatingActivity.Band, data: RatingActivity.Comparison) -> some View {
        let sample = data[level]
        let name = l("Rating ", "Nota ") + level.rawValue
        let mean = duration(sample.mean())
        let count =
            sample.rated == 0
            ? l("No ratings", "Sem avaliações")
            : "\(sample.recorded)/\(sample.rated)" + l(" days with activity", " dias com uso")
        return VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.callout.weight(.medium)).foregroundStyle(Color.quiet)
            Text(mean).font(.title3.bold().monospacedDigit())
            Text(count).font(.caption).foregroundStyle(Color.quiet)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(Color.page, in: RoundedRectangle(cornerRadius: 9))
            .accessibilityElement(children: .combine)
            .accessibilityLabel([name, mean, count].joined(separator: ", "))
    }

    private func category(_ id: String, data: RatingActivity.Comparison, scale: Double) -> some View {
        let bands = RatingActivity.Band.allCases
        let labels = bands.map { band in
            let value = data[band].mean(id)
            return l("Rating ", "Nota ") + band.rawValue + ", "
                + (value == nil ? l("No records", "Sem registros") : duration(value))
        }
        return HStack(spacing: 12) {
            Text(categoryName(id)).lineLimit(1).help(categoryName(id)).frame(width: 164, alignment: .leading)
            ForEach(bands, id: \.self) { band in
                let time = data[band].mean(id)
                VStack(alignment: .leading, spacing: 3) {
                    Text(duration(time)).font(.callout.monospacedDigit())
                    GeometryReader { area in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.control)
                            if let time, time > 0 {
                                Capsule().fill(metric.color).frame(
                                    width: max(2, area.size.width * min(1, time / scale)))
                            }
                        }
                    }.frame(height: 5)
                }
            }
        }.frame(height: 38).padding(.trailing, 5)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(([categoryName(id)] + labels).joined(separator: ", "))
    }

    @ViewBuilder private func comparison(_ data: RatingActivity.Comparison) -> some View {
        let bands = RatingActivity.Band.allCases
        let scale = max(1, bands.compactMap { data[$0].mean() }.max() ?? 1)
        HStack(spacing: 10) {
            ForEach(bands, id: \.self) { band in group(band, data: data) }
        }
        hint(
            l(
                "Daily averages for completed days with a rating and recorded use. Private and excluded apps are omitted.",
                "Médias dos dias encerrados com nota e uso registrado. Apps privados e excluídos ficam de fora."))
        if data.categories.isEmpty {
            ContentUnavailableView(l("No matching activity", "Sem atividade correspondente"), systemImage: "clock")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 3, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(data.categories, id: \.self) { id in
                            category(id, data: data, scale: scale)
                            Divider()
                        }
                    } header: {
                        HStack(spacing: 12) {
                            Text(l("Category", "Categoria")).frame(width: 164, alignment: .leading)
                            ForEach(bands, id: \.self) { band in
                                Text(l("Rating ", "Nota ") + band.rawValue).frame(
                                    maxWidth: .infinity, alignment: .leading)
                            }
                        }.padding(.trailing, 5).padding(.vertical, 5)
                            .font(.callout.weight(.medium)).foregroundStyle(Color.quiet).background(Color.surface)
                    }
                }
            }.id(metric)
        }
        hint(
            l(
                "A dash means no recorded days. Zero means no time in that category. Patterns do not establish cause.",
                "Traço indica falta de registros. Zero indica categoria sem uso. A comparação não determina causas."
            ))
    }

    var body: some View {
        let request = Request(
            date: day, part: period, size: window.rawValue, previous: previous, revision: model.revision)
        VStack(alignment: .leading, spacing: 10) {
            Picker(l("Rating", "Avaliação"), selection: $metric) {
                ForEach(RatingHistory.Metric.allCases, id: \.self) { metric in
                    Text(metric.title).tag(metric)
                }
            }.pickerStyle(.segmented).labelsHidden()
            if request == loaded, let result {
                comparison(result[metric])
            } else if failure {
                Text(l("Could not read activity.", "Não foi possível ler a atividade.")).foregroundStyle(
                    Color.rose)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.task(id: request) {
            guard model.unlocked, !model.professional, !model.changingHistory else { return }
            failure = false
            let store = model.store
            let size = window
            let work = Task.detached(priority: .userInitiated) {
                try store.ratingActivity(
                    through: request.date, period: request.part, window: size, previous: request.previous)
            }
            do {
                let value = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                try Task.checkCancellation()
                guard model.store === store, model.unlocked, !model.professional, !model.changingHistory else {
                    return
                }
                result = value
                loaded = request
            } catch is CancellationError {} catch {
                if !Task.isCancelled { failure = true }
            }
        }
    }
}
