package com.globe.app.astro

import io.github.cosinekitty.astronomy.Aberration
import io.github.cosinekitty.astronomy.Body
import io.github.cosinekitty.astronomy.KM_PER_AU
import io.github.cosinekitty.astronomy.Time
import io.github.cosinekitty.astronomy.geoMoon
import io.github.cosinekitty.astronomy.geoVector
import io.github.cosinekitty.astronomy.rotationEqjEqd
import io.github.cosinekitty.astronomy.siderealTime
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Precise geocentric Sun and Moon positions from Astronomy Engine (VSOP87 and a
 * truncated ELP lunar theory, both well under an arcminute).
 *
 * Vectors are in the Earth model frame used everywhere in the app
 * (+Y = North Pole, -X = 0° (Greenwich), +Z = 90°E) and measured in Earth
 * equatorial radii, so the real distances are kept for eclipse geometry.
 */
object Ephemeris {
    const val EARTH_RADIUS_KM = 6378.1366
    /** NASA eclipse canon value (959.63" at 1 AU). */
    const val SUN_RADIUS = 696_000.0 / EARTH_RADIUS_KM
    const val MOON_RADIUS = 1737.4 / EARTH_RADIUS_KM
    /** Earth's polar radius in equatorial radii (WGS 84 flattening). */
    const val EARTH_POLAR_RADIUS = 1.0 - 1.0 / 298.257223563

    private const val AU = KM_PER_AU / EARTH_RADIUS_KM

    class Bodies(val timeMs: Long, val sun: DoubleArray, val moon: DoubleArray)

    @Volatile private var last: Bodies? = null

    /** Sun and Moon for one UTC instant. The latest result is cached, since every renderer asks for the same frame time. */
    fun at(timeMs: Long): Bodies {
        last?.let { if (it.timeMs == timeMs) return it }
        val time = Time.fromMillisecondsSince1970(timeMs)
        val toDate = rotationEqjEqd(time)
        val sun = toDate.rotate(geoVector(Body.Sun, time, Aberration.Corrected))
        val moon = toDate.rotate(geoMoon(time))
        val gast = Math.toRadians(siderealTime(time) * 15.0)
        return Bodies(timeMs, earthFixed(sun.x, sun.y, sun.z, gast), earthFixed(moon.x, moon.y, moon.z, gast))
            .also { last = it }
    }

    /** Equator-of-date AU vector to the app frame, in Earth radii. */
    private fun earthFixed(x: Double, y: Double, z: Double, gast: Double): DoubleArray {
        val c = cos(gast)
        val s = sin(gast)
        val ex = (c * x + s * y) * AU
        val ey = (-s * x + c * y) * AU
        return doubleArrayOf(-ex, z * AU, ey)
    }

    fun sunDirection(timeMs: Long): FloatArray = unitFloat(at(timeMs).sun)
    fun moonDirection(timeMs: Long): FloatArray = unitFloat(at(timeMs).moon)

    private fun unitFloat(v: DoubleArray): FloatArray {
        val len = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
        return floatArrayOf((v[0] / len).toFloat(), (v[1] / len).toFloat(), (v[2] / len).toFloat())
    }
}
