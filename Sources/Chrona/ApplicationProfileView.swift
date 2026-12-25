import ChronaCore
import SwiftUI

struct ApplicationProfileView: View {
    @ObservedObject var model: Monitor
    let app: AppInfo
    let profile: AppProfile?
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
            if let profile {
                metrics(profile)
                ProfileHours(hours: profile.hourly, peak: profile.peakHour, hue: hue)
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
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(label(hour)).accessibilityValue(value.elapsed)
                }
            }
        }.padding(18).surface()
    }
}
