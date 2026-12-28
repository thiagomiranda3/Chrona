import AppIntents
import SwiftUI
import WidgetKit

private func localized(_ en: String, _ pt: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("pt") == true ? pt : en
}
private enum Rounds {
    static func total(_ now: Date) -> Int {
        let defaults = UserDefaults.standard
        let date = defaults.object(forKey: "day") as? Date ?? .distantPast
        let finished = Calendar.current.isDate(date, inSameDayAs: now) ? defaults.integer(forKey: "rounds") : 0
        guard let end = defaults.object(forKey: "end") as? Date, end <= now,
            Calendar.current.isDate(end, inSameDayAs: now)
        else { return finished }
        return finished + 1
    }
}
struct WidgetRoundIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle widget focus timer"
    func perform() async throws -> some IntentResult {
        let prefs = UserDefaults.standard
        let now = Date()
        let active = (prefs.object(forKey: "end") as? Date ?? .distantPast) > now
        prefs.set(Rounds.total(now), forKey: "rounds")
        prefs.set(now, forKey: "day")
        if active {
            prefs.removeObject(forKey: "end")
        } else {
            prefs.set(now.addingTimeInterval(1500), forKey: "end")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "ChronaLaunch")
        return .result()
    }
}

struct LaunchEntry: TimelineEntry {
    let date: Date
    let rounds: Int
    let end: Date?
    init(_ now: Date = Date()) {
        date = now
        rounds = Rounds.total(now)
        let edge = UserDefaults.standard.object(forKey: "end") as? Date
        end = (edge ?? .distantPast) > now ? edge : nil
    }
}
struct LaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> LaunchEntry { LaunchEntry() }
    func getSnapshot(in context: Context, completion: @escaping (LaunchEntry) -> Void) {
        completion(LaunchEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LaunchEntry>) -> Void) {
        let first = LaunchEntry()
        var entries = [first]
        let midnight = Calendar.current.dateInterval(of: .day, for: first.date)!.end
        if let end = first.end, end < midnight { entries.append(LaunchEntry(end)) }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }
}
struct LaunchView: View {
    let entry: LaunchEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Chrona", systemImage: "clock.badge.checkmark").font(.headline)
                if let end = entry.end {
                    Text(timerInterval: entry.date...end, countsDown: true).font(.title2.bold()).monospacedDigit()
                } else {
                    Text("\(entry.rounds * 25) min").font(.title2.bold())
                }
                Text(localized("Widget focus today", "Foco no widget hoje")).font(.caption2).lineLimit(1)
                    .minimumScaleFactor(0.7)
                Button(intent: WidgetRoundIntent()) {
                    Label(
                        entry.end == nil ? "25 min" : localized("Stop", "Parar"),
                        systemImage: entry.end == nil ? "play.fill" : "stop.fill")
                }.buttonStyle(.bordered)
            }
            if family != .systemSmall {
                VStack(alignment: .leading, spacing: 12) {
                    destination("overview", localized("Dashboard", "Painel"), "chart.bar.fill")
                    destination("timeline", localized("Timeline", "Linha do tempo"), "calendar")
                    destination("focus", localized("Focus", "Foco"), "scope")
                }
            }
        }.widgetURL(URL(string: "chrona://overview"))
            .containerBackground(for: .widget) { Color.teal.opacity(0.14) }
    }
    func destination(_ page: String, _ label: String, _ icon: String) -> some View {
        Link(destination: URL(string: "chrona://" + page)!) {
            Label(label, systemImage: icon).font(.caption).lineLimit(1)
        }
    }
}
struct ChronaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChronaLaunch", provider: LaunchProvider()) { entry in LaunchView(entry: entry) }
            .configurationDisplayName("Chrona")
            .description(
                localized(
                    "Time independent 25-minute rounds or open reports.",
                    "Cronometre blocos independentes de 25 minutos ou abra relatórios.")
            )
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct SummaryEntry: TimelineEntry {
    let date: Date
    let value: DesktopSnapshot?
}

private struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: .now, value: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        completion(placeholder(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let now = Date()
        let value = DesktopSnapshot.sharedFile().flatMap { DesktopSnapshot.read($0, now: now) }
        var entries = [SummaryEntry(date: now, value: value)]
        if let value { entries.append(SummaryEntry(date: value.expiration(), value: nil)) }
        completion(Timeline(entries: entries, policy: .never))
    }
}
private struct PersonalSummaryWidget: Widget {
    private func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes/60)h \(minutes%60)m"
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DesktopSnapshot.kind, provider: SummaryProvider()) { entry in
            VStack(alignment: .leading, spacing: 7) {
                Label(localized("Today", "Hoje"), systemImage: "clock").font(.headline)
                if let value = entry.value {
                    Text(duration(value.recordedMinutes)).font(.title.bold()).monospacedDigit()
                    Text(localized("Focus", "Foco") + " · " + duration(value.focusMinutes)).font(.caption)
                    Text(value.timestamp, style: .time).font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text(
                        localized(
                            "Open Chrona to check sharing in Personal privacy settings.",
                            "Abra o Chrona e confira a privacidade no modo Pessoal.")
                    ).font(.caption)
                }
            }.privacySensitive()
                .containerBackground(for: .widget) { Color.teal.opacity(0.12) }
                .widgetURL(URL(string: "chrona://overview"))
        }
        .configurationDisplayName(localized("Chrona today", "Chrona hoje"))
        .description(
            localized("Personal totals shared from Chrona.", "Totais do modo Pessoal compartilhados pelo Chrona.")
        )
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main struct ChronaWidgets: WidgetBundle {
    var body: some Widget {
        ChronaWidget()
        #if CHRONA_WIDGET_SHARING
        PersonalSummaryWidget()
        #endif
    }
}
