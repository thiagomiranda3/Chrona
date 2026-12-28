import AppKit
import ChronaCore
import SwiftUI

struct ModeChooser: View {
    @ObservedObject var hub: ModeHub
    @State private var selection: ModeChoice = .personal
    private func tile(_ mode: TrackingMode) -> some View {
        let choice: ModeChoice = mode == .personal ? .personal : .professional
        let selected = selection.modes.contains(mode)
        return Button {
            selection = choice
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: mode.symbol).font(.system(size: 22, weight: .medium))
                        .foregroundStyle(mode.color).frame(width: 46, height: 46)
                        .background(mode.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(
                        selected ? mode.color : Color.quiet)
                }
                Text(mode.title).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(
                    Color.ink)
                Text(
                    mode == .personal
                        ? l(
                            "See your habits, focus and app usage throughout the day.",
                            "Entenda seus hábitos, seu foco e o uso de apps ao longo do dia.")
                        : l(
                            "Track work separately by project, client and schedule.",
                            "Acompanhe o trabalho por projeto, cliente e horário.")
                )
                .font(.body).lineSpacing(3).foregroundStyle(Color.quiet).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }.padding(20).frame(maxWidth: .infinity, minHeight: 188, alignment: .topLeading)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 17))
                .overlay(
                    RoundedRectangle(cornerRadius: 17).strokeBorder(
                        selected ? mode.color : Color.rule, lineWidth: selected ? 2 : 1)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack {
                Brand(size: 26)
                Text("Chrona").font(.system(size: 20, weight: .bold, design: .rounded))
            }
            Text(
                hub.choice == nil
                    ? l("What would you like to track?", "O que você quer acompanhar?")
                    : l("Choose your modes", "Escolha seus modos")
            ).font(.system(size: 28, weight: .bold)).tracking(-0.6)
            HStack(spacing: 14) {
                tile(.personal)
                tile(.professional)
            }
            Toggle(
                l("Track both at the same time", "Registrar nos dois modos ao mesmo tempo"),
                isOn: Binding(get: { selection == .both }, set: { selection = $0 ? .both : .personal })
            ).toggleStyle(.switch).fontWeight(.medium)
            Label(
                l(
                    "Each mode has its own history and permissions. Switching views never transfers time. Disabled modes keep their data and stop collecting. MCP access and local API keys are revoked when a mode is disabled.",
                    "Cada modo tem seu histórico e permissões. Trocar de painel não transfere tempo. Desativar um modo mantém os dados, interrompe a coleta e revoga o acesso MCP e as chaves da API local."
                ), systemImage: "lock.shield"
            ).font(.callout).lineSpacing(2).foregroundStyle(Color.quiet).fixedSize(
                horizontal: false, vertical: true)
            if !hub.failure.isEmpty { Text(hub.failure).foregroundStyle(Color.rose).fixedSize(horizontal: false, vertical: true) }
            if let mode = hub.unavailable { StorageRecovery(hub: hub, mode: mode, selected: $selection) }
            HStack {
                if hub.choice != nil {
                    Button(l("Cancel", "Cancelar")) { hub.cancelChoice() }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button {
                    hub.choose(selection)
                } label: {
                    Text(hub.choice == nil ? l("Start", "Começar") : l("Apply", "Aplicar")).fontWeight(.semibold)
                        .foregroundStyle(Color.white).padding(.horizontal, 27).padding(.vertical, 10)
                        .background(
                            Color(red: 0.02, green: 0.44, blue: 0.37), in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).keyboardShortcut(.defaultAction)
            }
        }.padding(34).padding(.top, 8).frame(width: 626).background(Color.page).foregroundStyle(Color.ink)
            .onAppear {
                selection = hub.choice ?? (hub.preview ? nil : UserDefaults.standard.string(forKey: "enabledModes").flatMap(ModeChoice.init(rawValue:))) ?? .personal
            }
    }
}
struct ModeLink: View {
    @ObservedObject var hub: ModeHub
    @ObservedObject var model: Monitor
    var rail = false
    var body: some View {
        if hub.dual {
            Menu {
                ForEach(TrackingMode.allCases) { target in
                    Button {
                        hub.select(target, open: true)
                    } label: {
                        Label(target.title, systemImage: target.symbol)
                    }
                }
                Divider()
                Button(l("Manage modes…", "Gerenciar modos…")) { hub.presentChoice() }
            } label: {
                if rail {
                    Image(systemName: model.mode.symbol).foregroundStyle(model.mode.color)
                        .accessibilityLabel(model.mode.title)
                } else {
                    Label(model.mode.title, systemImage: model.mode.symbol).fontWeight(.medium).foregroundStyle(
                        model.mode.color
                    ).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.menuStyle(.borderlessButton).padding(9).background(
                model.mode.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10)
            )
            .padding(.horizontal, 16).padding(.bottom, 15)
        } else if model.professional && rail {
            Image(systemName: model.mode.symbol).foregroundStyle(model.mode.color)
                .accessibilityLabel(model.mode.title)
        } else if model.professional {
            Label(model.mode.title, systemImage: model.mode.symbol).foregroundStyle(model.mode.color).frame(
                maxWidth: .infinity, alignment: .leading
            ).padding(.leading, 24).padding(.bottom, 14)
        }
    }
}
struct MenuModes: View {
    @AppStorage("splitMenus", store: .standard) var splitMenus = false
    @ObservedObject var hub: ModeHub
    @ObservedObject var model: Monitor
    var body: some View {
        if hub.dual {
            if !splitMenus {
                HStack(spacing: 4) {
                    ForEach(TrackingMode.allCases) { mode in
                        let active = mode == model.mode
                        Button {
                            hub.select(mode)
                        } label: {
                            Label(mode.title, systemImage: mode.symbol).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(active ? mode.color : Color.quiet)
                                .frame(maxWidth: .infinity, minHeight: 29)
                                .background(
                                    active ? Color.surface : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.padding(3).background(Color.control, in: RoundedRectangle(cornerRadius: 10))
            } else {
                Label(model.mode.title, systemImage: model.mode.symbol).foregroundStyle(model.mode.color).font(
                    .headline)
            }
            if let other = hub.all.first(where: { $0.mode != model.mode }) {
                OtherModeControls(hub: hub, model: other)
            }
        }
    }
}
private struct OtherModeControls: View {
    @ObservedObject var hub: ModeHub
    @ObservedObject var model: Monitor
    var body: some View {
        HStack {
            Circle().fill(model.pausedUntil != nil || model.outsideSchedule ? Color.apricot : model.mode.color)
                .frame(width: 6, height: 6)
            Text(model.mode.title)
            Text(
                model.pausedUntil != nil
                    ? l("Paused", "Pausado")
                    : model.outsideSchedule ? l("Off hours", "Fora do horário") : l("On", "Ativo")
            ).foregroundStyle(Color.quiet)
            Spacer()
            Button {
                model.pause(model.pausedUntil == nil ? .distantFuture : nil)
            } label: {
                Image(systemName: model.pausedUntil == nil ? "pause.fill" : "play.fill")
            }.buttonStyle(.plain).accessibilityLabel(
                (model.pausedUntil == nil ? l("Pause ", "Pausar ") : l("Resume ", "Retomar ")) + model.mode.title)
            Menu {
                Button(l("Pause both", "Pausar ambos")) { hub.pauseAll(.distantFuture) }
                Button(l("Resume both", "Retomar ambos")) { hub.pauseAll(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel(l("Both modes", "Ambos os modos"))
        }.font(.caption)
    }
}
struct ModeSettings: View {
    @AppStorage("splitMenus", store: .standard) var splitMenus = false
    @ObservedObject var hub: ModeHub
    @ObservedObject var model: Monitor
    var body: some View {
        Section(l("Tracking mode", "Modo de monitoramento")) {
            HStack {
                Label(model.mode.title, systemImage: model.mode.symbol).foregroundStyle(model.mode.color)
                    .fontWeight(.semibold)
                Spacer()
                Button(l("Manage modes…", "Gerenciar modos…")) { hub.presentChoice() }
            }
            Text(
                l(
                    "This window changes only the current mode. Language, appearance, app updates, launch at login and the global pause shortcut apply to the entire app.",
                    "Esta janela configura o modo atual. Idioma, aparência, atualizações, início com o Mac e atalho global de pausa valem para todo o app."
                )
            ).font(.caption)
            if hub.dual, let other = hub.all.first(where: { $0.mode != model.mode }) {
                Toggle(l("Separate menu bar icons", "Ícones separados na barra de menu"), isOn: $splitMenus)
                Button(l("Open ", "Abrir ") + other.mode.title) { hub.select(other.mode, open: true) }
            }
        }
    }
}
