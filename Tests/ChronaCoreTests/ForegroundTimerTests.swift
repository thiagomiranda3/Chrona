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

@Test func appTimerMigrationRequiresExplicitBrowserSessionChoice() throws {
    let old = Data(#"[{"id":"org.mozilla.firefox","title":"Review","project":""}]"#.utf8)
    let migrated = try #require(ForegroundTimerRule.load(old).first)
    #expect(!migrated.spansApps)
    let session = ForegroundTimerRule(app: migrated.id, title: migrated.title, project: "", spansApps: true)
    let data = try JSONEncoder().encode([session])
    #expect(ForegroundTimerRule.load(data).first?.spansApps == true)
    #expect(!ForegroundTimerRule(app: "test.other", title: "Test", project: "", spansApps: true).valid)
    #expect(ForegroundTimerRule.load(try JSONEncoder().encode([session, migrated])).isEmpty)
}
