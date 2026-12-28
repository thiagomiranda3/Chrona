import Foundation
import Testing

@testable import ChronaCore

@Test func ratingActivityUsesOnlyRecordedRatedDaysAndTheCorrectDayPart() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "personal.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .gmt
    let anchor = Date(timeIntervalSince1970: 1_735_689_600)
    func stamp(_ back: Int, _ hour: Double = 0) -> Date {
        anchor.addingTimeInterval(Double(-back) * 86400 + hour * 3600)
    }
    var routine = Routine()
    for (offset, score) in [(0, 3), (1, 4), (2, 5), (3, 2), (4, 1), (5, 2), (6, 3), (7, 5)] {
        var value = Reflection()
        value.quality = score
        value.mood = offset == 1 ? 2 : 0
        routine.reflect(value, on: stamp(offset), period: 2, calendar: cal)
    }
    try store.saveRoutine(routine, replacing: Routine())
    try store.save(AppInfo("editor", "Editor", category: "Design"))
    try store.save(AppInfo("mail", "Mail", category: "Communication"))
    var hidden = AppInfo("excluded", "Excluded", category: "Ignored")
    hidden.ignored = true
    try store.save(hidden)
    try store.save(AppInfo(Confidential.id, "Private", category: "Private"))
    for (offset, from, to, app) in [
        (0, 12.0, 13.0, "editor"), (1, 11.0, 14.0, "editor"), (2, 17.5, 21.0, "mail"),
        (3, 8.0, 12.0, "mail"), (4, 13.0, 14.0, "excluded"), (5, 13.0, 14.0, Confidential.id),
        (6, 15.0, 16.0, "editor"), (7, 13.0, 17.0, "mail"),
    ] {
        try store.save(Session(app, stamp(offset, from), stamp(offset, to)))
    }
    func read(_ part: Int, previous: Bool = false) throws -> RatingActivity {
        try store.ratingActivity(
            through: anchor, period: part, window: .week, previous: previous,
            now: stamp(0, 19), calendar: cal)
    }
    let data = try read(2)
    let quality = data[.quality]
    #expect(quality.categories == ["Design", "Communication"])
    #expect(quality[.low].rated == 3 && quality[.low].recorded == 0)
    #expect(quality[.low].mean() == nil)
    #expect(quality[.middle].rated == 1 && quality[.middle].recorded == 1)
    #expect(quality[.middle].mean("Communication") == 0)
    #expect(quality[.high].mean() == 4500)
    #expect(quality[.high].mean("Design") == 3600)
    #expect(quality[.high].mean("Communication") == 900)
    #expect(data[.mood][.low].mean() == 7200)
    #expect(data[.energy].categories.isEmpty)
    #expect(try read(2, previous: true)[.quality][.high].mean() == 14400)
    #expect(try read(0)[.quality].categories.isEmpty)
    #expect(throws: HistoryError.invalid) { try read(4) }
}

@Test func ratingActivityClipsAcrossClockChangesAndRejectsProfessionalAndCancelledReads() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let store = try Store(url: dir.appending(path: "personal.sqlite"))
    let work = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    try store.save(AppInfo("a", "Editor", category: "Studio"))
    var plan = Routine()
    var score = Reflection()
    score.energy = 3
    for (month, day, hours) in [(3, 11, 23), (11, 4, 25)] {
        let anchor = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day)))
        let previous = try #require(cal.date(byAdding: .day, value: -1, to: anchor))
        let start = try #require(cal.date(byAdding: .day, value: -2, to: anchor))
        let original = plan
        for part in 0...3 {
            plan.reflect(score, on: previous, period: part, calendar: cal)
            plan.reflect(score, on: start, period: part, calendar: cal)
        }
        try store.saveRoutine(plan, replacing: original)
        try store.save(Session("a", start, anchor))
        for part in 0...3 {
            let result = try store.ratingActivity(
                through: anchor, period: part, window: .week, previous: false,
                now: anchor, calendar: cal)
            let expected = [24 + hours, hours, 12, 12][part]
            #expect(result[.energy][.middle].mean() == Double(expected) * 1800)
        }
    }
    #expect(throws: ModeError.wrongHistory) {
        try work.ratingActivity(through: Date(), period: 0, window: .week, previous: false)
    }
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try store.ratingActivity(through: Date(), period: 0, window: .week, previous: false)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}
