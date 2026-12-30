import Foundation

/// Real-scale Sun–Earth–Moon geometry for exploring eclipses. Port of `eclipse/EclipseGeometry.kt`;
/// keep the two in step.
///
/// Everything is measured in Earth equatorial radii in the app's Earth frame. The scene draws the
/// Moon and Sun much closer than they are; eclipse shading uses these true distances instead, so
/// shadows land where they really fall. The Earth and Moon shaders mirror `discOverlap`,
/// `solarView` and `lunarLight`.
public enum EclipseGeometry {
    public typealias Bodies = Ephemeris.Bodies
    public typealias Eclipse = EclipseCatalog.Eclipse

    /// Earth's shadow is enlarged by the atmosphere: Danjon's 1/85, as in NASA's eclipse canon.
    public static let earthShadowRadius = 6371.0 * (1.0 + 1.0 / 85.0) / Ephemeris.earthRadiusKm

    private static let e2 = 1.0 - Ephemeris.earthPolarRadius * Ephemeris.earthPolarRadius
    private static let minute: Int64 = 60_000
    private static let hour: Int64 = 3_600_000

    // MARK: - Shared

    /// Fraction of the area of a disc of angular radius `r1` covered by a disc of radius `r2`
    /// whose centre is `d` away. Used for the Moon over the Sun and for the Earth over the Sun
    /// as seen from the Moon.
    public static func discOverlap(_ r1: Double, _ r2: Double, _ d: Double) -> Double {
        if d >= r1 + r2 { return 0 }
        if d <= abs(r1 - r2) { return r2 >= r1 ? 1 : (r2 * r2) / (r1 * r1) }
        let a1 = r1 * r1 * acos(((d * d + r1 * r1 - r2 * r2) / (2 * d * r1)).clamped(-1, 1))
        let a2 = r2 * r2 * acos(((d * d + r2 * r2 - r1 * r1) / (2 * d * r2)).clamped(-1, 1))
        let p = (-d + r1 + r2) * (d + r1 - r2)
        let q = (d - r1 + r2) * (d + r1 + r2)
        let k = max(0, p * q).squareRoot()
        return ((a1 + a2 - 0.5 * k) / (.pi * r1 * r1)).clamped(0, 1)
    }

    /// Angle between two directions, accurate for the tiny angles eclipses need.
    public static func separation(_ a: Vec3, _ b: Vec3) -> Double {
        2 * asin(min(0.5 * length(unit(a) - unit(b)), 1))
    }

    // MARK: - Observer

    /// A place on the WGS 84 ellipsoid (geodetic latitude, east longitude), app frame.
    public static func surfacePoint(_ place: LatLon) -> Vec3 {
        let lat = radians(place.lat), lon = radians(place.lon)
        let n = 1 / (1 - e2 * sin(lat) * sin(lat)).squareRoot()
        return Vec3(-n * cos(lat) * cos(lon), n * (1 - e2) * sin(lat), n * cos(lat) * sin(lon))
    }

    /// Local vertical (geodetic) at a place, app frame.
    public static func zenith(_ place: LatLon) -> Vec3 {
        let lat = radians(place.lat), lon = radians(place.lon)
        return Vec3(-cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
    }

    /// Geodetic latitude and east longitude of a point on the ellipsoid.
    public static func latLon(of p: Vec3) -> LatLon {
        let x = -p.x, y = p.z, z = p.y
        return LatLon(degrees(atan2(z, (1 - e2) * (x * x + y * y).squareRoot())), degrees(atan2(y, x)))
    }

    // MARK: - Solar

    /// The Sun and Moon as seen from one place, for the sky close-up. Offsets are in radians on
    /// the sky, centred on the Sun, zenith up and west to the right (as you see them facing the Sun).
    public struct SolarView: Sendable {
        public let obscuration: Double
        public let magnitude: Double
        public let sunRadius: Double
        public let moonRadius: Double
        public let moonX: Double
        public let moonY: Double
        public let separation: Double
        public let sunAltitudeDeg: Double

        public var isTotal: Bool { moonRadius >= sunRadius && separation <= moonRadius - sunRadius }
        public var isAnnular: Bool { moonRadius < sunRadius && separation <= sunRadius - moonRadius }
        /// Negative while the discs overlap.
        var outerMargin: Double { separation - sunRadius - moonRadius }
        /// Negative while one disc lies fully inside the other.
        var innerMargin: Double { separation - abs(moonRadius - sunRadius) }
    }

    public static func solarView(_ bodies: Bodies, _ place: LatLon) -> SolarView {
        let p = surfacePoint(place)
        let up = zenith(place)
        let toSun = bodies.sun - p
        let toMoon = bodies.moon - p
        let rs = asin(Ephemeris.sunRadius / length(toSun))
        let rm = asin(Ephemeris.moonRadius / length(toMoon))
        let sep = separation(toSun, toMoon)
        let s = unit(toSun)
        // Sky frame around the Sun: "up" toward the zenith, "right" = forward × up.
        var skyUp = up - s * dot(up, s)
        if length(skyUp) < 1e-9 { skyUp = Vec3(0, 1, 0) - s * s.y }
        skyUp = unit(skyUp)
        let right = cross(s, skyUp)
        let rel = unit(toMoon) - s
        return SolarView(
            obscuration: discOverlap(rs, rm, sep),
            magnitude: max(0, (rs + rm - sep) / (2 * rs)),
            sunRadius: rs, moonRadius: rm,
            moonX: dot(rel, right), moonY: dot(rel, skyUp),
            separation: sep,
            sunAltitudeDeg: degrees(asin(dot(s, up).clamped(-1, 1)))
        )
    }

    /// The Moon's shadow on the fundamental plane (through Earth's centre, perpendicular to the
    /// shadow axis).
    public struct Shadow: Sendable {
        /// Signed distance of the axis from Earth's centre, Earth radii, north positive.
        public let gamma: Double
        /// Penumbra radius on the plane.
        public let penumbraRadius: Double
        /// Umbra radius on the plane; negative means antumbra (annular).
        public let umbraRadius: Double
        /// Where the axis meets the surface, or nil if it misses.
        public let center: LatLon?
        public let umbraAtCenter: Double

        /// Negative while the penumbra touches Earth.
        var penumbraMargin: Double { abs(gamma) - 1 - penumbraRadius }
        /// Negative while the umbra or antumbra touches Earth.
        var umbraMargin: Double { abs(gamma) - 1 - abs(umbraRadius) }
        public var touchesEarth: Bool { penumbraMargin < 0 }
        public var umbraTouchesEarth: Bool { umbraMargin < 0 }
    }

    public static func shadow(_ bodies: Bodies) -> Shadow {
        let sm = bodies.moon - bodies.sun
        let distSM = length(sm)
        let u = sm * (1 / distSM)
        let s0 = -dot(bodies.moon, u)
        let closest = bodies.moon + u * s0
        let gammaAbs = length(closest)
        let north = Vec3(0, 1, 0) - u * u.y
        let tanP = (Ephemeris.sunRadius + Ephemeris.moonRadius) / distSM
        let tanU = (Ephemeris.sunRadius - Ephemeris.moonRadius) / distSM
        let hit = axisHit(bodies.moon, u)
        let sHit = hit.map { length($0 - bodies.moon) } ?? s0
        return Shadow(
            gamma: dot(closest, north) >= 0 ? gammaAbs : -gammaAbs,
            penumbraRadius: Ephemeris.moonRadius + s0 * tanP,
            umbraRadius: Ephemeris.moonRadius - s0 * tanU,
            center: hit.map(latLon(of:)),
            umbraAtCenter: Ephemeris.moonRadius - sHit * tanU
        )
    }

    /// First intersection of the line `origin` + s·`dir` with the ellipsoid, or nil.
    private static func axisHit(_ origin: Vec3, _ dir: Vec3) -> Vec3? {
        // Stretch the polar axis so the ellipsoid becomes the unit sphere.
        let stretch = Vec3(1, 1 / Ephemeris.earthPolarRadius, 1)
        let o = origin * stretch
        let d = dir * stretch
        let a = dot(d, d)
        let b = 2 * dot(o, d)
        let c = dot(o, o) - 1
        let disc = b * b - 4 * a * c
        if disc < 0 { return nil }
        let s = (-b - disc.squareRoot()) / (2 * a)
        if s < 0 { return nil }
        return (o + d * s) / stretch
    }

    // MARK: - Lunar

    /// The Moon inside Earth's shadow, on a plane at the Moon's distance. `moonX` and `moonY`
    /// place the Moon's centre relative to the shadow axis as seen from Earth with celestial
    /// north up (Earth radii).
    public struct LunarShadow: Sendable {
        public let moonX: Double
        public let moonY: Double
        public let umbraRadius: Double
        public let penumbraRadius: Double

        public var offset: Double { (moonX * moonX + moonY * moonY).squareRoot() }
        public var moonRadius: Double { Ephemeris.moonRadius }
        public var umbralMagnitude: Double { (umbraRadius + moonRadius - offset) / (2 * moonRadius) }
        public var penumbralMagnitude: Double { (penumbraRadius + moonRadius - offset) / (2 * moonRadius) }
        public var touchesPenumbra: Bool { penumbralMagnitude > 0 }
    }

    public static func lunarShadow(_ bodies: Bodies) -> LunarShadow {
        let sunDist = length(bodies.sun)
        let axis = bodies.sun * (-1 / sunDist)
        let z = dot(bodies.moon, axis)
        let rel = bodies.moon - axis * z
        let up = unit(Vec3(0, 1, 0) - axis * axis.y)
        let right = cross(axis, up)
        return LunarShadow(
            moonX: dot(rel, right), moonY: dot(rel, up),
            umbraRadius: earthShadowRadius - z * (Ephemeris.sunRadius - earthShadowRadius) / sunDist,
            penumbraRadius: earthShadowRadius + z * (Ephemeris.sunRadius + earthShadowRadius) / sunDist
        )
    }

    /// Fraction of the Sun visible from a point (Earth radii, app frame), with Earth in the way.
    public static func lunarLight(_ bodies: Bodies, _ point: Vec3) -> Double {
        let toSun = bodies.sun - point
        let rs = asin(Ephemeris.sunRadius / length(toSun))
        let re = asin(min(earthShadowRadius / length(point), 1))
        return 1 - discOverlap(rs, re, separation(toSun, -point))
    }

    /// Altitude of the Moon above the horizon at a place, degrees (geometric).
    public static func moonAltitudeDeg(_ bodies: Bodies, _ place: LatLon) -> Double {
        let toMoon = unit(bodies.moon - surfacePoint(place))
        return degrees(asin(dot(toMoon, zenith(place)).clamped(-1, 1)))
    }

    /// Start, greatest and end instants defining where a lunar eclipse is visible on Earth.
    public struct LunarVisibilityWindow: Sendable {
        public let startMs: Int64
        public let midMs: Int64
        public let endMs: Int64
        public let umbral: Bool
    }

    /// Uses U1...U4 for umbral (total/partial) eclipses, and P1...P4 for penumbral eclipses.
    /// `contacts` comes from `lunarContacts` and is never empty.
    public static func lunarVisibilityWindow(_ contacts: [Contact]) -> LunarVisibilityWindow {
        let mid = contacts.time(.greatest) ?? contacts[contacts.count / 2].timeMs
        if let u1 = contacts.time(.u1), let u4 = contacts.time(.u4) {
            return LunarVisibilityWindow(startMs: u1, midMs: mid, endMs: u4, umbral: true)
        }
        return LunarVisibilityWindow(
            startMs: contacts.time(.p1) ?? contacts[0].timeMs, midMs: mid,
            endMs: contacts.time(.p4) ?? contacts[contacts.count - 1].timeMs, umbral: false)
    }

    /// Whether a place sees all, part (at moonrise or moonset), or none of a lunar eclipse.
    public enum LunarLocalVisibility: Sendable { case all, rising, setting, partial, none }

    private static func moonIsUp(_ timeMs: Int64, _ place: LatLon) -> Bool {
        moonAltitudeDeg(Ephemeris.at(timeMs), place) >= -0.5
    }

    public static func localLunar(_ contacts: [Contact], _ place: LatLon) -> LunarLocalVisibility {
        let w = lunarVisibilityWindow(contacts)
        switch (moonIsUp(w.startMs, place), moonIsUp(w.midMs, place), moonIsUp(w.endMs, place)) {
        case (true, true, true): return .all
        case (false, false, false): return .none
        case (false, _, true): return .rising
        case (true, _, false): return .setting
        default: return .partial
        }
    }

    /// Fast visibility test for a lunar eclipse from one place (umbral if partial/total, else penumbral).
    public static func isLunarVisible(_ e: Eclipse, from place: LatLon) -> Bool {
        let cosD = dot(zenith(place), zenith(e.point))
        if cosD > 0.57 { return true }
        if cosD < -0.71 { return false }
        let partial = e.partialS.flatMap { $0 > 0 ? $0 : nil }
        let halfMs = Int64(partial ?? e.penumbralS ?? 7200) * 500
        return [0, -halfMs, halfMs].contains { moonIsUp(e.greatestMs + $0, place) }
    }

    /// Fast visibility test for a solar eclipse from one or more places (e.g. a city or a country's cities).
    public static func isSolarVisible(_ e: Eclipse, from places: [LatLon]) -> Bool {
        let centerZ = zenith(e.point)
        let candidates = places.filter { dot(zenith($0), centerZ) >= -0.643 }
        if candidates.isEmpty { return false }
        let step = 15 * minute
        // Closest sampled approach per place, near or above the horizon, for the exact check below.
        var bestMargin = [Double](repeating: .greatestFiniteMagnitude, count: candidates.count)
        var bestTime = [Int64](repeating: e.greatestMs, count: candidates.count)
        let reach = 3 * hour + 15 * minute
        for t in stride(from: e.greatestMs - reach, through: e.greatestMs + reach, by: Int(step)) {
            let b = Ephemeris.at(t)
            for (i, place) in candidates.enumerated() {
                let v = solarView(b, place)
                let margin = v.separation - (v.sunRadius + v.moonRadius)
                if margin < 0 && v.sunAltitudeDeg >= -0.5 { return true }
                if v.sunAltitudeDeg > -10 && margin < bestMargin[i] {
                    bestMargin[i] = margin
                    bestTime[i] = t
                }
            }
        }
        return candidates.indices.contains {
            bestMargin[$0] < 0.008 && overlapAboveHorizon(candidates[$0], near: bestTime[$0], step)
        }
    }

    /// Whether the Moon overlaps the Sun from one place near `near` while the Sun is up. The overlap
    /// is bounded exactly, and the Sun's altitude checked at its start, peak and end: a short eclipse
    /// right after sunrise or before sunset has its maximum below the horizon.
    private static func overlapAboveHorizon(_ place: LatLon, near: Int64, _ step: Int64) -> Bool {
        func view(_ t: Int64) -> SolarView { solarView(Ephemeris.at(t), place) }
        func margin(_ t: Int64) -> Double { view(t).outerMargin }
        let peak = minimize(near - step, near + step) { view($0).separation }
        if margin(peak) >= 0 { return false }
        let begin = root(peak - 4 * hour, peak, margin) ?? peak - 4 * hour
        let end = root(peak, peak + 4 * hour, margin) ?? peak + 4 * hour
        return [begin, peak, end].contains { view($0).sunAltitudeDeg >= -0.5 }
    }

    /// True if `e` is visible from at least one of `places`.
    public static func isVisible(_ e: Eclipse, from places: [LatLon]) -> Bool {
        e.kind == .solar ? isSolarVisible(e, from: places) : places.contains { isLunarVisible(e, from: $0) }
    }

    /// Keep only eclipses visible from at least one of `places`.
    public static func filter(_ eclipses: [Eclipse], visibleFrom places: [LatLon]) -> [Eclipse] {
        eclipses.filter { isVisible($0, from: places) }
    }

    /// The place with the best view of `e` (preferring visible places nearest greatest eclipse).
    public static func bestPoint(for e: Eclipse, among places: [LatLon]) -> LatLon {
        guard places.count > 1 else { return places.first ?? e.point }
        let centerZ = zenith(e.point)
        let ordered = places.map { ($0, dot(zenith($0), centerZ)) }.sorted { $0.1 > $1.1 }.map(\.0)
        return ordered.first { isVisible(e, from: [$0]) } ?? ordered[0]
    }

    // MARK: - Timing

    public enum ContactKind: String, Sendable { case p1, u1, u2, greatest, u3, u4, p4 }

    public struct Contact: Sendable {
        public let kind: ContactKind
        public let timeMs: Int64
    }

    /// Global contacts of a solar eclipse: penumbra and umbra first and last touching Earth.
    public static func solarContacts(near: Int64) -> [Contact] {
        func shadowAt(_ t: Int64) -> Shadow { shadow(Ephemeris.at(t)) }
        let greatest = minimize(near - hour, near + hour) { abs(shadowAt($0).gamma) }
        return contacts(around: greatest, [
            (.p1, .p4, 5 * hour, { shadowAt($0).penumbraMargin }),
            (.u1, .u4, 3 * hour, { shadowAt($0).umbraMargin })
        ])
    }

    /// Contacts of a lunar eclipse with the penumbra (P), umbra (U1, U4) and totality (U2, U3).
    public static func lunarContacts(near: Int64) -> [Contact] {
        func shadowAt(_ t: Int64) -> LunarShadow { lunarShadow(Ephemeris.at(t)) }
        let greatest = minimize(near - hour, near + hour) { shadowAt($0).offset }
        let r = Ephemeris.moonRadius
        return contacts(around: greatest, [
            (.p1, .p4, 5 * hour, { let s = shadowAt($0); return s.offset - s.penumbraRadius - r }),
            (.u1, .u4, 5 * hour, { let s = shadowAt($0); return s.offset - s.umbraRadius - r }),
            (.u2, .u3, 5 * hour, { let s = shadowAt($0); return s.offset - s.umbraRadius + r })
        ])
    }

    private static func contacts(
        around greatest: Int64,
        _ phases: [(first: ContactKind, last: ContactKind, reach: Int64, margin: (Int64) -> Double)]
    ) -> [Contact] {
        var out = [Contact(kind: .greatest, timeMs: greatest)]
        for phase in phases where phase.margin(greatest) < 0 {
            if let t = root(greatest - phase.reach, greatest, phase.margin) { out.append(Contact(kind: phase.first, timeMs: t)) }
            if let t = root(greatest, greatest + phase.reach, phase.margin) { out.append(Contact(kind: phase.last, timeMs: t)) }
        }
        return out.sorted { $0.timeMs < $1.timeMs }
    }

    /// Smooth playback speed (min/s) around a solar eclipse's peak. Begins easing down from 5 min/s
    /// at the same ±15% of (U4 - U1) boundary (±15 min for partial-only eclipses), holds 1 min/s
    /// across the inner peak core, and eases smoothly back to 5 min/s symmetrically.
    public static func solarPeakSpeed(_ contacts: [Contact], _ timeMs: Int64, center: Int64? = nil) -> Double {
        guard let greatest = contacts.time(.greatest) else { return 5 }
        var halfWindow = Double(15 * minute)
        if let u1 = contacts.time(.u1), let u4 = contacts.time(.u4) { halfWindow = Double(u4 - u1) * 0.15 }
        if halfWindow <= 0 { return 5 }
        let d = Double(abs(timeMs - (center ?? greatest))) / halfWindow
        if d >= 1 { return 5 }
        let core = 0.35
        if d <= core { return 1 }
        let u = (d - core) / (1 - core)
        return 1 + 4 * (u * u * (3 - 2 * u))
    }

    /// True inside the solar peak slowdown window (where `solarPeakSpeed` eases below 5 min/s).
    public static func isSolarPeak(_ contacts: [Contact], _ timeMs: Int64, center: Int64? = nil) -> Bool {
        solarPeakSpeed(contacts, timeMs, center: center) < 5
    }

    /// What one place sees during a solar eclipse. Contacts are nil when that phase does not happen
    /// there; the Sun may be below the horizon for some.
    public struct LocalCircumstances: Sendable {
        public var partialBegin: Int64?
        public var centralBegin: Int64?
        public var maximum: Int64?
        public var centralEnd: Int64?
        public var partialEnd: Int64?
        public var maxObscuration = 0.0
        public var maxMagnitude = 0.0
        public var sunAltitudeAtMaxDeg = 0.0
        public var total = false

        public var seen: Bool { maximum != nil }
        public var centralDurationMs: Int64? {
            guard let centralBegin, let centralEnd else { return nil }
            return centralEnd - centralBegin
        }
    }

    public static func localSolar(_ startMs: Int64, _ endMs: Int64, _ place: LatLon) -> LocalCircumstances {
        func view(_ t: Int64) -> SolarView { solarView(Ephemeris.at(t), place) }
        func outer(_ t: Int64) -> Double { view(t).outerMargin }
        func inner(_ t: Int64) -> Double { view(t).innerMargin }
        var best = startMs
        var bestValue = Double.greatestFiniteMagnitude
        for t in stride(from: startMs, through: endMs, by: Int(minute)) {
            let v = outer(t)
            if v < bestValue { bestValue = v; best = t }
        }
        if bestValue >= 0 { return LocalCircumstances() }
        let maximum = minimize(best - minute, best + minute) { view($0).separation }
        let atMax = view(maximum)
        let begin = root(startMs, maximum, outer)
        let end = root(maximum, endMs, outer)
        let central = inner(maximum) < 0
        return LocalCircumstances(
            partialBegin: begin,
            centralBegin: central ? root(begin ?? startMs, maximum, inner) : nil,
            maximum: maximum,
            centralEnd: central ? root(maximum, end ?? endMs, inner) : nil,
            partialEnd: end,
            maxObscuration: atMax.obscuration,
            maxMagnitude: atMax.magnitude,
            sunAltitudeAtMaxDeg: atMax.sunAltitudeDeg,
            total: central && atMax.moonRadius >= atMax.sunRadius
        )
    }

    // MARK: - Path

    /// One sample of the path of totality or annularity and its width across the track.
    public struct PathSample: Sendable {
        public let timeMs: Int64
        public let center: LatLon
        public let limitA: LatLon
        public let limitB: LatLon
        public let widthKm: Double
    }

    /// The path of totality or annularity, sampled every `step` ms from `startMs` to `endMs` inclusive.
    public static func centralPath(_ startMs: Int64, _ endMs: Int64, step: Int64 = 60_000) -> [PathSample] {
        let track = BodyTrack(startMs - pathWindow - minute, endMs + pathWindow + minute)
        var out: [PathSample] = []
        var t = startMs
        while true {
            if let sample = pathSample(t, track) { out.append(sample) }
            if t >= endMs { return out }
            t = min(t + step, endMs)
        }
    }

    /// The path's two edges across the track at `t`. A place is inside the path if the umbra covers
    /// it at some moment while the Sun is up, so each edge is where that stops being true along the
    /// line through the shadow's centre, perpendicular to its motion. Near Earth's limb the footprint
    /// is a long oval that stretches and turns as it moves, so its outline at a single instant would
    /// not give the edge of the swept path.
    private static func pathSample(_ t: Int64, _ track: BodyTrack) -> PathSample? {
        let bodies = track.at(t)
        // Only while the shadow's axis meets the ground: in the first and last minutes, when just
        // the umbra's edge touches Earth, there is no centre to measure across from.
        guard let hit = axisHit(bodies.moon, unit(bodies.moon - bodies.sun)) else { return nil }
        let anchor = unit(hit)
        let travel = unit(anchorOf(track.at(t + 30_000))) - unit(anchorOf(track.at(t - 30_000)))
        if length(travel) < 1e-9 { return nil }
        let across = unit(cross(anchor, travel))
        func point(_ d: Double) -> Vec3 { anchor * cos(d) + across * sin(d) }
        // Most negative margin into the umbra while the Sun is up, over the shadow's pass near t.
        func deepest(_ q: Vec3) -> Double {
            let place = latLon(of: q)
            func margin(_ tt: Int64) -> Double {
                let v = solarView(track.at(tt), place)
                return v.sunAltitudeDeg < -0.5 ? 1 : v.innerMargin
            }
            var best = t
            var bestValue = margin(t)
            for tt in stride(from: t - pathWindow, through: t + pathWindow, by: Int(minute)) {
                let m = margin(tt)
                if m < bestValue { bestValue = m; best = tt }
            }
            return bestValue < 0 ? bestValue : margin(minimize(best - minute, best + minute, margin))
        }
        if deepest(anchor) >= 0 { return nil }
        func reach(_ sign: Double) -> Double {
            var lo = 0.0, hi = 0.005
            while hi < 1 && deepest(point(sign * hi)) < 0 { lo = hi; hi *= 2 }
            for _ in 0..<20 {
                let mid = 0.5 * (lo + hi)
                if deepest(point(sign * mid)) < 0 { lo = mid } else { hi = mid }
            }
            return 0.5 * (lo + hi)
        }
        let dA = reach(1)
        let dB = reach(-1)
        return PathSample(timeMs: t, center: latLon(of: hit), limitA: latLon(of: point(dA)),
                          limitB: latLon(of: point(-dB)), widthKm: (dA + dB) * Ephemeris.earthRadiusKm)
    }

    /// How far from an instant the umbra may still be passing a point across the track (long ovals at the limb).
    private static let pathWindow: Int64 = 20 * 60_000

    /// Sun and Moon positions precomputed once a minute and interpolated quadratically: the path
    /// search asks for thousands of instants, and the interpolation error is about a kilometre.
    private struct BodyTrack {
        private let startMs: Int64
        private let bodies: [Bodies]

        init(_ startMs: Int64, _ endMs: Int64) {
            self.startMs = startMs
            bodies = (0...((endMs - startMs) / minute + 2)).map { Ephemeris.at(startMs + $0 * minute) }
        }

        func at(_ t: Int64) -> Bodies {
            let x = (Double(t - startMs) / Double(minute)).clamped(0, Double(bodies.count - 1))
            let i = Int(x).clamped(1, bodies.count - 2)
            let f = x - Double(i)
            // Quadratic through the samples at i-1, i, i+1.
            let w0 = 0.5 * f * (f - 1), w1 = 1 - f * f, w2 = 0.5 * f * (f + 1)
            func mix(_ body: KeyPath<Bodies, Vec3>) -> Vec3 {
                let before = bodies[i - 1][keyPath: body] * w0
                let here = bodies[i][keyPath: body] * w1
                return before + here + bodies[i + 1][keyPath: body] * w2
            }
            return Bodies(timeMs: t, sun: mix(\.sun), moon: mix(\.moon))
        }
    }

    private static func anchorOf(_ b: Bodies) -> Vec3 {
        let axis = unit(b.moon - b.sun)
        return axisHit(b.moon, axis) ?? b.moon - axis * dot(b.moon, axis)
    }

    // MARK: - Solvers

    /// Golden-section search for the minimum of `f` in [a, b], to one second.
    static func minimize(_ a: Int64, _ b: Int64, _ f: (Int64) -> Double) -> Int64 {
        let g = (5.0.squareRoot() - 1) / 2
        var lo = Double(a), hi = Double(b)
        var x1 = hi - g * (hi - lo), x2 = lo + g * (hi - lo)
        var f1 = f(Int64(x1)), f2 = f(Int64(x2))
        while hi - lo > 1000 {
            if f1 < f2 {
                hi = x2; x2 = x1; f2 = f1
                x1 = hi - g * (hi - lo); f1 = f(Int64(x1))
            } else {
                lo = x1; x1 = x2; f1 = f2
                x2 = lo + g * (hi - lo); f2 = f(Int64(x2))
            }
        }
        return Int64((lo + hi) / 2)
    }

    /// Where `f` changes sign between `a` and `b`, to one second, or nil if it does not. The interval
    /// is scanned in ten-minute steps from the end where `f` is negative, so the crossing nearest
    /// that end is found.
    static func root(_ a: Int64, _ b: Int64, _ f: (Int64) -> Double) -> Int64? {
        let inside: Int64
        if f(a) < 0 { inside = a } else if f(b) < 0 { inside = b } else { return nil }
        let outside = inside == a ? b : a
        if f(outside) < 0 { return nil }
        var lo: Int64
        var hi = inside
        repeat {
            lo = hi
            hi = outside > inside ? min(hi + 10 * minute, outside) : max(hi - 10 * minute, outside)
        } while hi != outside && f(hi) < 0
        while abs(hi - lo) > 1000 {
            let mid = (lo + hi) / 2
            if f(mid) < 0 { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }
}

extension [EclipseGeometry.Contact] {
    /// When a phase happens, or nil if this eclipse does not have it.
    public func time(_ kind: EclipseGeometry.ContactKind) -> Int64? {
        first { $0.kind == kind }?.timeMs
    }
}
