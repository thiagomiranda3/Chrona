import ChronaCore
import SwiftUI

extension PlanField.Kind {
    var label: String {
        switch self {
        case .text: l("Text", "Texto")
        case .number: l("Number", "Número")
        case .date: l("Date", "Data")
        case .choice: l("Dropdown", "Lista")
        case .check: l("Checkbox", "Caixa de seleção")
        }
    }
    var icon: String {
        switch self {
        case .text: "text.alignleft"
        case .number: "number"
        case .date: "calendar"
        case .choice: "list.bullet"
        case .check: "checkmark.square"
        }
    }
}

extension PlanField {
    var displayed: String {
        switch kind {
        case .date: date?.formatted(.dateTime.locale(uiLocale).day().month().year()) ?? "—"
        case .check: value == "1" ? l("Yes", "Sim") : l("No", "Não")
        case .number: value.replacingOccurrences(of: ".", with: uiLocale.decimalSeparator ?? ".")
        default: value
        }
    }
}

private struct FieldRow: View {
    @Binding var field: PlanField
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(field.kind.label, systemImage: field.kind.icon).foregroundStyle(Color.quiet)
                Spacer()
                Button(role: .destructive, action: remove) {
                    Image(systemName: "trash")
                }.accessibilityLabel(l("Remove field ", "Remover campo ") + field.name)
            }
            TextField(l("Field name", "Nome do campo"), text: $field.name).accessibilityLabel(
                l("Field name", "Nome do campo"))
            editor
        }.padding(12).background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var editor: some View {
        let label = field.name.isEmpty ? field.kind.label : field.name
        switch field.kind {
        case .text:
            TextField(l("Value", "Valor"), text: $field.value).accessibilityLabel(label)
        case .number:
            TextField(
                l("Number without grouping", "Número sem separador de milhar"),
                text: Binding(
                    get: { field.displayed },
                    set: {
                        let separator = uiLocale.decimalSeparator ?? "."
                        guard separator == "." || !$0.contains(".") else { return }
                        field.value = $0.replacingOccurrences(of: separator, with: ".")
                    })
            ).accessibilityLabel(label)
        case .date:
            DatePicker(
                l("Date", "Data"),
                selection: Binding(
                    get: { field.date ?? .now },
                    set: {
                        field.value = String(Habit.key($0))
                    }), displayedComponents: .date
            ).accessibilityLabel(label)
        case .check:
            Toggle(
                l("Checked", "Marcado"),
                isOn: Binding(
                    get: { field.value == "1" },
                    set: {
                        field.value = $0 ? "1" : "0"
                    })
            ).accessibilityLabel(label)
        case .choice:
            TextField(
                l("Choices separated by commas", "Opções separadas por vírgulas"),
                text: Binding(
                    get: { field.options.joined(separator: ",") },
                    set: {
                        guard $0.count <= 1600 else { return }
                        field.options = $0.components(separatedBy: ",")
                        if !field.options.contains(field.value) { field.value = "" }
                    })
            )
            .accessibilityLabel(l("Choices separated by commas", "Opções separadas por vírgulas"))
            HStack {
                Text(l("Value", "Valor"))
                Spacer()
                Menu {
                    ForEach(Array(Set(field.options)).filter { !$0.isEmpty }.sorted(), id: \.self) { item in
                        Button {
                            field.value = item
                        } label: {
                            if field.value == item {
                                Label(item, systemImage: "checkmark")
                            } else {
                                Text(verbatim: item)
                            }
                        }
                    }
                } label: {
                    Label(
                        field.value.isEmpty ? l("Choose…", "Escolher…") : field.value, systemImage: "chevron.down"
                    )
                    .lineLimit(1).padding(6).background(Color.control, in: RoundedRectangle(cornerRadius: 6))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(label).accessibilityValue(field.value)
            }
        }
    }
}

struct PlanFieldsView: View {
    @Binding var fields: [PlanField]
    let readOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l("Custom fields", "Campos personalizados")).sectionTitle()
                Spacer()
                if !readOnly {
                    Menu {
                        ForEach(PlanField.Kind.allCases, id: \.self) { kind in
                            Button {
                                fields.append(PlanField("", kind: kind))
                            } label: {
                                Label(kind.label, systemImage: kind.icon)
                            }
                        }
                    } label: {
                        Label(l("Add field", "Novo campo"), systemImage: "plus")
                    }.fixedSize().disabled(fields.count >= 16)
                }
            }
            hint(
                l(
                    "Included in full Professional backups and recurring copies. Kept out of invoices and time entries.",
                    "Incluídos no backup completo do Profissional e nas repetições. Ficam fora das faturas e dos lançamentos."
                ))
            if fields.isEmpty {
                ContentUnavailableView(
                    l("No custom fields", "Sem campos personalizados"), systemImage: "list.bullet.rectangle")
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach($fields) { $field in
                            let id = field.id
                            FieldRow(field: $field) { fields.removeAll { $0.id == id } }
                                .disabled(readOnly)
                        }
                    }.padding(.horizontal, 3)
                }
            }
        }.textFieldStyle(.roundedBorder)
    }
}
