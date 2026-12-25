import ChronaCore
import SwiftUI

struct AppEditor: View {
    @ObservedObject var model: Monitor
    @State var app: AppInfo
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack {
            Form {
                LabeledContent(app.name, value: app.id)
                TextField(Page.categories.title, text: $app.category)
                HStack {
                    Text(l("Tile color", "Cor do bloco"))
                    ForEach(palette.indices, id: \.self) { i in
                        Button {
                            app.color = String(i)
                        } label: {
                            Circle().fill(palette[i]).frame(width: 18, height: 18)
                                .overlay {
                                    if app.color == String(i) { Image(systemName: "checkmark").font(.caption) }
                                }
                        }.buttonStyle(.plain).accessibilityLabel("Color \(i+1)")
                    }
                }
                TextField("Tags", text: $app.tags, prompt: Text("Swift, Work"))
                Button(l("Import Finder tags", "Importar tags do Finder")) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id),
                        let tags = try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames
                    {
                        app.tags = tags.joined(separator: ", ")
                    }
                }
                TextField(l("Focus group", "Grupo de foco"), text: $app.groupName)
                Picker(l("Productivity", "Produtividade"), selection: $app.rating) {
                    ForEach(["Neutral", "Productive", "Distracting"], id: \.self) { Text($0) }
                }
                Picker(l("Project", "Projeto"), selection: $app.project) {
                    Text("—").tag("")
                    ForEach(model.projects) { Text($0.id).tag($0.id) }
                }
                Stepper(
                    l("Idle timeout", "Inatividade") + " · "
                        + (app.idleMinutes == 0 ? l("Default", "Padrão") : "\(app.idleMinutes) min"),
                    value: $app.idleMinutes, in: 0...240)
                Toggle(l("Ignore future activity", "Ignorar atividade futura"), isOn: $app.ignored)
            }.formStyle(.grouped)
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }
                Spacer()
                Button(l("Save", "Salvar")) {
                    model.update(app)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(app.category.isEmpty)
            }.padding()
        }.frame(width: 490, height: 540)
    }
}

struct SessionEditor: View {
    @ObservedObject var model: Monitor
    @State var session: Session
    @State var confirm = false
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AppBadge(id: session.app, model: model)
            DatePicker(
                l("Start", "Início"), selection: $session.start, displayedComponents: [.date, .hourAndMinute])
            DatePicker(l("End", "Fim"), selection: $session.end, displayedComponents: [.date, .hourAndMinute])
            Picker(l("Project", "Projeto"), selection: $session.project) {
                Text("—").tag("")
                ForEach(model.projects) { Text($0.id).tag($0.id) }
            }
            HStack {
                Button(l("Erase interval", "Apagar intervalo"), role: .destructive) { confirm = true }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }
                Button(l("Save", "Salvar")) {
                    model.attempt {
                        try model.store.edit(session)
                        finish()
                    }
                }.keyboardShortcut(.defaultAction)
            }.disabled(session.start >= session.end)
            if !model.errorMessage.isEmpty { Text(model.errorMessage).foregroundStyle(.red) }
        }.padding(24).frame(width: 450)
            .confirmationDialog(
                l("Delete all activity within these dates?", "Remover toda atividade neste intervalo?"),
                isPresented: $confirm
            ) {
                Button(l("Delete", "Apagar"), role: .destructive) {
                    model.attempt {
                        try model.store.remove(DateInterval(start: session.start, end: session.end))
                        finish()
                    }
                }
            }
    }
    func finish() {
        model.revision += 1
        model.refreshToday()
        dismiss()
    }
}

struct Timeline: View {
    @ObservedObject var model: Monitor
    let data: Report
    @Binding var editing: Session?
    @State var scale = 1.0
    @State var short = false
    var body: some View {
        HStack {
            Toggle(l("Hide visits under 10s", "Ocultar visitas abaixo de 10s"), isOn: $short)
            Spacer()
            Image(systemName: "magnifyingglass")
            Slider(value: $scale, in: 1...4).frame(width: 120)
        }
        ForEach(Array(data.sessions.enumerated()), id: \.element.id) { index, row in
            if index > 0 {
                let gap = row.start.timeIntervalSince(data.sessions[index - 1].end)
                if gap > 1 { Label(gap.elapsed, systemImage: "pause.circle").foregroundStyle(.secondary) }
            }
            if !short || row.seconds >= 10 {
                Button {
                    model.attempt {
                        if let original = try model.store.history(DateInterval(start: row.start, end: row.end))
                            .sessions.first(where: { $0.id == row.id })
                        {
                            editing = original
                        }
                    }
                } label: {
                    VStack(alignment: .leading) {
                        HStack {
                            Text(row.start.formatted(date: .abbreviated, time: .standard)).monospacedDigit()
                            AppBadge(id: row.app, model: model)
                            Spacer()
                            Text(row.project).foregroundStyle(.secondary)
                            Text(row.seconds.elapsed).monospacedDigit()
                        }
                        ProgressView(value: min(1, row.seconds * scale / max(1, data.longest))).tint(.teal)
                    }.padding(12).background(.background, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain)
            }
        }
    }
}
