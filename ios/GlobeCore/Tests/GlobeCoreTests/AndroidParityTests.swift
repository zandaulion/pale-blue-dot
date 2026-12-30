import Foundation
import GlobeCore
import XCTest

/// Compares the Swift port with values written by the Android app's own Kotlin code.
final class AndroidParityTests: XCTestCase {
    func testSunAndMoonPositions() throws {
        let rows = try fixture("ephemeris")
        XCTAssertGreaterThan(rows.count, 700)
        for row in rows {
            let v = row.dropFirst().map { Double($0)! }
            let b = Ephemeris.at(Int64(row[0])!)
            // Earth radii: the Sun to about 60 m, the Moon to about 6 cm.
            for i in 0..<3 {
                XCTAssertEqual(b.sun[i], v[i], accuracy: 1e-5, row[0])
                XCTAssertEqual(b.moon[i], v[i + 3], accuracy: 1e-8, row[0])
            }
        }
    }

    func testLocalCircumstances() throws {
        let rows = try fixture("local")
        XCTAssertGreaterThan(rows.count, 90)
        for r in rows {
            let t = Int64(r[0])!, place = LatLon(Double(r[1])!, Double(r[2])!)
            let l = EclipseGeometry.localSolar(t - 3 * hour, t + 3 * hour, place)
            for (actual, expected) in zip([l.partialBegin, l.centralBegin, l.maximum, l.centralEnd, l.partialEnd], r[3...7]) {
                XCTAssertEqual(actual == nil, expected == "null", r[0])
                if let actual, let expected = Int64(expected) { XCTAssertLessThan(abs(actual - expected), 1000, r[0]) }
            }
            XCTAssertEqual(l.maxObscuration, Double(r[8])!, accuracy: 1e-5, r[0])
            XCTAssertEqual(l.sunAltitudeAtMaxDeg, Double(r[9])!, accuracy: 0.01, r[0])
            XCTAssertEqual(l.total, r[10] == "true", r[0])
            let v = EclipseGeometry.solarView(Ephemeris.at(t), place)
            XCTAssertEqual(v.moonX, Double(r[11])!, accuracy: 1e-9, r[0])
            XCTAssertEqual(v.moonY, Double(r[12])!, accuracy: 1e-9, r[0])
        }
    }

    func testEclipseStates() throws {
        let names: [String: EclipseState] = ["NONE": .none, "NEAR_SOLAR": .nearSolar, "NEAR_LUNAR": .nearLunar,
                                             "SOLAR": .solar, "LUNAR": .lunar]
        let rows = try fixture("states")
        XCTAssertEqual(Set(rows.map { $0[1] }), Set(names.keys), "every state is covered")
        for r in rows {
            let t = Int64(r[0])!
            XCTAssertEqual(EclipseState.detect(t), names[r[1]], r[0])
            let shading = EclipseShading.at(t)
            XCTAssertEqual(shading.solar, r[2] == "true", r[0])
            XCTAssertEqual(shading.lunar, r[3] == "true", r[0])
        }
    }

    func testDaylight() throws {
        let names: [String: Daylight.State] = ["ORDINARY": .ordinary, "POLAR_DAY": .polarDay,
                                               "POLAR_NIGHT": .polarNight, "ZONE_UNSET": .zoneUnset]
        let rows = try fixture("daylight")
        XCTAssertEqual(Set(rows.map { $0[4] }), Set(names.keys), "every state is covered")
        for r in rows {
            let d = Daylight(at: LatLon(Double(r[0])!, Double(r[1])!), zoneId: r[2] == "null" ? nil : r[2], nowMs: Int64(r[3])!)
            let label = "\(r[2]) \(r[3])"
            XCTAssertEqual(d.state, names[r[4]], label)
            for (actual, expected) in zip([d.sunriseMs, d.sunsetMs], r[5...6]) {
                XCTAssertEqual(actual == nil, expected == "null", label)
                if let actual, let expected = Int64(expected) { XCTAssertLessThanOrEqual(abs(actual - expected), 1, label) }
            }
            XCTAssertEqual(d.daylightMinutes, Int(r[7]), label)
            XCTAssertEqual(d.isDay, r[8] == "true", label)
        }
    }

    func testStars() throws {
        let stars = StarField.vertices()
        XCTAssertEqual(stars.count, StarField.count * StarField.floatsPerStar)
        let rows = try fixture("stars")
        XCTAssertGreaterThan(rows.count, 20)
        for r in rows {
            let start = Int(r[0])! * StarField.floatsPerStar
            for i in 0..<8 { XCTAssertEqual(stars[start + i], Float(r[i + 1])!, accuracy: i < 3 ? 1e-3 : 1e-5, r[0]) }
        }
    }
}
