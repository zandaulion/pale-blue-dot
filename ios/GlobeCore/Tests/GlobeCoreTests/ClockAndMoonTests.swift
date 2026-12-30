import Foundation
@testable import GlobeCore
import XCTest

private final class FakeTime: @unchecked Sendable {
    var wall: Int64 = 1_000_000
    var elapsed: Int64 = 500
}

final class ClockAndMoonTests: XCTestCase {
    func testClock() {
        let time = FakeTime()
        let clock = SceneClock(wallMs: { time.wall }, elapsedMs: { time.elapsed })
        clock.setPlaying(true)
        XCTAssertFalse(clock.isPlaying, "real time cannot be played")
        clock.offsetMs = 50
        XCTAssertEqual(clock.nowMs(), 1_000_050)

        clock.enter(7_000)
        time.wall += 900; time.elapsed += 900
        XCTAssertEqual(clock.nowMs(), 7_000, "held")
        clock.setPlaying(true)
        clock.setRate(60)
        time.elapsed += 10
        XCTAssertEqual(clock.nowMs(), 7_600)
        clock.setRate(2) // keeps the instant already reached
        time.elapsed += 10
        XCTAssertEqual(clock.nowMs(), 7_620)
        clock.setPlaying(false)
        time.elapsed += 1_000
        XCTAssertEqual(clock.nowMs(), 7_620)
        clock.exit()
        XCTAssertEqual(clock.nowMs(), time.wall)
        XCTAssertEqual(clock.rate, 1)
    }

    func testRealClockFollowsTheSystem() {
        XCTAssertLessThan(abs(SceneClock().nowMs() - Int64(Date().timeIntervalSince1970 * 1000)), 1000)
    }

    func testMoonPhase() {
        // Every total eclipse this century happens at full Moon (lunar) or new Moon (solar).
        let century = catalog.filter { $0.type == .total && $0.greatestMs > 946_684_800_000 }
        XCTAssertGreaterThan(century.count, 100)
        for e in century {
            let phase = MoonPhase(nowMs: e.greatestMs)
            XCTAssertEqual(phase.name, e.kind == .solar ? .new : .full, isoDay(e.greatestMs))
            XCTAssertTrue(e.kind == .solar ? phase.illuminationPercent <= 4 : phase.illuminationPercent >= 96)
        }
    }
}
