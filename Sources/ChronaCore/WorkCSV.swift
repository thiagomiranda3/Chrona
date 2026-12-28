import Foundation
import GRDB

/// Local, single-person time entries. Never mix a team export into a single work ledger.
public struct WorkCSV: Sendable {
    public enum Issue: Error { case limit, invalid, columns, people }
    public enum Order: String, CaseIterable, Sendable { case year, day, month }
    public enum Problem: Error, Sendable { case date, duration, invalid, future, occupied, overlap }
    public struct Row: Identifiable, Sendable {
        public let id: Int
        public let entry: WorkEntry?
        public let problem: Problem?
        public let sourceProject: String
    }
    /// In-memory evidence of exactly what this Store wrote, including SQLite date precision.
    public struct Receipt: Sendable {
        fileprivate let store: ObjectIdentifier
        fileprivate let rows: [WorkEntry]
        public var count: Int { rows.count }
        public var interval: DateInterval? {
            guard let start = rows.first?.start, let end = rows.last?.end else { return nil }
            return DateInterval(start: start, end: end)
        }
        public var seconds: Double { rows.reduce(0) { $0 + $1.seconds } }
    }
    public struct Review: Sendable {
        fileprivate let store: ObjectIdentifier
        public let rows: [Row]
        fileprivate let projects: [Project]
        fileprivate let until: Date
        public var eligible: [Row] { rows.filter { $0.problem == nil } }
    }
    public static let maximumBytes = 4 * 1024 * 1024
    public let utc: Bool
    public let count: Int
    private let header: [String: Int]
    private let records: [[String]]

    public init(_ data: Data) throws {
        let table = try Self.parse(data)
        guard let headings = table.first, table.count > 1 else { throw Issue.columns }
        var columns = [String: Int]()
        for (index, raw) in headings.enumerated() {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !name.isEmpty, columns.updateValue(index, forKey: name) == nil else { throw Issue.columns }
        }
        let absolute = columns["start_utc"] != nil
        if absolute {
            guard columns["end_utc"] != nil else { throw Issue.columns }
        } else {
            guard columns["start date"] != nil, columns["start time"] != nil,
                columns["end time"] != nil || columns["duration"] != nil || columns["duration (h)"] != nil
            else { throw Issue.columns }
        }
        var person: [String]?
        let identity = ["email", "user", "user email", "user name", "first name", "last name", "member"].compactMap
        { columns[$0] }
        for row in table.dropFirst() {
            guard row.count == headings.count else { throw Issue.invalid }
            let key = identity.map { row[$0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            guard person == nil || person == key else { throw Issue.people }
            person = key
        }
        utc = absolute
        count = table.count - 1
        header = columns
        records = Array(table.dropFirst())
    }

    // Quoted delimiters, double quotes, embedded newlines, optional BOM and CRLF.
    private static func parse(_ data: Data) throws -> [[String]] {
        guard data.count <= maximumBytes else { throw Issue.limit }
        let bytes = Array(data)
        var i = bytes.starts(with: [0xef, 0xbb, 0xbf]) ? 3 : 0
        var table = [[String]]()
        var row = [String]()
        var buffer = [UInt8]()
        var quoted = false
        var closed = false
        var delimiter: UInt8?
        func appendCell() throws {
            guard row.count < 100 else { throw Issue.limit }
            guard let field = String(bytes: buffer, encoding: .utf8) else { throw Issue.invalid }
            row.append(field)
            buffer.removeAll(keepingCapacity: true)
            closed = false
        }
        func appendRecord() throws {
            if row.isEmpty && buffer.isEmpty && !closed { return }
            try appendCell()
            guard table.count < 2001 else { throw Issue.limit }
            table.append(row)
            row.removeAll(keepingCapacity: true)
        }
        while i < bytes.count {
            if i.isMultiple(of: 4096) { try Task.checkCancellation() }
            let byte = bytes[i]
            i += 1
            guard byte != 0 else { throw Issue.invalid }
            if quoted {
                if byte != 34 {
                    buffer.append(byte)
                } else if i < bytes.count && bytes[i] == 34 {
                    buffer.append(34)
                    i += 1
                } else {
                    quoted = false
                    closed = true
                }
            } else if byte == 10 || byte == 13 {
                try appendRecord()
                if byte == 13 && i < bytes.count && bytes[i] == 10 { i += 1 }
            } else if byte == delimiter || (delimiter == nil && (byte == 44 || byte == 59)) {
                delimiter = byte
                try appendCell()
            } else {
                guard !closed else { throw Issue.invalid }
                if byte == 34 {
                    guard buffer.isEmpty else { throw Issue.invalid }
                    quoted = true
                } else {
                    buffer.append(byte)
                }
            }
        }
        guard !quoted else { throw Issue.invalid }
        try appendRecord()
        return table
    }

    private static func duration(_ text: String) throws -> TimeInterval {
        let values = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(values.count),
            values.allSatisfy({ !$0.isEmpty && $0.count <= 8 && $0.utf8.allSatisfy { (48...57).contains($0) } }),
            let hours = Int(values[0]), values[1].count == 2, let minutes = Int(values[1]), minutes < 60
        else { throw Problem.duration }
        let seconds = values.count == 3 ? Int(values[2]) ?? 60 : 0
        guard seconds < 60, values.count == 2 || values[2].count == 2 else { throw Problem.duration }
        return Double(hours * 3600 + minutes * 60 + seconds)
    }

    private static func timestamp(_ day: String, _ clock: String, order: Order, cal: Calendar) throws -> Date {
        let parts = day.split(omittingEmptySubsequences: false) { "-/.".contains($0) }
        guard parts.count == 3, parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
            let a = Int(parts[0]), let b = Int(parts[1]), let c = Int(parts[2])
        else { throw Problem.date }
        let year: Int
        let month: Int
        let date: Int
        switch order {
        case .year: (year, month, date) = (a, b, c)
        case .day: (year, month, date) = (c, b, a)
        case .month: (year, month, date) = (c, a, b)
        }
        guard (1970...9999).contains(year), (1...12).contains(month), (1...31).contains(date) else {
            throw Problem.date
        }
        let pieces = clock.uppercased().split(separator: " ")
        guard (1...2).contains(pieces.count), let first = pieces.first,
            let interval = try? duration(String(first)), interval < 86400
        else { throw Problem.date }
        var hour = Int(interval) / 3600
        if pieces.count == 2 {
            guard (1...12).contains(hour), ["AM", "PM"].contains(pieces[1]) else { throw Problem.date }
            hour = hour % 12 + (pieces[1] == "PM" ? 12 : 0)
        }
        let fields = DateComponents(
            year: year, month: month, day: date, hour: hour,
            minute: Int(interval) / 60 % 60, second: Int(interval) % 60)
        func matches(_ instant: Date) -> Bool {
            let parts = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
            return parts.year == year && parts.month == month && parts.day == date && parts.hour == hour
                && parts.minute == fields.minute && parts.second == fields.second
        }
        guard let value = cal.date(from: fields), matches(value) else { throw Problem.date }
        // Test the other possible UTC offset on clock-change days, including half-hour shifts.
        let prior = cal.timeZone.secondsFromGMT(for: value.addingTimeInterval(-86400))
        let later = cal.timeZone.secondsFromGMT(for: value.addingTimeInterval(86400))
        if prior > later {
            let change = Double(prior - later)
            if matches(value.addingTimeInterval(change)) || matches(value.addingTimeInterval(-change)) {
                throw Problem.date
            }
        }
        return value
    }

    /// Keep the identifier, never a fixed offset. Civil dates can span multiple DST regimes.
    public enum SourceZones {
        private static func fold(_ value: String) -> String {
            value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: "_", with: " ")
        }

        private static let catalog = Set(TimeZone.knownTimeZoneIdentifiers + ["UTC"])
            .sorted().map { (id: $0, key: fold($0)) }

        public static func matching(_ query: String) -> [String] {
            let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
            return catalog.compactMap { row in
                words.allSatisfy { row.key.contains($0) } ? row.id : nil
            }
        }
    }

    public struct Options: Sendable, Equatable {
        public var order: Order = .year
        public var zone = TimeZone.current
        public var matchProjects = false
        public var fallback = ""
        public var billable = false
        public var labels = false
        public var untitled = "Imported work"
        public init() {}
    }

    fileprivate func candidates(
        _ options: Options, projects: [Project], until: Date
    ) throws -> [Row] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = options.zone
        let names = Set(projects.map(\.id))
        guard options.fallback.isEmpty || names.contains(options.fallback) else { throw WorkError.stale }
        let full = ISO8601DateFormatter()
        full.formatOptions.insert(.withFractionalSeconds)
        let simple = ISO8601DateFormatter()
        func absolute(_ raw: String) throws -> Date {
            guard
                raw.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,3})?Z/)
                    != nil,
                let parsed = full.date(from: raw) ?? simple.date(from: raw),
                simple.string(from: parsed) == String(raw.prefix(19)) + "Z"
            else { throw Problem.date }
            return parsed
        }
        func candidate(_ fields: [String], number: Int) throws -> Row {
            func read(_ column: String) -> String {
                guard let index = header[column] else { return "" }
                return fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let original = read("project")
            do {
                let start: Date
                let end: Date
                if utc {
                    start = try absolute(read("start_utc"))
                    end = try absolute(read("end_utc"))
                } else {
                    let day = read("start date")
                    start = try Self.timestamp(day, read("start time"), order: options.order, cal: cal)
                    if !read("end time").isEmpty {
                        let last = read("end date")
                        end = try Self.timestamp(
                            last.isEmpty ? day : last, read("end time"), order: options.order, cal: cal)
                    } else {
                        let value = read("duration")
                        let duration = try Self.duration(value.isEmpty ? read("duration (h)") : value)
                        end = start.addingTimeInterval(duration)
                    }
                }
                guard end > start else { throw Problem.duration }
                guard end <= until else { throw Problem.future }
                let title =
                    [read("description"), read("task"), read("title")].first { !$0.isEmpty } ?? options.untitled
                let clean = title.components(separatedBy: .newlines).joined(separator: " ")
                guard original.count <= 200, original.rangeOfCharacter(from: .controlCharacters) == nil,
                    clean.isWorkLabel, clean.rangeOfCharacter(from: .controlCharacters) == nil
                else {
                    throw Problem.invalid
                }
                let project = options.matchProjects && names.contains(original) ? original : options.fallback
                let flag = read("billable").lowercased()
                let charge = options.billable && ["yes", "true", "1", "sim"].contains(flag)
                var entry = WorkEntry(
                    title: clean, project: project, start: start, end: end, billable: charge,
                    tags: options.labels ? read("tags") : nil, team: options.labels ? read("team") : nil)
                guard entry.valid(at: until) else { throw Problem.invalid }
                entry.cleanLabels()
                return Row(id: number, entry: entry, problem: nil, sourceProject: original)
            } catch let problem as Problem {
                return Row(id: number, entry: nil, problem: problem, sourceProject: original)
            }
        }
        return try records.enumerated().map { index, fields in
            try Task.checkCancellation()
            return try candidate(fields, number: index + 2)
        }
    }
}

extension Store {
    public func reviewCSV(_ file: WorkCSV, options: WorkCSV.Options, before: Date = .now)
        async throws -> WorkCSV.Review
    {
        guard mode == .professional else { throw ModeError.wrongHistory }
        let until = min(before, Date())
        let projects: [Project] = try await db.read { db in try Self.value(db, "projects", []) }
        let records = try file.candidates(options, projects: projects, until: until)
        let candidates: [(Int, WorkEntry)] = records.compactMap { item in
            guard let entry = item.entry else { return nil }
            return (item.id, entry)
        }
        let rows = candidates.sorted { left, right in
            if left.1.start != right.1.start { return left.1.start < right.1.start }
            return left.0 < right.0
        }
        try Task.checkCancellation()
        let conflicts: [Int: WorkCSV.Problem] = try await db.read { db in
            guard let start = rows.first?.1.start, let end = rows.map({ $0.1.end }).max() else { return [:] }
            let range = DateInterval(start: start, end: end)
            let cursor = try Self.workRows(in: range, excluding: nil).fetchCursor(db)
            var busy = try cursor.next()
            var last = Date.distantPast
            var found = [Int: WorkCSV.Problem]()
            for (id, row) in rows {
                try Task.checkCancellation()
                while let other = busy, other.end <= row.start {
                    try Task.checkCancellation()
                    busy = try cursor.next()
                }
                if let other = busy, other.start < row.end {
                    found[id] = .occupied
                } else if row.start < last {
                    found[id] = .overlap
                } else {
                    last = row.end
                }
            }
            return found
        }
        let reviewed = records.map { item in
            guard let problem = conflicts[item.id] else { return item }
            return WorkCSV.Row(id: item.id, entry: item.entry, problem: problem, sourceProject: item.sourceProject)
        }
        return WorkCSV.Review(store: ObjectIdentifier(self), rows: reviewed, projects: projects, until: until)
    }

    @discardableResult
    public func importCSV(_ selection: Set<Int>, from review: WorkCSV.Review, before: Date = .now)
        async throws -> WorkCSV.Receipt
    {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard review.store == ObjectIdentifier(self) else { throw WorkError.stale }
        let rows = review.eligible.filter { selection.contains($0.id) }.compactMap(\.entry).sorted {
            $0.start < $1.start
        }
        guard !selection.isEmpty, rows.count == selection.count,
            let first = rows.first, let last = rows.last
        else { throw WorkError.invalid }
        let until = min(review.until, before, Date())
        try Task.checkCancellation()
        let origin = ObjectIdentifier(self)
        return try await db.write { db in
            let projects: [Project] = try Self.value(db, "projects", [])
            guard projects == review.projects else { throw WorkError.stale }
            let range = DateInterval(start: first.start, end: last.end)
            let cursor = try Self.workRows(in: range, excluding: nil).fetchCursor(db)
            var busy = try cursor.next()
            var previous = Date.distantPast
            for row in rows {
                try Task.checkCancellation()
                guard row.valid(at: until), row.start >= previous else { throw WorkError.invalid }
                while let other = busy, other.end <= row.start {
                    try Task.checkCancellation()
                    busy = try cursor.next()
                }
                if let other = busy, other.start < row.end { throw WorkError.overlap }
                previous = row.end
            }
            var written = [WorkEntry]()
            for row in rows {
                try Task.checkCancellation()
                try row.insert(db)
                guard let saved = try WorkEntry.fetchOne(db, key: row.id) else { throw WorkError.stale }
                written.append(saved)
            }
            try Task.checkCancellation()
            return WorkCSV.Receipt(store: origin, rows: written)
        }
    }

    public func undoCSV(_ receipt: WorkCSV.Receipt) async throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard receipt.store == ObjectIdentifier(self), !receipt.rows.isEmpty else { throw WorkError.stale }
        try Task.checkCancellation()
        try await db.write { db in
            let book: BusinessBook = try Self.value(db, "business", BusinessBook())
            let billed = book.billed
            guard !receipt.rows.contains(where: { billed.contains($0.id) }) else { throw BillingError.locked }
            for row in receipt.rows {
                try Task.checkCancellation()
                guard try WorkEntry.fetchOne(db, key: row.id) == row,
                    try WorkEntry.deleteOne(db, key: row.id)
                else { throw WorkError.stale }
            }
            try Task.checkCancellation()
        }
    }
}

extension WorkCSV {
    public static func read(_ url: URL) async throws -> Self {
        try Task.checkCancellation()
        guard url.isFileURL,
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true
        else { throw Issue.invalid }
        guard (values.fileSize ?? 0) <= maximumBytes else { throw Issue.limit }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var bytes = Data()
        while let chunk = try file.read(upToCount: 64 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard bytes.count + chunk.count <= maximumBytes else { throw Issue.limit }
            bytes.append(chunk)
        }
        try Task.checkCancellation()
        return try Self(bytes)
    }
}
