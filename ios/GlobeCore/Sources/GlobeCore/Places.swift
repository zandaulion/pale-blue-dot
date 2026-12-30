import Foundation

/// A place someone saved, or one of the app's cities.
public struct Place: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public var name: String
    public let at: LatLon
    /// An IANA name such as Europe/Bucharest.
    public var zone: String?

    public init(id: String = "custom:\(UUID().uuidString)", name: String, at: LatLon, zone: String?) {
        (self.id, self.name, self.at, self.zone) = (id, name, at, zone)
    }
}

/// The saved places, with at most one primary place. Port of `places/PlaceStore.kt`.
public struct PlaceBook: Codable, Equatable, Sendable {
    public private(set) var places: [Place] = []
    public private(set) var primaryId: String?

    public init() {}

    public var primary: Place? { places.first { $0.id == primaryId } }

    /// Adds a place, or replaces the one with its id. The first place becomes the primary one.
    public mutating func save(_ place: Place) {
        if let i = places.firstIndex(where: { $0.id == place.id }) { places[i] = place } else { places.append(place) }
        if primaryId == nil { primaryId = place.id }
    }

    public mutating func remove(_ id: String) {
        places.removeAll { $0.id == id }
        if primaryId == id { primaryId = nil }
    }

    public mutating func setPrimary(_ id: String) {
        if places.contains(where: { $0.id == id }) { primaryId = id }
    }

    /// The saved place a tap means.
    public func nearest(to point: LatLon) -> Place? {
        places.map { ($0, $0.at.angle(to: point)) }.filter { $0.1 <= 3 }.min { $0.1 < $1.1 }?.0
    }

    /// The rings on the globe: x, y, z.
    public var pins: [Float] {
        places.flatMap { place -> [Float] in
            let p = EclipseGeometry.zenith(place.at) * 1.014
            return [Float(p.x), Float(p.y), Float(p.z)]
        }
    }
}

public extension [Place] {
    /// Cities whose name or country contains the text, ignoring case and accents, by name.
    /// `otherNames` are more names to find them by, by id.
    func search(_ text: String, locale: Locale, otherNames: [String: String] = [:]) -> [Place] {
        func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale) }
        let wanted = fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        return filter { wanted.isEmpty || fold($0.name).contains(wanted) || otherNames[$0.id].map { fold($0).contains(wanted) } ?? false }
            .sorted { $0.name.compare($1.name, locale: locale) == .orderedAscending }
    }
}

/// Suggests a time zone from the nearest town. Only a suggestion: zone borders do not follow the
/// nearest towns everywhere. Port of `places/TimeZoneSuggester.kt`.
public struct TimeZonePoints: Sendable {
    private let zones: [String]
    private let towns: [(lat: Int16, lon: Int16, zone: UInt16)] // hundredths of a degree

    public enum Failure: Error { case format }

    /// Reads the Android app's timezone_points_v1.bin (big-endian).
    public init(_ data: Data) throws {
        var rest = data[...]
        func take(_ count: Int) throws -> Data {
            guard rest.count >= count else { throw Failure.format }
            defer { rest = rest.dropFirst(count) }
            return rest.prefix(count)
        }
        func number(_ bytes: Int) throws -> Int { try take(bytes).reduce(0) { $0 << 8 | Int($1) } }
        guard try take(4) == Data("TZP1".utf8) else { throw Failure.format }
        zones = try (0..<number(2)).map { _ in String(decoding: try take(number(1)), as: UTF8.self) }
        let count = try number(4), bytes = [UInt8](try take(count * 6))
        func short(_ i: Int) -> UInt16 { UInt16(bytes[i]) << 8 | UInt16(bytes[i + 1]) }
        towns = (0..<count).map {
            (Int16(bitPattern: short($0 * 6)), Int16(bitPattern: short($0 * 6 + 2)), short($0 * 6 + 4))
        }
        guard towns.allSatisfy({ Int($0.zone) < zones.count }) else { throw Failure.format }
    }

    /// Nil in the open ocean, more than 800 km from any town.
    public func suggest(_ place: LatLon) -> String? {
        let cosLat = cos(radians(place.lat))
        func distance(_ town: (lat: Int16, lon: Int16, zone: UInt16)) -> Double {
            let dLat = Double(town.lat) / 100 - place.lat
            var dLon = abs(Double(town.lon) / 100 - place.lon)
            if dLon > 180 { dLon = 360 - dLon }
            return (dLat * dLat + dLon * cosLat * dLon * cosLat).squareRoot() * 111.2
        }
        guard let best = towns.map({ ($0.zone, distance($0)) }).min(by: { $0.1 < $1.1 }), best.1 <= 800 else { return nil }
        let zone = zones[Int(best.0)]
        return TimeZone(identifier: zone) == nil ? nil : zone
    }
}
