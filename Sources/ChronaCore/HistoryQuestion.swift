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

/// Compare elapsed calendar periods with the same local cutoff in each period.
public struct HistoryComparison: Sendable {
    public let current: DateInterval
    public let prior: DateInterval
    public let filter: UsageFilter?

    public init?(
        _ input: String, apps: [AppInfo], aliases: [String: String] = [:], now: Date = .now,
        calendar cal: Calendar = .current
    ) {
        func words(_ text: String) -> String {
            text.folding(
                options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
            )
            .split { !$0.isNumber && !$0.isLetter }.joined(separator: " ")
        }
        var query = words(input)
        let forms: [(String, Calendar.Component, Int)] = [
            ("today vs yesterday", .day, 1), ("hoje vs ontem", .day, 1), ("hoje e ontem", .day, 1),
            ("this week vs last week", .weekOfYear, 1), ("esta semana vs semana passada", .weekOfYear, 1),
            ("this month vs last month", .month, 1), ("este mes vs mes passado", .month, 1),
            ("this month vs 3 months ago", .month, 3), ("este mes vs 3 meses atras", .month, 3),
            ("more than three months ago", .month, 3), ("more than 3 months ago", .month, 3),
            ("mais do que ha tres meses", .month, 3), ("mais do que ha 3 meses", .month, 3),
            ("mais que ha tres meses", .month, 3), ("mais que ha 3 meses", .month, 3),
        ]
        guard let (suffix, unit, offset) = forms.first(where: { query == $0.0 || query.hasSuffix(" " + $0.0) }),
            let range = cal.dateInterval(of: unit, for: now),
            let start = cal.date(byAdding: unit, value: -offset, to: range.start),
            let other = cal.dateInterval(of: unit, for: start)
        else { return nil }
        query = String(query.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
        for prefix in [
            "compare ", "comparar ", "estou usando mais ", "estou usando ", "uso ", "am i using ", "time in ",
            "tempo em ", "tempo no ", "tempo na ",
        ] where query.hasPrefix(prefix) {
            query.removeFirst(prefix.count)
            break
        }
        let eligible = apps.filter { !$0.ignored && $0.id != Confidential.id }
        let categoryOnly = query.hasPrefix("categoria ") || query.hasPrefix("category ")
        if categoryOnly { query = String(query.dropFirst(query.hasPrefix("category ") ? 9 : 10)) }
        if !categoryOnly && ["", "compare", "comparar", "total", "tempo total", "total time"].contains(query) {
            filter = nil
        } else {
            let names: [AppInfo] = categoryOnly ? [] : eligible.filter { words($0.name) == query }
            let categories = Set(eligible.map(\.category)).filter { key in
                words(key) == query || aliases[key].map(words) == query
                    || (key == "Social Networking" && ["social media", "redes sociais"].contains(query))
            }
            guard names.count + categories.count == 1 else { return nil }
            if let name = names.first {
                filter = .app(name.id)
            } else if let category = categories.first {
                filter = .category(category)
            } else {
                return nil
            }
        }
        // Comparing a short month with the 31st should stop both periods at the same
        // number of calendar days. Preserve wall time across clock changes.
        let days = cal.dateComponents([.day], from: range.start, to: cal.startOfDay(for: now)).day ?? 0
        guard let corresponding = cal.date(byAdding: .day, value: days, to: start) else { return nil }
        let time = cal.dateComponents([.hour, .minute, .second], from: now)
        let cutoff =
            cal.date(
                bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0,
                of: corresponding) ?? corresponding
        if cutoff >= other.end {
            let length = cal.dateComponents([.day], from: start, to: other.end).day ?? 0
            guard let shortened = cal.date(byAdding: .day, value: length, to: range.start) else { return nil }
            current = DateInterval(start: range.start, end: min(now, shortened))
            prior = other
        } else {
            current = DateInterval(start: range.start, end: now)
            prior = DateInterval(start: start, end: cutoff)
        }
    }

    public func totals(_ db: Store) throws -> (Double?, Double?) {
        func measured(_ period: DateInterval) throws -> Double? {
            let report = try db.comparison(in: period)
            guard report.total > 0 else { return nil }
            switch filter {
            case .app(let id): return report.apps[id, default: 0]
            case .category(let name): return report.categories[name, default: 0]
            default: return report.total
            }
        }
        return try (measured(current), measured(prior))
    }
}
