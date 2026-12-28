import Foundation
import Testing

@testable import ChronaCore

@Test func powerMeasurementsNormalizeByActualTimeAndSeparateScheduledChecks() throws {
    func point(
        _ time: Double, _ cpu: Double, _ checks: Int, _ scheduled: Int,
        pluggedIn: Bool = true, pressure: Bool = false
    ) -> ResourceSample.Snapshot {
        ResourceSample.Snapshot(
            uptime: time, cpuSeconds: cpu, memory: 23_000_000,
            checks: checks, scheduled: scheduled, economy: !pluggedIn || pressure, lowPower: false,
            thermalPressure: pressure, pluggedIn: pluggedIn, charge: 0.5)
    }
    let start = point(40, 7, 100, 80)
    let end = point(130, 7.9, 129, 98)
    let sample = try #require(ResourceSample(start: start, end: end, queryMS: 1.4))
    #expect(abs(sample.cpuPercent - 1) < 0.0001 && sample.elapsed == 90)
    #expect(sample.checks == 29 && sample.scheduled == 18 && sample.other == 11)
    #expect(sample.scheduledPerMinute == 12 && !sample.conditionsChanged)
    #expect(
        ResourceSample(start: start, end: point(120, 8, 120, 90, pluggedIn: false), queryMS: 0)?.conditionsChanged
            == true)
    #expect(
        ResourceSample(start: start, end: point(120, 8, 120, 90, pressure: true), queryMS: 0)?.conditionsChanged
            == true)
    #expect(ResourceSample(start: start, end: start, queryMS: 0) == nil)
    #expect(ResourceSample(start: start, end: point(120, 6, 103, 82), queryMS: 0) == nil)
    #expect(ResourceSample(start: start, end: point(120, 9, 102, 90), queryMS: 0) == nil)
}

@Test func processPowerUsesElapsedTimeAndRejectsResetOrUnsupportedCounters() throws {
    func point(_ uptime: Double, _ energy: UInt64?, _ wakes: UInt64?) -> ResourceSample.Snapshot {
        .init(
            uptime: uptime, cpuSeconds: 0, memory: 0, checks: 0, scheduled: 0,
            economy: false, lowPower: false, thermalPressure: false, pluggedIn: nil, charge: nil,
            energyNanojoules: energy, interrupts: wakes)
    }
    let start = point(75, 1_000_000, 10)
    let valid = try #require(ResourceSample(start: start, end: point(155, 201_000_000, 17), queryMS: 1))
    #expect(valid.processMilliwatts == 2.5)
    #expect(valid.interruptWakeups == 7)
    let flat = try #require(ResourceSample(start: start, end: point(90, 1_000_000, 10), queryMS: 1))
    #expect(flat.processMilliwatts == nil && flat.interruptWakeups == 0)
    for end in [point(100, nil, nil), point(100, 1, 1)] {
        let sample = try #require(ResourceSample(start: start, end: end, queryMS: 1))
        #expect(sample.processMilliwatts == nil && sample.interruptWakeups == nil)
        #expect(sample.elapsed == 25)
    }
}
