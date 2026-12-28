import ChronaCore
import SwiftUI

struct AppEditor: View {
    @ObservedObject var model: Monitor
    @State var app: AppInfo
    @State private var mask = false
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack {
            Form {
                LabeledContent(app.name, value: app.id)
                HStack {
                    TextField(
                        l("Category", "Categoria"),
                        text: Binding(
                            get: { app.category },
                            set: {
                                app.category = $0
                                app.automaticCategory = false
                            }))
                    if app.id != Confidential.id {
                        Button(l("Automatic", "Automática")) {
                            let url =
                                model.preview
                                ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)
                            app.category =
                                CategorySuggestion.lookup(app.id, app.name, url: url)?.category
                                ?? AppInfo.otherApps
                            app.automaticCategory = true
                        }.help(l("Use macOS or the local catalog", "Usar o macOS ou o catálogo local"))
                    }
                }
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
                if model.professional || !model.projects.isEmpty {
                    Picker(l("Project", "Projeto"), selection: $app.project) {
                        Text("—").tag("")
                        ForEach(model.projects) { Text($0.id).tag($0.id) }
                    }
                }
                Stepper(
                    l("Idle timeout", "Inatividade") + " · "
                        + (app.idleMinutes == 0 ? l("Default", "Padrão") : "\(app.idleMinutes) min"),
                    value: $app.idleMinutes, in: 0...240)
                if app.id != Confidential.id {
                    Toggle(l("Group future use under Private", "Agrupar uso futuro em Privado"), isOn: $mask)
                        .disabled(app.ignored)
                    hint(
                        l(
                            "Keeps the local rule. Future sessions omit app identity, project, domain and context.",
                            "Mantém a regra local. Sessões futuras omitem a identidade do app, projeto, domínio e contexto."
                        ))
                }
                Toggle(l("Ignore future activity", "Ignorar atividade futura"), isOn: $app.ignored)
            }.formStyle(.grouped)
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }
                Spacer()
                Button(l("Save", "Salvar")) {
                    var ids = Set(model.defaults.stringArray(forKey: "privateApps") ?? [])
                    if mask { ids.insert(app.id) } else { ids.remove(app.id) }
                    model.defaults.set(Array(ids), forKey: "privateApps")
                    app.category = app.category.trimmingCharacters(in: .whitespacesAndNewlines)
                    if app.automaticCategory != false, let current = model.apps[app.id], app.needsCategory,
                        !current.needsCategory
                    {
                        app.category = current.category
                    }
                    model.update(app)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(
                    app.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding()
        }.frame(width: 510, height: 610).onAppear {
            mask = model.defaults.stringArray(forKey: "privateApps")?.contains(app.id) == true
        }
    }
}

/// SwiftUI's macOS DatePicker omits seconds. Use the system AppKit control.
struct SessionTime: NSViewRepresentable {
    let label: String
    @Binding var value: Date
    @MainActor final class Coordinator: NSObject {
        var binding: Binding<Date>
        init(_ binding: Binding<Date>) { self.binding = binding }
        @objc func changed(_ picker: NSDatePicker) {
            binding.wrappedValue = picker.dateValue
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($value) }
    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinuteSecond]
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        picker.isContinuous = true
        return picker
    }
    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.binding = $value
        picker.setAccessibilityLabel(label)
        if picker.locale != context.environment.locale { picker.locale = context.environment.locale }
        if picker.dateValue != value { picker.dateValue = value }
    }
}
struct SessionEditor: View {
    @ObservedObject var model: Monitor
    @State var session: Session
    var reviewReason: ReviewReason? = nil
    @State var confirm = false
    @Environment(\.dismiss) var dismiss
    private var suggestion: SessionPurpose? {
        guard !model.professional, let app = model.apps[session.app],
            !Set(model.defaults.stringArray(forKey: "privateApps") ?? []).contains(app.id)
        else { return nil }
        return session.suggestedPurpose(
            for: app, focusLabels: model.defaults.bool(forKey: "focusLabels"),
            developer: model.defaults.bool(forKey: "devInsights"))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AppBadge(id: session.app, model: model)
            if let reason = reviewReason {
                VStack(alignment: .leading, spacing: 6) {
                    Label(reason.label, systemImage: reason.symbol).font(.headline).foregroundStyle(reason.tint)
                    Text(reason.explanation).font(.callout)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(
                    reason.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                GridRow {
                    Text(l("Start", "Início")).foregroundStyle(Color.quiet)
                    SessionTime(label: l("Start", "Início"), value: $session.start).fixedSize()
                }
                GridRow {
                    Text(l("End", "Fim")).foregroundStyle(Color.quiet)
                    SessionTime(label: l("End", "Fim"), value: $session.end).fixedSize()
                }
                GridRow {
                    Text(l("Duration", "Duração")).foregroundStyle(Color.quiet)
                    if session.start >= session.end {
                        Text(l("End must be later than start.", "O fim deve ser posterior ao início."))
                            .foregroundStyle(Color.rose)
                    } else {
                        Text(session.seconds.preciseElapsed).font(
                            .system(.body, design: .rounded).weight(.semibold)
                        ).monospacedDigit()
                    }
                }
                if session.app != Confidential.id {
                    GridRow {
                        Text(l("Purpose", "Finalidade")).foregroundStyle(Color.quiet)
                        Picker(l("Purpose", "Finalidade"), selection: $session.purpose) {
                            Text(l("Automatic", "Automática")).tag(nil as SessionPurpose?)
                            ForEach(SessionPurpose.allCases, id: \.self) { value in
                                Text(categoryName(value.rawValue)).tag(Optional(value))
                            }
                        }.labelsHidden().help(
                            l("Only for the category breakdown.", "Usada apenas no detalhamento por categoria."))
                    }
                }
                if model.professional || !model.projects.isEmpty {
                    GridRow {
                        Text(l("Project", "Projeto")).foregroundStyle(Color.quiet)
                        Picker(l("Project", "Projeto"), selection: $session.project) {
                            Text("—").tag("")
                            ForEach(model.projects) { Text($0.id).tag($0.id) }
                        }.labelsHidden()
                    }
                }
            }
            if let suggestion {
                HStack {
                    Label(l("From recorded context", "Pelo contexto registrado"), systemImage: "lightbulb")
                        .foregroundStyle(Color.quiet)
                    Spacer()
                    Button(l("Use ", "Usar ") + categoryName(suggestion.rawValue)) {
                        session.purpose = suggestion
                    }
                }.font(.callout)
            }
            Divider()
            HStack {
                Button(l("Erase interval", "Apagar intervalo"), role: .destructive) { confirm = true }.disabled(
                    session.start >= session.end)
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) {
                    model.attempt {
                        try model.store.edit(session)
                        finish()
                    }
                }.keyboardShortcut(.defaultAction).disabled(session.start >= session.end)
            }
            if !model.errorMessage.isEmpty { Text(model.errorMessage).foregroundStyle(.red) }
        }.padding(24).frame(width: 450).background(Color.page)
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
    let revision: Int
    let range: DateInterval?
    @State private var note: JournalEdit?
    @State private var notes = [JournalEntry]()
    private struct Request: Equatable {
        let revision: Int
        let selection: DateInterval?
        let hideShort: Bool
    }
    @State private var loaded: Request?
    @State private var slice: TimelineSlice?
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
                .help(l("Previous interval", "Intervalo anterior")).accessibilityLabel(
                    l("Previous interval", "Intervalo anterior"))
                Button {
                    move(1)
                } label: {
                    Image(systemName: "chevron.right").frame(width: 25, height: 26)
                }
                .help(l("Next interval", "Próximo intervalo")).accessibilityLabel(
                    l("Next interval", "Próximo intervalo"))
            }
            Button {
                zoom(2)
            } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 25, height: 26)
            }
            .disabled(selection == nil).help(l("Zoom out", "Afastar")).accessibilityLabel(l("Zoom out", "Afastar"))
            Button {
                zoom(0.5)
            } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 25, height: 26)
            }
            .disabled((selection?.duration ?? data.span) <= 60).help(l("Zoom in", "Ampliar")).accessibilityLabel(
                l("Zoom in", "Ampliar"))
        }.toggleStyle(.switch).controlSize(.small).buttonStyle(HoverButton())
    }
    private var timelineNotes: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Button {
                    let end = min(Date(), range?.end ?? .now)
                    let defaultSpan = DateInterval(start: end.addingTimeInterval(-1800), end: end)
                    let span = selection ?? defaultSpan
                    note = JournalEdit(.init(.note, start: span.start, end: span.end))
                } label: {
                    Label(
                        selection == nil
                            ? l("New time note", "Nova nota de intervalo")
                            : l("Annotate selection", "Anotar seleção"), systemImage: "square.and.pencil")
                }
                Spacer()
            }
            if !notes.isEmpty {
                DisclosureGroup(l("Time notes", "Notas de intervalo") + " · \(notes.count)") {
                    ForEach(notes) { entry in
                        Button {
                            note = JournalEdit(entry, existing: true)
                        } label: {
                            HStack {
                                Text(displayDate(entry.start)).foregroundStyle(Color.quiet)
                                Text(entry.text).lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Color.faint)
                            }.padding(7)
                        }.buttonStyle(HoverButton())
                    }
                }
            }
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
                Capsule().fill(slice?.lanes.firstIndex { $0.app == row.app }.map { palette[$0] } ?? .quiet).frame(
                    width: 3, height: 24)
                AppBadge(id: row.app, model: model)
                if !row.domain.isEmpty { Text(row.domain).foregroundStyle(Color.faint).lineLimit(1) }
                Spacer()
                Text(row.project).foregroundStyle(Color.quiet).lineLimit(1)
                Text(row.seconds.elapsed).monospacedDigit().fontWeight(.medium)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.faint)
            }.padding(.horizontal, 14).frame(height: 42)
        }.buttonStyle(HoverButton()).help(l("Edit original session", "Editar sessão original"))
            .contextMenu {
                Button(l("Edit original session", "Editar sessão original")) { edit(row) }
                if !model.professional {
                    Button(l("Add time note", "Adicionar nota ao intervalo")) {
                        note = JournalEdit(.init(.note, start: row.start, end: row.end))
                    }
                }
            }
    }
    var body: some View {
        let request = Request(revision: revision, selection: selection, hideShort: hideShort)
        VStack(spacing: 14) {
            controls
            if !model.professional { timelineNotes }
            if loaded == request, let slice {
                if !slice.rows.isEmpty {
                    ActivityMap(model: model, slice: slice, selection: $selection).id(selection)
                } else {
                    ContentUnavailableView(
                        l("No sessions in this interval", "Sem sessões neste intervalo"), systemImage: "clock")
                }
            } else {
                ProgressView().frame(height: 100)
            }
        }.padding(18).surface()
            .sheet(item: $note) { JournalEditor(model: model, edit: $0) }
            .task(id: request) {
                guard !model.professional else { return }
                notes = []
                let interval = selection ?? range
                let store = model.store
                do {
                    let rows = try await Task.detached { try store.journal(.note, in: interval) }.value
                    if !Task.isCancelled { notes = rows }
                } catch { model.errorMessage = error.localizedDescription }
            }
            .task(id: request) {
                guard loaded != request else { return }
                let source = data.sessions
                let work = Task.detached(priority: .userInitiated) {
                    try TimelineSlice(source, selection: request.selection, hideShort: request.hideShort)
                }
                do {
                    let result = try await withTaskCancellationHandler {
                        try await work.value
                    } onCancel: {
                        work.cancel()
                    }
                    try Task.checkCancellation()
                    if loaded?.selection != selection || loaded?.hideShort != hideShort {
                        collapsed = []
                        visible = 80
                    }
                    slice = result
                    loaded = request
                } catch is CancellationError {} catch { model.errorMessage = error.localizedDescription }
            }
        if loaded == request, let slice { list(slice.rows) }
    }
    @ViewBuilder func list(_ rows: [Session]) -> some View {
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
                            Text(
                                "\(block.count) "
                                    + (block.count == 1 ? l("session", "sessão") : l("sessions", "sessões"))
                            ).foregroundStyle(Color.faint)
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

private struct ActivityMap: View {
    let model: Monitor
    let slice: TimelineSlice
    @Binding var selection: DateInterval?
    @State private var hover: Double?
    @State private var cursor: Int?
    @GestureState private var drag: ClosedRange<Double>?
    @FocusState private var focused: Bool

    private let pitch: CGFloat = 33
    private let nameWidth: CGFloat = 142
    private let timeWidth: CGFloat = 72

    private func timestamp(_ date: Date, in range: DateInterval, detail: Bool = false) -> String {
        let cal = Calendar.current
        let day = cal.isDate(range.start, inSameDayAs: range.end)
        let stamp = date.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated))
        if range.duration >= 172800 && !detail { return stamp }
        let pieces = cal.dateComponents([.hour, .minute, .second], from: date)
        let time = String(format: "%02d:%02d", pieces.hour ?? 0, pieces.minute ?? 0)
        let seconds = detail || range.duration < 300 ? String(format: ":%02d", pieces.second ?? 0) : ""
        let offset =
            detail && cal.timeZone.secondsFromGMT(for: range.start) != cal.timeZone.secondsFromGMT(for: range.end)
            ? " " + (cal.timeZone.abbreviation(for: date) ?? "") : ""
        return (day ? "" : stamp + " ") + time + seconds + offset
    }

    private func selected(_ range: DateInterval) -> Int? {
        if let hover { return slice.index(at: range.start.addingTimeInterval(hover * range.duration)) }
        if let cursor, slice.rows.indices.contains(cursor) { return cursor }
        return nil
    }

    private func inspect(_ index: Int, range: DateInterval) -> String {
        let row = slice.rows[index]
        return (model.apps[row.app]?.name ?? row.app) + "   ·   " + timestamp(row.start, in: range, detail: true)
            + " – " + timestamp(row.end, in: range, detail: true) + "   ·   " + row.seconds.elapsed
    }
    private func step(_ direction: Int, in range: DateInterval) {
        let position = selected(range) ?? 0
        hover = nil
        cursor = max(0, min(slice.rows.count - 1, position + direction))
    }
    private func activate(_ range: DateInterval) {
        guard !slice.rows.isEmpty else { return }
        let index = selected(range) ?? 0
        let row = slice.rows[index]
        let middle = row.start.timeIntervalSince(range.start) + row.seconds / 2
        if let zoom = slice.zoom(from: middle / range.duration) { selection = zoom }
    }

    private func laneColor(_ index: Int) -> Color {
        slice.lanes[index].app == nil ? Color.quiet : palette[index]
    }

    var body: some View {
        if let range = slice.range, range.duration > 0, !slice.rows.isEmpty {
            VStack(spacing: 12) {
                HStack {
                    Text(l("Activity by app", "Atividade por app")).sectionTitle().accessibilityAddTraits(
                        .isHeader)
                    Spacer()
                    Text(
                        "\(slice.rows.count) "
                            + (slice.rows.count == 1 ? l("session", "sessão") : l("sessions", "sessões"))
                    ).foregroundStyle(Color.quiet)
                    Text(slice.total.elapsed).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.sea)
                        .padding(.horizontal, 9).padding(.vertical, 4).background(
                            Color.sea.opacity(0.10), in: Capsule())
                }
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(slice.lanes.indices, id: \.self) { i in
                            HStack(spacing: 7) {
                                if let app = slice.lanes[i].app {
                                    AppGlyph(id: app, model: model, size: 20)
                                    Text(model.apps[app]?.name ?? app).lineLimit(1)
                                } else {
                                    Image(systemName: "square.grid.2x2.fill").foregroundStyle(Color.quiet).frame(
                                        width: 20)
                                    Text(l("Others", "Outros"))
                                }
                            }.frame(height: pitch)
                        }
                    }.frame(width: nameWidth, alignment: .leading)
                    plot(range)
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(slice.lanes.indices, id: \.self) { i in
                            Text(slice.lanes[i].seconds.elapsed).monospacedDigit().frame(height: pitch)
                        }
                    }.frame(width: timeWidth, alignment: .trailing)
                }
                Divider()
                footer(range)
            }.font(.system(size: 12, weight: .medium))
        }
    }

    @ViewBuilder private func footer(_ range: DateInterval) -> some View {
        HStack(spacing: 7) {
            if let drag {
                Image(systemName: "arrow.left.and.right")
                if let zoom = slice.zoom(from: drag.lowerBound, to: drag.upperBound) {
                    Text(
                        timestamp(zoom.start, in: range, detail: true) + " – "
                            + timestamp(zoom.end, in: range, detail: true) + "   ·   " + zoom.duration.elapsed)
                }
            } else if let index = selected(range) {
                Image(systemName: "clock").foregroundStyle(Color.sea)
                Text(inspect(index, range: range)).foregroundStyle(Color.ink)
            } else if let hover {
                Image(systemName: "minus.circle")
                Text(
                    timestamp(range.start.addingTimeInterval(hover * range.duration), in: range, detail: true)
                        + "   ·   " + l("No recorded session", "Sem sessão registrada"))
            } else {
                Image(systemName: "cursorarrow.motionlines")
                Text(
                    range.duration > 60
                        ? l(
                            "Hover to inspect · Drag to zoom · ← → to step through sessions",
                            "Passe o cursor para explorar · Arraste para ampliar · ← → para navegar")
                        : l(
                            "Hover or use ← → to inspect sessions",
                            "Passe o cursor ou use ← → para explorar as sessões"))
            }
            Spacer(minLength: 0)
        }.lineLimit(1).minimumScaleFactor(0.72).monospacedDigit().foregroundStyle(Color.quiet).frame(height: 18)
    }

    private func plot(_ range: DateInterval) -> some View {
        let height = pitch * CGFloat(slice.lanes.count)
        let selectedIndex = selected(range)
        return chart(range, height: height, selectedIndex: selectedIndex)
            .focusable(true).focused($focused)
            .onChange(of: focused) { cursor = focused ? 0 : nil }
            .onKeyPress(.leftArrow) {
                step(-1, in: range)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                step(1, in: range)
                return .handled
            }
            .onKeyPress(.return) {
                activate(range)
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(l("Activity by app", "Atividade por app"))
            .accessibilityValue(inspect(selectedIndex ?? 0, range: range))
            .accessibilityAdjustableAction { direction in
                step(direction == .increment ? 1 : -1, in: range)
            }
            .accessibilityAction { activate(range) }
    }
    private func chart(_ range: DateInterval, height: CGFloat, selectedIndex: Int?) -> some View {
        return GeometryReader { box in
            let w = max(1, box.size.width)
            let crossing = !Calendar.current.isDate(range.start, inSameDayAs: range.end)
            let ticks = crossing ? (range.duration < 172800 ? 2 : 3) : (range.duration < 300 ? 3 : 4)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    for i in slice.lanes.indices {
                        let y = CGFloat(i) * pitch + 7
                        let track = CGRect(x: 0, y: y, width: w, height: pitch - 14)
                        context.fill(
                            Path(roundedRect: track, cornerRadius: 5), with: .color(Color.control.opacity(0.65)))
                        let hue = laneColor(i)
                        let fill = GraphicsContext.Shading.linearGradient(
                            Gradient(colors: [hue, hue.opacity(0.76)]), startPoint: CGPoint(x: 0, y: y),
                            endPoint: CGPoint(x: 0, y: y + pitch - 14))
                        for run in slice.lanes[i].runs {
                            let x = w * run.start.timeIntervalSince(range.start) / range.duration
                            let length = max(1.1, w * run.duration / range.duration)
                            let rect = CGRect(x: min(w - length, x), y: y, width: length, height: track.height)
                            context.fill(Path(roundedRect: rect, cornerRadius: min(5, length / 3)), with: fill)
                        }
                    }
                    for i in 1..<ticks {
                        let x = w * Double(i) / Double(ticks)
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: height))
                        context.stroke(
                            path, with: .color(Color.quiet.opacity(0.32)),
                            style: StrokeStyle(lineWidth: 0.7, dash: [2, 3]))
                    }
                }
                if let drag {
                    Rectangle().fill(Color.sea.opacity(0.14)).overlay(Rectangle().strokeBorder(Color.sea))
                        .frame(width: w * (drag.upperBound - drag.lowerBound), height: height)
                        .offset(x: w * drag.lowerBound)
                } else if let selectedIndex {
                    let row = slice.rows[selectedIndex]
                    let lane = slice.lanes.firstIndex { $0.app == row.app } ?? slice.lanes.count - 1
                    let x = w * row.start.timeIntervalSince(range.start) / range.duration
                    let length = max(3, w * row.seconds / range.duration)
                    RoundedRectangle(cornerRadius: 4).strokeBorder(Color.ink, lineWidth: 1.5)
                        .frame(width: length, height: pitch - 10).offset(
                            x: min(x, w - length), y: Double(lane) * pitch + 5)
                }
                if let hover, drag == nil {
                    Rectangle().fill(Color.ink.opacity(0.8)).frame(width: 1, height: height).offset(x: w * hover)
                }
                ForEach(0...ticks, id: \.self) { i in
                    let fraction = Double(i) / Double(ticks)
                    Text(timestamp(range.start.addingTimeInterval(range.duration * fraction), in: range))
                        .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(Color.quiet)
                        .fixedSize().position(x: min(w - 20, max(20, w * fraction)), y: height + 11)
                }
            }.frame(width: w, height: height).contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let point) = phase { hover = min(1, max(0, point.x / w)) } else { hover = nil }
                }
                .gesture(
                    DragGesture(minimumDistance: 0).updating($drag) { value, state, _ in
                        guard abs(value.translation.width) >= 4, range.duration > 60 else { return }
                        let a = min(1.0, max(0.0, Double(value.startLocation.x / w)))
                        let b = min(1.0, max(0.0, Double(value.location.x / w)))
                        state = min(a, b)...max(a, b)
                    }.onEnded { value in
                        let end: Double? = abs(value.translation.width) >= 4 ? Double(value.location.x / w) : nil
                        if let zoom = slice.zoom(from: value.startLocation.x / w, to: end) { selection = zoom }
                    })
        }.frame(height: height + 20)

    }
}
