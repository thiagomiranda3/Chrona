import ChronaCore
import SwiftUI

struct PlanFilesView: View {
    @ObservedObject var model: Monitor
    @Binding var files: [PlanFile]
    let readOnly: Bool
    @State private var problem = ""

    private var allowed: Bool {
        model.professional && model.unlocked && !model.preview && model.enabled && !model.changingHistory
    }

    private func add() {
        guard allowed && !readOnly else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.resolvesAliases = false
        panel.allowsMultipleSelection = true
        panel.prompt = l("Link", "Vincular")
        guard panel.runModal() == .OK, allowed else { return }
        do {
            guard files.count + panel.urls.count <= 12 else { throw PlanFile.Failure.limit }
            let proposed = files + (try panel.urls.map { try PlanFile(url: $0) })
            try PlanFile.validate(proposed)
            problem = ""
            files = proposed
        } catch PlanFile.Failure.limit {
            problem = l("Link up to 12 files per task.", "Vincule até 12 arquivos por tarefa.")
        } catch PlanFile.Failure.duplicate {
            problem = l("A file is already linked.", "Um dos arquivos já está vinculado.")
        } catch {
            problem = l("Choose regular files on a local disk.", "Selecione arquivos em um disco local.")
        }
    }

    private func reveal(_ file: PlanFile) {
        guard allowed else { return }
        do {
            let url = try file.resolve()
            problem = ""
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            problem = l(
                "Original unavailable. Reconnect its disk or link the file again.",
                "Original indisponível. Reconecte o disco ou vincule o arquivo novamente.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l("Linked files", "Arquivos vinculados")).sectionTitle()
                Spacer()
                if !readOnly {
                    Button(action: add) {
                        Label(l("Link files…", "Vincular arquivos…"), systemImage: "paperclip")
                    }.disabled(!allowed || files.count >= 12)
                }
            }
            hint(
                l(
                    "Save to keep links on this Mac. Links stay out of exports, backups and recurring copies. Removing a link leaves the original intact.",
                    "Salve para manter os vínculos neste Mac. Eles ficam fora de exportações, backups e repetições. Remover um vínculo preserva o original."
                ))
            if !problem.isEmpty { Text(problem).foregroundStyle(Color.rose) }
            if files.isEmpty {
                ContentUnavailableView(
                    l("No linked files", "Sem arquivos vinculados"),
                    systemImage: "paperclip",
                    description: Text(l("Link up to 12 local files.", "Vincule até 12 arquivos locais.")))
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(files) { file in
                            HStack(spacing: 10) {
                                Image(systemName: "doc").foregroundStyle(Color.sea).accessibilityHidden(true)
                                Text(verbatim: file.name).lineLimit(2).truncationMode(.middle)
                                Spacer()
                                Button(l("Show in Finder", "Mostrar no Finder")) { reveal(file) }
                                    .disabled(!allowed).accessibilityHint(file.name)
                                if !readOnly {
                                    Button {
                                        files.removeAll { $0.id == file.id }
                                        problem = ""
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                    }
                                    .accessibilityLabel(l("Unlink ", "Desvincular ") + file.name)
                                }
                            }.padding(12).background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
        }
    }
}
