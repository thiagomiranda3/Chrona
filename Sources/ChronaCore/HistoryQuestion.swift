import Foundation
import GRDB

private enum LocalDayPart: Int, CaseIterable {
    case overnight = 0
    case morning = 6
    case afternoon = 12
    case evening = 18

    var phrases: (today: [String], yesterday: [String]) {
        switch self {
        case .overnight:
            (
                ["early today", "hoje de madrugada", "esta madrugada"],
                ["early yesterday", "ontem de madrugada", "madrugada de ontem"]
            )
        case .morning:
            (
                ["this morning", "today morning", "hoje de manha", "esta manha", "hoje pela manha"],
                ["yesterday morning", "ontem de manha", "manha de ontem", "ontem pela manha"]
            )
        case .afternoon:
            (
                ["this afternoon", "hoje a tarde", "esta tarde"],
                ["yesterday afternoon", "ontem a tarde", "tarde de ontem"]
            )
        case .evening:
            (
                ["this evening", "tonight", "hoje a noite", "esta noite"],
                ["yesterday evening", "last night", "ontem a noite", "noite de ontem"]
            )
        }
    }

    func range(on date: Date, calendar: Calendar) -> DateInterval? {
        guard let day = calendar.dateInterval(of: .day, for: date) else { return nil }
        func boundary(_ hour: Int) -> Date? {
            if hour == 0 { return day.start }
            if hour == 24 { return day.end }
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start)
        }
        guard let start = boundary(rawValue), let end = boundary(rawValue + 6),
            day.start <= start, start < end, end <= day.end
        else { return nil }
        return DateInterval(start: start, end: end)
    }
}

/// Resolve a bounded set of questions without sending queries or history to a service.
public struct HistoryQuestion: Sendable {
    public enum Subject: Equatable, Sendable {
        case total, applications, categories, tags, projects
        case project(String)
        case appInProject(String, String)
        case tagInProject(String, String)
        case categoryInProject(String, String)
        case app(String)
        case category(String)
        case tag(String)

        public var projectID: String? {
            switch self {
            case .project(let key), .appInProject(_, let key), .tagInProject(_, let key),
                .categoryInProject(_, let key):
                key
            default: nil
            }
        }
        public var filter: UsageFilter? {
            switch self {
            case .app(let id), .appInProject(let id, _): .app(id)
            case .category(let key), .categoryInProject(let key, _): .category(key)
            case .tag(let key), .tagInProject(let key, _): .tag(key)
            default: nil
            }
        }
    }
    fileprivate static func tag(_ text: String, in apps: [AppInfo], normalize: (String) -> String) -> String? {
        let key = String(text.drop(while: { $0 != " " }).dropFirst())
        guard !key.isEmpty else { return nil }
        let candidates = Set(apps.flatMap(\.tagSet)).filter { normalize($0) == key }
        return candidates.count == 1 ? candidates.first : nil
    }

    fileprivate static func project(_ name: String, in projects: [Project], normalize: (String) -> String)
        -> String?
    {
        if ["sem projeto", "no project", "without a project", "without project"].contains(name) { return "" }
        guard name.hasPrefix("project ") || name.hasPrefix("projeto ") else { return nil }
        let key = String(name.dropFirst(8))
        let matches = projects.filter { normalize($0.id) == key }
        guard !key.isEmpty, matches.count == 1 else { return nil }
        return matches.first?.id
    }

    public let range: DateInterval
    public let subject: Subject
    public init(range: DateInterval, subject: Subject) {
        self.range = range
        self.subject = subject
    }
    public init(range: DateInterval, filter: UsageFilter?, project: String? = nil) {
        if let project {
            self.range = range
            switch filter {
            case .app(let id): subject = .appInProject(id, project)
            case .tag(let tag): subject = .tagInProject(tag, project)
            case .category(let category): subject = .categoryInProject(category, project)
            case nil: subject = .project(project)
            }
            return
        }
        self.range = range
        switch filter {
        case .app(let id): subject = .app(id)
        case .category(let key): subject = .category(key)
        case .tag(let key): subject = .tag(key)
        default: subject = .total
        }
    }

    public init?(
        _ text: String, apps: [AppInfo], projects: [Project] = [], now: Date = .now, calendar: Calendar = .current,
        previous: HistoryQuestion? = nil, aliases: [String: String] = [:]
    ) {
        func words(_ value: String) -> String {
            value.folding(
                options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
            )
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        }
        var query = words(text)
        guard !query.isEmpty else { return nil }
        if previous != nil {
            for prefix in ["and ", "e "] where query.hasPrefix(prefix) {
                query.removeFirst(prefix.count)
                break
            }
        }
        let eligible = apps.filter { !$0.ignored && $0.id != Confidential.id }
        let dates: [(Calendar.Component, Int, [String])] = [
            (.day, 0, ["today", "hoje"]), (.day, -1, ["yesterday", "ontem"]),
            (.weekOfYear, 0, ["this week", "esta semana", "essa semana", "nesta semana"]),
            (.weekOfYear, -1, ["last week", "semana passada", "ultima semana"]),
            (.month, 0, ["this month", "este mes", "esse mes", "neste mes"]),
            (.month, -1, ["last month", "mes passado", "ultimo mes"]),
            (.year, 0, ["this year", "este ano", "neste ano", "esse ano"]),
            (.year, -1, ["last year", "ano passado", "ultimo ano"]),
        ]
        var candidates = [(DateInterval, String)]()
        func match(_ phrase: String, _ interval: DateInterval) {
            var rest: String
            if query == phrase {
                rest = ""
            } else if query.hasPrefix(phrase + " ") {
                rest = String(query.dropFirst(phrase.count + 1))
            } else if query.hasSuffix(" " + phrase) {
                rest = String(query.dropLast(phrase.count + 1))
            } else {
                return
            }
            for suffix in [
                " na", " no", " da", " do", " of", " em", " in", " on", " nos", " for", " nas", " in the",
                " over the",
            ]
            where rest.hasSuffix(suffix) {
                rest.removeLast(suffix.count)
                break
            }
            if ["em", "in", "on", "na", "no", "nos"].contains(rest) { rest = "" }
            candidates.append((interval, rest))
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
        for part in LocalDayPart.allCases {
            if let today = part.range(on: now, calendar: calendar) {
                for phrase in part.phrases.today { match(phrase, today) }
            }
            if let yesterday, let past = part.range(on: yesterday, calendar: calendar) {
                for phrase in part.phrases.yesterday { match(phrase, past) }
            }
        }
        // Prefer the complete phrase when "yesterday" is part of "yesterday morning".
        let hasDayPart = !candidates.isEmpty
        for (unit, offset, phrases) in dates where !hasDayPart || unit != .day {
            guard let current = calendar.dateInterval(of: unit, for: now),
                let anchor = calendar.date(byAdding: unit, value: offset, to: current.start),
                let interval = calendar.dateInterval(of: unit, for: anchor)
            else { continue }
            for phrase in phrases { match(phrase, interval) }
        }
        let start = calendar.startOfDay(for: now)
        func recent(_ minutes: Int, _ phrases: [String]) {
            let range = DateInterval(start: now.addingTimeInterval(-Double(minutes * 60)), end: now)
            for phrase in phrases { match(phrase, range) }
        }
        recent(60, ["last hour", "past hour", "ultima hora"])
        for count in [15, 30, 60] {
            recent(count, ["last \(count) minutes", "past \(count) minutes", "ultimos \(count) minutos"])
        }
        for count in [2, 3, 4, 6, 12, 24, 48] {
            recent(count * 60, ["last \(count) hours", "past \(count) hours", "ultimas \(count) horas"])
        }
        for count in [7, 30, 90] {
            guard let first = calendar.date(byAdding: .day, value: 1 - count, to: start),
                let end = calendar.date(byAdding: .day, value: 1, to: start)
            else { continue }
            for phrase in ["last \(count) days", "ultimos \(count) dias"] {
                match(phrase, DateInterval(start: first, end: end))
            }
        }
        for phrase in ["all time", "todo o historico", "desde o inicio"] where now.timeIntervalSince1970 >= 0 {
            match(phrase, DateInterval(start: Date(timeIntervalSince1970: 0), end: now))
        }
        // Parse explicit dates before looking for years, so an invalid date never falls back to a whole year.
        let fields = query.split(separator: " ")
        func day(_ index: Int) -> DateInterval? {
            guard index + 2 < fields.count, fields[index].count == 4,
                let year = Int(fields[index]), year >= 1970, year <= calendar.component(.year, from: now),
                let month = Int(fields[index + 1]), let day = Int(fields[index + 2]),
                (1...12).contains(month), (1...31).contains(day)
            else { return nil }
            let components = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: components), date <= now,
                calendar.date(date, matchesComponents: components)
            else { return nil }
            return calendar.dateInterval(of: .day, for: date)
        }
        // An explicit interval includes both civil dates, including short and long days.
        var pairedDates = Set<Int>()
        for i in fields.indices where i + 6 < fields.count && fields[i].count == 4 && fields[i + 4].count == 4 {
            let prefix = i > 0 ? fields[i - 1] : ""
            let connector = fields[i + 3]
            let firstIndex: Int
            switch connector {
            case "to", "through": firstIndex = prefix == "from" ? i - 1 : i
            case "a", "ate": firstIndex = prefix == "de" ? i - 1 : i
            case "and" where prefix == "between", "e" where prefix == "entre": firstIndex = i - 1
            default: continue
            }
            guard Int(fields[i]) != nil, Int(fields[i + 4]) != nil else { continue }
            guard firstIndex == 0 || i + 7 == fields.count else { return nil }
            guard let first = day(i), let last = day(i + 4), first.start <= last.start,
                pairedDates.isEmpty
            else { return nil }
            let phrase = fields[firstIndex...(i + 6)].joined(separator: " ")
            match(phrase, DateInterval(start: first.start, end: last.end))
            guard candidates.count == 1 else { return nil }
            pairedDates = [i, i + 4]
        }
        for (i, field) in fields.enumerated() where field.count == 4 && !pairedDates.contains(i) {
            guard let year = Int(field), year >= 1970, year <= calendar.component(.year, from: now) else {
                continue
            }
            if i + 2 < fields.count, Int(fields[i + 1]) != nil, Int(fields[i + 2]) != nil {
                guard let interval = day(i) else { return nil }
                match(fields[i...i + 2].joined(separator: " "), interval)
            } else if let date = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                let interval = calendar.dateInterval(of: .year, for: date)
            {
                match(String(field), interval)
            }
        }
        if candidates.isEmpty, let previous { candidates.append((previous.range, query)) }
        guard candidates.count == 1, let (interval, question) = candidates.first else { return nil }
        range = interval
        if question.isEmpty, let previous {
            if let filter = previous.subject.filter, !eligible.contains(where: filter.matches) { return nil }
            subject = previous.subject
            return
        }
        switch question {
        case "total", "tempo total", "quanto tempo", "quanto tempo usei o mac", "quanto tempo no mac",
            "how much time", "how long did i use my mac", "total time", "screen time", "tempo de tela":
            subject = .total
        case "apps", "top apps", "most used apps", "which apps did i use", "apps mais usados",
            "quais apps mais usei", "quais apps usei", "aplicativos mais usados":
            subject = .applications
        case "projects", "top projects", "most used projects", "projetos", "projetos mais usados",
            "tempo por projeto":
            subject = .projects
        case "tags", "top tags", "most used tags", "etiquetas", "tags mais usadas", "etiquetas mais usadas":
            subject = .tags
        case "categorias", "categorias mais usadas", "top categorias", "categories", "top categories":
            subject = .categories
        default:
            let prefixes = [
                "no ", "na ", "in ", "time with ", "quanto tempo com a ", "tempo com a ", "tempo em ",
                "quanto tempo em ", "quanto tempo passei no ",
                "quanto tempo passei na ", "quanto tempo usei o ",
                "quanto tempo usei a ",
                "quanto tempo usei ", "quanto tempo no ", "quanto tempo na ", "tempo no ", "tempo na ",
                "how long did i use ", "how much time did i spend in ", "how much time in ", "time in ",
            ]
            let name =
                prefixes.first(where: { question.hasPrefix($0) }).map { String(question.dropFirst($0.count)) }
                ?? question
            let projectName =
                ["tempo sem projeto", "quanto tempo sem projeto"].contains(name)
                ? "sem projeto" : name == "time without a project" ? "without a project" : name
            guard
                let resolved = Self.lookup(
                    projectName, apps: eligible, projects: projects, aliases: aliases, normalize: words)
            else { return nil }
            subject = resolved
        }
    }

    /// Both single-period and comparison queries use the same explicit project qualifiers.
    fileprivate static func lookup(
        _ name: String, apps: [AppInfo], projects: [Project], aliases: [String: String],
        normalize: (String) -> String
    ) -> Subject? {
        if let id = project(name, in: projects, normalize: normalize) { return .project(id) }
        guard !name.hasPrefix("project "), !name.hasPrefix("projeto ") else { return nil }
        func simple(_ text: String) -> Subject? {
            if text.hasPrefix("tag ") || text.hasPrefix("etiqueta ") {
                return tag(text, in: apps, normalize: normalize).map(Subject.tag)
            }
            let prefix = ["category ", "categoria "].first(where: text.hasPrefix)
            let key = String(text.dropFirst(prefix?.count ?? 0))
            guard !key.isEmpty else { return nil }
            let matches = prefix == nil ? apps.filter { normalize($0.name) == key } : []
            let categories = Set(apps.map(\.category)).filter { category in
                normalize(category) == key || aliases[category].map(normalize) == key
                    || (category == "Social Networking" && ["social media", "redes sociais"].contains(key))
            }
            guard matches.count + categories.count == 1 else { return nil }
            if let app = matches.first { return .app(app.id) }
            return categories.first.map(Subject.category)
        }

        var splits = [(String, String)]()
        for marker in [" in project ", " no projeto ", " do projeto "] {
            if let found = name.range(of: marker) {
                let projectName = "project " + name[found.upperBound...]
                guard let id = project(projectName, in: projects, normalize: normalize) else { return nil }
                splits.append((String(name[..<found.lowerBound]), id))
            }
        }
        for suffix in [" without a project", " without project", " sem projeto"] where name.hasSuffix(suffix) {
            splits.append((String(name.dropLast(suffix.count)), ""))
        }
        let direct = simple(name)
        guard let (left, id) = splits.first else { return direct }
        guard direct == nil, splits.count == 1 else { return nil }
        switch simple(left) {
        case .app(let key): return .appInProject(key, id)
        case .tag(let key): return .tagInProject(key, id)
        case .category(let key): return .categoryInProject(key, id)
        default: return nil
        }
    }
}

/// Compare elapsed calendar periods with the same local cutoff in each period.
public struct HistoryComparison: Sendable {
    public let current: DateInterval
    public let prior: DateInterval
    public let filter: UsageFilter?
    public let project: String?

    public init?(
        _ input: String, apps: [AppInfo], projects: [Project] = [], aliases: [String: String] = [:],
        now: Date = .now,
        calendar cal: Calendar = .current
    ) {
        func words(_ text: String) -> String {
            text.folding(
                options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
            )
            .split { !$0.isNumber && !$0.isLetter }.joined(separator: " ")
        }
        var query = words(input)
        var part: LocalDayPart?
        var forms: [(String, Calendar.Component, Int)] = []
        for window in LocalDayPart.allCases {
            let names = window.phrases
            for phrase in names.today {
                for other in names.yesterday {
                    let pair = phrase + " vs " + other
                    if query == pair || query.hasSuffix(" " + pair) {
                        forms.append((pair, .day, 1))
                        part = window
                    }
                }
            }
        }
        forms += [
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
        if ["", "compare", "comparar", "total", "tempo total", "total time"].contains(query) {
            project = nil
            filter = nil
        } else {
            guard
                let subject = HistoryQuestion.lookup(
                    query, apps: eligible, projects: projects, aliases: aliases, normalize: words)
            else { return nil }
            project = subject.projectID
            filter = subject.filter
        }
        if let part {
            guard let today = part.range(on: now, calendar: cal),
                let yesterday = part.range(on: start, calendar: cal), now > today.start
            else { return nil }
            current = DateInterval(start: today.start, end: min(now, today.end))
            if now >= today.end {
                prior = yesterday
            } else {
                guard let cutoff = cal.date(byAdding: .day, value: -1, to: now),
                    cutoff >= yesterday.start, cutoff <= yesterday.end
                else { return nil }
                prior = DateInterval(start: yesterday.start, end: cutoff)
            }
            return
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

    public func totals(_ store: Store) throws -> (Double?, Double?) {
        try store.db.read { connection in
            let apps = try AppInfo.fetchAll(connection).filter { !$0.ignored && $0.id != Confidential.id }
            let categories = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.category) })
            guard !apps.isEmpty else { return (nil, nil) }
            let selected = filter.map { rule in apps.filter(rule.matches).map(\.id) }
            let projectApps = project == nil ? nil : selected.map { Set($0) }
            func measured(_ period: DateInterval) throws -> Double? {
                var report = Report(Archive(apps: [], sessions: []))
                try Store.addUsage(
                    connection, in: period, categories: categories, includeProjects: project != nil,
                    project: nil, projectApps: projectApps, to: &report)
                guard report.total > 0 else { return nil }
                if let project { return report.projects[project, default: 0] }
                if let selected { return selected.reduce(0.0) { $0 + report.apps[$1, default: 0] } }
                return report.total
            }
            return try (measured(current), measured(prior))
        }
    }
}

/// A source record without project names, domains or captured context.
public struct HistoryEvidence: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let start: Date
    public let end: Date
}

extension Store {
    public func evidence(in range: DateInterval, filter: UsageFilter?, before: Date? = nil, project: String? = nil)
        throws
        -> [HistoryEvidence]
    {
        let ceiling = min(before ?? range.end, range.end)
        guard ceiling > range.start else { return [] }
        return try db.read { db in
            let apps = try AppInfo.fetchAll(db).filter {
                !$0.ignored && $0.id != Confidential.id && (filter?.matches($0) ?? true)
            }
            guard !apps.isEmpty else { return [] }
            let names = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.name) })
            var arguments: StatementArguments = [ceiling, range.start]
            if let project { arguments += [project] }
            let cursor = try Row.fetchCursor(
                db,
                sql: """
                    SELECT id, app, start, end FROM sessions
                    WHERE start < ? AND end > ? AND end > start \(project == nil ? "" : "AND project = ?") ORDER BY end DESC
                    """, arguments: arguments)
            var rows = [HistoryEvidence]()
            while let row = try cursor.next() {
                try Task.checkCancellation()
                guard let app = names[row["app"] as String] else { continue }
                rows.append(
                    .init(
                        id: row["id"], name: app, start: max(range.start, row["start"] as Date),
                        end: min(ceiling, row["end"] as Date)))
                if rows.count == 25 { break }
            }
            return rows
        }
    }
}

/// Local calendar boundaries include the repeated hour on a fall-back day.
/// The chart is built only on request and holds grouped totals, never raw visits.
public struct HistorySeries: Sendable {
    public let unit: Calendar.Component
    public let bins: [TimeBin]

    public init(store: Store, question: HistoryQuestion, now: Date = .now, calendar: Calendar = .current) throws {
        let span = question.range
        let start = span.start
        let end = min(span.end, now)
        let days = calendar.dateComponents([.day], from: start, to: span.end).day ?? 0
        let component: Calendar.Component
        if days > 400 {
            component = .year
        } else if days > 93 {
            component = .month
        } else if span.duration <= 48 * 3600
            || calendar.isDate(start, inSameDayAs: span.end.addingTimeInterval(-0.001))
        {
            component = .hour
        } else {
            component = .day
        }
        unit = component
        guard end > start else {
            bins = []
            return
        }
        bins = try store.db.read { db in
            let filter = question.subject.filter
            let project = question.subject.projectID
            let apps = try AppInfo.fetchAll(db).filter {
                !$0.ignored && $0.id != Confidential.id && (filter?.matches($0) ?? true)
            }
            guard !apps.isEmpty else { return [] }
            let categories = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.category) })
            var result = [TimeBin]()
            var date = start
            var iterations = 0
            while date < end {
                try Task.checkCancellation()
                iterations += 1
                guard iterations <= 128, let boundary = calendar.dateInterval(of: component, for: date)?.end,
                    boundary > date
                else { throw HistoryError.invalid }
                let interval = DateInterval(start: date, end: min(end, boundary))
                var report = Report(Archive(apps: [], sessions: []))
                try Store.addUsage(
                    db, in: interval, categories: categories, includeProjects: false, project: project, to: &report
                )
                if start.timeIntervalSince1970 != 0 || report.total > 0 || !result.isEmpty {
                    result.append(TimeBin(start: date, end: interval.end, values: report.categories))
                }
                date = interval.end
            }
            return result
        }
    }
}
