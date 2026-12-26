import Foundation

public struct ActivityContext: Codable, Sendable, Hashable {
    public var power = "", displays = "", focus = "", workspace = "", branch = "", language = "", activity = ""
    public init() {}
    public var value: Self? { self == Self() ? nil : self }
    public static func language(for document: String) -> String {
        guard let file = URL(string: document), file.isFileURL else { return "" }
        let ext = file.pathExtension.lowercased()
        return [
            "swift": "Swift", "m": "Objective-C", "h": "C / Objective-C", "py": "Python", "rb": "Ruby",
            "rs": "Rust", "go": "Go", "js": "JavaScript", "jsx": "JavaScript", "ts": "TypeScript",
            "tsx": "TypeScript", "java": "Java", "kt": "Kotlin", "cs": "C#", "cpp": "C++", "c": "C", "php": "PHP",
            "sql": "SQL", "css": "CSS", "html": "HTML", "md": "Markdown", "dart": "Dart", "sh": "Shell",
            "vue": "Vue", "scala": "Scala",
        ][ext] ?? ""
    }
}
public struct ContextTotals: Sendable {
    public var power = [String: Double](), displays = [String: Double](), focus = [String: Double](),
        workspace = [String: Double](), branch = [String: Double](), language = [String: Double](),
        activity = [String: Double](), editors = [String: Double]()
    public var changes = 0
    public var runs = [String: [DateInterval]]()
    public init(_ data: Report) {
        var previous = ""
        for row in data.sessions {
            guard let c = row.context else { continue }
            if !c.power.isEmpty { power[c.power, default: 0] += row.seconds }
            if !c.displays.isEmpty { displays[c.displays, default: 0] += row.seconds }
            if !c.focus.isEmpty { focus[c.focus, default: 0] += row.seconds }
            if !c.workspace.isEmpty {
                workspace[c.workspace, default: 0] += row.seconds
                runs[c.workspace, default: []].append(DateInterval(start: row.start, end: row.end))
                if !previous.isEmpty && previous != c.workspace { changes += 1 }
                previous = c.workspace
            }
            if !c.branch.isEmpty { branch[c.workspace + " / " + c.branch, default: 0] += row.seconds }
            if !c.language.isEmpty { language[c.language, default: 0] += row.seconds }
            if !c.activity.isEmpty { activity[c.activity, default: 0] += row.seconds }
            if !c.workspace.isEmpty || !c.language.isEmpty { editors[row.app, default: 0] += row.seconds }
        }
    }
}
public enum Confidential {
    public static let id = "chrona.private.activity"
    public static func anonymized(_ app: AppInfo, hidden: Set<String>) -> AppInfo {
        guard !app.ignored, hidden.contains(app.id) else { return app }
        var anonymized = AppInfo(id, "Private", category: "Private")
        anonymized.idleMinutes = app.idleMinutes
        return anonymized
    }
}
