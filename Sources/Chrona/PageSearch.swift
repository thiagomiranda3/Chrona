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
                    pages: [.discover, .lab, .inventory, .memories, .calendar, .focus, .journey, .weekend, .insights]),
            Group(title: l("Studio", "Estúdio"), pages: [.ask, .atlas, .intelligence, .context, .records]),
            Group(
                title: l("Planning", "Organização"),
                pages: professional ? [.goals, .reports] : [.goals, .rules, .reports]),
        ]
    }
}

struct PageSearch: View {
    let professional: Bool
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

    var body: some View {
        let pages = matches
        VStack(spacing: 12) {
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
        }.padding(18).frame(width: 415, height: 420).background(Color.page).onAppear { focused = true }
    }
}
