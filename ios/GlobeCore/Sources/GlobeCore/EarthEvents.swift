import Foundation

/// A reported event. Port of `events/EarthEventsProvider.kt`.
public struct EarthEvent: Identifiable, Equatable, Codable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable { case earthquake, volcano, wildfire, storm }

    public let id: String
    public let place: LatLon
    /// As the source wrote it, in English.
    public let title: String
    public let kind: Kind
    public let observedAtMs, updatedAtMs: Int64?
    public let source: String
    public let link: URL?
    public let magnitude, depthKm: Double?
    /// Android's marker size in pixels.
    public let markerSize: Float

    public init(id: String, place: LatLon, title: String, kind: Kind, observedAtMs: Int64?, updatedAtMs: Int64?, source: String,
                link: URL?, magnitude: Double?, depthKm: Double?, markerSize: Float) {
        (self.id, self.place, self.title, self.kind) = (id, place, title, kind)
        (self.observedAtMs, self.updatedAtMs, self.source, self.link) = (observedAtMs, updatedAtMs, source, link)
        (self.magnitude, self.depthKm, self.markerSize) = (magnitude, depthKm, markerSize)
    }
}

/// The public feeds of USGS and NASA EONET.
public enum EventFeed {
    public static let maxBytes = 8 * 1024 * 1024

    public static func url(_ kind: EarthEvent.Kind) -> URL {
        func eonet(_ category: String, days: Int?) -> String {
            "https://eonet.gsfc.nasa.gov/api/v3/events?status=open&category=\(category)" + (days.map { "&days=\($0)" } ?? "")
        }
        let address = switch kind {
        case .earthquake: "https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_week.geojson"
        case .volcano: eonet("volcanoes", days: nil)
        case .wildfire: eonet("wildfires", days: 10)
        case .storm: eonet("severeStorms", days: 7)
        }
        return URL(string: address)!
    }

    public enum Failure: Error { case notAFeed }

    /// Leaves out records it cannot read, so that one of them does not lose the feed.
    public static func parse(_ kind: EarthEvent.Kind, _ json: Data) throws -> [EarthEvent] {
        let root = try JSONSerialization.jsonObject(with: json) as? [String: Any]
        guard let items = root?[kind == .earthquake ? "features" : "events"] as? [Any] else { throw Failure.notAFeed }
        return items.compactMap { item in
            guard let item = item as? [String: Any], let id = item["id"] as? String,
                  !id.allSatisfy(\.isWhitespace) else { return nil }
            return kind == .earthquake ? quake(id, item) : eonet(id, kind, item)
        }
    }

    private static func quake(_ id: String, _ item: [String: Any]) -> EarthEvent? {
        guard let facts = item["properties"] as? [String: Any], let shape = item["geometry"] as? [String: Any],
              let place = point(shape), let coordinates = shape["coordinates"] as? [Any] else { return nil }
        let magnitude = number(facts["mag"])
        if let magnitude, magnitude < 4.5 { return nil }
        return EarthEvent(
            id: "usgs:\(id)", place: place, title: facts["title"] as? String ?? "Earthquake", kind: .earthquake,
            observedAtMs: time(facts["time"]), updatedAtMs: time(facts["updated"]), source: "USGS", link: link(facts["url"]),
            magnitude: magnitude, depthKm: coordinates.count > 2 ? number(coordinates[2]) : nil,
            markerSize: magnitude.map { Float(8 + ($0 - 4) * 8).clamped(10, 36) } ?? 14)
    }

    private static func eonet(_ id: String, _ kind: EarthEvent.Kind, _ item: [String: Any]) -> EarthEvent? {
        // Storms move, so an event has a point for each report. Areas are left out.
        let points = (item["geometry"] as? [[String: Any]] ?? []).compactMap { shape in
            point(shape).map { (place: $0, time: date(shape["date"])) }
        }
        guard var latest = points.first else { return nil }
        for p in points.dropFirst() where p.time ?? .min > latest.time ?? .min { latest = p }
        return EarthEvent(
            id: "eonet:\(id)", place: latest.place, title: item["title"] as? String ?? "Reported event", kind: kind,
            observedAtMs: latest.time, updatedAtMs: nil, source: "NASA EONET", link: page(item["sources"]),
            magnitude: nil, depthKm: nil, markerSize: 16)
    }

    private static func point(_ shape: [String: Any]) -> LatLon? {
        guard shape["type"] as? String == "Point", let c = shape["coordinates"] as? [Any], c.count >= 2,
              let lon = number(c[0]), let lat = number(c[1]), abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        return LatLon(lat, lon)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let value = (value as? NSNumber)?.doubleValue, value.isFinite else { return nil }
        return value
    }

    private static func time(_ value: Any?) -> Int64? {
        guard let ms = number(value), ms > 0, ms < 1e15 else { return nil }
        return Int64(ms)
    }

    private static func link(_ value: Any?) -> URL? {
        (value as? String).flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil }
    }

    /// A page people can read. EONET's own link gives raw data, and IRWIN is not public.
    private static func page(_ sources: Any?) -> URL? {
        (sources as? [[String: Any]] ?? []).lazy.compactMap { source in
            link((source["url"] as? String)?.replacing(/^http:/, with: "https:"))
        }.first { $0.host() != "irwin.doi.gov" }
    }

    /// EONET writes 2026-12-30T12:00:00Z; the seconds are enough.
    private static func date(_ value: Any?) -> Int64? {
        guard let text = value as? String, text.count >= 19,
              let date = ISO8601DateFormatter().date(from: text.prefix(19) + "Z") else { return nil }
        return Int64(date.timeIntervalSince1970 * 1000)
    }
}

public extension LatLon {
    /// Degrees along the globe's surface.
    func angle(to other: LatLon) -> Double {
        degrees(acos(dot(EclipseGeometry.zenith(self), EclipseGeometry.zenith(other)).clamped(-1, 1)))
    }
}

/// The event markers on the globe: x, y, z, size, kind.
public enum EventMarkers {
    public static let floatsEach = 5
    static let radius = 1.006

    public static func vertices(_ events: [EarthEvent]) -> [Float] {
        events.flatMap { event -> [Float] in
            let p = EclipseGeometry.zenith(event.place) * radius
            return [Float(p.x), Float(p.y), Float(p.z), event.markerSize, Float(EarthEvent.Kind.allCases.firstIndex(of: event.kind)!)]
        }
    }

    /// The event a tap means: the nearest, if it is near enough. The reach grows with the camera's
    /// distance, because the markers then look closer together.
    public static func nearest(to place: LatLon, in events: [EarthEvent], cameraDistance: Float) -> EarthEvent? {
        let reach = (2 + Double(cameraDistance) * 0.7).clamped(3, 9)
        return events.map { ($0, $0.place.angle(to: place)) }.filter { $0.1 <= reach }.min { $0.1 < $1.1 }?.0
    }
}
