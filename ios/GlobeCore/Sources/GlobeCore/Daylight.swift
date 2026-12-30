import Foundation

/// Approximate NOAA sunrise at apparent upper-limb zenith 90.833°. Port of `places/Daylight.kt`.
public struct Daylight: Sendable, Equatable {
    public enum State: String, Sendable { case ordinary, polarDay, polarNight, zoneUnset }

    public let state: State
    public var sunriseMs: Int64?
    public var sunsetMs: Int64?
    public var daylightMinutes: Int?
    public let isDay: Bool

    /// `zoneId` is an IANA name; an unknown or missing one gives `.zoneUnset`.
    public init(at place: LatLon, zoneId: String?, nowMs: Int64) {
        let sun = Ephemeris.sunDirection(nowMs)
        isDay = dot(EclipseGeometry.zenith(place), Vec3(sun)) > 0
        guard let zoneId, let zone = TimeZone(identifier: zoneId) else {
            state = .zoneUnset
            return
        }
        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = zone
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func localDate(_ ms: Int64) -> DateComponents {
            localCalendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        }
        let today = localDate(nowMs)
        let midnight = utcCalendar.date(from: today)!
        let lat = radians(place.lat)
        var rises: [Int64] = []
        var sets: [Int64] = []
        var polar: State?
        for dayOffset in -1...1 {
            let date = utcCalendar.date(byAdding: .day, value: dayOffset, to: midnight)!
            let n = utcCalendar.ordinality(of: .day, in: .year, for: date)!
            let daysInYear = utcCalendar.range(of: .day, in: .year, for: date)!.count
            let g = 2 * Double.pi / Double(daysInYear) * Double(n - 1)
            var eq = 0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g)
            eq = 229.18 * (eq - 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
            var decl = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g)
            decl += -0.006758 * cos(2 * g) + 0.000907 * sin(2 * g)
            decl += -0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
            let cosHa = cos(radians(90.833)) / (cos(lat) * cos(decl)) - tan(lat) * tan(decl)
            if dayOffset == 0 { polar = cosHa < -1 ? .polarDay : cosHa > 1 ? .polarNight : nil }
            guard (-1...1).contains(cosHa) else { continue }
            let ha = degrees(acos(cosHa))
            let base = Int64(date.timeIntervalSince1970 * 1000)
            let rise = base + Int64((720 - 4 * (place.lon + ha) - eq) * 60_000)
            let set = base + Int64((720 - 4 * (place.lon - ha) - eq) * 60_000)
            if localDate(rise) == today { rises.append(rise) }
            if localDate(set) == today { sets.append(set) }
        }
        if let polar, rises.isEmpty, sets.isEmpty {
            state = polar
            daylightMinutes = polar == .polarDay ? 1440 : 0
            return
        }
        state = .ordinary
        sunriseMs = rises.min()
        sunsetMs = sets.min()
        if let sunriseMs, let sunsetMs, sunsetMs > sunriseMs {
            daylightMinutes = Int((sunsetMs - sunriseMs) / 60_000)
        }
    }
}
