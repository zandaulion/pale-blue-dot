import Foundation
@testable import GlobeCore
import XCTest

final class LiveDataTests: XCTestCase {
    func testReadsEarthquakesAndSkipsBrokenOnes() throws {
        let feed = """
        {"features": [
          {"id": "a1", "properties": {"mag": 6.1, "title": "M 6.1 - 10 km S of Somewhere", "time": 1767000000000,
            "updated": 1767000100000, "url": "https://earthquake.usgs.gov/a1"},
            "geometry": {"type": "Point", "coordinates": [142.5, -38.2, 35.5]}},
          {"id": "small", "properties": {"mag": 4.4}, "geometry": {"type": "Point", "coordinates": [0, 0, 1]}},
          {"id": "nomag", "properties": {"mag": null, "time": 0, "url": "http://plain"},
            "geometry": {"type": "Point", "coordinates": [10, 20, null]}},
          {"id": "outside", "properties": {"mag": 5}, "geometry": {"type": "Point", "coordinates": [10, 95]}},
          {"id": " ", "properties": {"mag": 5}, "geometry": {"type": "Point", "coordinates": [10, 9]}},
          {"id": "nowhere", "properties": {"mag": 5}, "geometry": null}, 7]}
        """
        let events = try EventFeed.parse(.earthquake, Data(feed.utf8))
        XCTAssertEqual(events.map(\.id), ["usgs:a1", "usgs:nomag"])
        let quake = events[0]
        XCTAssertEqual(quake.place, LatLon(-38.2, 142.5))
        XCTAssertEqual(quake.magnitude, 6.1)
        XCTAssertEqual(quake.depthKm, 35.5)
        XCTAssertEqual(quake.observedAtMs, 1_767_000_000_000)
        XCTAssertEqual(quake.markerSize, 24.8, accuracy: 0.001)
        XCTAssertEqual(quake.link?.host, "earthquake.usgs.gov")
        XCTAssertNil(events[1].link)
        XCTAssertNil(events[1].observedAtMs)
        XCTAssertNil(events[1].depthKm)
        XCTAssertEqual(events[1].markerSize, 14)
    }

    func testAStormIsWhereItWasLastSeen() throws {
        let feed = """
        {"events": [
          {"id": "E1", "title": "Storm", "link": "https://eonet.gsfc.nasa.gov/E1", "sources": [
            {"id": "IRWIN", "url": "https://irwin.doi.gov/x"}, {"id": "GDACS", "url": "http://www.gdacs.org/r?id=1"}], "geometry": [
            {"type": "Point", "date": "2026-12-28T06:00:00Z", "coordinates": [130, 15]},
            {"type": "Point", "date": "2026-12-29T06:00:00Z", "coordinates": [128, 17]},
            {"type": "Polygon", "date": "2026-12-30T06:00:00Z", "coordinates": [[[1, 2]]]},
            {"type": "Point", "date": "soon", "coordinates": [1, 1]}]},
          {"id": "E2", "title": "Area only", "geometry": [{"type": "Polygon", "coordinates": []}]}]}
        """
        let events = try EventFeed.parse(.storm, Data(feed.utf8))
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].place, LatLon(17, 128))
        XCTAssertEqual(events[0].observedAtMs, 1_798_524_000_000)
        XCTAssertEqual(events[0].kind, .storm)
        XCTAssertEqual(events[0].link?.absoluteString, "https://www.gdacs.org/r?id=1", "a page to read, not raw data")
    }

    func testAnErrorPageIsNotAnEmptyFeed() {
        for page in ["<html>", "{}", "[]"] {
            XCTAssertThrowsError(try EventFeed.parse(.volcano, Data(page.utf8)), page)
        }
    }

    func testTapsFindTheNearestMarkerWithinReach() throws {
        func event(_ id: String, _ lat: Double, _ lon: Double) -> EarthEvent {
            EarthEvent(id: id, place: LatLon(lat, lon), title: id, kind: .volcano, observedAtMs: nil, updatedAtMs: nil,
                       source: "", link: nil, magnitude: nil, depthKm: nil, markerSize: 16)
        }
        let events = [event("far", 0, 175), event("near", 0, -179)]
        XCTAssertEqual(EventMarkers.nearest(to: LatLon(0, 179), in: events, cameraDistance: 2)?.id, "near", "across the date line")
        XCTAssertNil(EventMarkers.nearest(to: LatLon(0, 160), in: events, cameraDistance: 20))
        XCTAssertNil(EventMarkers.nearest(to: LatLon(5, 180), in: events, cameraDistance: 1.2))
        XCTAssertNotNil(EventMarkers.nearest(to: LatLon(5, 180), in: events, cameraDistance: 8))
        XCTAssertEqual(EventMarkers.vertices(events).count, 2 * EventMarkers.floatsEach)
    }

    func testCloudsAreBrightAndColourless() {
        let pixels: [UInt8] = [255, 255, 255, 255, 0, 0, 0, 255, 250, 200, 90, 255, 150, 150, 150, 255]
        let cover = pixels.withUnsafeBufferPointer { SatelliteClouds.cover(rgba: $0) }
        XCTAssertEqual(cover[0], 255)
        XCTAssertEqual(cover[1], 0)
        XCTAssertEqual(cover[2], 0, "bright desert")
        XCTAssertEqual(Int(cover[3]), 117, accuracy: 1)
    }

    func testAsksForYesterdaysPicture() {
        let date = SatelliteClouds.date(nowMs: 1_767_225_600_000) // 2026-01-01T00:00Z
        XCTAssertEqual(date, "2025-12-31")
        let urls = SatelliteClouds.urls(date: date)
        XCTAssertEqual(urls.count, 3)
        XCTAssertTrue(urls.allSatisfy { $0.absoluteString.hasSuffix("TIME=2025-12-31") })
    }

    func testABlankPictureIsNotAClearSky() {
        func blank(blackShare: Double) -> Bool {
            let pixels = (0..<100).flatMap { Double($0) < blackShare * 100 ? [1, 2, 0, 255] : [10, 20, 60, 255] as [UInt8] }
            return pixels.withUnsafeBufferPointer { SatelliteClouds.isBlank(rgba: $0) }
        }
        XCTAssertTrue(blank(blackShare: 1))
        XCTAssertFalse(blank(blackShare: 0.27))
    }

    func testATapFindsTheStationOnlyInFrontOfEarth() {
        let time: Int64 = 1_798_600_000_000
        let station = SpaceStation.position(time)
        func hit(from eye: SIMD3<Float>, off: Float) -> Bool {
            let view = SceneView(eye: eye, target: .zero, up: [0, 1, 0], width: 400, height: 800)
            return SpaceStation.isHit(view.project(station)! + SIMD2(off, 0), in: view, timeMs: time)
        }
        XCTAssertTrue(hit(from: station * 5, off: 30))
        XCTAssertFalse(hit(from: station * 5, off: 50))
        XCTAssertFalse(hit(from: station * -5, off: 0))
    }

    func testTheStationFollowsItsRibbon() {
        let start: Int64 = 1_798_600_000_000
        let period = 86_400_000 / 15.49
        XCTAssertEqual(length(SpaceStation.position(start)), 1.064, accuracy: 1e-5)
        let around = SpaceStation.position(start + Int64(period.rounded()))
        XCTAssertLessThan(length(around - SpaceStation.position(start)), 0.01, "back after one orbit")
        let heights = (0..<200).map { abs(SpaceStation.position(start + Int64(Double($0) * period / 200)).y) }
        XCTAssertEqual(Double(heights.max()!), 1.064 * sin(51.6 * .pi / 180), accuracy: 0.001)

        // The drawn ribbon, swung by the same turn, passes through the station.
        let ribbon = SpaceStation.ribbon(), turn = Float(SpaceStation.turn(start)), station = SpaceStation.position(start)
        let nearest = stride(from: 0, to: ribbon.count, by: 3).map { i -> Float in
            let p = SIMD3(ribbon[i], ribbon[i + 1], ribbon[i + 2])
            return length(SIMD3(p.x * cos(turn) + p.z * sin(turn), p.y, -p.x * sin(turn) + p.z * cos(turn)) - station)
        }.min()!
        XCTAssertLessThan(nearest, 0.015)
    }

    func testEarthHidesWhatIsBehindIt() {
        let view = SceneView(eye: [0, 0, 5], target: .zero, up: [0, 1, 0], width: 400, height: 800)
        XCTAssertFalse(view.isHidden([0, 0, 1.064]))
        XCTAssertTrue(view.isHidden([0, 0, -1.064]))
        XCTAssertFalse(view.isHidden([0, 1.5, -1]))
    }

    func testArrowsPointAtTheSkyBody() {
        let view = SceneView(eye: [0, 0, 5], target: .zero, up: [0, 1, 0], width: 400, height: 800)
        let anchor = SIMD2<Float>(200, 400)
        XCTAssertEqual(view.arrow(from: anchor, to: [0, 1, 0]), 0, accuracy: 1e-4)
        XCTAssertEqual(view.arrow(from: anchor, to: [1, 0, 0]), .pi / 2, accuracy: 1e-4)
        XCTAssertEqual(view.arrow(from: anchor, to: [-1, 0, 0]), -.pi / 2, accuracy: 1e-4)
    }
}
