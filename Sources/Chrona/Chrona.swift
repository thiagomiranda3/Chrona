import AppKit
import Charts
import ChronaCore
import SwiftUI

final class LaunchDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = Monitor.shared
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.scheme == "chrona", let host = url.host,
            ["overview", "timeline", "focus"].contains(host)
        else { return }
        guard let page = Page(rawValue: host) else { return }
        Monitor.shared.request(page)
        Monitor.shared.show()
    }
}
@main
struct Chrona: App {
    @NSApplicationDelegateAdaptor(LaunchDelegate.self) var delegate
    @StateObject private var model = Monitor.shared
    @AppStorage("label") var label = 0
    @AppStorage("protect") var protect = false
    var body: some Scene {
        MenuBarExtra {
            QuickView(model: model)
        } label: {
            Image(systemName: model.pausedUntil == nil ? "clock.badge.checkmark" : "pause.circle")
            if !protect {
                if label == 1 { Text(model.today.total.elapsed) }
                if label == 2, let active = model.active { Text(model.status + " · " + active.seconds.elapsed) }
                if label == 3 { Text("\(Int(100 * model.today.focusSeconds / max(1, model.today.total)))%") }
            }
        }.menuBarExtraStyle(.window)
    }
}

struct AppBadge: View {
    let id: String
    @ObservedObject var model: Monitor
    var body: some View {
        HStack(spacing: 8) {
            AppGlyph(id: id, model: model, size: 23)
            Text(model.apps[id]?.name ?? id).lineLimit(1)
        }
    }
}

struct QuickView: View {
    @ObservedObject var model: Monitor
    @Environment(\.dismiss) var dismiss
    @AppStorage("protect") var protect = false
    @AppStorage("appearance") var appearance = "auto"
    @AppStorage("language") var language = "auto"
    @State var bins: [TimeBin] = []

    func open(_ page: Page, app: String? = nil, time: DateInterval? = nil) {
        model.request(page, app: app, time: time)
        dismiss()
        model.show()
    }
    var statusBar: some View {
        HStack(spacing: 9) {
            Brand(size: 21)
            Text("Chrona").font(.system(size: 17, weight: .bold, design: .rounded))
            Spacer()
            let paused = model.pausedUntil != nil
            Circle().fill(paused ? Color.apricot : Color.wave).frame(width: 7, height: 7)
            Text(
                model.preview
                    ? l("Preview", "Prévia") : paused ? l("Paused", "Pausado") : l("Tracking on", "Monitorando")
            )
            .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.quiet)
            Button {
                open(.settings)
            } label: {
                Image(systemName: "gearshape").frame(width: 24, height: 24).foregroundStyle(Color.quiet)
            }.buttonStyle(HoverButton()).help(Page.settings.title).accessibilityLabel(Page.settings.title)
                .keyboardShortcut(",")
        }
    }
    var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(l("Active today", "Ativo hoje")).font(.system(size: 12, weight: .medium)).foregroundStyle(
                        Color.quiet)
                    Text(model.today.total.elapsed).font(.system(size: 30, weight: .semibold, design: .rounded))
                        .tracking(-0.7)
                }
                Spacer()
                Button {
                    open(.focus)
                } label: {
                    VStack(alignment: .trailing, spacing: 6) {
                        Label(l("Focus", "Foco"), systemImage: "scope").font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.lilac)
                        Text(model.today.focusSeconds.elapsed).font(
                            .system(size: 17, weight: .medium, design: .rounded))
                    }
                }.buttonStyle(.plain)
            }
            if !bins.isEmpty {
                UsagePlot(bins: bins, stacked: true, compact: true) { span in open(.timeline, time: span) }.frame(
                    height: 87)
            }
            if let s = model.active {
                HStack {
                    AppBadge(id: s.app, model: model)
                    Spacer()
                    Text(s.start, style: .timer).font(.system(size: 13, weight: .medium)).monospacedDigit()
                        .fixedSize().foregroundStyle(Color.sea)
                }.padding(.horizontal, 10).frame(height: 39).background(
                    Color.sea.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            }
        }.padding(15).surface()
    }
    var appList: some View {
        VStack(alignment: .leading, spacing: 9) {
            let top = ranking(model.today.apps)
            ForEach(Array(top.prefix(5)), id: \.key) { row in
                Button {
                    open(.applications, app: row.key)
                } label: {
                    HStack {
                        AppBadge(id: row.key, model: model).frame(maxWidth: .infinity, alignment: .leading)
                        Track(
                            ratio: row.value / max(top.first?.value ?? 1, 0.001),
                            color: shade(model.apps[row.key]?.category ?? "")
                        ).frame(width: 86)
                        Text(row.value.elapsed).font(.system(size: 12, weight: .medium)).monospacedDigit().frame(
                            width: 64, alignment: .trailing)
                    }.padding(.horizontal, 3).frame(height: 26)
                }.buttonStyle(HoverButton())
            }
        }
    }
    var actions: some View {
        HStack(spacing: 10) {
            Button {
                open(.overview)
            } label: {
                Label(l("Dashboard", "Painel"), systemImage: "square.grid.2x2.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.adaptive(0xffffff, 0x0b2822))
                    .frame(maxWidth: .infinity).frame(height: 34)
                    .background(Color.sea, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).keyboardShortcut("d")
            if model.pausedUntil != nil {
                Button(l("Resume", "Retomar"), systemImage: "play.fill") { model.pause(nil) }
                    .buttonStyle(.plain).padding(.horizontal, 8).frame(height: 34).background(
                        Color.control, in: RoundedRectangle(cornerRadius: 9))
            } else {
                Menu {
                    ForEach([15, 30, 60], id: \.self) { n in
                        Button("\(n) min") { model.pause(Date().addingTimeInterval(Double(n) * 60)) }
                    }
                    Button(l("Until tomorrow", "Até amanhã")) {
                        model.pause(Calendar.current.dateInterval(of: .day, for: Date())?.end)
                    }
                    Button(l("Indefinitely", "Indefinidamente")) { model.pause(.distantFuture) }
                } label: {
                    Label(l("Pause", "Pausar"), systemImage: "pause.fill").frame(height: 34).padding(
                        .horizontal, 11
                    )
                    .background(Color.control, in: RoundedRectangle(cornerRadius: 9))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power").frame(width: 27, height: 32).foregroundStyle(Color.quiet)
            }.buttonStyle(HoverButton()).keyboardShortcut("q").help(l("Quit Chrona", "Sair do Chrona"))
                .accessibilityLabel(l("Quit Chrona", "Sair do Chrona"))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            statusBar
            if !protect {
                summary
                if !model.today.apps.isEmpty { appList }
                if !model.projects.isEmpty {
                    Picker(l("Project", "Projeto"), selection: $model.selectedProject) {
                        Text(l("Automatic", "Automático")).tag("")
                        ForEach(model.projects) { Text($0.id).tag($0.id) }
                    }.onChange(of: model.selectedProject) { model.sample() }
                }
            }
            if !model.availableVersion.isEmpty {
                Link(
                    l("Download ", "Baixar ") + model.availableVersion,
                    destination: URL(string: "https://github.com/thiagomiranda3/Chrona/releases/latest")!)
            }
            if !model.needsAuth && !model.errorMessage.isEmpty {
                Text(model.errorMessage).foregroundStyle(.red).font(.caption)
            }
            Divider()
            actions
        }.padding(16).frame(width: 350).foregroundStyle(Color.ink)
            .background(Color.page.ignoresSafeArea())
            .preferredColorScheme(appearance == "auto" ? nil : appearance == "dark" ? .dark : .light)
            .environment(\.locale, language == "auto" ? Locale.current : Locale(identifier: language))
            .onAppear {
                model.menuOpen = true
                model.sample()
                model.refreshToday()
            }
            .onDisappear { model.menuOpen = false }
            .onReceive(model.$today) { report in
                bins = TimeBin.series(report, interval: nil, isDay: true)
            }
    }
}
