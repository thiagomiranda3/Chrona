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
