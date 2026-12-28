import Foundation
import Testing

@testable import ChronaCore

@Test func eventTimersRejectConflictsChangesAndMissedStarts() {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    func timer(_ start: Double, _ end: Double) -> EventTimer {
        let event = WorkEntry(
            title: "Call", project: "A", start: base.addingTimeInterval(start), end: base.addingTimeInterval(end))
        return EventTimer(event: event, calendar: "Work", item: "one")
    }
    let next = timer(600, 900)
    #expect(next.canQueue(among: [], at: base))
    #expect(!next.canQueue(among: [timer(500, 601)], at: base))
    #expect(next.canQueue(among: [timer(500, 600), timer(900, 960)], at: base))
    #expect(!next.canQueue(among: [], at: next.event.start))
    #expect(!timer(10, 90000).canQueue(among: [], at: base))
    let projects = [Project("A", client: "", rate: 0)]
    #expect(!next.canStart(at: base, projects: projects))
    #expect(!next.canStart(at: next.event.start, projects: []))
    #expect(next.canStart(at: next.event.start, projects: projects))
    #expect(!next.canStart(at: next.event.start.addingTimeInterval(30), projects: projects))
    #expect(next.matches(item: "one", title: "Call", start: next.event.start, end: next.event.end))
    #expect(!next.matches(item: "other", title: "Call", start: next.event.start, end: next.event.end))
    #expect(!next.matches(item: "one", title: "Cancelled", start: next.event.start, end: next.event.end))
    #expect(
        !next.matches(
            item: "one", title: "Call", start: next.event.start, end: next.event.end.addingTimeInterval(60)))
}

@Test func calendarSelectionRechecksEverythingBeforeQueuingInTimeOrder() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let projects = [Project("Design", client: "", rate: 0)]
    func timer(_ offset: Int) -> EventTimer {
        let start = now.addingTimeInterval(Double(offset))
        let row = WorkEntry(title: "Call", project: "", start: start, end: start.addingTimeInterval(600))
        return EventTimer(event: row, calendar: "one", item: "series")
    }
    let first = timer(1)
    let next = timer(601).assigned(to: "Design")
    let last = timer(1201)
    let valid = try EventTimer.adding([last, first], to: [next], projects: projects, at: now)
    #expect(valid == [first, next, last] && valid[1].event.project == "Design")
    #expect(throws: EventTimer.QueueError.changed) {
        try EventTimer.adding([first, last], to: [], projects: projects, at: first.event.start)
    }
    #expect(throws: EventTimer.QueueError.conflict) {
        try EventTimer.adding([first, timer(600)], to: [], projects: projects, at: now)
    }
    #expect(throws: EventTimer.QueueError.conflict) {
        try EventTimer.adding([last, first], to: [timer(1202)], projects: projects, at: now)
    }
    #expect(throws: EventTimer.QueueError.project) {
        try EventTimer.adding([first, next], to: [], projects: [], at: now)
    }
    var stale = first.event
    stale.start = now.addingTimeInterval(1800)
    stale.end = now.addingTimeInterval(2400)
    let moved = EventTimer(event: stale, calendar: first.calendar, item: first.item)
    #expect(throws: EventTimer.QueueError.conflict) {
        try EventTimer.adding([moved], to: [first], projects: projects, at: now)
    }
    stale.billable = true
    #expect(throws: EventTimer.QueueError.changed) {
        try EventTimer.adding(
            [EventTimer(event: stale, calendar: first.calendar, item: first.item)], to: [], projects: projects,
            at: now)
    }
    let full = (1...20).map { timer($0 * 600) }
    #expect(try EventTimer.adding(full, to: [], projects: [], at: now).count == 20)
    #expect(throws: EventTimer.QueueError.full) {
        try EventTimer.adding([timer(15000)], to: full, projects: [], at: now)
    }
}
