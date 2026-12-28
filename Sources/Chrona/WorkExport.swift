import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor func saveDocument(_ title: String, type: UTType, data: () throws -> Data) throws {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [type]
    panel.nameFieldStringValue = title
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try data().write(to: url, options: .atomic)
}

@MainActor func workPDF(_ title: String, subtitle: String, lines: [String]) throws -> Data {
    let output = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    guard let sink = CGDataConsumer(data: output), let context = CGContext(consumer: sink, mediaBox: &box, nil)
    else {
        throw CocoaError(.fileWriteUnknown)
    }
    func draw(_ string: String, at y: CGFloat, size: CGFloat = 11, bold: Bool = false) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.black])
        let setter = CTTypesetterCreateWithAttributedString(text)
        var start = 0
        var baseline = y
        while start < text.length {
            let length = CTTypesetterSuggestLineBreak(setter, start, 505)
            guard length > 0 else { break }
            context.textPosition = CGPoint(x: 45, y: baseline)
            CTLineDraw(CTTypesetterCreateLine(setter, CFRange(location: start, length: length)), context)
            start += length
            baseline -= size + 5
        }
        return baseline
    }
    var y: CGFloat = 0
    var page = 0
    for line in lines {
        if y < 140 {
            if page > 0 { context.endPDFPage() }
            context.beginPDFPage(nil)
            page += 1
            _ = draw("Chrona Professional  ·  \(page)", at: 800, bold: true)
            y = draw(String(title.prefix(100)), at: 763, size: 20, bold: true)
            y = draw(String(subtitle.prefix(200)), at: y - 6) - 18
        }
        y = draw(line, at: y) - 9
    }
    if page > 0 { context.endPDFPage() }
    context.closePDF()
    return output as Data
}

struct WorkExport: View {
    @ObservedObject var model: Monitor
    let sheet: Timesheet
    let period: String
    let workspace: String?
    @State private var signed = false
    @State private var title = ""
    @State private var includeTitles = false
    @State private var includeLabels = false
    @State private var review: SheetReview?
    @State private var message = ""
    private var heading: String { title.isEmpty ? Page.timesheet.title : title }
    var body: some View {
        panel(l("Documents and review", "Documentos e revisão")) {
            TextField(l("Report title", "Título do relatório"), text: $title).textFieldStyle(.roundedBorder)
            Toggle(
                l("Include task titles in PDF and CSV", "Incluir nomes das tarefas no PDF e CSV"),
                isOn: $includeTitles)
            Toggle(l("Include teams and tags in CSV", "Incluir equipes e etiquetas no CSV"), isOn: $includeLabels)
            HStack {
                Button(l("Export PDF", "Exportar PDF")) {
                    save("Chrona.pdf", .pdf) {
                        let lines = sheet.rows.map { row in
                            [
                                displayDate(row.start), row.project, includeTitles ? row.title : "",
                                row.seconds.preciseElapsed,
                                row.billable == true ? l("Billable", "Faturável") : "",
                            ].filter { !$0.isEmpty }.joined(separator: "  ·  ")
                        }
                        return try workPDF(
                            heading, subtitle: period + "  ·  " + sheet.seconds.preciseElapsed, lines: lines)
                    }
                }
                Button(l("Export CSV", "Exportar CSV")) {
                    save("Chrona.csv", .commaSeparatedText) {
                        Data(sheet.csv(includeTitles: includeTitles, includeLabels: includeLabels).utf8)
                    }
                }
            }.disabled(sheet.rows.isEmpty)
            Divider()
            Picker(l("Review format", "Formato de revisão"), selection: $signed) {
                Text(l("Unsigned", "Sem assinatura")).tag(false)
                Text(l("Signed", "Com assinatura")).tag(true)
            }.pickerStyle(.segmented)
            if signed {
                SignedReviewView(model: model, sheet: sheet, heading: heading, workspace: workspace).id(workspace)
            } else {
                hint(
                    l(
                        "Review files contain the report title, dates and daily totals, including billable time. Exchange files yourself. Identities are unverified.",
                        "O arquivo de revisão inclui título, datas e totais diários com tempo faturável. Troque os arquivos por conta própria. Identidades não são verificadas."
                    ))
                HStack {
                    Button(l("Request review…", "Solicitar revisão…")) {
                        save("Chrona.json", .json) { try JSONEncoder().encode(SheetReview(sheet, title: heading)) }
                    }.disabled(sheet.rows.isEmpty)
                    Button(l("Open review…", "Abrir revisão…")) { open() }
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
        }
        #if DEBUG
            .onAppear {
                if model.preview { signed = ProcessInfo.processInfo.environment["CHRONA_APPROVALS"] != nil }
            }
        #endif
        .sheet(isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } })) {
            if let review { ReviewDialog(review: review, current: try? SheetReview(sheet, title: heading)) }
        }
    }

    private func save(_ name: String, _ type: UTType, data: () throws -> Data) {
        guard model.enabled && model.unlocked else { return }
        message = ""
        do { try saveDocument(name, type: type, data: data) } catch { message = workMessage(error) }
    }
    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        message = ""
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            review = try SheetReview.read(file.read(upToCount: 1_000_001) ?? Data())
        } catch { message = l("Invalid review file.", "Arquivo de revisão inválido.") }
    }
}

private struct ReviewDialog: View {
    let review: SheetReview
    let current: SheetReview?
    @Environment(\.dismiss) private var dismiss
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(review.title).sectionTitle()
            Text(l("Date · total · billable", "Data · total · faturável"))
            List(review.days, id: \.date) { row in
                Text(dayLabel(row)).monospacedDigit()
            }
            decisionView
            if !error.isEmpty { Text(error) }
            Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
        }.frame(width: 435, height: 390).padding()
    }
    private func dayLabel(_ row: SheetReview.Day) -> String {
        let total = Double(row.milliseconds) / 1000.0
        let billable = Double(row.billable) / 1000.0
        return "\(row.date)  ·  \(total.preciseElapsed)  ·  \(billable.preciseElapsed)"
    }

    @ViewBuilder private var decisionView: some View {
        if review.decision == .pending {
            HStack {
                Button(l("Request changes…", "Pedir ajustes…")) { reply(.changes) }
                Button(l("Approve…", "Aprovar…")) { reply(.approved) }
            }
        } else if current?.matches(review) != true {
            Text(
                l(
                    "The title or totals differ from the current selection.",
                    "O título ou os totais divergem da seleção atual.")
            ).foregroundStyle(Color.rose)
        } else if review.decision == .approved {
            Text(l("Approved · totals match", "Aprovada · totais conferem"))
        } else {
            Text(l("Changes requested", "Ajustes solicitados"))
        }
    }

    private func reply(_ decision: SheetReview.Decision) {
        var result = review
        result.decision = decision
        do { try saveDocument("Chrona-review.json", type: .json) { try JSONEncoder().encode(result) } } catch {
            self.error = error.localizedDescription
        }
    }
}
