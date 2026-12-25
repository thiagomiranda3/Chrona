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
@main struct ChronaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChronaLaunch", provider: LaunchProvider()) { _ in
            VStack(alignment: .leading, spacing: 12) {
                Label("Chrona", systemImage: "clock.badge.checkmark").font(.headline)
                Link(destination: URL(string: "chrona://overview")!) {
                    Label("Dashboard", systemImage: "chart.bar.fill")
                }
                Link(destination: URL(string: "chrona://timeline")!) { Label("Timeline", systemImage: "calendar") }
                Link(destination: URL(string: "chrona://focus")!) { Label("Focus", systemImage: "scope") }
            }.containerBackground(for: .widget) { Color.teal.opacity(0.14) }
        }.configurationDisplayName("Chrona").description("Open your local reports.").supportedFamilies([
            .systemSmall
        ])
    }
}
