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
