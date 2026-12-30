import CAstronomy
import Foundation

/// Precise geocentric Sun and Moon positions from Astronomy Engine (VSOP87 and a
/// truncated ELP lunar theory, both well under an arcminute). Port of `astro/Ephemeris.kt`.
///
/// Vectors are in the app's Earth frame (see `Vec3`) and measured in Earth equatorial
/// radii, so the real distances are kept for eclipse geometry.
public enum Ephemeris {
    public static let earthRadiusKm = 6378.1366
    /// NASA eclipse canon value (959.63" at 1 AU).
    public static let sunRadius = 696_000.0 / earthRadiusKm
    public static let moonRadius = 1737.4 / earthRadiusKm
    /// Earth's polar radius in equatorial radii (WGS 84 flattening).
    public static let earthPolarRadius = 1.0 - 1.0 / 298.257223563

    private static let au = KM_PER_AU / earthRadiusKm
    /// 2000-01-01 12:00 UTC, the library's day zero.
    private static let j2000Ms: Int64 = 946_728_000_000

    public struct Bodies: Sendable {
        public let timeMs: Int64
        public let sun: Vec3
        public let moon: Vec3
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var last: Bodies?

        func get(_ timeMs: Int64) -> Bodies? {
            lock.lock(); defer { lock.unlock() }
            return last?.timeMs == timeMs ? last : nil
        }

        func set(_ bodies: Bodies) {
            lock.lock(); defer { lock.unlock() }
            last = bodies
        }
    }

    private static let cache = Cache()

    /// Sun and Moon for one UTC instant. The latest result is cached, since every renderer
    /// asks for the same frame time.
    public static func at(_ timeMs: Int64) -> Bodies {
        if let hit = cache.get(timeMs) { return hit }
        var time = Astronomy_TimeFromDays(Double(timeMs - j2000Ms) / 86_400_000.0)
        let toDate = Astronomy_Rotation_EQJ_EQD(&time)
        let sun = Astronomy_RotateVector(toDate, Astronomy_GeoVector(BODY_SUN, time, ABERRATION))
        let moon = Astronomy_RotateVector(toDate, Astronomy_GeoMoon(time))
        let gast = radians(Astronomy_SiderealTime(&time) * 15.0)
        let bodies = Bodies(timeMs: timeMs, sun: earthFixed(sun, gast), moon: earthFixed(moon, gast))
        cache.set(bodies)
        return bodies
    }

    /// Equator-of-date AU vector to the app frame, in Earth radii.
    private static func earthFixed(_ v: astro_vector_t, _ gast: Double) -> Vec3 {
        let c = cos(gast), s = sin(gast)
        return Vec3(-(c * v.x + s * v.y), v.z, -s * v.x + c * v.y) * au
    }

    /// Unit direction from Earth toward the Sun.
    public static func sunDirection(_ timeMs: Int64) -> SIMD3<Float> { SIMD3<Float>(unit(at(timeMs).sun)) }
    /// Unit direction from Earth's centre toward the Moon.
    public static func moonDirection(_ timeMs: Int64) -> SIMD3<Float> { SIMD3<Float>(unit(at(timeMs).moon)) }
}
