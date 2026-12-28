import Foundation
import Testing

@testable import ChronaCore

@Test func calendarFileUsesLocalDaysUTCBlocksAndNewIdentifiers() throws {
    let date = try Date("2026-11-01T05:45:00Z", strategy: .iso8601)
    let zone = try #require(TimeZone(identifier: "America/New_York"))
    let block = PlannedBlock(start: date, minutes: 45)
    let other = PlannedBlock(start: date.addingTimeInterval(86400), minutes: 30)
    var plan = WorkPlan("Secret", project: "Hidden", due: date, minutes: 80)
    plan.notes = "Confidential"
    plan.blocks = [block, other]
    let data = try PlanCalendarFile.make(
        plan, deadline: true, blocks: [block.id], summary: "Task", timeZone: zone, now: date)
    let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n")
    #expect(lines.first == "BEGIN:VCALENDAR")
    #expect(lines.suffix(2) == ["END:VCALENDAR", ""])
    #expect(lines.filter { $0 == "BEGIN:VEVENT" }.count == 2)
    #expect(Set(lines.filter { $0.hasPrefix("UID:") }).count == 2)
    #expect(lines.contains("DTSTART;VALUE=DATE:20261101"))
    #expect(lines.contains("DTEND;VALUE=DATE:20261102"))
    #expect(lines.contains("DTSTART:20261101T054500Z"))
    #expect(lines.contains("DTEND:20261101T063000Z"))
    #expect(lines.contains("TRANSP:TRANSPARENT"))
    #expect(lines.contains("TRANSP:OPAQUE"))
    for privateValue in ["Secret", "Hidden", plan.id, "Confidential", block.id.uuidString, "20261102T054500Z"] {
        #expect(!lines.joined().contains(privateValue))
    }
}

@Test func calendarFileEscapesTextFoldsUTF8AndRetainsTheLocalDeadline() throws {
    let date = try Date("2026-12-31T16:15:00Z", strategy: .iso8601)
    let zone = try #require(TimeZone(secondsFromGMT: 9 * 3600))
    let name = String(repeating: "🌸é", count: 40)
    let plan = WorkPlan(name, project: "", due: date, minutes: 5)
    let label = name + ",;:\\\r\nBEGIN:VALARM\nATTENDEE:other"
    let data = try PlanCalendarFile.make(plan, deadline: true, blocks: [], summary: label, timeZone: zone)
    let text = try #require(String(data: data, encoding: .utf8))
    let lines = text.components(separatedBy: "\r\n")
    #expect(lines.allSatisfy { $0.utf8.count <= 75 })
    #expect(lines.contains("DTSTART;VALUE=DATE:20270101"))
    #expect(lines.contains("DTEND;VALUE=DATE:20270102"))
    #expect(!lines.contains("BEGIN:VALARM"))
    #expect(!lines.contains { $0.hasPrefix("ATTENDEE:") })
    let unfolded = text.replacingOccurrences(of: "\r\n ", with: "")
    #expect(unfolded.contains("SUMMARY:" + name + #"\,\;:\\\nBEGIN:VALARM\nATTENDEE:other"# + "\r\n"))
}

@Test func calendarFileRejectsInvalidOrUnreviewedChoices() throws {
    var plan = WorkPlan("Private", project: "", due: .now, minutes: 5)
    #expect(throws: WorkError.invalid) {
        try PlanCalendarFile.make(plan, deadline: false, blocks: [], summary: "Busy")
    }
    #expect(throws: WorkError.invalid) {
        try PlanCalendarFile.make(plan, deadline: true, blocks: [UUID()], summary: "Busy")
    }
    #expect(throws: WorkError.invalid) {
        try PlanCalendarFile.make(plan, deadline: true, blocks: [], summary: "\u{0}")
    }
    plan.blocks = (0...100).map { PlannedBlock(start: Date(timeIntervalSince1970: Double($0 * 600)), minutes: 5) }
    let ids = Set((plan.blocks ?? []).map(\.id))
    #expect(throws: WorkError.invalid) {
        try PlanCalendarFile.make(plan, deadline: false, blocks: ids, summary: "Task")
    }
}
