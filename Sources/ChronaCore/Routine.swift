import Foundation
import GRDB

/// A check-in belongs to a civil date, so travelling does not move a rest day.
public struct Habit: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var started: Int
    public var targetMinutes: Int
    public var lifetimeHours: Int
    public var practice: Practice?
    public var minutes: [Int: Int] = [:]
    public var rest: Set<Int> = []

    public init(
        _ name: String, start: Date = .now, target: Int = 30, hours: Int = 0, calendar: Calendar = .current
    ) {
        self.name = name
        started = Self.key(start, calendar)
        targetMinutes = target
        lifetimeHours = hours
    }

    public static func key(_ date: Date, _ calendar: Calendar = .current) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    static func validDate(_ key: Int) -> Bool {
        guard (19_000_101...99_991_231).contains(key) else { return false }
        return DateComponents(
            calendar: Calendar(identifier: .gregorian), year: key / 10000, month: key / 100 % 100, day: key % 100
        ).isValidDate
    }
    var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120
            && practice?.valid != false && Self.validDate(started) && (1...1440).contains(targetMinutes)
            && (0...100000).contains(lifetimeHours)
            && rest.isDisjoint(with: minutes.keys) && rest.allSatisfy { $0 >= started && Self.validDate($0) }
            && minutes.allSatisfy { $0.key >= started && Self.validDate($0.key) && (1...1440).contains($0.value) }
    }

    public enum Mark: Equatable, Sendable { case inactive, pending, partial, done, missed, rest }
    public func mark(on date: Date, now: Date = .now, calendar: Calendar = .current) -> Mark {
        let k = Self.key(date, calendar)
        if k < started { return .inactive }
        if rest.contains(k) { return .rest }
        if let value = minutes[k] { return value >= targetMinutes ? .done : .partial }
        return k >= Self.key(now, calendar) ? .pending : .missed
    }

    public func progress(through date: Date, now: Date = .now, calendar cal: Calendar = .current)
        -> (streak: Int, wins: Int, due: Int, total: Int)
    {
        let end = min(cal.startOfDay(for: date), cal.startOfDay(for: now))
        let last = Self.key(end, cal)
        let total = minutes.reduce(0) { $0 + ($1.key <= last ? $1.value : 0) }
        var wins = 0
        var due = 0
        var streak = 0
        var intact = true
        var cursor = end
        var offset = 0
        while intact || offset < 7 {
            let state = mark(on: cursor, now: now, calendar: cal)
            if state == .inactive { break }
            if state != .rest {
                if offset < 7 {
                    due += 1
                    if state == .done { wins += 1 }
                }
                if state == .done {
                    if intact { streak += 1 }
                } else if !cal.isDate(cursor, inSameDayAs: now) {
                    intact = false
                }
            }
            guard let previous = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
            offset += 1
        }
        return (streak, wins, due, total)
    }
}

public struct IdealBlock: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var category: String?
    public var start: Int
    public var end: Int
    public var weekdays: Set<Int>
    public init(_ title: String, category: String? = nil, start: Int, end: Int, weekdays: Set<Int> = Set(1...7)) {
        self.title = title
        self.category = category
        self.start = start
        self.end = end
        self.weekdays = weekdays
    }
    public func window(on day: Date, calendar cal: Calendar = .current) -> DateInterval? {
        guard weekdays.contains(cal.component(.weekday, from: day)),
            let span = cal.dateInterval(of: .day, for: day)
        else { return nil }
        func time(_ minute: Int) -> Date? {
            if minute == 0 { return span.start }
            if minute == 1440 { return span.end }
            return cal.date(
                bySettingHour: minute / 60, minute: minute % 60, second: 0, of: span.start,
                matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }
        guard let a = time(start), let b = time(end), a < b, b <= span.end else { return nil }
        return DateInterval(start: a, end: b)
    }
    public func usage(in report: Report, on day: Date, calendar: Calendar = .current) -> (
        matched: Double, other: Double, gap: Double
    )? {
        guard let span = window(on: day, calendar: calendar) else { return nil }
        var matched = 0.0
        var other = 0.0
        for row in report.sessions {
            let length = min(row.end, span.end).timeIntervalSince(max(row.start, span.start))
            guard length > 0 else { continue }
            if category == nil || category == report.appCategories[row.app] {
                matched += length
            } else {
                other += length
            }
        }
        return (matched, other, max(0, span.duration - matched - other))
    }
}

public struct Routine: Codable, Equatable, Sendable {
    public var habits: [Habit] = []
    public var breaks: [TimeOff]?
    private var validBreaks: Bool {
        guard let breaks else { return true }
        guard Set(breaks.map(\.id)).count == breaks.count else { return false }
        var last = 0
        for item in breaks.sorted(by: { $0.start < $1.start }) {
            guard item.start > last, item.start <= item.end,
                Habit.validDate(item.start), Habit.validDate(item.end)
            else { return false }
            last = item.end
        }
        return true
    }
    public private(set) var dismissedReturns: [String: Date]?
    public mutating func dismissReturn(_ event: MemoryBook.ReturningInterest) {
        if dismissedReturns == nil { dismissedReturns = [:] }
        dismissedReturns?[event.category] = event.date
    }
    public mutating func resetReturns() { dismissedReturns = nil }
    public private(set) var reflections: [Int: Reflection]?

    public func reflection(on date: Date, period: Int, calendar: Calendar = .current) -> Reflection {
        guard (0...3).contains(period) else { return Reflection() }
        return reflections?[Habit.key(date, calendar) * 10 + period] ?? Reflection()
    }

    public mutating func reflect(_ value: Reflection, on date: Date, period: Int, calendar: Calendar = .current) {
        guard (0...3).contains(period), value.valid, period == 0 || value.intention == nil else { return }
        let key = Habit.key(date, calendar) * 10 + period
        if reflections == nil { reflections = [:] }
        reflections?[key] = value == Reflection() ? nil : value
        if reflections?.isEmpty == true { reflections = nil }
    }
    public var blocks: [IdealBlock] = []
    public enum Choice: Sendable { case accept, dismiss, skip }
    public struct Preference: Codable, Sendable, Equatable {
        public let score: Int
        public let last: Date
        public let delay: Int
    }
    public private(set) var feedback: [Int: Preference]?

    public func suggestion(_ hours: [RoutineInsights.FocusHour], now: Date = .now, calendar: Calendar = .current)
        -> Int?
    {
        let weekday = calendar.component(.weekday, from: now)
        let today = calendar.startOfDay(for: now)
        guard feedback?.values.contains(where: { calendar.isDate($0.last, inSameDayAs: today) }) != true else {
            return nil
        }
        var best: (hour: Int, weight: Double)?
        for hour in hours {
            let preference = feedback?[hour.id]
            if let preference,
                let after = calendar.date(
                    byAdding: .day, value: preference.delay,
                    to: calendar.startOfDay(for: preference.last)), today < after
            {
                continue
            }
            let start = hour.id * 60
            guard
                !blocks.contains(where: {
                    $0.weekdays.contains(weekday) && $0.start < start + 60 && $0.end > start
                })
            else { continue }
            let weight = hour.mean * (1 + 0.15 * Double(preference?.score ?? 0))
            if weight > (best?.weight ?? 0) { best = (hour.id, weight) }
        }
        return best?.hour
    }

    public mutating func respond(
        _ choice: Choice, hour: Int, title: String, now: Date = .now, calendar: Calendar = .current
    ) {
        guard (0..<24).contains(hour) else { return }
        let score = feedback?[hour]?.score ?? 0
        let delta: Int
        let delay: Int
        switch choice {
        case .accept:
            let day = calendar.component(.weekday, from: now)
            let start = hour * 60
            guard !blocks.contains(where: { $0.weekdays.contains(day) && $0.start < start + 60 && $0.end > start })
            else { return }
            blocks.append(IdealBlock(title, start: start, end: start + 60, weekdays: [day]))
            delta = 2
            delay = 1
        case .dismiss:
            delta = -2
            delay = 14
        case .skip:
            delta = -1
            delay = 3
        }
        if feedback == nil { feedback = [:] }
        feedback?[hour] = Preference(score: min(4, max(-4, score + delta)), last: now, delay: delay)
    }

    public mutating func resetFeedback() { feedback = nil }

    public var budgets: [String: Int] = [:]
    public init() {}

    public var valid: Bool {
        guard
            validBreaks,
            dismissedReturns?.allSatisfy({ !$0.key.isEmpty && $0.value.timeIntervalSince1970 >= 0 }) != false,
            reflections?.allSatisfy({
                Habit.validDate($0.key / 10) && (0...3).contains($0.key % 10) && $0.value.valid
                    && ($0.key % 10 == 0 || $0.value.intention == nil)
            }) != false,
            feedback?.allSatisfy({
                (0..<24).contains($0.key) && (-4...4).contains($0.value.score)
                    && [1, 3, 14].contains($0.value.delay)
            }) != false,
            Set(habits.map(\.id)).count == habits.count, habits.allSatisfy(\.valid),
            Set(blocks.map(\.id)).count == blocks.count,
            budgets.allSatisfy({ !$0.key.isEmpty && (1...1440).contains($0.value) }),
            budgets.values.reduce(0, +) <= 1440
        else { return false }
        var ends = [Int: Int]()
        for block in blocks.sorted(by: { $0.start < $1.start }) {
            guard !block.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, block.title.count <= 120,
                block.category?.isEmpty != true, !block.weekdays.isEmpty, block.weekdays.isSubset(of: Set(1...7)),
                block.start >= 0, block.start < block.end, block.end <= 1440
            else { return false }
            for day in block.weekdays {
                guard block.start >= ends[day, default: 0] else { return false }
                ends[day] = block.end
            }
        }
        return true
    }

    mutating func prune(before cutoff: Date, calendar: Calendar = .current) {
        prune(habitsBefore: cutoff, ratingsBefore: cutoff, calendar: calendar)
    }
    mutating func prune(habitsBefore: Date?, ratingsBefore: Date?, calendar: Calendar) {
        if let cutoff = ratingsBefore {
            let key = Habit.key(cutoff, calendar)
            reflections = reflections?.filter { $0.key / 10 >= key }
            dismissedReturns = dismissedReturns?.filter { $0.value >= cutoff }
            if dismissedReturns?.isEmpty == true { resetReturns() }
            feedback = feedback?.filter { $0.value.last >= cutoff }
            if reflections?.isEmpty == true { reflections = nil }
            if feedback?.isEmpty == true { feedback = nil }
        }
        guard let habitsBefore else { return }
        let key = Habit.key(habitsBefore, calendar)
        for index in habits.indices {
            habits[index].minutes = habits[index].minutes.filter { $0.key >= key }
            habits[index].rest = habits[index].rest.filter { $0 >= key }
        }
    }

    mutating func clearCheckIns() {
        reflections = nil
        resetReturns()
        resetFeedback()
        for i in habits.indices {
            habits[i].minutes.removeAll()
            habits[i].rest.removeAll()
        }
    }
}

extension Store {
    public func timeOff() throws -> [TimeOff] {
        guard mode == .personal else { return [] }
        return try get("timeOff", [])
    }

    public func routine() throws -> Routine {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try get("routine", Routine())
    }
    public func pruneRoutine(before cutoff: Date) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        try db.write { db in
            let old = try Self.value(db, "routine", Routine())
            var next = old
            next.prune(before: cutoff)
            if old != next { try Self.put(db, "routine", JSONEncoder().encode(next)) }
        }
    }

    public func saveRoutine(_ next: Routine, replacing old: Routine) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        guard next.valid else { throw HistoryError.invalid }
        try db.write { db in
            guard try Self.value(db, "routine", Routine()) == old else { throw HistoryError.invalid }
            try Self.put(db, "routine", JSONEncoder().encode(next))
            if next.breaks != old.breaks { try Self.put(db, "timeOff", JSONEncoder().encode(next.breaks ?? [])) }
        }
    }
}

/// Calculated only when the user opens the Patterns tab. Uses complete, recorded days.
public struct RoutineInsights: Sendable {
    public struct FocusHour: Identifiable, Sendable {
        public let id: Int
        public let mean: Double
        public let observed: Int
    }
    public struct Shift: Identifiable, Sendable {
        public enum Kind: Sendable { case app, category, firstUse }
        public let id: String
        public let kind: Kind
        public let name: String
        public let delta: Double
        public let samples: Int
    }
    public struct Association: Identifiable, Sendable {
        public let id: UUID
        public let name: String
        public let complete: Double
        public let missed: Double
        public let counts: [Int]
        public let firstUseMinutes: [Int]
    }
    public let hours: [FocusHour]
    public let shifts: [Shift]
    public let habits: [Association]
    public let prediction: ClosedRange<Double>?
    public let samples: Int
    public let forecastSamples: Int
    public let observed: Double

    public init(store: Store, focus: Int, now: Date = .now, calendar cal: Calendar = .current) throws {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        let today = cal.startOfDay(for: now)
        let plan = try store.routine()
        struct Summary {
            let apps, categories: [String: Double]
            let total: Double
            let interruptions: Int
        }
        var days = [Int: Summary]()
        var tails = [Double]()
        var byHour = [Int: [Double]]()
        var comparable = 0
        var startTimes = [Int: Double]()
        var visible = Set<String>()
        var labels = Set<String>()
        for index in 1...56 where index <= 28 || index.isMultiple(of: 7) {
            try Task.checkCancellation()
            guard let date = cal.date(byAdding: .day, value: -index, to: today),
                let span = cal.dateInterval(of: .day, for: date)
            else { continue }
            let raw = try store.dashboard(span)
            if raw.sessions.isEmpty { continue }
            let allowed = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
            let filtered = Archive(apps: allowed, sessions: raw.sessions)
            let report = Report(filtered, in: span, calendar: cal, focusMinutes: focus)
            guard let first = report.sessions.first else { continue }
            if index <= 28 {
                days[index] = Summary(
                    apps: report.apps, categories: report.categories, total: report.total,
                    interruptions: report.interruptions)
                visible.formUnion(report.apps.keys)
                labels.formUnion(report.categories.keys)
                startTimes[index] = Double(
                    cal.component(.hour, from: first.start) * 3600 + cal.component(.minute, from: first.start) * 60
                )
            }
            if index.isMultiple(of: 7) {
                comparable += 1
                for (hour, value) in Patterns(report, calendar: cal).focused {
                    byHour[hour, default: []].append(value)
                }
                guard let time = cal.date(byAdding: .day, value: -index, to: now),
                    cal.component(.hour, from: time) == cal.component(.hour, from: now), time >= span.start,
                    time < span.end
                else { continue }
                let rest = report.sessions.reduce(0.0) {
                    $0 + max(0, $1.end.timeIntervalSince(max(time, $1.start)))
                }
                tails.append(rest)
            }
        }
        var current = 0.0
        if now > today {
            let range = DateInterval(start: today, end: now)
            let raw = try store.dashboard(range)
            let allowed = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
            current = Report(Archive(apps: allowed, sessions: raw.sessions), in: range, calendar: cal).total
        }
        observed = current
        samples = comparable
        forecastSamples = tails.count
        let remaining = cal.dateInterval(of: .day, for: now)?.end.timeIntervalSince(now) ?? 0
        if tails.count >= 3, let low = tails.min(), let high = tails.max() {
            prediction = (current + min(remaining, low))...(current + min(remaining, high))
        } else {
            prediction = nil
        }
        hours = byHour.compactMap { hour, values in
            guard values.count >= 2 else { return nil }
            return FocusHour(id: hour, mean: values.reduce(0, +) / Double(comparable), observed: values.count)
        }.sorted { $0.mean == $1.mean ? $0.id < $1.id : $0.mean > $1.mean }

        // Pair like weekdays two weeks apart. A missing day cannot establish a zero.
        let pairs = (1...14).filter { days[$0] != nil && days[$0 + 14] != nil }
        var changes = [Shift]()
        func append(_ kind: Shift.Kind, _ label: String, _ measure: (Int) -> Double) {
            guard pairs.count >= 4 else { return }
            var sum = 0.0
            for d in pairs { sum += measure(d) - measure(d + 14) }
            let delta = sum / Double(pairs.count)
            if abs(delta) >= 900 {
                changes.append(
                    Shift(id: "\(kind)-\(label)", kind: kind, name: label, delta: delta, samples: pairs.count))
            }
        }
        for id in visible { append(.app, id) { days[$0]?.apps[id] ?? 0 } }
        for name in labels { append(.category, name) { days[$0]?.categories[name] ?? 0 } }
        append(.firstUse, "") { startTimes[$0] ?? 0 }
        shifts = changes.sorted { abs($0.delta) == abs($1.delta) ? $0.id < $1.id : abs($0.delta) > abs($1.delta) }

        var associations = [Association]()
        for habit in plan.habits {
            var rates = [[Double](), [Double]()]
            var starts = [[Int](), [Int]()]
            for (offset, report) in days where report.total >= 900 {
                guard let date = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
                let state = habit.mark(on: date, now: now, calendar: cal)
                if state == .done || state == .missed || state == .partial {
                    let index = state == .done ? 0 : 1
                    if let first = startTimes[offset] { starts[index].append(Int(first / 60)) }
                    rates[index].append(Double(report.interruptions) * 3600 / report.total)
                }
            }
            if rates.allSatisfy({ $0.count >= 3 }) {
                let averages = rates.map { $0.reduce(0, +) / Double($0.count) }
                associations.append(
                    Association(
                        id: habit.id, name: habit.name, complete: averages[0], missed: averages[1],
                        counts: rates.map(\.count), firstUseMinutes: starts.map { $0.sorted()[($0.count - 1) / 2] }
                    ))
            }
        }
        habits = associations
    }
}

/// Compare a civil day with its disjoint routine blocks in one pass over ordered foreground intervals.
public struct RoutineTimeline: Sendable {
    public struct Interval: Identifiable, Sendable {
        public let span: DateInterval
        public let block: IdealBlock?
        public let categories: [String: TimeInterval]
        public let recorded: TimeInterval
        public let matched: TimeInterval
        public let remaining: TimeInterval
        public var id: Date { span.start }
        public var gap: TimeInterval { max(0, span.duration - remaining - recorded) }
        public var other: TimeInterval { max(0, recorded - matched) }
    }

    public let day: DateInterval
    public let periods: [Interval]
    public let planned: TimeInterval
    public let matched: TimeInterval
    public let outside: TimeInterval
    public let byBlock: [UUID: Interval]
    public let blocks: [IdealBlock]

    public init(
        plan: Routine, report: Report, day: Date, now: Date = .now, calendar: Calendar = .current
    ) throws {
        try Task.checkCancellation()
        guard let span = calendar.dateInterval(of: .day, for: day) else { throw HistoryError.invalid }
        self.day = span
        let weekday = calendar.component(.weekday, from: span.start)
        let rest = plan.isResting(on: day, calendar: calendar)
        let choices = rest ? [] : plan.blocks.filter { $0.weekdays.contains(weekday) }.sorted { $0.start < $1.start }
        blocks = choices
        var result = [Interval]()
        var index = 0
        var cursor = span.start
        func add(through end: Date, block: IdealBlock?) throws {
            try Task.checkCancellation()
            guard cursor < end else { return }
            let slice = DateInterval(start: cursor, end: end)
            let cutoff = min(end, max(now, cursor))
            var categories = [String: TimeInterval]()
            var recorded = 0.0
            while index < report.sessions.count {
                if index.isMultiple(of: 256) { try Task.checkCancellation() }
                let row = report.sessions[index]
                if row.start >= cutoff { break }
                let seconds = min(cutoff, row.end).timeIntervalSince(max(cursor, row.start))
                if seconds > 0, row.app != Confidential.id, let category = report.appCategories[row.app] {
                    categories[category, default: 0] += seconds
                    recorded += seconds
                }
                if row.end > cutoff { break }
                index += 1
            }
            let matched: Double
            if let block {
                matched = block.category.map { categories[$0, default: 0] } ?? recorded
            } else {
                matched = 0
            }
            result.append(Interval(span: slice, block: block, categories: categories,
                recorded: recorded, matched: matched, remaining: end.timeIntervalSince(cutoff)))
            cursor = end
        }
        for block in choices {
            guard let range = block.window(on: span.start, calendar: calendar) else { continue }
            guard range.start >= cursor else { throw HistoryError.invalid }
            try add(through: range.start, block: nil)
            try add(through: range.end, block: block)
        }
        try add(through: span.end, block: nil)
        periods = result
        var lookup = [UUID: Interval]()
        var planned = 0.0
        var matched = 0.0
        var outside = 0.0
        for row in result {
            if let block = row.block {
                guard lookup.updateValue(row, forKey: block.id) == nil else { throw HistoryError.invalid }
                planned += row.span.duration
                matched += row.matched
            } else {
                outside += row.recorded
            }
        }
        self.planned = planned
        self.matched = matched
        self.outside = outside
        byBlock = lookup
    }
}
