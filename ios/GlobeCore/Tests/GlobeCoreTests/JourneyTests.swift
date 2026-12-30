import Foundation
@testable import GlobeCore
import XCTest

final class JourneyTests: XCTestCase {
    /// The Android file has English where iOS has keys; the shape is the same.
    private func journeys() throws -> [Journey] {
        struct File: Decodable { let journeys: [Journey] }
        return try JSONDecoder().decode(File.self, from: asset("journeys_v1.json")).journeys
    }

    private func event(_ id: String, _ kind: EarthEvent.Kind, _ place: LatLon, _ time: Int64) -> EarthEvent {
        EarthEvent(id: id, place: place, title: id, kind: kind, observedAtMs: time, updatedAtMs: nil, source: "", link: nil,
                   magnitude: nil, depthKm: nil, markerSize: 16)
    }

    func testEveryStepCanBeDone() throws {
        let all = try journeys()
        XCTAssertEqual(all.map(\.id), ["follow_sunrise", "ring_of_fire", "understand_seasons"])
        for journey in all {
            var step: Journey.Step? = journey.steps[0], count = 0
            while let s = step {
                count += 1
                XCTAssertEqual(journey.number(of: s), count)
                switch s.kind {
                case .choice:
                    XCTAssertTrue(s.options!.indices.contains(s.correct!), s.id)
                    XCTAssertNotNil(s.right)
                    XCTAssertNotNil(s.wrong)
                case .advance: XCTAssertGreaterThan(s.hours!, 0)
                case .ack, .reveal: XCTAssertNotNil(s.action)
                }
                step = journey.next(after: s.id)
            }
            XCTAssertEqual(count, journey.steps.count)
        }
        XCTAssertEqual(all[0].step("gone").id, "intro")
    }

    func testStepsHappenInTheCurrentYear() throws {
        let june = try journeys()[2].step("june_north")
        let now = ISO8601DateFormatter().date(from: "2026-12-30T10:00:00Z")!
        XCTAssertEqual(june.date(now: now), ISO8601DateFormatter().date(from: "2026-06-21T12:00:00Z"))
        XCTAssertNil(try journeys()[0].step("intro").date(now: now))
        XCTAssertTrue(june.showsGuides)
    }

    func testARecentEventNearbyReplacesTheHistoricalOne() throws {
        let japan = try journeys()[1].step("japan"), now: Int64 = 1_798_600_000_000
        let events = [event("far", .earthquake, LatLon(0, 0), now - hour), event("volcano", .volcano, LatLon(38, 142), now - hour),
                      event("near", .earthquake, LatLon(40, 145), now - 2 * hour)]
        XCTAssertEqual(japan.recentEvent(events, nowMs: now)?.id, "near")
        XCTAssertNil(japan.recentEvent(events, nowMs: now + 31 * 24 * hour))
    }

    func testChallengesCanBeAnswered() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<50 {
            XCTAssertEqual(Challenge.next(after: .daytime, events: [], using: &random), .night)
            let storm = [event("s", .storm, LatLon(10, 10), 0)]
            XCTAssertTrue([.night, .find(.storm)].contains(Challenge.next(after: .daytime, events: storm, using: &random)))
        }
        let sun = SIMD3<Float>(EclipseGeometry.zenith(LatLon(0, 0)))
        func solved(_ c: Challenge, _ lat: Double, _ lon: Double) -> Bool {
            c.isSolved(by: LatLon(lat, lon), sun: sun, events: [event("s", .storm, LatLon(10, 10), 0)], cameraDistance: 3)
        }
        XCTAssertTrue(solved(.daytime, 20, 20))
        XCTAssertFalse(solved(.night, 20, 20))
        XCTAssertTrue(solved(.night, 0, 180))
        XCTAssertTrue(solved(.find(.storm), 11, 11))
        XCTAssertFalse(solved(.find(.storm), 20, 20))
        XCTAssertFalse(solved(.find(.volcano), 10, 10))
    }
}
