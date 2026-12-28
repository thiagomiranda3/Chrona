import Foundation
import Testing

@testable import ChronaCore

private let headers = "Description,Email,Project,Start date,Start time,Duration,Billable,Tags\n"
private let firstRow =
    "\"Draft, \"\"version 2\"\"\",one@example.org,Studio,2025-03-08,11:30 PM,01:15:02,Yes,\"One, Two\"\n"
private let secondRow = "Review,one@example.org,Other,2025-03-09,01:00:00,00:30:00,No,Three\n"

private func csv(_ text: String) throws -> WorkCSV { try WorkCSV(Data(text.utf8)) }

private func options() -> WorkCSV.Options {
    var settings = WorkCSV.Options()
    settings.zone = TimeZone(identifier: "America/New_York")!
    return settings
}

@Test func workCSVUnderstandsQuotedFieldsMidnightAndProjectConsent() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    try store.set("projects", [Project("Studio", client: "C", rate: 45)])
    let raw = "\u{feff}" + (headers + firstRow + secondRow).replacingOccurrences(of: "\n", with: "\r\n")
    let file = try csv(raw)
    let initial = try await store.reviewCSV(file, options: options())
    #expect(initial.eligible.count == 2)
    let first = try #require(initial.eligible.first?.entry)
    #expect(first.title == "Draft, \"version 2\"")
    #expect(first.seconds == 4502)
    #expect(first.project.isEmpty && first.labels.isEmpty && first.billable == false && !first.timed)
    let parsed = ISO8601DateFormatter()
    #expect(first.start == parsed.date(from: "2025-03-09T04:30:00Z"))
    var chosen = options()
    chosen.matchProjects = true
    chosen.billable = true
    chosen.labels = true
    let ready = try await store.reviewCSV(file, options: chosen)
    let entry = try #require(ready.eligible.first?.entry)
    #expect(entry.project == "Studio" && entry.billable == true && entry.labels == ["One", "Two"])
    #expect(ready.eligible.last?.entry?.project == "")
    #expect(try store.workEntries().isEmpty)
    try await store.importCSV([2], from: ready)
    #expect(try store.workEntries() == [entry])
    let repeated = try await store.reviewCSV(file, options: chosen)
    #expect(repeated.rows.first?.problem == .occupied)
    #expect(repeated.eligible.map(\.id) == [3])
    await #expect(throws: WorkError.invalid) { try await store.importCSV([2, 3], from: repeated) }
    #expect(try store.workEntries() == [entry])
}

@Test func workCSVHandlesCivilDatesAndRejectsClockChangesInsteadOfGuessing() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let input = try csv(
        """
        Task;Start Date;Start Time;End Date;End Time
        "Before
        lunch";08/03/2025;11:00 AM;08/03/2025;12:00 PM
        Missing;09/03/2025;02:30;09/03/2025;03:45
        Repeated;02/11/2025;01:30;02/11/2025;02:30
        Range;02/11/2025;00:30;02/11/2025;02:30
        Bad;31/02/2025;07:00;31/02/2025;08:00
        Backwards;08/03/2025;22:00;08/03/2025;21:00
        """)
    var settings = options()
    settings.order = .day
    let result = try await store.reviewCSV(input, options: settings)
    #expect(result.rows.map(\.problem) == [nil, .date, .date, nil, .date, .duration])
    #expect(result.eligible.map(\.entry?.seconds) == [3600, 10800])
    #expect(result.eligible.first?.entry?.title == "Before lunch")
}

@Test func workCSVRejectsMixedPeopleAndBrokenRecords() throws {
    let other = secondRow.replacingOccurrences(of: "one@", with: "two@")
    #expect(throws: WorkCSV.Issue.people) { try csv(headers + firstRow + other) }
    #expect(throws: WorkCSV.Issue.columns) { try csv("Start Date,START DATE\n1,2") }
    #expect(throws: WorkCSV.Issue.columns) { try csv("Duration,Project\n1:00,A") }
    for row in ["\"unfinished", "a,\"escaped\"extra", "too,few", "a,\u{0}", "ab\"cd"] {
        #expect(throws: WorkCSV.Issue.invalid) { try csv(headers + row) }
    }
    #expect(throws: WorkCSV.Issue.limit) { try csv(headers + String(repeating: firstRow, count: 2001)) }
    #expect(throws: WorkCSV.Issue.limit) { try WorkCSV(Data(repeating: 65, count: WorkCSV.maximumBytes + 1)) }
}

@Test func workCSVRechecksTimerProjectsAndHiddenWorkBeforeCommitting() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: folder.appending(path: "home.sqlite"))
    let file = try csv(headers + firstRow + secondRow + secondRow)
    await #expect(throws: ModeError.wrongHistory) { try await personal.reviewCSV(file, options: options()) }
    let review = try await store.reviewCSV(file, options: options())
    #expect(review.rows.map(\.problem) == [nil, nil, .overlap])
    let second = try #require(review.rows[1].entry)
    let timer = second.start.addingTimeInterval(2)
    await #expect(throws: WorkError.invalid) { try await store.importCSV([2, 3], from: review, before: timer) }
    await #expect(throws: ModeError.wrongHistory) { try await personal.importCSV([2], from: review) }
    let clipped = try await store.reviewCSV(file, options: options(), before: timer)
    #expect(clipped.rows[1].problem == .future)
    try store.set("projects", [Project("Hidden", client: "C", rate: 50)])
    await #expect(throws: WorkError.stale) { try await store.importCSV([2, 3], from: review) }
    #expect(try store.workEntries().isEmpty)
    let current = try await store.reviewCSV(file, options: options())
    let conflict = WorkEntry(title: "Hidden", project: "Hidden", start: second.start, end: second.end)
    try store.saveWork(conflict)
    await #expect(throws: WorkError.overlap) { try await store.importCSV([2, 3], from: current) }
    #expect(try store.workEntries() == [conflict])
    let attempt = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        try await store.importCSV([2], from: current)
    }
    await #expect(throws: CancellationError.self) { try await attempt.value }
    #expect(try store.workEntries() == [conflict])
}

@Test func workCSVReadsChronaUTCTimesWithFractionalSeconds() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let start = Date(timeIntervalSince1970: 1_700_000_000.125)
    let row = WorkEntry(title: "Review", project: "", start: start, end: start.addingTimeInterval(28.75))
    let sheet = Timesheet(entries: [row], projects: [], book: BusinessBook(), range: nil)
    let file = try csv(sheet.csv(includeTitles: true))
    #expect(file.utc)
    let review = try await store.reviewCSV(file, options: options())
    let result = try #require(review.eligible.first?.entry)
    #expect(result.start == start && result.end == row.end && result.title == row.title)
}

@Test func workCSVLoadsOnlyLocalFilesAndDetectsHalfHourClockChanges() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let url = folder.appending(path: "example.csv")
    let text = """
        Description,Start Date,Start Time,Duration (h)
        Repeated,04/06/2025,01:45:00,00:20:00
        Fine,04/06/2025,02:45:00,01:15:00
        """
    try Data(text.utf8).write(to: url)
    let file = try await WorkCSV.read(url)
    var settings = options()
    settings.order = .month
    settings.zone = try #require(TimeZone(identifier: "Australia/Lord_Howe"))
    let review = try await store.reviewCSV(file, options: settings)
    #expect(review.rows.map(\.problem) == [.date, nil])
    #expect(review.eligible.first?.entry?.seconds == 4500)
    await #expect(throws: WorkCSV.Issue.invalid) { try await WorkCSV.read(folder) }
    let remote = try #require(URL(string: "https://example.org/sample.csv"))
    await #expect(throws: WorkCSV.Issue.invalid) { try await WorkCSV.read(remote) }
}

@Test func workCSVUndoRequiresTheSameStoreAndAllRowsUnchangedAndUnbilled() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let other = try Store(url: folder.appending(path: "other.sqlite"), mode: .professional)
    let personal = try Store(url: folder.appending(path: "home.sqlite"))
    let projects = [Project("Studio", client: "C", rate: 80)]
    try store.set("projects", projects)
    let file = try csv(headers + firstRow + secondRow)
    var choice = options()
    choice.billable = true
    choice.matchProjects = true
    let review = try await store.reviewCSV(file, options: choice)
    let receipt = try await store.importCSV([2, 3], from: review)
    #expect(receipt.count == 2)
    #expect(receipt.seconds == 6302)
    #expect(receipt.interval?.start == review.rows.first?.entry?.start)
    #expect(receipt.interval?.end == review.rows.last?.entry?.end)
    await #expect(throws: WorkError.stale) { try await other.importCSV([2], from: review) }
    await #expect(throws: WorkError.stale) { try await other.undoCSV(receipt) }
    await #expect(throws: ModeError.wrongHistory) { try await personal.undoCSV(receipt) }
    let entered = try store.workEntries()
    let first = try #require(entered.first)
    let last = try #require(entered.last)
    let independent = WorkEntry(
        title: "Other task", project: "", start: last.end, end: last.end.addingTimeInterval(90))
    try store.saveWork(independent)
    var changed = last
    changed.title = "Changed"
    try store.saveWork(changed, replacing: last)
    await #expect(throws: WorkError.stale) { try await store.undoCSV(receipt) }
    #expect(try store.workEntries() == [first, changed, independent])
    try store.saveWork(last, replacing: changed)
    var book = BusinessBook()
    let invoice = try Invoice(entries: [first], projects: projects, currency: "USD")
    try book.issue(invoice)
    try store.saveBusiness(book, replacing: BusinessBook())
    await #expect(throws: BillingError.locked) { try await store.undoCSV(receipt) }
    #expect(try store.workEntries() == entered + [independent])
    try store.saveBusiness(BusinessBook(), replacing: book)
    try await store.undoCSV(receipt)
    #expect(try store.workEntries() == [independent])
    await #expect(throws: WorkError.stale) { try await store.undoCSV(receipt) }
}

@Test func workCSVSearchesSourceCitiesWithoutLosingSeasonalOffsets() throws {
    let brazil = WorkCSV.SourceZones.matching("  SÃO paulo ")
    #expect(brazil == ["America/Sao_Paulo"])
    #expect(WorkCSV.SourceZones.matching("york AMÉRICA").contains("America/New_York"))
    #expect(WorkCSV.SourceZones.matching("new_york").contains("America/New_York"))
    #expect(WorkCSV.SourceZones.matching("UTC").contains("UTC"))
    #expect(WorkCSV.SourceZones.matching("does not exist").isEmpty)
    let all = WorkCSV.SourceZones.matching(" ")
    #expect(all == Array(Set(all)).sorted())
    #expect(all.allSatisfy { TimeZone(identifier: $0) != nil })
    let id = try #require(WorkCSV.SourceZones.matching("York").first { $0 == "America/New_York" })
    let zone = try #require(TimeZone(identifier: id))
    #expect(zone.secondsFromGMT(for: Date(timeIntervalSince1970: 1_735_689_600)) == -18000)
    #expect(zone.secondsFromGMT(for: Date(timeIntervalSince1970: 1_751_328_000)) == -14400)
}
