import Foundation

/// A machine-local grant for one known application. No implicit fallback project.
public struct ForegroundTimerRule: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let project: String
    // Missing on older grants. They always retain foreground-only behavior.
    private let browserSession: Bool?
    public var spansApps: Bool { browserSession == true }

    public init(app: String, title: String, project: String, spansApps: Bool = false) {
        id = app
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.project = project
        browserSession = spansApps ? true : nil
    }

    public var valid: Bool {
        (!spansApps || BrowserTimerSignal.browsers.contains(id))
            && !id.isEmpty && id != Confidential.id && id.count <= 512 && !title.isEmpty && title.count <= 200
            && title == title.trimmingCharacters(in: .whitespacesAndNewlines)
            && [id, title, project].allSatisfy { $0.rangeOfCharacter(from: .controlCharacters) == nil }
    }

    public func accepts(_ app: AppInfo?, projects: [Project]) -> Bool {
        guard let app, !app.ignored, app.id == id, valid else { return false }
        return project.isEmpty || projects.contains { $0.id == project }
    }

    public static func load(_ data: Data?) -> [Self] {
        guard let data, let rules = try? JSONDecoder().decode([Self].self, from: data),
            rules.allSatisfy(\.valid), Set(rules.map(\.id)).count == rules.count
        else { return [] }
        return rules
    }
}
