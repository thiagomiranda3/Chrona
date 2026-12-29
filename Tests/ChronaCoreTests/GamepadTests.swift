import ChronaCore
import Foundation
import Testing

private let start = Date(timeIntervalSince1970: 1_735_689_600)
private func stamp(_ offset: Double) -> Date { start.addingTimeInterval(offset) }

@Test func gamepadRequiresOptInAndAnEligiblePersonalGame() {
    let game = AppInfo("demo.game", "Game", category: "Games")
    #expect(GamepadActivity.eligible(game, mode: .personal, enabled: true) == game.id)
    #expect(GamepadActivity.eligible(game, mode: .personal, enabled: false) == nil)
    #expect(GamepadActivity.eligible(game, mode: .professional, enabled: true) == nil)
    var hidden = game
    hidden.ignored = true
    for app in [
        nil, hidden, AppInfo(Confidential.id, "Private", category: "Games"),
        AppInfo("demo.editor", "Editor", category: "Design"),
    ] {
        #expect(GamepadActivity.eligible(app, mode: .personal, enabled: true) == nil)
    }
}

@Test func gamepadDiscardsStaleSignalsAfterAppSwitchPauseAndClockChange() {
    var activity = GamepadActivity()
    var probes = 0
    func event() -> Double? {
        probes += 1
        return 1
    }
    #expect(activity.sample(nil, at: start, idle: 200, changeAge: event()) == 200)
    #expect(activity.sample("a", at: stamp(10), idle: 210, changeAge: event()) == 210)
    #expect(probes == 0)
    for invalid in [Double.nan, .infinity, -1, 21, 20] {
        #expect(activity.sample("a", at: stamp(30), idle: 230, changeAge: invalid) == 230)
    }
    #expect(activity.sample("a", at: stamp(40), idle: 240, changeAge: event()) == 1)
    #expect(activity.sample("a", at: stamp(55), idle: 255, changeAge: nil) == 16)
    #expect(activity.sample("a", at: stamp(60), idle: 5, changeAge: nil) == 5)
    #expect(activity.sample("b", at: stamp(70), idle: 15, changeAge: event()) == 15)
    #expect(activity.sample("b", at: stamp(80), idle: 25, changeAge: 11) == 25)
    #expect(activity.sample("b", at: stamp(90), idle: 35, changeAge: 3) == 3)
    #expect(activity.sample("b", at: stamp(85), idle: 30, changeAge: event()) == 30)
    #expect(activity.sample(nil, at: stamp(100), idle: 45, changeAge: event()) == 45)
    #expect(activity.sample("b", at: stamp(120), idle: 65, changeAge: event()) == 65)
    #expect(probes == 1)
}

@Test func gamepadKeepsCheckpointsThroughKeyboardIdleAndCutsBackWhenPlayStops() {
    var tracker = Tracker()
    var activity = GamepadActivity()
    func sample(_ time: Double, _ age: Double?) -> Session? {
        let idle = activity.sample("game", at: stamp(time), idle: time, changeAge: age)
        return tracker.update(at: stamp(time), app: "game", idle: idle, threshold: 180)
    }
    for t in stride(from: 0.0, through: 600, by: 60) {
        #expect(sample(t, 5) == nil)
    }
    #expect(tracker.checkpoint?.seconds == 595)
    var switched = tracker
    let visit = switched.update(at: stamp(615), app: "other", idle: 615, threshold: 180)
    #expect(visit?.seconds == 615)
    #expect(switched.current == nil)
    #expect(sample(660, nil) == nil)
    #expect(sample(720, nil) == nil)
    #expect(sample(775, nil)?.seconds == 595)
    #expect(tracker.isIdle)
    #expect(sample(790, 3) == nil)
    #expect(tracker.current?.start == stamp(787))
    #expect(tracker.current?.app == "game")
}
