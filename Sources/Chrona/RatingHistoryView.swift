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
            HStack(spacing: 10) {
                ForEach(RatingHistory.Metric.allCases, id: \.self) { metric in card(metric, data: data) }
            }
            hint(
                l(
                    "Averages use only the days rated for each measure, from 1 to 5. Gaps mean no rating.",
                    "As médias usam apenas os dias com nota de 1 a 5 em cada item. Lacunas indicam dias sem nota.")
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
                            }.padding(.horizontal, 6).font(.callout.weight(.medium)).foregroundStyle(Color.quiet)
                                .padding(.vertical, 5).background(Color.surface)
                        }
                    }
                }.id("\(window.rawValue)-\(period)-\(previous)")
            }
        }.padding(20).frame(width: 644, height: 534).background(Color.surface)
    }
}
