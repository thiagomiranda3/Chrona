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
        self.init(data, checking: {})
    }

    public static func load(_ data: Report) async throws -> Self {
        try Task.checkCancellation()
        let worker = Task.detached(priority: .userInitiated) {
            try Self(data, checking: Task.checkCancellation)
        }
        let result = try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
        try Task.checkCancellation()
        return result
    }

    init(_ data: Report, checking check: () throws -> Void) rethrows {
        try check()
        var previous = ""
        for (index, row) in data.sessions.enumerated() {
            if index > 0 && index.isMultiple(of: 256) { try check() }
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
        try check()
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

extension Session {
    /// An editor hint only. Respect both the current permission switches and any existing choice.
    public func suggestedPurpose(for info: AppInfo, focusLabels: Bool, developer: Bool) -> SessionPurpose? {
        guard info.id == app, app != Confidential.id, !info.ignored, purpose == nil, let context else {
            return nil
        }
        if focusLabels {
            let label = context.focus.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(
                    options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            switch label {
            case "study", "studying", "estudo", "estudos", "aula", "learning": return .study
            case "work", "trabalho": return .work
            case "gaming", "games", "jogos": return .games
            case "leisure", "lazer", "entertainment": return .leisure
            case "meetings", "meeting", "reuniao", "reunioes": return .meetings
            case "coding", "programacao", "development", "desenvolvimento": return .development
            case "music", "musica": return .music
            case "design": return .design
            case "research", "pesquisa": return .research
            default: break
            }
        }
        guard developer else { return nil }
        if context.activity == "Research" { return .research }
        if !context.language.isEmpty || ["Debugging", "Implementation", "Maintenance"].contains(context.activity) {
            return .development
        }
        return nil
    }
}
