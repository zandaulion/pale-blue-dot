import Foundation
@testable import GlobeCore
import XCTest

final class PlacesAndTodayTests: XCTestCase {
    private let oslo = Place(id: "a", name: "Oslo, Norway", at: LatLon(59.9, 10.75), zone: "Europe/Oslo")
    private let quito = Place(id: "b", name: "Quito, Ecuador", at: LatLon(-0.2, -78.5), zone: nil)

    func testTheFirstPlaceIsPrimaryUntilItIsRemoved() throws {
        var book = PlaceBook()
        book.save(oslo)
        book.save(quito)
        XCTAssertEqual(book.primary, oslo)
        var renamed = oslo
        renamed.name = "Home"
        book.save(renamed)
        XCTAssertEqual(book.places.map(\.name), ["Home", "Quito, Ecuador"], "it keeps its position")
        book.setPrimary("missing")
        XCTAssertEqual(book.primary?.id, "a")
        XCTAssertEqual(try JSONDecoder().decode(PlaceBook.self, from: JSONEncoder().encode(book)), book)
        book.remove("a")
        XCTAssertNil(book.primary)
        XCTAssertEqual(book.pins.count, 3)
    }

    func testTapsFindASavedPlace() {
        var book = PlaceBook()
        book.save(oslo)
        XCTAssertEqual(book.nearest(to: LatLon(61, 12))?.id, "a")
        XCTAssertNil(book.nearest(to: LatLon(64, 12)))
    }

    func testCitySearchIgnoresCaseAndAccents() {
        let cities = [quito, oslo, Place(id: "c", name: "São Tomé", at: LatLon(0, 6), zone: nil)]
        let english = Locale(identifier: "en")
        XCTAssertEqual(cities.search("sao", locale: english).map(\.id), ["c"])
        XCTAssertEqual(cities.search(" NORWAY ", locale: english).map(\.id), ["a"])
        XCTAssertEqual(cities.search("st thomas", locale: english, otherNames: ["c": "St Thomas"]).map(\.id), ["c"])
        XCTAssertEqual(cities.search("", locale: english).map(\.id), ["a", "b", "c"])
    }

    func testSuggestsTheZoneOfTheNearestTown() throws {
        let points = try TimeZonePoints(asset("timezone_points_v1.bin"))
        XCTAssertEqual(points.suggest(LatLon(44.4, 26.1)), "Europe/Bucharest")
        XCTAssertEqual(points.suggest(LatLon(-33.9, 151.2)), "Australia/Sydney")
        XCTAssertEqual(points.suggest(LatLon(-17.7, -179.9)), "Pacific/Fiji", "across the date line")
        XCTAssertNil(points.suggest(LatLon(-48, -125)), "open ocean")
        XCTAssertThrowsError(try TimeZonePoints(Data("TZP1".utf8)))
    }

    func testSeasonsAreNasasDates() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        func next(_ text: String) -> SeasonMarker {
            SeasonMarker.next(now: ISO8601DateFormatter().date(from: text)!, calendar: utc)
        }
        let june = next("2026-04-01T00:00:00Z")
        XCTAssertEqual(june.name, .juneSolstice)
        // 2026-06-21 08:24 UTC
        XCTAssertEqual(june.date.timeIntervalSince1970, 1_782_030_240, accuracy: 90)
        XCTAssertEqual(next("2026-06-21T20:00:00Z"), june, "all of its day")
        XCTAssertEqual(next("2026-12-30T00:00:00Z").name, .marchEquinox, "into the next year")
    }

    func testTodayShowsTheNewestReportOfTheDaysKind() {
        let now: Int64 = 1_798_600_000_000, hour: Int64 = 3_600_000
        func event(_ id: String, _ kind: EarthEvent.Kind, _ time: Int64?) -> EarthEvent {
            EarthEvent(id: id, place: LatLon(0, 0), title: id, kind: kind, observedAtMs: time, updatedAtMs: nil, source: "",
                       link: nil, magnitude: nil, depthKm: nil, markerSize: 16)
        }
        let storms = [event("old", .storm, now - 9 * hour), event("new", .storm, now - hour), event("tie", .storm, now - hour),
                      event("future", .storm, now + hour), event("undated", .storm, nil)]
        XCTAssertEqual(storms.newest(now)?.id, "new")
        XCTAssertEqual(Today.event(storms, nowMs: now)?.id, "new", "the other kinds have nothing")
        XCTAssertNil(Today.event([event("ancient", .storm, now - 31 * 24 * hour)], nowMs: now))
        let june: Int64 = 1_782_000_000_000 // the day count starts again at New Year
        let all = EarthEvent.Kind.allCases.map { event($0.rawValue, $0, june) }
        let week = Set((0..<4).map { Today.event(all, nowMs: june + $0 * 24 * hour)?.id })
        XCTAssertEqual(week.count, 4, "each kind has its day")
    }
}
