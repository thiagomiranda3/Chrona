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
                        }.buttonStyle(.plain).accessibilityLabel(l("Color ", "Cor ") + String(i + 1))
                            .accessibilityAddTraits(app.color == String(i) ? .isSelected : [])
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
                    ForEach(["Neutral", "Productive", "Distracting"], id: \.self) {
                        Text(categoryName($0)).tag($0)
                    }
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
    @Binding var selection: DateInterval?
    @State private var hideShort = false
    @State private var visible = 80
    @State private var collapsed = Set<Date>()
    @State private var grouped = true

    func clock(_ date: Date, seconds: Bool = false) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let s = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        return seconds ? s + String(format: ":%02d", c.second ?? 0) : s
    }
    func edit(_ row: Session) {
        model.attempt {
            editing = try model.store.history(DateInterval(start: row.start, end: row.end)).sessions.first {
                $0.id == row.id
            }
        }
    }
    func zoom(_ ratio: Double) {
        guard let a = data.sessions.first?.start, let b = data.sessions.last?.end else { return }
        let duration = b.timeIntervalSince(a)
        let width = min(duration, max(60, (selection?.duration ?? duration) * ratio))
        if width >= duration {
            selection = nil
            return
        }
        let center = (selection?.start ?? a).addingTimeInterval((selection?.duration ?? duration) / 2)
        let start = max(a, min(b.addingTimeInterval(-width), center.addingTimeInterval(-width / 2)))
        selection = DateInterval(start: start, duration: width)
    }
    func move(_ step: Int) {
        guard let range = selection, let a = data.sessions.first?.start, let b = data.sessions.last?.end else {
            return
        }
        let start = max(
            a,
            min(
                b.addingTimeInterval(-range.duration),
                range.start.addingTimeInterval(range.duration * Double(step))))
        selection = DateInterval(start: start, duration: range.duration)
    }
    var controls: some View {
        HStack(spacing: 12) {
            Toggle(l("Group by hour", "Agrupar por hora"), isOn: $grouped)
            Toggle(l("Hide visits under 10s", "Ocultar abaixo de 10s"), isOn: $hideShort)
            Spacer()
            if selection != nil {
                Button(l("Reset", "Redefinir")) { selection = nil }.foregroundStyle(Color.sea)
                Button {
                    move(-1)
                } label: {
                    Image(systemName: "chevron.left").frame(width: 25, height: 26)
                }
                .help(l("Previous interval", "Intervalo anterior"))
                Button {
                    move(1)
                } label: {
                    Image(systemName: "chevron.right").frame(width: 25, height: 26)
                }
                .help(l("Next interval", "Próximo intervalo"))
            }
            Button {
                zoom(2)
            } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 25, height: 26)
            }
            .disabled(selection == nil).help(l("Zoom out", "Afastar"))
            Button {
                zoom(0.5)
            } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 25, height: 26)
            }
            .disabled((selection?.duration ?? data.span) <= 60).help(l("Zoom in", "Ampliar"))
        }.toggleStyle(.switch).controlSize(.small).buttonStyle(HoverButton())
    }
    func ribbon(_ rows: [Session], _ range: DateInterval) -> some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let width = geo.size.width
                Canvas { context, size in
                    for row in rows {
                        let x = width * row.start.timeIntervalSince(range.start) / range.duration
                        let w = width * row.seconds / range.duration
                        let color = shade(data.appCategories[row.app] ?? "")
                        let rect = CGRect(x: x, y: 0, width: max(1, w - 1), height: size.height)
                        context.fill(Path(roundedRect: rect, cornerRadius: min(4, w / 3)), with: .color(color))
                    }
                }.background(Color.control).clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle()).onTapGesture { point in
                        let time = range.start.addingTimeInterval(range.duration * (point.x / width))
                        let span = min(range.duration, max(60, range.duration / 4))
                        let start = min(
                            range.end.addingTimeInterval(-span),
                            max(range.start, time.addingTimeInterval(-span / 2)))
                        selection = DateInterval(start: start, duration: span)
                    }.help(l("Click a time to zoom in", "Clique em um horário para ampliar"))
            }.frame(height: 32)
            HStack {
                Text(displayDate(range.start))
                Spacer()
                Text("\(rows.count) " + l("sessions", "sessões"))
                Spacer()
                Text(displayDate(range.end))
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(Color.quiet)
        }
    }
    func breakLabel(_ gap: TimeInterval) -> some View {
        Label(gap.elapsed + l(" between sessions", " entre sessões"), systemImage: "pause.circle")
            .font(.caption).foregroundStyle(Color.quiet)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 15)
    }
    func entry(_ row: Session) -> some View {
        Button {
            edit(row)
        } label: {
            HStack(spacing: 14) {
                Text(clock(row.start, seconds: true)).font(.system(size: 12, design: .monospaced)).foregroundStyle(
                    Color.quiet)
                Capsule().fill(shade(data.appCategories[row.app] ?? "")).frame(width: 3, height: 24)
                AppBadge(id: row.app, model: model)
                if !row.domain.isEmpty { Text(row.domain).foregroundStyle(Color.faint).lineLimit(1) }
                Spacer()
                Text(row.project).foregroundStyle(Color.quiet)
                Text(row.seconds.elapsed).monospacedDigit().fontWeight(.medium)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.faint)
            }.padding(.horizontal, 14).frame(height: 42)
        }.buttonStyle(HoverButton()).help(l("Edit original session", "Editar sessão original"))
    }
    var body: some View {
        let range = selection ?? data.sessions.first.map { DateInterval(start: $0.start, duration: data.span) }
        let rows = data.sessions.compactMap { row -> Session? in
            if hideShort && row.seconds < 10 { return nil }
            if let selection { return row.clipped(to: selection) }
            return row
        }
        VStack(spacing: 18) {
            controls
            if let range, range.duration > 0 { ribbon(rows, range) }
        }.padding(18).surface().onChange(of: selection) {
            collapsed = []
            visible = 80
        }
        if rows.isEmpty { ContentUnavailableView(l("No sessions", "Sem sessões"), systemImage: "clock") }
        let groups = Dictionary(grouping: rows.prefix(visible)) { row in
            grouped ? Calendar.current.dateInterval(of: .hour, for: row.start)!.start : Date.distantPast
        }
        let hours = groups.keys.sorted()
        ForEach(Array(hours.enumerated()), id: \.element) { index, hour in
            let block = groups[hour] ?? []
            if index > 0, !hideShort, let previous = groups[hours[index - 1]]?.last, let first = block.first {
                let gap = first.start.timeIntervalSince(previous.end)
                if gap >= 60 { breakLabel(gap) }
            }
            VStack(spacing: 2) {
                if grouped {
                    Button {
                        if collapsed.contains(hour) { collapsed.remove(hour) } else { collapsed.insert(hour) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: collapsed.contains(hour) ? "chevron.right" : "chevron.down").frame(
                                width: 12)
                            Text(displayDate(hour)).fontWeight(.semibold)
                            Spacer()
                            Text("\(block.count) " + l("sessions", "sessões")).foregroundStyle(Color.faint)
                        }.padding(.horizontal, 14).frame(height: 35)
                    }.buttonStyle(HoverButton())
                    Divider()
                }
                if !grouped || !collapsed.contains(hour) {
                    ForEach(Array(block.enumerated()), id: \.element.id) { n, row in
                        if n > 0 {
                            let gap = row.start.timeIntervalSince(block[n - 1].end)
                            if gap >= 60 && !hideShort {
                                breakLabel(gap)
                            }
                        }
                        entry(row)
                    }
                }
            }.padding(7).surface()
        }
        if rows.count > visible {
            Button(l("Show more", "Mostrar mais")) { visible += 80 }
        }
    }
}
