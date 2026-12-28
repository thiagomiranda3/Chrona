import ChronaCore
import SwiftUI

struct GitComparison: Identifiable {
    let id: String
    let result: GitActivity
}

struct GitActivityView: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let result: GitActivity
    @State private var offset = 0
    private var peak: Double { max(1, result.days.map(\.seconds).max() ?? 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(name + " · " + l("Commit timing", "Horários dos commits")).lineLimit(2)
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                counter(l("In editor", "No editor"), result.during)
                counter(l("15 min after", "15 min seguintes"), result.after)
                counter(l("Other times", "Outros horários"), result.count - result.during - result.after)
            }
            hint(
                l(
                    "Dates span the first to last recorded use here. Commit counts cover every author on local HEAD. Timing alone cannot identify who worked on a change.",
                    "Entre o primeiro e o último uso registrado neste projeto. Inclui todos os autores do HEAD local. O horário não identifica quem fez a alteração."
                ))
            if result.truncated {
                Text(l("Limited to 5,000 timestamps.", "Limite de 5.000 horários.")).foregroundStyle(Color.rose)
            }
            if result.count == 0 { hint(l("No commits in this interval.", "Sem commits neste intervalo.")) }
            HStack {
                Text(l("Day", "Dia")).frame(width: 138, alignment: .leading)
                Text(l("Editor time", "Tempo no editor"))
                Spacer()
                Text(l("During / Total", "Durante / Total"))
            }.font(.caption).foregroundStyle(Color.quiet)
            let maximum = peak
            ForEach(result.days.dropFirst(offset).prefix(7)) { day in
                activity(day, maximum: maximum)
            }
            if result.days.count > 7 {
                HStack {
                    Button(l("Newer", "Mais recentes")) { offset = max(0, offset - 7) }.disabled(offset == 0)
                    Spacer()
                    Text("\(offset + 1)–\(min(result.days.count, offset + 7)) / \(result.days.count)")
                    Spacer()
                    Button(l("Older", "Mais antigos")) { offset += 7 }.disabled(offset + 7 >= result.days.count)
                }
            }
        }.padding(24).frame(width: 580).fixedSize(horizontal: false, vertical: true).background(Color.page)
    }

    private func activity(_ day: GitActivity.Day, maximum: Double) -> some View {
        let date = day.id.formatted(.dateTime.day().month().year().locale(uiLocale))
        let nearby = "\(day.after) " + l("shortly after", "logo após")
        let total = "\(day.total) " + l("total", "no total")
        return HStack {
            Text(date).lineLimit(1).minimumScaleFactor(0.88).frame(width: 138, alignment: .leading)
            Track(ratio: day.seconds / maximum, color: .sky)
            Text(day.seconds.elapsed).frame(width: 100, alignment: .trailing)
            Text("\(day.during) / \(day.total)").frame(width: 106, alignment: .trailing)
        }.monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(date + " · " + day.seconds.elapsed + l(" in editor", " no editor"))
            .accessibilityValue(
                ["\(day.during) " + l("during", "durante"), nearby, total].joined(separator: " · "))
    }

    private func counter(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(Color.quiet)
            Text(String(value)).font(.title2.bold().monospacedDigit())
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
