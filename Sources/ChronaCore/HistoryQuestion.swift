import Foundation

/// Resolve a bounded set of questions without sending queries or history to a service.
public struct HistoryQuestion: Sendable {
    public enum Subject: Equatable, Sendable {
        case total, applications, categories
        case app(String)
    }
    public let range: DateInterval
    public let subject: Subject
    public init?(_ text: String, apps: [AppInfo], now: Date = .now, calendar: Calendar = .current) {
        func words(_ value: String) -> String {
            value.folding(
                options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
            )
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        }
        let query = words(text)
        let dates: [(Calendar.Component, Int, [String])] = [
            (.day, 0, ["today", "hoje"]), (.day, -1, ["yesterday", "ontem"]),
            (.weekOfYear, 0, ["this week", "esta semana", "essa semana", "nesta semana"]),
            (.weekOfYear, -1, ["last week", "semana passada", "ultima semana"]),
            (.month, 0, ["this month", "este mes", "esse mes", "neste mes"]),
            (.month, -1, ["last month", "mes passado", "ultimo mes"]),
        ]
        var candidates = [(DateInterval, String)]()
        for (unit, offset, phrases) in dates {
            for phrase in phrases where query.hasSuffix(" " + phrase) || query.hasPrefix(phrase + " ") {
                guard let current = calendar.dateInterval(of: unit, for: now),
                    let anchor = calendar.date(byAdding: unit, value: offset, to: current.start),
                    let interval = calendar.dateInterval(of: unit, for: anchor)
                else { continue }
                var rest =
                    query.hasPrefix(phrase + " ")
                    ? String(query.dropFirst(phrase.count + 1)) : String(query.dropLast(phrase.count + 1))
                for suffix in [" na", " no", " da", " do", " of"] where rest.hasSuffix(suffix) {
                    rest.removeLast(suffix.count)
                    break
                }
                candidates.append((interval, rest))
            }
        }
        guard candidates.count == 1, let (interval, question) = candidates.first else { return nil }
        range = interval
        switch question {
        case "total", "tempo total", "quanto tempo", "quanto tempo usei o mac", "quanto tempo no mac",
            "how much time", "how long did i use my mac", "total time", "screen time", "tempo de tela":
            subject = .total
        case "apps", "top apps", "most used apps", "which apps did i use", "apps mais usados",
            "quais apps mais usei", "quais apps usei", "aplicativos mais usados":
            subject = .applications
        case "categorias", "categorias mais usadas", "top categorias", "categories", "top categories":
            subject = .categories
        default:
            let prefixes = [
                "quanto tempo passei no ", "quanto tempo passei na ", "quanto tempo usei o ",
                "quanto tempo usei a ",
                "quanto tempo usei ", "quanto tempo no ", "quanto tempo na ", "tempo no ", "tempo na ",
                "how long did i use ", "how much time did i spend in ", "how much time in ", "time in ",
            ]
            let name =
                prefixes.first(where: { question.hasPrefix($0) }).map { String(question.dropFirst($0.count)) }
                ?? question
            let matches = apps.filter { !$0.ignored && $0.id != Confidential.id && words($0.name) == name }
            guard !name.isEmpty, matches.count == 1, let app = matches.first else { return nil }
            subject = .app(app.id)
        }
    }
}
