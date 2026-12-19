import CoreGraphics
@testable import DesignSystem
import Foundation
import Testing

/// Spec mobile/app-experience, "Startanimation"; timing from Contract/design/README.md.
@Suite struct LaunchAnimationTests {
    let screen = CGRect(x: 0, y: 0, width: 402, height: 874)
    let targets = [
        LaunchFrame.Target(circle: CGRect(x: 40, y: 600, width: 140, height: 140), fraction: 0.64),
        LaunchFrame.Target(circle: CGRect(x: 222, y: 600, width: 140, height: 140), fraction: 1.2),
    ]

    @Test func styleFollowsTheSituation() {
        #expect(LaunchStyle.decide(reduceMotion: false, opensDestination: false, locked: false) == .full)
        #expect(LaunchStyle.decide(reduceMotion: true, opensDestination: false, locked: false) == .fade)
        #expect(LaunchStyle.decide(reduceMotion: false, opensDestination: true, locked: false) == .none)
        #expect(LaunchStyle.decide(reduceMotion: true, opensDestination: true, locked: false) == .none)
        #expect(LaunchStyle.decide(reduceMotion: false, opensDestination: false, locked: true) == .none)
    }

    @Test func firstFrameIsTheLaunchScreen() {
        let frame = LaunchFrame(style: .full, time: 0, bounds: screen, targets: targets)
        #expect(frame.owl == 1)
        #expect(frame.cover == 1)
        #expect(frame.eyes.map(\.openness) == [0, 0])
        // Tile of 152 pt in the middle of the screen; eyes at 190/322, 274 with radius 60 on the 512 grid.
        let s = 152.0 / 512
        let left = frame.eyes[0].circle
        #expect(abs(left.midX - (201 - 76 + 190 * s)) < 0.001)
        #expect(abs(left.midY - (437 - 76 + 274 * s)) < 0.001)
        #expect(abs(left.width - 120 * s) < 0.001)
    }

    @Test func eyesOpenThenTurnIntoTheRingsOfToday() {
        let open = LaunchFrame(style: .full, time: 0.2, bounds: screen, targets: targets)
        #expect(open.eyes.map(\.openness) == [1, 1])
        #expect(open.eyes.map(\.ring) == [0, 0])
        #expect(open.owl == 1)

        let arrived = LaunchFrame(style: .full, time: 0.9, bounds: screen, targets: targets)
        #expect(arrived.owl == 0)
        #expect(arrived.cover == 1)
        #expect(arrived.eyes.map(\.circle) == targets.map(\.circle))
        #expect(arrived.eyes.map(\.progress) == [0.64, 1.2])
        #expect(arrived.eyes.map(\.track) == [1, 1])
        #expect(!arrived.finished)

        let done = LaunchFrame(style: .full, time: 1.0, bounds: screen, targets: targets)
        #expect(done.cover == 0)
        #expect(done.finished)
    }

    @Test func takesAboutOneSecond() {
        #expect(!LaunchFrame(style: .full, time: 0.99, bounds: screen, targets: targets).finished)
        #expect(LaunchFrame(style: .full, time: 1.0, bounds: screen, targets: targets).finished)
    }

    @Test func withoutRingsOnScreenTheOwlOnlyOpensItsEyes() {
        // Signed out, nothing loaded yet, or the rings of "Today" below the fold.
        let below = targets.map { LaunchFrame.Target(circle: $0.circle.offsetBy(dx: 0, dy: 400), fraction: $0.fraction) }
        for targets in [[], below, Array(targets.prefix(1))] {
            let frame = LaunchFrame(style: .full, time: 0.3, bounds: screen, targets: targets)
            #expect(frame.eyes.map(\.openness) == [1, 1])
            #expect(frame.eyes.map(\.ring) == [0, 0])
            #expect(LaunchFrame(style: .full, time: LaunchFrame.eyesOnlyTotal, bounds: screen, targets: targets).finished)
            #expect(LaunchFrame(style: .full, time: LaunchFrame.eyesOnlyTotal, bounds: screen, targets: targets).cover == 0)
        }
    }

    @Test func reduceMotionCrossFadesWithoutMovement() {
        let start = LaunchFrame(style: .fade, time: 0, bounds: screen, targets: targets)
        let middle = LaunchFrame(style: .fade, time: 0.125, bounds: screen, targets: targets)
        let end = LaunchFrame(style: .fade, time: 0.25, bounds: screen, targets: targets)
        #expect(start.eyes.map(\.circle) == end.eyes.map(\.circle))
        #expect(middle.eyes.map(\.openness) == [0, 0])
        #expect(abs(middle.cover - 0.5) < 0.001)
        #expect(end.finished)
    }

    @Test func noneIsFinishedAtOnce() {
        let frame = LaunchFrame(style: .none, time: 0, bounds: screen, targets: targets)
        #expect(frame.finished)
        #expect(frame.cover == 0)
    }

    @Test func busyMainThreadPausesInsteadOfSkipping() {
        var clock = LaunchClock()
        let start = Date(timeIntervalSince1970: 0)
        _ = clock.advance(to: start, targets: [])
        _ = clock.advance(to: start.addingTimeInterval(2), targets: [])
        #expect(clock.elapsed == LaunchClock.maxStep)
    }

    @Test func ringsAreFixedWhenTheEyesStartToChange() {
        var clock = LaunchClock()
        var date = Date(timeIntervalSince1970: 0)
        var seen: [LaunchFrame.Target] = []
        while clock.elapsed < 0.4 {
            seen = clock.advance(to: date, targets: [])
            date += 1.0 / 60
        }
        #expect(seen.isEmpty)
        // "Today" laid out its rings too late: the owl does not suddenly fly to them.
        #expect(clock.advance(to: date, targets: targets).isEmpty)
    }
}
