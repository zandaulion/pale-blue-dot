import Foundation
import GlobeCore
import XCTest

/// Checks the eclipse geometry against NASA's catalogue for every eclipse from 1900 to 2100.
/// The same checks and tolerances as Android's EclipseGeometryTest.
final class NasaTests: XCTestCase {
    private typealias G = EclipseGeometry
    private let aug2017 = solar.first { $0.greatestMs / 1000 == 1_503_339_930 }!

    func testCatalogCoversTwoCenturies() {
        XCTAssertEqual(solar.count, 454)
        XCTAssertEqual(lunar.count, 459)
        XCTAssertTrue(zip(catalog, catalog.dropFirst()).allSatisfy { $0.greatestMs < $1.greatestMs })
        XCTAssertEqual(aug2017.type, .total)
        XCTAssertEqual(aug2017.durationS, 160)
        XCTAssertEqual(catalog[EclipseCatalog.nextIndex(catalog, aug2017.greatestMs)].greatestMs, aug2017.greatestMs)
        XCTAssertEqual(EclipseCatalog.nextIndex(catalog, .max), catalog.count - 1)
    }

    func testDiscOverlapLimits() {
        XCTAssertEqual(G.discOverlap(1, 1, 2.5), 0, accuracy: 1e-12)
        XCTAssertEqual(G.discOverlap(1, 1.1, 0.05), 1, accuracy: 1e-12)
        XCTAssertEqual(G.discOverlap(1, 0.9, 0), 0.81, accuracy: 1e-12)
        // Two equal discs offset by one radius overlap by 39.1%.
        XCTAssertEqual(G.discOverlap(1, 1, 1), 0.391, accuracy: 1e-3)
    }

    func testSolarGreatestEclipse() throws {
        for e in solar {
            let greatest = try XCTUnwrap(G.solarContacts(near: e.greatestMs).time(.greatest))
            XCTAssertLessThan(abs(greatest - e.greatestMs), 20_000, "\(e.greatestMs)")
            let shadow = G.shadow(Ephemeris.at(e.greatestMs))
            XCTAssertEqual(shadow.gamma, e.gamma, accuracy: 0.001, "\(e.greatestMs)")
            if e.type == .partial {
                XCTAssertTrue(!shadow.umbraTouchesEarth || abs(e.gamma) > 0.99, "\(e.greatestMs)")
            } else {
                XCTAssertTrue(shadow.umbraTouchesEarth, "\(e.greatestMs)")
            }
            guard e.isCentral, abs(e.gamma) < 0.9 else { continue }
            let c = try XCTUnwrap(shadow.center)
            // NASA rounds the point of greatest eclipse to whole degrees.
            XCTAssertLessThan(degreesApart(c, e.point), 0.75, "\(e.greatestMs)")
            // Eclipses with a magnitude within 0.002 of 1 sit on the total/annular boundary.
            guard abs(e.magnitude - 1) > 0.002 else { continue }
            if e.type == .total { XCTAssertGreaterThan(shadow.umbraAtCenter, 0, "\(e.greatestMs)") }
            if e.type == .annular { XCTAssertLessThan(shadow.umbraAtCenter, 0, "\(e.greatestMs)") }
        }
    }

    func testCentralDuration() throws {
        var checked = 0
        for e in solar where e.isCentral && abs(e.gamma) < 0.9 && (e.widthKm ?? 0) > 5 {
            guard let expected = e.durationS, expected > 0 else { continue }
            // Measured on the centre line itself: NASA's rounded coordinates can fall outside a narrow path.
            let c = try XCTUnwrap(G.shadow(Ephemeris.at(e.greatestMs)).center)
            let local = G.localSolar(e.greatestMs - hour, e.greatestMs + hour, c)
            let duration = Double(try XCTUnwrap(local.centralDurationMs, "\(e.greatestMs)")) / 1000
            XCTAssertEqual(duration, Double(expected), accuracy: max(6, Double(expected) * 0.06), "\(e.greatestMs)")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 200)
    }

    func testPathWidthsIncludingNearTheLimb() throws {
        for e in solar where e.isCentral && (e.widthKm ?? 0) > 5 {
            let expected = Double(e.widthKm!)
            let path = G.centralPath(e.greatestMs, e.greatestMs)
            XCTAssertEqual(path.count, 1, "\(e.greatestMs)")
            XCTAssertEqual(try XCTUnwrap(path.first).widthKm, expected, accuracy: max(5, expected * 0.11), "\(e.greatestMs)")
        }
    }

    func testGrazingPathEdgesAreSmooth() throws {
        // 2033-03-30: gamma 0.978, the shadow sweeps Alaska and the Arctic at a low angle.
        let e = try XCTUnwrap(solar.first { isoDay($0.greatestMs) == "2033-03-30" })
        let contacts = G.solarContacts(near: e.greatestMs)
        let widths = G.centralPath(try XCTUnwrap(contacts.time(.u1)), try XCTUnwrap(contacts.time(.u4))).map(\.widthKm)
        XCTAssertGreaterThan(widths.count, 30)
        for (a, b) in zip(widths, widths.dropFirst()) { XCTAssertTrue((0.9...1.1).contains(b / a), "\(a) -> \(b)") }
    }

    func testLocalCircumstancesForAKnownPlace() throws {
        // 2017-08-21 near Hopkinsville, Kentucky: total, 2m40s, maximum 18:24:59 UTC per NASA.
        let window = (aug2017.greatestMs - 3 * hour, aug2017.greatestMs + 3 * hour)
        let local = G.localSolar(window.0, window.1, LatLon(36.97, -87.67))
        XCTAssertTrue(local.total)
        XCTAssertEqual(Double(try XCTUnwrap(local.centralDurationMs)) / 1000, 160, accuracy: 5)
        XCTAssertLessThan(abs(try XCTUnwrap(local.maximum) - aug2017.greatestMs), 90_000)
        XCTAssertGreaterThan(local.sunAltitudeAtMaxDeg, 60)
        XCTAssertFalse(G.localSolar(window.0, window.1, LatLon(-33.87, 151.21)).seen) // Sydney
    }

    func testLunarEclipses() throws {
        for e in lunar {
            let contacts = G.lunarContacts(near: e.greatestMs)
            XCTAssertLessThan(abs(try XCTUnwrap(contacts.time(.greatest)) - e.greatestMs), 20_000, "\(e.greatestMs)")
            let shadow = G.lunarShadow(Ephemeris.at(e.greatestMs))
            let penumbral = try XCTUnwrap(e.penumbralMagnitude)
            XCTAssertEqual(shadow.umbralMagnitude, e.magnitude, accuracy: 0.005, "\(e.greatestMs)")
            XCTAssertEqual(shadow.penumbralMagnitude, penumbral, accuracy: 0.005, "\(e.greatestMs)")
            func check(_ expected: Int?, _ a: G.ContactKind, _ b: G.ContactKind) throws {
                guard let expected else { return }
                let span = try XCTUnwrap(contacts.time(b)) - XCTUnwrap(contacts.time(a))
                XCTAssertEqual(Double(span) / 1000, Double(expected), accuracy: 60, "\(a) \(e.greatestMs)")
            }
            // Phases that barely happen are very sensitive to the shadow's size; compare the clear ones.
            if e.magnitude > 1.05 { try check(e.durationS, .u2, .u3) }
            if e.magnitude > 0.05 { try check(e.partialS, .u1, .u4) }
            if penumbral > 0.05 { try check(e.penumbralS, .p1, .p4) }
        }
    }

    func testLunarVisibility() throws {
        let recent = lunar.filter { $0.greatestMs > 1_700_000_000_000 }
        let total = try XCTUnwrap(recent.first { $0.type == .total })
        let contacts = G.lunarContacts(near: total.greatestMs)
        let window = G.lunarVisibilityWindow(contacts)
        XCTAssertTrue(window.umbral)
        XCTAssertEqual(window.startMs, contacts.time(.u1))
        XCTAssertEqual(window.endMs, contacts.time(.u4))
        func shifted(_ d: Double) -> Double { (total.point.lon + d + 540).truncatingRemainder(dividingBy: 360) - 180 }
        XCTAssertEqual(G.localLunar(contacts, total.point), .all)
        XCTAssertEqual(G.localLunar(contacts, LatLon(-total.point.lat, shifted(180))), .none)
        XCTAssertEqual(G.localLunar(contacts, LatLon(0, shifted(90))), .setting)
        XCTAssertEqual(G.localLunar(contacts, LatLon(0, shifted(-90))), .rising)

        let penumbral = try XCTUnwrap(recent.first { $0.type == .penumbral })
        let penContacts = G.lunarContacts(near: penumbral.greatestMs)
        let penWindow = G.lunarVisibilityWindow(penContacts)
        XCTAssertFalse(penWindow.umbral)
        XCTAssertEqual(penWindow.startMs, penContacts.time(.p1))
        XCTAssertEqual(penWindow.endMs, penContacts.time(.p4))
    }

    func testVisibilityFilter() throws {
        let sydney = LatLon(-33.87, 151.21), newYork = LatLon(40.71, -74.01)
        XCTAssertTrue(G.isVisible(aug2017, from: [LatLon(36.97, -87.67)]))
        XCTAssertTrue(G.isVisible(aug2017, from: [newYork]))
        XCTAssertFalse(G.isVisible(aug2017, from: [sydney]))
        XCTAssertTrue(G.isVisible(aug2017, from: [sydney, newYork]))
        XCTAssertEqual(G.bestPoint(for: aug2017, among: [sydney, newYork]), newYork)
        let bucharest = G.filter(catalog, visibleFrom: [LatLon(44.43, 26.10)])
        XCTAssertTrue((50...200).contains(bucharest.filter { $0.kind == .solar }.count))
        XCTAssertTrue((150...350).contains(bucharest.filter { $0.kind == .lunar }.count))
        // Seen only briefly near sunrise or sunset, with the maximum below the horizon.
        func on(_ day: String) throws -> EclipseCatalog.Eclipse { try XCTUnwrap(solar.first { isoDay($0.greatestMs) == day }) }
        XCTAssertTrue(G.isSolarVisible(try on("2025-09-21"), from: [sydney]))
        XCTAssertTrue(G.isSolarVisible(try on("2021-12-04"), from: [LatLon(-54.8, -68.3)])) // Ushuaia
    }

    func testPlaybackSlowsAroundThePeak() throws {
        let contacts = G.solarContacts(near: aug2017.greatestMs)
        let peak = try XCTUnwrap(contacts.time(.greatest))
        let u1 = try XCTUnwrap(contacts.time(.u1)), u4 = try XCTUnwrap(contacts.time(.u4))
        let half = Double(u4 - u1) * 0.15
        func speed(_ part: Double) -> Double { G.solarPeakSpeed(contacts, peak + Int64(half * part)) }
        for side in [-1.0, 1.0] {
            XCTAssertEqual(speed(side * 1.001), 5, accuracy: 1e-6)
            XCTAssertEqual(speed(side * 0.675), 3, accuracy: 0.05)
            XCTAssertEqual(speed(side * 0.30), 1, accuracy: 1e-6)
        }
        XCTAssertFalse(G.isSolarPeak(contacts, u1))
        XCTAssertFalse(G.isSolarPeak(contacts, u4))
        let shifted = peak - 45 * 60_000
        XCTAssertTrue(G.isSolarPeak(contacts, shifted, center: shifted))
        XCTAssertFalse(G.isSolarPeak(contacts, peak, center: shifted))
        let partial = try XCTUnwrap(solar.first { $0.type == .partial && $0.greatestMs > 1_700_000_000_000 })
        let partialContacts = G.solarContacts(near: partial.greatestMs)
        let g = try XCTUnwrap(partialContacts.time(.greatest))
        XCTAssertTrue(G.isSolarPeak(partialContacts, g))
        XCTAssertFalse(G.isSolarPeak(partialContacts, g - hour / 2))
    }

    private func degreesApart(_ a: LatLon, _ b: LatLon) -> Double {
        EclipseGeometry.separation(EclipseGeometry.zenith(a), EclipseGeometry.zenith(b)) * 180 / .pi
    }
}
