import ChronaCore
import SwiftUI

struct PlanFilesView: View {
    @ObservedObject var model: Monitor
    @Binding var files: [PlanFile]
    let readOnly: Bool
    @State private var problem = ""
    @State private var copying = false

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
                if !files.isEmpty {
                    Button(l("Copy…", "Copiar…")) { copying = true }.disabled(!allowed)
                }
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
        .sheet(isPresented: $copying) { CopyFilesView(model: model, files: files) }
        #if DEBUG
            .onChange(of: files, initial: true) {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_COPIES"] == "1", !files.isEmpty {
                    copying = true
                }
            }
        #endif
    }
}

private struct CopyFilesView: View {
    @ObservedObject var model: Monitor
    let files: [PlanFile]
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<UUID>()
    @State private var result: URL?
    @State private var job: Task<URL, Error>?
    @State private var failed = false

    private var allowed: Bool {
        model.professional && model.unlocked && !model.preview && model.enabled && !model.changingHistory
    }

    private func copySelection() {
        let items = files.filter { selected.contains($0.id) }
        guard allowed, job == nil, !items.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = l("Save copies", "Salvar cópias")
        panel.message = l(
            "A synced folder may share the copies.", "Uma pasta sincronizada pode compartilhar as cópias.")
        guard panel.runModal() == .OK, let url = panel.url, allowed else { return }
        failed = false
        let work = Task.detached(priority: .userInitiated) {
            try PlanFile.exportCopies(items, to: ReportFolder(url))
        }
        job = work
        Task { @MainActor in
            defer { job = nil }
            do {
                let path = try await work.value
                guard allowed else { return }
                result = path
            } catch is CancellationError {
            } catch { failed = true }
        }
    }

    private func selection(_ file: PlanFile) -> Binding<Bool> {
        Binding(
            get: { selected.contains(file.id) },
            set: { new in
                if new { selected.insert(file.id) } else { selected.remove(file.id) }
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Copy linked files", "Copiar arquivos vinculados")).sectionTitle()
            hint(
                l(
                    "Choose files for a new folder. Copies include contents and metadata. Unlinking leaves copies intact.",
                    "Escolha os arquivos para uma nova pasta. As cópias incluem conteúdo e metadados. Desvincular preserva as cópias."
                ))
            List(files) { file in
                Toggle(isOn: selection(file)) {
                    Text(verbatim: file.name).lineLimit(2).truncationMode(.middle)
                }.toggleStyle(.checkbox).padding(.vertical, 4)
            }.disabled(job != nil || result != nil)
            if failed {
                Text(
                    l(
                        "Check the destination and link missing or renamed files again.",
                        "Confira o destino e vincule novamente arquivos ausentes ou renomeados.")
                )
                .foregroundStyle(Color.rose)
            }
            HStack {
                if let result {
                    Button(l("Show copies in Finder", "Mostrar cópias no Finder")) {
                        if allowed { NSWorkspace.shared.activateFileViewerSelecting([result]) }
                    }.disabled(!allowed)
                    Spacer()
                    Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.defaultAction)
                } else if let job {
                    ProgressView().controlSize(.small)
                    Text(l("Copying files…", "Copiando arquivos…"))
                    Spacer()
                    Button(l("Stop", "Parar")) { job.cancel() }.keyboardShortcut(.cancelAction)
                } else {
                    Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(l("Copy", "Copiar") + " (\(selected.count))…", action: copySelection)
                        .disabled(!allowed || selected.isEmpty).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(20).frame(width: 450, height: 360).background(Color.page)
            .onDisappear { job?.cancel() }
            .onChange(of: allowed) { if !allowed { job?.cancel() } }
            #if DEBUG
                .onAppear { if model.preview, let first = files.first { selected = [first.id] } }
            #endif
    }
}
