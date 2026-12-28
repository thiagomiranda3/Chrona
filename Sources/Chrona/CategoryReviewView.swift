import ChronaCore
import SwiftUI

extension CategoryReview {
    func summary(adding selected: Set<String> = []) -> String {
        let value = coverage(adding: selected)
        let count = "\(value.count)/\(apps.count) apps"
        guard let share = value.timeShare else { return count }
        let percent = share.formatted(.percent.precision(.fractionLength(0...1)).locale(uiLocale))
        return count + " · " + percent + l(" of time", " do tempo")
    }
}

extension CategorySuggestion.Source {
    fileprivate var confidence: String {
        switch self {
        case .catalog, .declaration, .spotlight: l("High", "Alta")
        case .name, .capabilities, .learned: l("Review", "Revisar")
        case .manual, .fallback: ""
        }
    }

    fileprivate var title: String {
        switch self {
        case .learned: l("Your past choices", "Suas escolhas anteriores")
        case .manual: l("Manual choice", "Escolha manual")
        case .capabilities: l("Supported formats", "Formatos aceitos")
        case .fallback: l("Other apps", "Outros apps")
        case .catalog: l("Chrona catalog", "Catálogo do Chrona")
        case .declaration: l("App metadata", "Metadados do app")
        case .spotlight: "Spotlight"
        case .name: l("App name", "Nome do app")
        }
    }
}

struct CategoryReviewView: View {
    @ObservedObject var model: Monitor
    let review: CategoryReview
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var suggestions: [String: CategorySuggestion] = [:]
    @State private var manual: [String: CategorySuggestion] = [:]
    @State private var selected = Set<String>()
    @State private var failure = ""

    private var available: Set<String> { Set(suggestions.keys).union(manual.keys) }
    private var categories: [String] {
        let existing = model.apps.values.filter { !$0.needsCategory && $0.id != Confidential.id }.map(\.category)
        return CategorySuggestion.standardCategories.union(existing).sorted {
            categoryName($0).localizedStandardCompare(categoryName($1)) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Review categories", "Revisar categorias") + " · " + review.mode.title).font(.title2.bold())
            Text(
                l(
                    "Review apps without a specific category. Changes apply to their entire history in this mode.",
                    "Revise os apps sem categoria específica. As mudanças valem para todo o histórico deles neste modo."
                )
            ).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 20) {
                metric(l("Current list", "Lista atual"), review.summary())
                Image(systemName: "arrow.right").foregroundStyle(Color.quiet)
                metric(l("With selection", "Com a seleção"), review.summary(adding: selected))
            }.padding(14).surface()
            if loading {
                ProgressView(l("Checking local categories…", "Verificando categorias locais…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let options = categories
                HStack {
                    Text(l("Selected", "Selecionados") + " · \(selected.count)/\(review.candidates.count)").font(
                        .headline)
                    Spacer()
                    let all = !available.isEmpty && selected == available
                    Button(all ? l("Clear selection", "Limpar seleção") : l("Select all", "Selecionar tudo")) {
                        selected = all ? [] : available
                    }.disabled(available.isEmpty)
                }
                List(review.candidates) { app in
                    row(app, options: options).padding(.vertical, 3)
                }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 10))
                Text(
                    l(
                        "Pick a category to keep it fixed. Edit rules lets you create a new one.",
                        "Escolha uma categoria para fixá-la. Para criar outra, use Editar regras.")
                )
                .font(.callout).foregroundStyle(Color.quiet)
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Apply", "Aplicar") + " (\(selected.count))", action: apply)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(
                        selected.isEmpty || model.changingHistory)
            }
        }.padding(22).frame(width: 600, height: 540).background(Color.page).task { await lookup() }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout).foregroundStyle(Color.quiet)
            Text(value).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ app: AppInfo, options: [String]) -> some View {
        let suggestion = manual[app.id] ?? suggestions[app.id]
        return HStack(spacing: 10) {
            Toggle(
                isOn: Binding(
                    get: { selected.contains(app.id) },
                    set: { checked in
                        if checked { selected.insert(app.id) } else { selected.remove(app.id) }
                    }
                )
            ) {
                Text(app.name).lineLimit(1).truncationMode(.middle)
            }.toggleStyle(.checkbox).disabled(suggestion == nil).help(app.id)
            Spacer()
            Text((review.seconds[app.id] ?? 0).elapsed).monospacedDigit().foregroundStyle(Color.quiet)
            VStack(alignment: .leading, spacing: 2) {
                Menu {
                    if manual[app.id] != nil {
                        Button(l("Return to automatic", "Voltar à automática")) {
                            manual[app.id] = nil
                            if suggestions[app.id] == nil { selected.remove(app.id) }
                        }
                        Divider()
                    }
                    ForEach(options, id: \.self) { option in
                        Button {
                            manual[app.id] = CategorySuggestion.manual(option)
                            selected.insert(app.id)
                        } label: {
                            if manual[app.id]?.category == option {
                                Label(categoryName(option), systemImage: "checkmark")
                            } else {
                                Text(categoryName(option))
                            }
                        }
                    }
                } label: {
                    Text(suggestion.map { categoryName($0.category) } ?? l("Choose…", "Escolher…"))
                        .lineLimit(1)
                }
                .accessibilityLabel(l("Category for ", "Categoria de ") + app.name)
                Text(
                    suggestion.map {
                        [$0.source.title, $0.source.confidence].filter { !$0.isEmpty }.joined(separator: " · ")
                    } ?? l("No match", "Sem sugestão")
                )
                .font(.caption).foregroundStyle(Color.quiet).padding(.leading, 6)
            }.frame(width: 180, alignment: .leading)
        }
    }

    private func lookup() async {
        let apps = review.candidates
        let known = Array(model.apps.values)
        let preview = model.preview
        let work = Task.detached(priority: .userInitiated) {
            var matches = [String: CategorySuggestion]()
            let learned = CategorySuggestion.learnedSuggestions(for: apps, from: known)
            for app in apps {
                if Task.isCancelled { break }
                matches[app.id] =
                    CategorySuggestion.lookup(
                        app.id, app.name,
                        url: preview ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id))
                    ?? learned[app.id]
            }
            return matches
        }
        let result = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        guard !Task.isCancelled else { return }
        suggestions = result
        selected = Set(result.keys)
        loading = false
    }

    private func apply() {
        guard model.enabled, model.unlocked, !model.changingHistory else { return }
        let choices = suggestions.merging(manual) { _, override in override }.filter { selected.contains($0.key) }
        do {
            try model.store.applyCategories(choices, review: review)
            var apps = model.apps
            for (id, match) in choices {
                apps[id]?.category = match.category
                apps[id]?.automaticCategory = match.source != .manual
            }
            model.apps = apps
            model.revision += 1
            model.refreshToday()
            dismiss()
        } catch HistoryError.invalid {
            failure = l("The app list changed. Reopen the review.", "A lista mudou. Abra a revisão novamente.")
        } catch { failure = error.localizedDescription }
    }
}
