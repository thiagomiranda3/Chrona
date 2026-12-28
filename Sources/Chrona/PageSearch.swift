import SwiftUI

extension Page {
    struct Group {
        let title: String
        let pages: [Page]
    }
    static func groups(professional: Bool) -> [Group] {
        [
            Group(
                title: l("Workspace", "Painel"),
                pages: professional
                    ? [.overview, .daily, .timeline, .applications, .categories]
                    : [.overview, .daily, .routine, .journal, .timeline, .applications, .categories]),
            professional
                ? Group(
                    title: l("Work", "Trabalho"),
                    pages: [.tasks, .planning, .timesheet, .projects, .calendar, .focus, .insights])
                : Group(
                    title: l("Analysis", "Análise"),
                    pages: [
                        .discover, .lab, .inventory, .memories, .calendar, .focus, .journey, .weekend, .insights,
                    ]),
            Group(title: l("Studio", "Estúdio"), pages: [.ask, .atlas, .intelligence, .context, .records]),
            Group(
                title: l("Planning", "Organização"),
                pages: professional ? [.goals, .reports] : [.goals, .rules, .reports]),
        ]
    }
}

struct PageSearch: View {
    let professional: Bool
    @State var guide = false
    let open: (Page) -> Void
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var matches: [Page] {
        let pages = Page.groups(professional: professional).flatMap(\.pages) + [.settings]
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty
            ? pages
            : pages.filter {
                $0.title.localizedStandardContains(text) || $0.rawValue.localizedStandardContains(text)
            }
    }

    private func select(_ page: Page) {
        dismiss()
        open(page)
    }

    private func shortcut(_ title: String, _ keys: String, _ spoken: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys).font(.system(.body, design: .rounded, weight: .semibold))
                .padding(.vertical, 3).padding(.horizontal, 8)
                .background(Color.control, in: RoundedRectangle(cornerRadius: 6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + ", " + spoken)
    }

    private var shortcuts: some View {
        VStack(spacing: 12) {
            HStack {
                Label(l("Keyboard shortcuts", "Atalhos de teclado"), systemImage: "keyboard").sectionTitle()
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Divider()
            shortcut(l("Find a page", "Buscar uma página"), "⌘ K", "Command K")
            shortcut(l("Show or hide sidebar", "Alternar barra lateral"), "⌥ ⌘ S", "Option Command S")
            shortcut(
                l("Protect and lock both modes", "Proteger e bloquear os dois modos"), "⇧ ⌘ L", "Shift Command L")
            shortcut(l("Keyboard shortcuts", "Atalhos de teclado"), "⌘ /", l("Command slash", "Command barra"))
            Divider()
            shortcut(l("Today", "Hoje"), "⌘ 0", "Command 0")
            shortcut(
                l("Day, week, month, year", "Dia, semana, mês, ano"), "⌘ 1–4",
                l("Command 1 to 4", "Command de 1 a 4"))
            shortcut(
                l("Previous or next period", "Período anterior ou próximo"), "⌥ ⌘ ← / →",
                l("Option Command left or right", "Option Command esquerda ou direita"))
            shortcut(l("Choose date", "Escolher data"), "⇧ ⌘ D", "Shift Command D")
            shortcut(l("Refresh", "Atualizar"), "⌘ R", "Command R")
            Divider()
            shortcut(
                l("Select a chart range", "Selecionar intervalo no gráfico"), "⇧ ← / →",
                l("Shift left or right", "Shift esquerda ou direita"))
            shortcut(
                l("Open or clear selection", "Abrir ou limpar seleção"), "↩ / Esc",
                l("Return or Escape", "Return ou Escape"))
            Divider()
            Button(l("Find a page", "Buscar uma página")) { guide = false }.keyboardShortcut("k")
        }.padding(18).frame(width: 436, height: 490).background(Color.page)
    }

    var body: some View {
        if guide {
            shortcuts
        } else {
            search
        }
    }

    private var search: some View {
        let pages = matches
        return VStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
                TextField(l("Find a page", "Buscar uma página"), text: $query)
                    .accessibilityValue(pages.indices.contains(index) ? query + " · " + pages[index].title : query)
                    .accessibilityHint(
                        l(
                            "Use arrows to choose a page, then press Return.",
                            "Use as setas para escolher uma página e pressione Return.")
                    )
                    .focused($focused).textFieldStyle(.plain).font(.title3)
                    .onSubmit { if pages.indices.contains(index) { select(pages[index]) } }
                    .onKeyPress(.downArrow) {
                        index = min(index + 1, max(0, pages.count - 1))
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        index = max(0, index - 1)
                        return .handled
                    }
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 3) {
                        if pages.isEmpty {
                            ContentUnavailableView.search(text: query)
                        }
                        ForEach(Array(pages.enumerated()), id: \.element) { n, page in
                            Button {
                                select(page)
                            } label: {
                                HStack {
                                    Label(page.title, systemImage: page.icon)
                                    Spacer()
                                    if n == index { Image(systemName: "return").accessibilityHidden(true) }
                                }.padding(9).background(
                                    n == index ? Color.sea.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 9))
                            }.buttonStyle(HoverButton()).accessibilityAddTraits(n == index ? .isSelected : []).id(
                                page)
                        }
                    }
                }.onChange(of: index) { if pages.indices.contains(index) { reader.scrollTo(pages[index]) } }
                    .onChange(of: query) {
                        index = 0
                        if let first = pages.first { reader.scrollTo(first) }
                    }
            }
            Divider()
            HStack {
                Text(l("↑ ↓ Choose   ↩ Open", "↑ ↓ Escolher   ↩ Abrir")).foregroundStyle(Color.quiet)
                Spacer()
                Button(l("Keyboard shortcuts", "Atalhos de teclado") + "  ⌘/") { guide = true }
                    .keyboardShortcut("/").buttonStyle(.link)
            }.font(.caption)
        }.padding(18).frame(width: 436, height: 490).background(Color.page).onAppear { focused = true }
    }
}

#if DEBUG
    /// Walk the native focus loop in a preview. Never log field contents or send global key events.
    @MainActor private func checkKeyLoop(_ window: NSWindow) async {
        func advance(reverse: Bool) async -> ObjectIdentifier? {
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                if reverse { editor.insertBacktab(nil) } else { editor.insertTab(nil) }
            } else if reverse {
                window.selectPreviousKeyView(nil)
            } else {
                window.selectNextKeyView(nil)
            }
            try? await Task.sleep(for: .milliseconds(14))
            guard let responder = window.firstResponder, responder !== window else { return nil }
            // Text fields can share a window's field editor.
            if let editor = responder as? NSTextView, editor.isFieldEditor, let owner = editor.delegate {
                return ObjectIdentifier(owner)
            }
            return ObjectIdentifier(responder)
        }
        var path = [ObjectIdentifier]()
        var seen = Set<ObjectIdentifier>()
        for _ in 0..<256 {
            guard let current = await advance(reverse: false) else {
                print("focus missing", path.count)
                return
            }
            if !seen.insert(current).inserted {
                guard current == path.first else {
                    print("focus subcycle", path.count, path.firstIndex(of: current) ?? -1)
                    return
                }
                for (index, expected) in path.reversed().enumerated() {
                    guard await advance(reverse: true) == expected else {
                        print("focus asymmetric", path.count, index)
                        return
                    }
                }
                print("focus cycle", path.count)
                return
            }
            path.append(current)
        }
        print("focus limit", path.count)
    }

    /// Dispatch to the isolated preview only, without global key events or Accessibility access.
    @MainActor func checkPreviewKeys(_ window: NSWindow) async {
        if ProcessInfo.processInfo.environment["CHRONA_TAB"] == "1" {
            if ProcessInfo.processInfo.environment["CHRONA_AGENDA_GAPS"] != nil {
                for _ in 0..<80 where !WorkBlockReviewView.previewReady {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                guard WorkBlockReviewView.previewReady else { return }
                try? await Task.sleep(for: .milliseconds(150))
            }
            var front = window
            while let sheet = front.attachedSheet { front = sheet }
            await checkKeyLoop(front)
            return
        }
        if ProcessInfo.processInfo.environment["CHRONA_PLAN_VALUES"] == "1" {
            guard let sheet = window.attachedSheet else { return }
            for _ in 0..<8 {
                if let list = sheet.firstResponder as? NSTableView, list.numberOfRows > 1 {
                    list.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                    for (text, code) in [("\u{f701}", UInt16(125)), ("\u{f700}", UInt16(126))] {
                        guard let key = NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber,
                            context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false,
                            keyCode: code)
                        else { return }
                        sheet.sendEvent(key)
                        try? await Task.sleep(for: .milliseconds(80))
                        print("interval row", list.selectedRow)
                    }
                    return
                }
                sheet.selectNextKeyView(nil)
                try? await Task.sleep(for: .milliseconds(60))
            }
            return
        }
        if ProcessInfo.processInfo.environment["CHRONA_RANGE_KEYS"] == "1" {
            // The chart loads asynchronously. Wait for focus before sending the first arrow.
            for _ in 0..<80 where !UsagePlot.previewRangeReady {
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard UsagePlot.previewRangeReady else {
                print("chart did not receive focus")
                return
            }
            let keys: [(String, UInt16, Bool)] = [
                ("\u{f703}", 124, false), ("\u{f702}", 123, true), ("\u{1b}", 53, false),
                ("\u{f703}", 124, true), ("\u{f703}", 124, true), ("\u{f702}", 123, true), ("\r", 36, false),
            ]
            for (text, code, extend) in keys {
                var flags: NSEvent.ModifierFlags = code > 120 ? [.numericPad, .function] : []
                if extend { flags.insert(.shift) }
                guard
                    let press = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil,
                        characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)
                else { return }
                window.sendEvent(press)
                try? await Task.sleep(for: .milliseconds(80))
            }
            return
        }
        let agenda = ProcessInfo.processInfo.environment["CHRONA_AGENDA_KEYS"] == "1"
        if agenda {
            for _ in 0..<80 where !WorkCalendarView.previewGridReady {
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard WorkCalendarView.previewGridReady else {
                print("agenda did not receive focus")
                return
            }
        }
        if agenda || ProcessInfo.processInfo.environment["CHRONA_YEAR_KEYS"] == "1" {
            let keys: [(String, UInt16)] = agenda ? [
                ("\u{f703}", 124), ("\u{f701}", 125), ("\u{f702}", 123), ("\u{f700}", 126),
            ] : [
                ("\u{f702}", 123), ("\u{f701}", 125), ("\u{f703}", 124), ("\u{f700}", 126), ("\r", 36),
            ]
            for (text, code) in keys {
                guard
                    let press = NSEvent.keyEvent(
                        with: .keyDown, location: .zero,
                        modifierFlags: code == 36 ? [] : [.numericPad, .function],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false,
                        keyCode: code)
                else { return }
                window.sendEvent(press)
                try? await Task.sleep(for: .milliseconds(agenda ? 150 : 50))
            }
            return
        }
        func command(
            _ key: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = .command,
            name: String? = nil
        ) async {
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                    keyCode: code)
            else { return }
            let handled = window.performKeyEquivalent(with: event)
            try? await Task.sleep(for: .milliseconds(240))
            print("command-\(name ?? key) \(handled) \(window.attachedSheet != nil)")
        }
        await command("2", 19)
        await command("3", 20)
        await command("4", 21)
        await command("1", 18)
        await command("\u{f702}", 123, [.command, .option, .function, .numericPad], name: "previous")
        await command("\u{f703}", 124, [.command, .option, .function, .numericPad], name: "next")
        await command("3", 20)
        await command("0", 29)
        await command("/", 44)
    }
#endif
