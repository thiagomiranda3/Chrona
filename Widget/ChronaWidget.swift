import SwiftUI
import WidgetKit

struct LaunchEntry: TimelineEntry {
    var date = Date()
}
struct LaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> LaunchEntry { LaunchEntry() }
    func getSnapshot(in context: Context, completion: @escaping (LaunchEntry) -> Void) {
        completion(LaunchEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LaunchEntry>) -> Void) {
        completion(Timeline(entries: [LaunchEntry()], policy: .never))
    }
}
private func localized(_ english: String, _ portuguese: String) -> String {
    Locale.current.language.languageCode?.identifier == "pt" ? portuguese : english
}

struct LaunchView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Chrona", systemImage: "clock.badge.checkmark").font(.headline)
            if family == .systemSmall {
                Label(localized("Open dashboard", "Abrir painel"), systemImage: "chart.bar.fill").font(
                    .subheadline)
            } else {
                HStack {
                    destination("overview", localized("Dashboard", "Painel"), "chart.bar.fill")
                    destination("timeline", localized("Timeline", "Linha do tempo"), "calendar")
                    destination("focus", localized("Focus", "Foco"), "scope")
                }
            }
        }
        .widgetURL(URL(string: "chrona://overview"))
        .containerBackground(for: .widget) { Color.teal.opacity(0.14) }
    }

    func destination(_ page: String, _ label: String, _ icon: String) -> some View {
        Link(destination: URL(string: "chrona://" + page)!) {
            VStack {
                Image(systemName: icon).font(.title2)
                Text(label).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth: .infinity)
        }
    }
}
@main struct ChronaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChronaLaunch", provider: LaunchProvider()) { _ in
            LaunchView()
        }.configurationDisplayName("Chrona")
            .description(localized("Open your local reports.", "Abra seus relatórios locais."))
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
