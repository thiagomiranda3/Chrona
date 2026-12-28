import Foundation
import Testing
@testable import ChronaCore

@Test func foregroundRuleRequiresKnownProjectAndEligibleApp() throws {
    var app = AppInfo("example.design", "Design")
    let project = Project("Studio", client: "", rate: 0)
    let rule = ForegroundTimerRule(app: app.id, title: " Review ", project: project.id)
    #expect(rule.title == "Review")
    #expect(rule.accepts(app, projects: [project]))
    #expect(!rule.accepts(app, projects: []))
    #expect(!rule.accepts(nil, projects: [project]))
    #expect(!rule.accepts(Confidential.anonymized(app, hidden: [app.id]), projects: [project]))
    app.ignored = true
    #expect(!rule.accepts(app, projects: [project]))
    #expect(!ForegroundTimerRule(app: Confidential.id, title: "Test", project: "").valid)
    #expect(!ForegroundTimerRule(app: app.id, title: " ", project: "").valid)
    #expect(!ForegroundTimerRule(app: app.id, title: String(repeating: "X", count: 201), project: "").valid)
}

@Test func foregroundRulesRejectDuplicatesAndCorruptGrants() throws {
    let rule = ForegroundTimerRule(app: "app", title: "Test", project: "")
    let other = ForegroundTimerRule(app: "app", title: "Other", project: "")
    let encoder = JSONEncoder()
    #expect(ForegroundTimerRule.load(try encoder.encode([rule])) == [rule])
    #expect(ForegroundTimerRule.load(try encoder.encode([rule, other])).isEmpty)
    #expect(ForegroundTimerRule.load(Data("oops".utf8)).isEmpty)
    #expect(ForegroundTimerRule.load(nil).isEmpty)
}
