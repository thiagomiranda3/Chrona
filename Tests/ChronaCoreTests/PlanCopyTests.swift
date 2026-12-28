import Foundation
import Testing

@testable import ChronaCore

@Test func selectedPlanCopiesHandleIdenticalNamesAndNeverReplaceAnEarlierExport() throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    try fm.createDirectory(at: base, withIntermediateDirectories: true)
    var files = [PlanFile]()
    for name in ["Green", "Red", "Private"] {
        let folder = base.appending(path: name)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        let url = folder.appending(path: "Notes.txt")
        try Data(name.utf8).write(to: url)
        files.append(try PlanFile(url: url))
    }
    let target = try ReportFolder(base)
    let selected = Array(files.prefix(2))
    let batch = try PlanFile.exportCopies(selected, to: target)
    #expect(try fm.contentsOfDirectory(atPath: batch.path).sorted() == ["2-Notes.txt", "Notes.txt"])
    let copy = batch.appending(path: "Notes.txt")
    #expect(try Data(contentsOf: copy) == Data("Green".utf8))
    #expect(try Data(contentsOf: batch.appending(path: "2-Notes.txt")) == Data("Red".utf8))
    try Data("My changes".utf8).write(to: copy)
    let next = try PlanFile.exportCopies(selected, to: target)
    #expect(next != batch)
    #expect(try Data(contentsOf: copy) == Data("My changes".utf8))
    #expect(try Data(contentsOf: selected[0].resolve()) == Data("Green".utf8))
    #expect(throws: PlanFile.Failure.unsupported) { try PlanFile.exportCopies([], to: target) }
    #expect(throws: PlanFile.Failure.duplicate) { try PlanFile.exportCopies([files[0], files[0]], to: target) }
}

@Test func planCopiesCleanUpPartialsAndRefuseMovedTargets() throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    let output = base.appending(path: "Output")
    try fm.createDirectory(at: output, withIntermediateDirectories: true)
    let destination = try ReportFolder(output)
    let links = try ["One", "Two"].map { name in
        let url = base.appending(path: name)
        try Data(name.utf8).write(to: url)
        return try PlanFile(url: url)
    }
    try fm.removeItem(at: links[1].resolve())
    #expect(throws: (any Error).self) { try PlanFile.exportCopies(links, to: destination) }
    #expect(try fm.contentsOfDirectory(atPath: output.path).isEmpty)
    try fm.moveItem(at: output, to: base.appending(path: "Moved"))
    try fm.createDirectory(at: output, withIntermediateDirectories: false)
    #expect(throws: HistoryError.disabled) { try PlanFile.exportCopies([links[0]], to: destination) }
    #expect(try fm.contentsOfDirectory(atPath: output.path).isEmpty)
}
