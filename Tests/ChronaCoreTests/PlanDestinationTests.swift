import Foundation
import Testing

@testable import ChronaCore

@Test func planningNamesRequireUniqueMatchesAndKeepManualDestinations() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let projects = ["Atlas", "Beta", "North"].map { Project($0, client: "", rate: 0) }
    try db.restore(Archive(apps: [], sessions: [], projects: projects, mode: .professional))
    let json = """
        {"results":[{"id":"1","title":"A","projectName":"atlas"},
        {"id":"2","title":"B","projectName":"Beta"},
        {"id":"3","title":"C","projectName":" Beta "},
        {"id":"4","title":"D","projectName":"Unknown"}]}
        """
    let batch = try PlanImport(data: Data(json.utf8), source: .tasks)
    let ids = batch.items.map(\.id)
    let matches = batch.matchingProjects(in: projects)
    #expect(matches.count == 3 && matches[ids[0]] == "Atlas" && matches[ids[3]] == nil)
    let extra = projects + [Project("ATLAS", client: "", rate: 0)]
    #expect(batch.matchingProjects(in: extra)[ids[0]] == nil)
    func insert(_ overrides: [String: String]) throws {
        try db.importPlans(
            batch, selection: Set(ids), project: "North", due: .now, minutes: 30, expectedProjects: projects,
            destinations: overrides)
    }
    #expect(throws: PlanImport.Issue.stale) { try insert(["unknown": "Atlas"]) }
    #expect(throws: PlanImport.Issue.stale) { try insert([ids[0]: "Missing"]) }
    #expect(try db.business().plans.isEmpty)
    try insert(matches.merging([ids[0]: "Beta", ids[1]: ""]) { _, manual in manual })
    #expect(try db.business().plans.map(\.project) == ["Beta", "", "Beta", "North"])
    #expect(try db.workEntries().isEmpty)
}

@Test func linearProjectNamesAreHintsOnly() throws {
    let json = """
        {"data":{"viewer":{"assignedIssues":{"nodes":[
          {"id":"82c31406-0ef9-47b1-83c2-84d6c030cbbf","identifier":"DEV-2","title":"Task","state":{"type":"started"},"project":{"name":"Atlas"}}],
          "pageInfo":{"hasNextPage":false}}}}}
        """
    let batch = try PlanImport(data: Data(json.utf8), source: .linear)
    #expect(batch.items.first?.sourceProject == "Atlas")
    #expect(batch.matchingProjects(in: []).isEmpty)
    #expect(batch.matchingProjects(in: [Project("ATLAS", client: "", rate: 0)]).values.first == "ATLAS")
}
