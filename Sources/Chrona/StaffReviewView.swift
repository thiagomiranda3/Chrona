import ChronaCore
import SwiftUI

struct StaffReviewView: View {
    @ObservedObject var model: Monitor
    let original: BusinessBook
    let review: StaffReview
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var policy = StaffReview.Policy.keep
    @State private var confirmed = false
    @State private var conflictsOnly = false
    @State private var message = ""

    private var destructive: Bool {
        (policy != .keep && review.conflicts > 0) || (policy == .replace && review.absent > 0)
    }
    private var ready: Bool {
        model.professional && model.enabled && !model.preview && model.unlocked && !model.hub.locked
            && !model.changingHistory
    }
    private var days: [SheetReview.Day] {
        guard conflictsOnly && policy != .replace else { return review.sheet.days }
        return review.sheet.days.filter { review.prior[$0.date] != nil && review.prior[$0.date] != $0 }
    }
    private func times(_ day: SheetReview.Day) -> String {
        (Double(day.milliseconds) / 1000).preciseElapsed + " · " + (Double(day.billable) / 1000).preciseElapsed
    }

    private func commit() {
        guard ready && (!destructive || confirmed) else { return }
        do {
            let identity = review.contributor == nil ? nil : try ReviewIdentity.key().publicKey.rawRepresentation
            guard ready else { return }
            try model.store.applyStaffReview(review, policy: policy, approver: identity, replacing: original)
            model.revision += 1
            saved()
        } catch {
            message = l(
                "Check the contact, signing identity and saved days. Reopen the person to refresh.",
                "Confira o contato, a identidade e os dias salvos. Reabra a pessoa para atualizar.")
        }
    }
    @ViewBuilder private var header: some View {
        Label(l("Review daily totals", "Conferir totais diários"), systemImage: "calendar.badge.checkmark")
            .font(.title2.bold()).accessibilityAddTraits(.isHeader)
        Text(review.person.name + " · " + review.sheet.title).font(.headline).lineLimit(2)
        if let person = review.contributor {
            let space = person.workspace.isEmpty ? l("Default", "Padrão") : person.workspace
            Label(
                l(
                    "Signed by contributor and approved on this Mac",
                    "Assinado pelo colaborador e aprovado neste Mac") + " · " + space,
                systemImage: "checkmark.seal")
        } else {
            Label(
                l(
                    "Unsigned file. Verify the person and dates.",
                    "Arquivo sem assinatura. Confira a pessoa e as datas."),
                systemImage: "exclamationmark.triangle")
        }
        HStack {
            Text(l("New", "Novos") + " · \(review.additions)")
            Text(l("Conflicts", "Conflitos") + " · \(review.conflicts)")
            Spacer()
            if policy != .replace {
                Toggle(l("Conflicts only", "Só conflitos"), isOn: $conflictsOnly).disabled(review.conflicts == 0)
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            header
            hint(l("Date · total · billable", "Data · total · faturável"))
            List {
                if policy == .replace, review.absent > 0 {
                    ForEach(review.removedByReplacement, id: \.date) { day in
                        HStack {
                            Text(day.date)
                            Label(l("Remove", "Remover"), systemImage: "minus.circle").foregroundStyle(Color.rose)
                            Spacer()
                            Text(times(day))
                        }.monospacedDigit().padding(.vertical, 3).accessibilityElement(children: .combine)
                    }
                }
                ForEach(days, id: \.date) { day in
                    let old = review.prior[day.date]
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(day.date)
                            if old == nil { Text(l("New", "Novo")).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Text(times(day))
                        }
                        if let old, old != day {
                            HStack {
                                Text(l("Saved", "Salvo")).foregroundStyle(.secondary)
                                Spacer()
                                Text(times(old))
                            }
                        }
                    }.monospacedDigit().padding(.vertical, 3).accessibilityElement(children: .combine)
                }
            }.listStyle(.inset).accessibilityLabel(l("Incoming totals", "Totais recebidos"))
            Picker(l("Import", "Importar"), selection: $policy) {
                Text(l("New days only", "Só dias novos")).tag(StaffReview.Policy.keep)
                Text(l("Update overlaps", "Atualizar conflitos")).tag(StaffReview.Policy.update)
                Text(l("Replace all", "Substituir tudo")).tag(StaffReview.Policy.replace)
            }.pickerStyle(.segmented).onChange(of: policy) { confirmed = false }
            if destructive {
                let removed = policy == .replace ? review.absent : 0
                Toggle(
                    l("Allow replacing or removing saved days", "Permitir substituir ou remover dias salvos")
                        + " · \(review.conflicts + removed)", isOn: $confirmed)
                if removed > 0 {
                    Text(
                        l("Days missing from the file will be removed", "Dias ausentes do arquivo serão removidos")
                            + " · \(removed)"
                    ).foregroundStyle(Color.rose)
                }
            }
            hint(
                l(
                    "Saves availability and daily totals for this person across workspaces. Timesheets and invoices stay unchanged.",
                    "Salva a disponibilidade e os totais desta pessoa para todos os espaços. Não altera horas lançadas nem faturas."
                ))
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Import and save", "Importar e salvar"), action: commit)
                    .disabled(!ready || (destructive && !confirmed)).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 575, height: 501)
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_STAFF_REPLACE"] == "1" {
                        policy = .replace
                    }
                }
            #endif
    }
}
