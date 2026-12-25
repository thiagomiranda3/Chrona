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
        Monitor.shared.requestedPage = Page(rawValue: host)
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
            if let icon = model.icons[id] {
                Image(nsImage: icon).resizable().frame(width: 20, height: 20)
            } else {
                Image(systemName: "app.dashed").frame(width: 20)
            }
            Text(model.apps[id]?.name ?? id).lineLimit(1)
        }
    }
}

struct QuickView: View {
    @ObservedObject var model: Monitor
    @Environment(\.dismiss) var dismiss
    @AppStorage("protect") var protect = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Chrona", systemImage: "clock.badge.checkmark").font(.headline)
                Spacer()
                Circle().fill(model.active == nil ? .orange : .green).frame(width: 7, height: 7)
                if !protect { Text(model.status).foregroundStyle(.secondary).lineLimit(1) }
            }
            if !protect {
                VStack(alignment: .leading) {
                    Text(l("Active today", "Ativo hoje")).foregroundStyle(.secondary)
                    Text(model.today.total.elapsed).font(.system(size: 32, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Chart(Array(0..<24), id: \.self) { hour in
                        BarMark(x: .value("Hour", hour), y: .value("Seconds", model.today.hourly[hour] ?? 0))
                            .foregroundStyle(.teal.gradient).cornerRadius(2)
                    }.chartYAxis(.hidden).chartXScale(domain: 0...23).frame(height: 64)
                }
                if let s = model.active {
                    HStack {
                        AppBadge(id: s.app, model: model)
                        Spacer()
                        Text(s.start, style: .timer).monospacedDigit().fixedSize()
                    }.padding(10).background(.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }
                ForEach(model.today.apps.sorted { $0.value > $1.value }.prefix(5), id: \.key) { key, value in
                    HStack {
                        AppBadge(id: key, model: model)
                        Spacer()
                        Text(value.elapsed).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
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
            if !model.errorMessage.isEmpty { Text(model.errorMessage).foregroundStyle(.red).font(.caption) }
            Divider()
            HStack {
                if model.pausedUntil != nil {
                    Button(l("Resume", "Retomar"), systemImage: "play") { model.pause(nil) }
                } else {
                    Menu(l("Pause", "Pausar"), systemImage: "pause") {
                        ForEach([15, 30, 60], id: \.self) { n in
                            Button("\(n) min") { model.pause(Date().addingTimeInterval(Double(n) * 60)) }
                        }
                        Button(l("Until tomorrow", "Até amanhã")) {
                            model.pause(Calendar.current.dateInterval(of: .day, for: Date())?.end)
                        }
                        Button(l("Indefinitely", "Indefinidamente")) { model.pause(.distantFuture) }
                    }.fixedSize()
                }
                Spacer()
                Button(l("Dashboard", "Painel")) {
                    dismiss()
                    model.show()
                }.buttonStyle(.borderedProminent).keyboardShortcut("d")
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .keyboardShortcut("q").help(l("Quit", "Sair"))
            }
        }.padding(18).frame(width: 322)
            .onAppear {
                model.menuOpen = true
                model.sample()
                model.refreshToday()
            }
            .onDisappear { model.menuOpen = false }
    }
}
