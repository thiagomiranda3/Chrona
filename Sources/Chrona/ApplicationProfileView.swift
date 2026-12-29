import ChronaCore
import SwiftUI

struct ApplicationProfileView: View {
    @ObservedObject var model: Monitor
    let app: AppInfo
    let profile: AppProfile?
    let report: Report
    let revision: Int
    let inspect: (DateInterval) -> Void
    private struct Hour: Identifiable { let id: Int }
    @State private var hour: Hour?
    let back: () -> Void
    let edit: () -> Void
    let timeline: () -> Void
    let select: (String) -> Void

    private var hue: Color {
        guard let i = Int(app.color), palette.indices.contains(i) else { return shade(app.category) }
        return palette[i]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Button(action: back) {
                    Image(systemName: "chevron.left").frame(width: 30, height: 32)
                }.buttonStyle(HoverButton()).keyboardShortcut("[", modifiers: .command)
                    .accessibilityLabel(l("Back to applications", "Voltar aos aplicativos"))
                    .help(l("Back to applications", "Voltar aos aplicativos"))
                AppGlyph(id: app.id, model: model, size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name).font(.system(size: 21, weight: .semibold)).lineLimit(1).help(app.id)
                    HStack(spacing: 6) {
                        Circle().fill(hue).frame(width: 7, height: 7)
                        Text(categoryName(app.category))
                        if app.ignored {
                            Label(l("Excluded", "Excluído do registro"), systemImage: "eye.slash")
                        }
                    }.foregroundStyle(Color.quiet).lineLimit(1)
                }
                Spacer()
                Button(action: edit) {
                    Label(l("Edit rules", "Editar regras"), systemImage: "slider.horizontal.3")
                }
                if profile != nil {
                    Button(action: timeline) {
                        Label(l("View sessions", "Ver sessões"), systemImage: "list.bullet")
                    }.buttonStyle(.borderedProminent)
                }
            }.controlSize(.large)
            let sources = model.windowsApps.members(of: app.id)
            if sources.count > 1 {
                Label(
                    l("Wine and CrossOver grouped by executable", "Wine e CrossOver agrupados por executável")
                        + " · " + sources.sorted().joined(separator: ", "),
                    systemImage: "square.stack"
                ).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if let profile {
                metrics(profile)
                ProfileHours(hours: profile.hourly, peak: profile.peakHour, hue: hue) { hour = Hour(id: $0) }
                    .sheet(item: $hour) { item in
                        ProfileHistory(
                            model: model, app: app, report: report, revision: revision,
                            hour: item.id, hue: hue, inspect: inspect)
                    }
                    #if DEBUG
                        .onAppear {
                            if model.preview, ProcessInfo.processInfo.environment["CHRONA_PROFILE_HOUR"] != nil,
                                let peak = profile.peakHour
                            {
                                hour = Hour(id: peak)
                            }
                        }
                    #endif
                HStack(alignment: .top, spacing: 16) {
                    switches(profile.incoming, incoming: true)
                    switches(profile.outgoing, incoming: false)
                }.fixedSize(horizontal: false, vertical: true)
            } else {
                ContentUnavailableView(
                    l("No activity in this period", "Sem atividade neste período"), systemImage: "clock",
                    description: Text(
                        app.ignored
                            ? l(
                                "This app is excluded from tracking.",
                                "O registro de tempo está desativado para este app.")
                            : l(
                                "Choose another date or check your filters.",
                                "Escolha outra data ou confira os filtros."))
                )
                .frame(minHeight: 250).surface()
            }
        }
    }

    private func metrics(_ p: AppProfile) -> some View {
        let usage = p.journey
        let share = p.share.formatted(.percent.precision(.fractionLength(0...1)).locale(uiLocale))
        let days =
            usage.days == 1
            ? l("1 active day", "1 dia ativo") : "\(usage.days)" + l(" active days", " dias ativos")
        let average = p.averageVisit.elapsed
        let last = usage.last.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(uiLocale))
        return HStack(spacing: 14) {
            Metric(
                title: l("Active time", "Tempo ativo"), value: usage.seconds.elapsed,
                detail: share + l(" of total", " do total"), icon: "clock", hue: .sea)
            Color.rule.frame(width: 1, height: 46)
            Metric(
                title: l("Sessions", "Sessões"), value: String(usage.visits),
                detail: days, icon: "square.stack", hue: .sky)
            Color.rule.frame(width: 1, height: 46)
            Metric(
                title: l("Longest session", "Maior sessão"), value: usage.longest.elapsed,
                detail: l("Average ", "Média de ") + average, icon: "timer", hue: .lilac)
        }.padding(18).surface().help(l("Last used ", "Último uso em ") + last)
    }

    private func switches(_ items: [AppProfile.SwitchCount], incoming: Bool) -> some View {
        let title = incoming ? l("Switched from", "Veio de") : l("Switched to", "Foi para")
        return VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: incoming ? "arrow.down.right" : "arrow.up.right").sectionTitle()
            if items.isEmpty {
                Text(l("No direct switches", "Sem trocas diretas")).foregroundStyle(Color.quiet)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            }
            ForEach(items.prefix(5)) { item in
                Button {
                    select(item.id)
                } label: {
                    HStack(spacing: 9) {
                        AppGlyph(id: item.id, model: model, size: 26)
                        Text(model.apps[item.id]?.name ?? item.id).lineLimit(1)
                        Spacer(minLength: 5)
                        Text("\(item.count)×").monospacedDigit().foregroundStyle(Color.quiet)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.faint)
                    }.padding(.horizontal, 4).frame(height: 32).contentShape(Rectangle())
                }.buttonStyle(HoverButton())
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(18).surface()
    }
}

private struct ProfileHours: View {
    let hours: [Int: Double]
    let peak: Int?
    let hue: Color
    let open: (Int) -> Void
    @State private var hover: Int?
    private func label(_ hour: Int) -> String {
        String(format: "%02d:00 – %02d:00", hour, hour + 1)
    }
    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text(l("Usage by hour", "Uso por hora")).sectionTitle()
                Spacer()
                if let selected = hover ?? peak {
                    if hover == nil {
                        Text(l("Peak", "Pico")).foregroundStyle(Color.quiet)
                    }
                    Text(label(selected)).foregroundStyle(Color.quiet)
                    Text(hours[selected, default: 0].elapsed).fontWeight(.semibold)
                }
            }.monospacedDigit()
            HStack(alignment: .bottom, spacing: 0) {
                let maximum = max(0.001, hours.values.max() ?? 1)
                ForEach(0..<24, id: \.self) { hour in
                    let value = hours[hour, default: 0]
                    let active = hour == (hover ?? peak)
                    Button {
                        open(hour)
                    } label: {
                        VStack(spacing: 9) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(value > 0 ? hue.opacity(active ? 1 : 0.58) : Color.control)
                                .frame(height: value > 0 ? max(4, 98 * value / maximum) : 3)
                                .padding(.horizontal, 3)
                            Text(hour.isMultiple(of: 3) || hour == 23 ? String(format: "%02d", hour) : " ")
                                .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.quiet)
                        }.frame(maxWidth: .infinity, minHeight: 122, alignment: .bottom)
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside { hover = hour } else if hover == hour { hover = nil }
                            }
                    }.buttonStyle(.plain).disabled(value <= 0)
                        .accessibilityLabel(label(hour) + " · " + value.preciseElapsed)
                        .help(l("Show dates for this hour", "Ver uso por data"))
                }
            }
            HStack {
                Text(l("Select a bar to see usage by date.", "Escolha uma barra para ver o uso por data."))
                    .font(.callout).foregroundStyle(Color.quiet)
                Spacer()
                Button {
                    if let peak { open(peak) }
                } label: {
                    Label(l("Explore peak hour", "Detalhar horário de pico"), systemImage: "calendar.badge.clock")
                }.disabled(peak == nil).controlSize(.small)
            }
        }.padding(18).surface()
    }
}

private struct ProfileHistory: View {
    @ObservedObject var model: Monitor
    let app: AppInfo
    let report: Report
    let revision: Int
    let hour: Int
    let hue: Color
    let inspect: (DateInterval) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mostTime = false
    @State private var history: AppHourHistory?
    @State private var loaded: Request?

    private struct Request: Equatable {
        let revision: Int
        let mostTime: Bool
    }

    private func row(_ item: AppHourHistory.Row) -> some View {
        let date = item.id.formatted(.dateTime.weekday().day().month().year().locale(uiLocale))
        let clock = item.id.formatted(.dateTime.hour().minute().timeZone(.specificName(.short)).locale(uiLocale))
        let count =
            String(item.sessions) + (item.sessions == 1 ? l(" session", " sessão") : l(" sessions", " sessões"))
        return Button {
            guard model.unlocked, !model.changingHistory else { return }
            dismiss()
            inspect(item.interval)
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(date).fontWeight(.medium)
                    Text(clock + " · " + count).font(.callout).foregroundStyle(Color.quiet)
                }.frame(width: 212, alignment: .leading)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.control)
                        Capsule().fill(hue).frame(
                            width: max(3, proxy.size.width * min(1, item.seconds / item.interval.duration)))
                    }
                }.frame(height: 8)
                Text(item.seconds.preciseElapsed).monospacedDigit().fontWeight(.semibold)
                    .frame(minWidth: 91, alignment: .trailing)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
            }.padding(.horizontal, 8).frame(minHeight: 54).contentShape(Rectangle())
        }.buttonStyle(HoverButton())
            .accessibilityLabel([date, clock, item.seconds.preciseElapsed, count].joined(separator: ", "))
            .help(l("Open this hour in Timeline", "Abrir esta hora na linha do tempo"))
    }

    var body: some View {
        let request = Request(revision: revision, mostTime: mostTime)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AppGlyph(id: app.id, model: model, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(l("Usage by date", "Uso por data")).font(.title2.bold()).accessibilityAddTraits(
                        .isHeader)
                    Text(app.name + String(format: " · %02d:00 – %02d:00", hour, hour + 1)).foregroundStyle(
                        Color.quiet
                    ).lineLimit(1)
                }
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker(l("Sort by", "Ordenar por"), selection: $mostTime) {
                Text(l("Most recent", "Mais recentes")).tag(false)
                Text(l("Most time", "Maior tempo")).tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if let history, loaded == request {
                if history.rows.isEmpty {
                    ContentUnavailableView(
                        l("No activity in this hour", "Sem atividade nesta hora"), systemImage: "clock")
                } else {
                    HStack {
                        Text(l("Active days", "Dias ativos") + " · " + String(history.days))
                        Spacer()
                        Text("Total · " + history.seconds.preciseElapsed).monospacedDigit()
                    }.font(.headline)
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(history.rows) { item in
                                row(item)
                                Divider()
                            }
                        }
                    }.id(mostTime)
                    hint(
                        l(
                            "Choose a date to see this app’s sessions. Each bar shows the share of that hour.",
                            "Escolha uma data para ver as sessões do app. A barra mostra a parcela usada daquela hora."
                        ))
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.padding(22).frame(width: 572, height: 475).background(Color.surface)
            .task(id: request) {
                let input = report
                let id = app.id
                let key = hour
                let work = Task.detached(priority: .userInitiated) {
                    try AppHourHistory(input, app: id, hour: key, mostTime: request.mostTime)
                }
                do {
                    let result = try await withTaskCancellationHandler {
                        try await work.value
                    } onCancel: {
                        work.cancel()
                    }
                    try Task.checkCancellation()
                    history = result
                    loaded = request
                } catch is CancellationError {} catch { model.errorMessage = error.localizedDescription }
            }
    }
}
