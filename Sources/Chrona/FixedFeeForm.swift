import ChronaCore
import SwiftUI

struct FeeEdit: Identifiable {
    let book: BusinessBook
    let project: Project
    var id: String { project.id }
    var existing: FixedFee? { book.fixedFees?.first { $0.project == id } }
}

struct FixedFeeForm: View {
    @ObservedObject var model: Monitor
    let edit: FeeEdit
    let currency: String
    @Environment(\.dismiss) private var dismiss
    @State private var first = Date.now
    @State private var last = Date.now
    @State private var text = ""
    @State private var failure = ""
    @State private var removing = false
    private var amount: Decimal? { Invoice.paymentAmount(text, locale: uiLocale) }
    private var canSave: Bool {
        guard let amount, amount > 0, amount <= 1_000_000_000_000 else { return false }
        return Calendar.current.compare(first, to: last, toGranularity: .day) != .orderedDescending
    }
    private func update(remove: Bool) {
        do {
            guard model.projects.contains(edit.project) else { throw BillingError.stale }
            try model.updateBusiness(edit.book) { book in
                if remove {
                    book.clearFee(edit.id)
                } else {
                    guard let amount, canSave else { throw BillingError.invalid }
                    try book.setFee(
                        FixedFee(
                            project: edit.id, currency: currency, amount: amount,
                            start: first, end: last))
                }
            }
            dismiss()
        } catch { failure = workMessage(error) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Fixed fee", "Preço fechado")).sectionTitle()
            Text(edit.id).font(.headline).lineLimit(2)
            Form {
                TextField(l("Total fee", "Preço total") + " · " + currency, text: $text)
                DatePicker(l("First day", "Primeiro dia"), selection: $first, displayedComponents: .date)
                DatePicker(l("Last day", "Último dia"), selection: $last, displayedComponents: .date)
            }
            if let old = edit.existing, old.currency != currency {
                Text(l("Saving replaces the fee in ", "Salvar substitui o preço em ") + old.currency)
                    .foregroundStyle(Color.rose)
            }
            hint(
                l(
                    "For profit estimates only. Revenue is spread over all days, including both dates. A larger invoiced total in the same currency takes precedence.",
                    "Só para estimar o lucro. A receita é distribuída por todos os dias, incluindo as duas datas. Se o total faturado na mesma moeda for maior, esse total prevalece."
                ))
            hint(
                l(
                    "Hourly invoices, budgets and payments stay unchanged. Enter up to two decimal places without grouping.",
                    "Faturas por hora, orçamentos e pagamentos permanecem iguais. Use até duas casas decimais, sem separar milhares."
                ))
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            HStack {
                if edit.existing != nil {
                    Button(l("Remove fee", "Remover preço"), role: .destructive) { removing = true }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) { update(remove: false) }.keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }.padding(22).frame(width: 460).background(Color.page)
            .onAppear {
                if let fee = edit.existing {
                    first = fee.start ?? first
                    last = fee.end ?? last
                    if fee.currency == currency {
                        text = fee.amount.formatted(Decimal.FormatStyle().locale(uiLocale).grouping(.never))
                    }
                } else {
                    last = Calendar.current.date(byAdding: .day, value: 29, to: first) ?? first
                }
            }
            .confirmationDialog(
                l("Use hourly estimates again?", "Voltar à estimativa por hora?"),
                isPresented: $removing, titleVisibility: .visible
            ) {
                Button(l("Remove fee", "Remover preço"), role: .destructive) { update(remove: true) }
            }
    }
}
