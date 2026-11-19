package com.globe.app.eclipse

import com.globe.app.astro.Ephemeris
import com.globe.app.astro.Ephemeris.Bodies
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Real-scale Sun–Earth–Moon geometry for exploring eclipses.
 *
 * Everything is measured in Earth equatorial radii in the app's Earth frame
 * (see [Ephemeris]). The scene draws the Moon and Sun much closer than they
 * are; eclipse shading uses these true distances instead, so shadows land
 * where they really fall. The GLSL in the Earth and Moon shaders mirrors
 * [discOverlap], [solarView] and [lunarLight].
 */
object EclipseGeometry {

    /** Earth's shadow is enlarged by the atmosphere: Danjon's 1/85, as in NASA's eclipse canon. */
    const val EARTH_SHADOW_RADIUS = 6371.0 * (1.0 + 1.0 / 85.0) / Ephemeris.EARTH_RADIUS_KM

    private const val E2 = 1.0 - Ephemeris.EARTH_POLAR_RADIUS * Ephemeris.EARTH_POLAR_RADIUS

    // ---------------------------------------------------------------- shared

    /**
     * Fraction of the area of a disc of angular radius [r1] covered by a disc of
     * radius [r2] whose centre is [d] away. Used for the Moon over the Sun and
     * for the Earth over the Sun as seen from the Moon.
     */
    fun discOverlap(r1: Double, r2: Double, d: Double): Double {
        if (d >= r1 + r2) return 0.0
        if (d <= abs(r1 - r2)) return if (r2 >= r1) 1.0 else (r2 * r2) / (r1 * r1)
        val a1 = r1 * r1 * acos(((d * d + r1 * r1 - r2 * r2) / (2 * d * r1)).coerceIn(-1.0, 1.0))
        val a2 = r2 * r2 * acos(((d * d + r2 * r2 - r1 * r1) / (2 * d * r2)).coerceIn(-1.0, 1.0))
        val k = sqrt(max(0.0, (-d + r1 + r2) * (d + r1 - r2) * (d - r1 + r2) * (d + r1 + r2)))
        return ((a1 + a2 - 0.5 * k) / (PI * r1 * r1)).coerceIn(0.0, 1.0)
    }

    /** Angle between two directions, accurate for the tiny angles eclipses need. */
    fun separation(a: DoubleArray, b: DoubleArray): Double {
        val ua = unit(a)
        val ub = unit(b)
        val dx = ua[0] - ub[0]; val dy = ua[1] - ub[1]; val dz = ua[2] - ub[2]
        return 2.0 * asin((0.5 * sqrt(dx * dx + dy * dy + dz * dz)).coerceAtMost(1.0))
    }

    // -------------------------------------------------------------- observer

    /** A place on the WGS 84 ellipsoid (geodetic latitude, east longitude), app frame. */
    fun surfacePoint(latDeg: Double, lonDeg: Double): DoubleArray {
        val lat = Math.toRadians(latDeg)
        val lon = Math.toRadians(lonDeg)
        val n = 1.0 / sqrt(1.0 - E2 * sin(lat) * sin(lat))
        val x = n * cos(lat) * cos(lon)
        val y = n * cos(lat) * sin(lon)
        val z = n * (1.0 - E2) * sin(lat)
        return doubleArrayOf(-x, z, y)
    }

    /** Local vertical (geodetic) at a place, app frame. */
    fun zenith(latDeg: Double, lonDeg: Double): DoubleArray {
        val lat = Math.toRadians(latDeg)
        val lon = Math.toRadians(lonDeg)
        return doubleArrayOf(-cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
    }

    /** Geodetic latitude and east longitude, in degrees, of a point on the ellipsoid. */
    fun latLonOf(p: DoubleArray): DoubleArray {
        val x = -p[0]; val y = p[2]; val z = p[1]
        val lat = Math.toDegrees(atan2(z, (1.0 - E2) * sqrt(x * x + y * y)))
        val lon = Math.toDegrees(atan2(y, x))
        return doubleArrayOf(lat, lon)
    }

    // ----------------------------------------------------------------- solar

    /**
     * The Sun and Moon as seen from one place, for the sky close-up.
     * Offsets are in radians on the sky, centred on the Sun, zenith up and
     * west to the right (as you see them facing the Sun).
     */
    class SolarView(
        val obscuration: Double,
        val magnitude: Double,
        val sunRadius: Double,
        val moonRadius: Double,
        val moonX: Double,
        val moonY: Double,
        val separation: Double,
        val sunAltitudeDeg: Double
    ) {
        val isTotal: Boolean get() = moonRadius >= sunRadius && separation <= moonRadius - sunRadius
        val isAnnular: Boolean get() = moonRadius < sunRadius && separation <= sunRadius - moonRadius
    }

    fun solarView(bodies: Bodies, latDeg: Double, lonDeg: Double): SolarView {
        val p = surfacePoint(latDeg, lonDeg)
        val up = zenith(latDeg, lonDeg)
        val toSun = sub(bodies.sun, p)
        val toMoon = sub(bodies.moon, p)
        val rs = asin(Ephemeris.SUN_RADIUS / length(toSun))
        val rm = asin(Ephemeris.MOON_RADIUS / length(toMoon))
        val sep = separation(toSun, toMoon)
        val s = unit(toSun)
        val m = unit(toMoon)
        // Sky frame around the Sun: "up" toward the zenith, "right" = forward × up.
        var skyUp = sub(up, scale(s, dot(up, s)))
        if (length(skyUp) < 1e-9) skyUp = sub(doubleArrayOf(0.0, 1.0, 0.0), scale(s, s[1]))
        skyUp = unit(skyUp)
        val right = cross(s, skyUp)
        val rel = sub(m, s)
        return SolarView(
            obscuration = discOverlap(rs, rm, sep),
            magnitude = max(0.0, (rs + rm - sep) / (2 * rs)),
            sunRadius = rs,
            moonRadius = rm,
            moonX = dot(rel, right),
            moonY = dot(rel, skyUp),
            separation = sep,
            sunAltitudeDeg = Math.toDegrees(asin(dot(s, up).coerceIn(-1.0, 1.0)))
        )
    }

    /**
     * The Moon's shadow on the fundamental plane (through Earth's centre,
     * perpendicular to the shadow axis).
     *
     * @property gamma signed distance of the axis from Earth's centre, Earth radii, north positive
     * @property penumbraRadius penumbra radius on the plane
     * @property umbraRadius umbra radius on the plane; negative means antumbra (annular)
     * @property center geodetic lat/lon where the axis meets the surface, or null if it misses
     */
    class Shadow(
        val gamma: Double,
        val penumbraRadius: Double,
        val umbraRadius: Double,
        val center: DoubleArray?,
        val umbraAtCenter: Double
    ) {
        val touchesEarth: Boolean get() = abs(gamma) < 1.0 + penumbraRadius
        val umbraTouchesEarth: Boolean get() = abs(gamma) < 1.0 + abs(umbraRadius)
    }

    fun shadow(bodies: Bodies): Shadow {
        val sm = sub(bodies.moon, bodies.sun)
        val distSM = length(sm)
        val u = scale(sm, 1.0 / distSM)
        val s0 = -dot(bodies.moon, u)
        val closest = add(bodies.moon, scale(u, s0))
        val gammaAbs = length(closest)
        val north = sub(doubleArrayOf(0.0, 1.0, 0.0), scale(u, u[1]))
        val gamma = if (dot(closest, north) >= 0) gammaAbs else -gammaAbs
        val tanP = (Ephemeris.SUN_RADIUS + Ephemeris.MOON_RADIUS) / distSM
        val tanU = (Ephemeris.SUN_RADIUS - Ephemeris.MOON_RADIUS) / distSM
        val hit = axisHit(bodies.moon, u)
        val sHit = hit?.let { length(sub(it, bodies.moon)) } ?: s0
        return Shadow(
            gamma = gamma,
            penumbraRadius = Ephemeris.MOON_RADIUS + s0 * tanP,
            umbraRadius = Ephemeris.MOON_RADIUS - s0 * tanU,
            center = hit?.let { latLonOf(it) },
            umbraAtCenter = Ephemeris.MOON_RADIUS - sHit * tanU
        )
    }

    /** First intersection of the line [origin] + s·[dir] with the ellipsoid, or null. */
    private fun axisHit(origin: DoubleArray, dir: DoubleArray): DoubleArray? {
        val k = 1.0 / Ephemeris.EARTH_POLAR_RADIUS
        // Stretch the polar axis so the ellipsoid becomes the unit sphere.
        val o = doubleArrayOf(origin[0], origin[1] * k, origin[2])
        val d = doubleArrayOf(dir[0], dir[1] * k, dir[2])
        val a = dot(d, d)
        val b = 2 * dot(o, d)
        val c = dot(o, o) - 1.0
        val disc = b * b - 4 * a * c
        if (disc < 0) return null
        val s = (-b - sqrt(disc)) / (2 * a)
        if (s < 0) return null
        return doubleArrayOf(o[0] + s * d[0], (o[1] + s * d[1]) / k, o[2] + s * d[2])
    }

    // ----------------------------------------------------------------- lunar

    /**
     * The Moon inside Earth's shadow, on a plane at the Moon's distance.
     * [moonX] and [moonY] place the Moon's centre relative to the shadow axis
     * as seen from Earth with celestial north up (Earth radii).
     */
    class LunarShadow(
        val moonX: Double,
        val moonY: Double,
        val umbraRadius: Double,
        val penumbraRadius: Double
    ) {
        val offset: Double get() = sqrt(moonX * moonX + moonY * moonY)
        val moonRadius: Double get() = Ephemeris.MOON_RADIUS
        val umbralMagnitude: Double get() = (umbraRadius + moonRadius - offset) / (2 * moonRadius)
        val penumbralMagnitude: Double get() = (penumbraRadius + moonRadius - offset) / (2 * moonRadius)
        val touchesPenumbra: Boolean get() = penumbralMagnitude > 0
    }

    fun lunarShadow(bodies: Bodies): LunarShadow {
        val sunDist = length(bodies.sun)
        val axis = scale(bodies.sun, -1.0 / sunDist)
        val z = dot(bodies.moon, axis)
        val rel = sub(bodies.moon, scale(axis, z))
        val up = unit(sub(doubleArrayOf(0.0, 1.0, 0.0), scale(axis, axis[1])))
        val right = cross(axis, up)
        return LunarShadow(
            moonX = dot(rel, right),
            moonY = dot(rel, up),
            umbraRadius = EARTH_SHADOW_RADIUS - z * (Ephemeris.SUN_RADIUS - EARTH_SHADOW_RADIUS) / sunDist,
            penumbraRadius = EARTH_SHADOW_RADIUS + z * (Ephemeris.SUN_RADIUS + EARTH_SHADOW_RADIUS) / sunDist
        )
    }

    /** Fraction of the Sun visible from a point (Earth radii, app frame), with Earth in the way. */
    fun lunarLight(bodies: Bodies, point: DoubleArray): Double {
        val toSun = sub(bodies.sun, point)
        val toEarth = scale(point, -1.0)
        val rs = asin(Ephemeris.SUN_RADIUS / length(toSun))
        val re = asin((EARTH_SHADOW_RADIUS / length(toEarth)).coerceAtMost(1.0))
        return 1.0 - discOverlap(rs, re, separation(toSun, toEarth))
    }

    /** Altitude of the Moon above the horizon at a place, degrees (geometric). */
    fun moonAltitudeDeg(bodies: Bodies, latDeg: Double, lonDeg: Double): Double {
        val toMoon = unit(sub(bodies.moon, surfacePoint(latDeg, lonDeg)))
        return Math.toDegrees(asin(dot(toMoon, zenith(latDeg, lonDeg)).coerceIn(-1.0, 1.0)))
    }

    // ---------------------------------------------------------------- timing

    enum class ContactKind { P1, U1, U2, GREATEST, U3, U4, P4 }

    class Contact(val kind: ContactKind, val timeMs: Long)

    /** Global contacts of a solar eclipse: penumbra and umbra first and last touching Earth. */
    fun solarContacts(nearMs: Long): List<Contact> {
        val greatest = minimize(nearMs - HOUR, nearMs + HOUR) { abs(shadow(Ephemeris.at(it)).gamma) }
        val out = mutableListOf(Contact(ContactKind.GREATEST, greatest))
        val pen = { t: Long -> shadow(Ephemeris.at(t)).let { abs(it.gamma) - 1.0 - it.penumbraRadius } }
        val umb = { t: Long -> shadow(Ephemeris.at(t)).let { abs(it.gamma) - 1.0 - abs(it.umbraRadius) } }
        if (pen(greatest) < 0) {
            root(greatest - 5 * HOUR, greatest, pen)?.let { out += Contact(ContactKind.P1, it) }
            root(greatest, greatest + 5 * HOUR, pen)?.let { out += Contact(ContactKind.P4, it) }
        }
        if (umb(greatest) < 0) {
            root(greatest - 3 * HOUR, greatest, umb)?.let { out += Contact(ContactKind.U1, it) }
            root(greatest, greatest + 3 * HOUR, umb)?.let { out += Contact(ContactKind.U4, it) }
        }
        return out.sortedBy { it.timeMs }
    }

    /** Contacts of a lunar eclipse with the penumbra (P), umbra (U1, U4) and totality (U2, U3). */
    fun lunarContacts(nearMs: Long): List<Contact> {
        val greatest = minimize(nearMs - HOUR, nearMs + HOUR) { lunarShadow(Ephemeris.at(it)).offset }
        val out = mutableListOf(Contact(ContactKind.GREATEST, greatest))
        val r = Ephemeris.MOON_RADIUS
        val conditions = listOf(
            Triple(ContactKind.P1, ContactKind.P4) { s: LunarShadow -> s.offset - s.penumbraRadius - r },
            Triple(ContactKind.U1, ContactKind.U4) { s: LunarShadow -> s.offset - s.umbraRadius - r },
            Triple(ContactKind.U2, ContactKind.U3) { s: LunarShadow -> s.offset - s.umbraRadius + r }
        )
        for ((first, last, f) in conditions) {
            val g = { t: Long -> f(lunarShadow(Ephemeris.at(t))) }
            if (g(greatest) >= 0) continue
            root(greatest - 5 * HOUR, greatest, g)?.let { out += Contact(first, it) }
            root(greatest, greatest + 5 * HOUR, g)?.let { out += Contact(last, it) }
        }
        return out.sortedBy { it.timeMs }
    }

    /**
     * What one place sees during a solar eclipse. Contacts are null when that
     * phase does not happen there; the Sun may be below the horizon for some.
     */
    class LocalCircumstances(
        val partialBegin: Long?,
        val centralBegin: Long?,
        val maximum: Long?,
        val centralEnd: Long?,
        val partialEnd: Long?,
        val maxObscuration: Double,
        val maxMagnitude: Double,
        val sunAltitudeAtMaxDeg: Double,
        val total: Boolean
    ) {
        val seen: Boolean get() = maximum != null
        val centralDurationMs: Long? get() = if (centralBegin != null && centralEnd != null) centralEnd - centralBegin else null
    }

    fun localSolar(startMs: Long, endMs: Long, latDeg: Double, lonDeg: Double): LocalCircumstances {
        val view = { t: Long -> solarView(Ephemeris.at(t), latDeg, lonDeg) }
        val outer = { t: Long -> view(t).let { it.separation - it.sunRadius - it.moonRadius } }
        val step = MINUTE
        var best = Long.MIN_VALUE
        var bestValue = Double.MAX_VALUE
        var t = startMs
        while (t <= endMs) {
            val v = outer(t)
            if (v < bestValue) { bestValue = v; best = t }
            t += step
        }
        if (bestValue >= 0) return LocalCircumstances(null, null, null, null, null, 0.0, 0.0, 0.0, false)
        val maximum = minimize(best - step, best + step) { view(it).separation }
        val atMax = view(maximum)
        val begin = root(startMs, maximum, outer)
        val end = root(maximum, endMs, outer)
        val inner = { t2: Long -> view(t2).let { it.separation - abs(it.moonRadius - it.sunRadius) } }
        val central = inner(maximum) < 0
        return LocalCircumstances(
            partialBegin = begin,
            centralBegin = if (central) root(begin ?: startMs, maximum, inner) else null,
            maximum = maximum,
            centralEnd = if (central) root(maximum, end ?: endMs, inner) else null,
            partialEnd = end,
            maxObscuration = atMax.obscuration,
            maxMagnitude = atMax.magnitude,
            sunAltitudeAtMaxDeg = atMax.sunAltitudeDeg,
            total = central && atMax.moonRadius >= atMax.sunRadius
        )
    }

    // ------------------------------------------------------------------ path

    /** One sample of the central path: centre line and the two limits (lat/lon degrees). */
    class PathSample(val timeMs: Long, val center: DoubleArray, val limitA: DoubleArray?, val limitB: DoubleArray?)

    /** The path of totality or annularity, sampled once a minute between [startMs] and [endMs]. */
    fun centralPath(startMs: Long, endMs: Long, stepMs: Long = MINUTE): List<PathSample> {
        val out = ArrayList<PathSample>()
        var t = startMs
        while (t <= endMs) {
            centerPoint(t)?.let { c ->
                val before = centerPoint(t - 30_000L)
                val after = centerPoint(t + 30_000L)
                val limits = if (before != null && after != null) limits(t, c, sub(after, before)) else null
                out += PathSample(t, latLonOf(c), limits?.first, limits?.second)
            }
            t += stepMs
        }
        return out
    }

    private fun centerPoint(t: Long): DoubleArray? {
        val b = Ephemeris.at(t)
        return axisHit(b.moon, unit(sub(b.moon, b.sun)))
    }

    private fun limits(t: Long, center: DoubleArray, track: DoubleArray): Pair<DoubleArray, DoubleArray>? {
        val bodies = Ephemeris.at(t)
        val c = unit(center)
        val perp = unit(cross(c, track))
        val edge = { theta: Double ->
            val q = add(scale(c, cos(theta)), scale(perp, sin(theta)))
            val ll = latLonOf(q)
            solarView(bodies, ll[0], ll[1]).let { it.separation - abs(it.moonRadius - it.sunRadius) }
        }
        val side = { sign: Double ->
            val maxTheta = 0.2
            if (edge(sign * maxTheta) <= 0) null
            else {
                var lo = 0.0; var hi = maxTheta
                repeat(40) { val mid = 0.5 * (lo + hi); if (edge(sign * mid) < 0) lo = mid else hi = mid }
                val theta = sign * 0.5 * (lo + hi)
                latLonOf(add(scale(c, cos(theta)), scale(perp, sin(theta))))
            }
        }
        val a = side(1.0) ?: return null
        val b = side(-1.0) ?: return null
        return a to b
    }

    // --------------------------------------------------------------- solvers

    private const val MINUTE = 60_000L
    private const val HOUR = 3_600_000L

    /** Golden-section search for the minimum of [f] in [a, b], to one second. */
    fun minimize(a: Long, b: Long, f: (Long) -> Double): Long {
        val g = (sqrt(5.0) - 1) / 2
        var lo = a.toDouble(); var hi = b.toDouble()
        var x1 = hi - g * (hi - lo); var x2 = lo + g * (hi - lo)
        var f1 = f(x1.toLong()); var f2 = f(x2.toLong())
        while (hi - lo > 1000) {
            if (f1 < f2) { hi = x2; x2 = x1; f2 = f1; x1 = hi - g * (hi - lo); f1 = f(x1.toLong()) }
            else { lo = x1; x1 = x2; f1 = f2; x2 = lo + g * (hi - lo); f2 = f(x2.toLong()) }
        }
        return ((lo + hi) / 2).toLong()
    }

    /**
     * Where [f] changes sign between [a] and [b], to one second, or null if it
     * does not. The interval is scanned in ten-minute steps from the end where
     * [f] is negative, so the crossing nearest that end is found.
     */
    fun root(a: Long, b: Long, f: (Long) -> Double): Long? {
        val inside = when { f(a) < 0 -> a; f(b) < 0 -> b; else -> return null }
        val outside = if (inside == a) b else a
        if (f(outside) < 0) return null
        val step = if (outside > inside) 10 * MINUTE else -10 * MINUTE
        var lo: Long
        var hi = inside
        do {
            lo = hi
            hi = if (step > 0) min(hi + step, outside) else max(hi + step, outside)
        } while (hi != outside && f(hi) < 0)
        while (abs(hi - lo) > 1000) {
            val mid = (lo + hi) / 2
            if (f(mid) < 0) lo = mid else hi = mid
        }
        return (lo + hi) / 2
    }

    // ------------------------------------------------------------ vector ops

    internal fun dot(a: DoubleArray, b: DoubleArray) = a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
    internal fun length(a: DoubleArray) = sqrt(dot(a, a))
    internal fun sub(a: DoubleArray, b: DoubleArray) = doubleArrayOf(a[0] - b[0], a[1] - b[1], a[2] - b[2])
    internal fun add(a: DoubleArray, b: DoubleArray) = doubleArrayOf(a[0] + b[0], a[1] + b[1], a[2] + b[2])
    internal fun scale(a: DoubleArray, k: Double) = doubleArrayOf(a[0] * k, a[1] * k, a[2] * k)
    internal fun unit(a: DoubleArray) = scale(a, 1.0 / length(a))
    internal fun cross(a: DoubleArray, b: DoubleArray) = doubleArrayOf(
        a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]
    )

}
