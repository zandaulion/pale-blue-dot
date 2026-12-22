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

    /** Start, greatest, and end instants defining where a lunar eclipse is visible on Earth. */
    class LunarVisibilityWindow(
        val startMs: Long,
        val midMs: Long,
        val endMs: Long,
        val umbral: Boolean
    )

    /** Uses U1..U4 for umbral (total/partial) eclipses, and P1..P4 for penumbral eclipses. */
    fun lunarVisibilityWindow(contacts: List<Contact>): LunarVisibilityWindow {
        val byKind = contacts.associateBy { it.kind }
        val mid = byKind[ContactKind.GREATEST]?.timeMs ?: contacts[contacts.size / 2].timeMs
        val u1 = byKind[ContactKind.U1]?.timeMs
        val u4 = byKind[ContactKind.U4]?.timeMs
        if (u1 != null && u4 != null) return LunarVisibilityWindow(u1, mid, u4, umbral = true)
        val p1 = byKind[ContactKind.P1]?.timeMs ?: contacts.first().timeMs
        val p4 = byKind[ContactKind.P4]?.timeMs ?: contacts.last().timeMs
        return LunarVisibilityWindow(p1, mid, p4, umbral = false)
    }

    /** Whether a place on Earth sees all, part (at moonrise or moonset), or none of a lunar eclipse. */
    enum class LunarLocalVisibility { ALL, RISING, SETTING, PARTIAL, NONE }

    fun localLunar(contacts: List<Contact>, latDeg: Double, lonDeg: Double): LunarLocalVisibility {
        val w = lunarVisibilityWindow(contacts)
        val upStart = moonAltitudeDeg(Ephemeris.at(w.startMs), latDeg, lonDeg) >= -0.5
        val upMid = moonAltitudeDeg(Ephemeris.at(w.midMs), latDeg, lonDeg) >= -0.5
        val upEnd = moonAltitudeDeg(Ephemeris.at(w.endMs), latDeg, lonDeg) >= -0.5
        return when {
            upStart && upMid && upEnd -> LunarLocalVisibility.ALL
            !upStart && !upMid && !upEnd -> LunarLocalVisibility.NONE
            !upStart && upEnd -> LunarLocalVisibility.RISING
            upStart && !upEnd -> LunarLocalVisibility.SETTING
            else -> LunarLocalVisibility.PARTIAL
        }
    }

    /** Fast visibility test for a lunar eclipse from one place (umbral if partial/total, else penumbral). */
    fun isLunarVisibleFrom(e: EclipseCatalog.Eclipse, latDeg: Double, lonDeg: Double): Boolean {
        val cosD = dot(zenith(latDeg, lonDeg), zenith(e.lat, e.lon))
        if (cosD > 0.57) return true
        if (cosD < -0.71) return false
        val halfMs = (e.partialS?.takeIf { it > 0 } ?: e.penumbralS ?: 7200) * 500L
        return moonAltitudeDeg(Ephemeris.at(e.greatestMs), latDeg, lonDeg) >= -0.5 ||
            moonAltitudeDeg(Ephemeris.at(e.greatestMs - halfMs), latDeg, lonDeg) >= -0.5 ||
            moonAltitudeDeg(Ephemeris.at(e.greatestMs + halfMs), latDeg, lonDeg) >= -0.5
    }

    /** Fast visibility test for a solar eclipse from one or more places (e.g. a city or a country's cities). */
    fun isSolarVisibleFrom(e: EclipseCatalog.Eclipse, points: List<Pair<Double, Double>>): Boolean {
        val centerZ = zenith(e.lat, e.lon)
        val candidates = points.filter { (la, lo) -> dot(zenith(la, lo), centerZ) >= -0.643 }
        if (candidates.isEmpty()) return false
        val step = 15 * MINUTE
        val start = e.greatestMs - 3 * HOUR - 15 * MINUTE
        val end = e.greatestMs + 3 * HOUR + 15 * MINUTE
        // Closest sampled approach per place, near or above the horizon, for the exact check below.
        val bestMargin = DoubleArray(candidates.size) { Double.MAX_VALUE }
        val bestTime = LongArray(candidates.size) { e.greatestMs }
        var t = start
        while (t <= end) {
            val b = Ephemeris.at(t)
            candidates.forEachIndexed { i, pt ->
                val v = solarView(b, pt.first, pt.second)
                val margin = v.separation - (v.sunRadius + v.moonRadius)
                if (margin < 0.0 && v.sunAltitudeDeg >= -0.5) return true
                if (v.sunAltitudeDeg > -10.0 && margin < bestMargin[i]) {
                    bestMargin[i] = margin
                    bestTime[i] = t
                }
            }
            t += step
        }
        return candidates.indices.any { i ->
            bestMargin[i] < 0.008 && overlapAboveHorizon(candidates[i].first, candidates[i].second, bestTime[i], step)
        }
    }

    /**
     * Whether the Moon overlaps the Sun from one place near [nearMs] while the Sun is up. The
     * overlap is bounded exactly, and the Sun's altitude checked at its start, peak and end: a
     * short eclipse right after sunrise or before sunset has its maximum below the horizon.
     */
    private fun overlapAboveHorizon(latDeg: Double, lonDeg: Double, nearMs: Long, step: Long): Boolean {
        val view = { t: Long -> solarView(Ephemeris.at(t), latDeg, lonDeg) }
        val margin = { t: Long -> view(t).let { it.separation - it.sunRadius - it.moonRadius } }
        val peak = minimize(nearMs - step, nearMs + step) { view(it).separation }
        if (margin(peak) >= 0) return false
        val begin = root(peak - 4 * HOUR, peak, margin) ?: (peak - 4 * HOUR)
        val end = root(peak, peak + 4 * HOUR, margin) ?: (peak + 4 * HOUR)
        return listOf(begin, peak, end).any { view(it).sunAltitudeDeg >= -0.5 }
    }

    /** True if [e] is visible from at least one place in [points]. */
    fun isVisibleFrom(e: EclipseCatalog.Eclipse, points: List<Pair<Double, Double>>): Boolean =
        if (e.kind == EclipseCatalog.Kind.SOLAR) isSolarVisibleFrom(e, points)
        else points.any { (la, lo) -> isLunarVisibleFrom(e, la, lo) }

    /** Keep only eclipses visible from at least one place in [points]. */
    fun filterVisibleFrom(
        eclipses: List<EclipseCatalog.Eclipse>,
        points: List<Pair<Double, Double>>
    ): List<EclipseCatalog.Eclipse> = eclipses.filter { isVisibleFrom(it, points) }

    /** Pick the place in [points] with the best view of [e] (preferring visible places nearest greatest eclipse). */
    fun bestPointFor(e: EclipseCatalog.Eclipse, points: List<Pair<Double, Double>>): Pair<Double, Double> {
        if (points.size <= 1) return points.firstOrNull() ?: (e.lat to e.lon)
        val centerZ = zenith(e.lat, e.lon)
        val ordered = points.sortedByDescending { (la, lo) -> dot(zenith(la, lo), centerZ) }
        return ordered.firstOrNull { isVisibleFrom(e, listOf(it)) } ?: ordered.first()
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

    /**
     * Smooth playback speed (min/s) around a solar eclipse's peak.
     * Begins easing down from 5 min/s at the same ±15% of (U4 - U1) boundary
     * (±15 min for partial-only eclipses), holds 1 min/s across the inner peak
     * core, and eases smoothly back to 5 min/s symmetrically.
     */
    fun solarPeakSpeed(contacts: List<Contact>, timeMs: Long, centerMs: Long? = null): Double {
        val u1 = contacts.firstOrNull { it.kind == ContactKind.U1 }?.timeMs
        val u4 = contacts.firstOrNull { it.kind == ContactKind.U4 }?.timeMs
        val greatest = contacts.firstOrNull { it.kind == ContactKind.GREATEST }?.timeMs ?: return 5.0
        val center = centerMs ?: greatest
        val halfWindow = if (u1 != null && u4 != null) (u4 - u1) * 0.15 else 15.0 * MINUTE
        if (halfWindow <= 0.0) return 5.0
        val d = abs(timeMs - center) / halfWindow
        if (d >= 1.0) return 5.0
        val core = 0.35
        if (d <= core) return 1.0
        val u = (d - core) / (1.0 - core)
        val smooth = u * u * (3.0 - 2.0 * u)
        return 1.0 + 4.0 * smooth
    }

    /** True inside the solar peak slowdown window (same bounds where [solarPeakSpeed] eases below 5 min/s). */
    fun isSolarPeak(contacts: List<Contact>, timeMs: Long, centerMs: Long? = null): Boolean =
        solarPeakSpeed(contacts, timeMs, centerMs) < 5.0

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

    /** One sample of the path of totality or annularity (lat/lon degrees) and its width across the track. */
    class PathSample(
        val timeMs: Long,
        val center: DoubleArray,
        val limitA: DoubleArray?,
        val limitB: DoubleArray?,
        val widthKm: Double?
    )

    /** The path of totality or annularity, sampled every [stepMs] from [startMs] to [endMs] inclusive. */
    fun centralPath(startMs: Long, endMs: Long, stepMs: Long = MINUTE): List<PathSample> {
        val track = BodyTrack(startMs - PATH_WINDOW - MINUTE, endMs + PATH_WINDOW + MINUTE)
        val out = ArrayList<PathSample>()
        var t = startMs
        while (true) {
            pathSample(t, track)?.let { out += it }
            if (t >= endMs) break
            t = min(t + stepMs, endMs)
        }
        return out
    }

    /**
     * The path's two edges across the track at [t]. A place is inside the path if the umbra
     * covers it at some moment while the Sun is up, so each edge is where that stops being true
     * along the line through the shadow's centre, perpendicular to its motion. Near Earth's limb
     * the footprint is a long oval that stretches and turns as it moves, so its outline at a
     * single instant would not give the edge of the swept path.
     */
    private fun pathSample(t: Long, track: BodyTrack): PathSample? {
        val bodies = track.at(t)
        // Only while the shadow's axis meets the ground: in the first and last minutes, when just
        // the umbra's edge touches Earth, there is no centre to measure across from.
        val hit = axisHit(bodies.moon, unit(sub(bodies.moon, bodies.sun))) ?: return null
        val anchor = unit(hit)
        val travel = sub(unit(anchorOf(track.at(t + 30_000L))), unit(anchorOf(track.at(t - 30_000L))))
        if (length(travel) < 1e-9) return null
        val across = unit(cross(anchor, travel))
        val at = { d: Double -> add(scale(anchor, cos(d)), scale(across, sin(d))) }
        // Most negative margin into the umbra while the Sun is up, over the shadow's pass near t.
        val deepest = { q: DoubleArray ->
            val ll = latLonOf(q)
            val margin = { tt: Long ->
                val v = solarView(track.at(tt), ll[0], ll[1])
                if (v.sunAltitudeDeg < -0.5) 1.0 else v.separation - abs(v.moonRadius - v.sunRadius)
            }
            var best = t; var bestValue = margin(t)
            var tt = t - PATH_WINDOW
            while (tt <= t + PATH_WINDOW) {
                val m = margin(tt)
                if (m < bestValue) { bestValue = m; best = tt }
                tt += MINUTE
            }
            if (bestValue < 0) bestValue
            else margin(minimize(best - MINUTE, best + MINUTE, margin))
        }
        if (deepest(anchor) >= 0) return null
        val reach = { sign: Double ->
            var lo = 0.0; var hi = 0.005
            while (hi < 1.0 && deepest(at(sign * hi)) < 0) { lo = hi; hi *= 2 }
            repeat(20) { val mid = 0.5 * (lo + hi); if (deepest(at(sign * mid)) < 0) lo = mid else hi = mid }
            0.5 * (lo + hi)
        }
        val dA = reach(1.0)
        val dB = reach(-1.0)
        return PathSample(t, latLonOf(hit), latLonOf(at(dA)), latLonOf(at(-dB)),
            (dA + dB) * Ephemeris.EARTH_RADIUS_KM)
    }

    /** How far from [t] the umbra may still be passing a point across the track (long ovals at the limb). */
    private const val PATH_WINDOW = 20 * 60_000L

    /**
     * Sun and Moon positions precomputed once a minute and interpolated quadratically: the path
     * search asks for thousands of instants, and the interpolation error is about a kilometre.
     */
    private class BodyTrack(private val startMs: Long, endMs: Long) {
        private val bodies = (0..((endMs - startMs) / MINUTE + 2).toInt()).map { Ephemeris.at(startMs + it * MINUTE) }

        fun at(t: Long): Bodies {
            val x = ((t - startMs).toDouble() / MINUTE).coerceIn(0.0, (bodies.size - 1).toDouble())
            val i = x.toInt().coerceIn(1, bodies.size - 2)
            val f = x - i
            // Quadratic through the samples at i-1, i, i+1.
            val w0 = 0.5 * f * (f - 1); val w1 = 1 - f * f; val w2 = 0.5 * f * (f + 1)
            fun mix(get: (Bodies) -> DoubleArray) = DoubleArray(3) { k ->
                w0 * get(bodies[i - 1])[k] + w1 * get(bodies[i])[k] + w2 * get(bodies[i + 1])[k]
            }
            return Bodies(t, mix { it.sun }, mix { it.moon })
        }
    }

    private fun anchorOf(b: Bodies): DoubleArray {
        val axis = unit(sub(b.moon, b.sun))
        return axisHit(b.moon, axis) ?: add(b.moon, scale(axis, -dot(b.moon, axis)))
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
