package com.globe.app.earth

import com.globe.app.astro.Ephemeris

/**
 * Direction from Earth toward the Sun (unit length) in the Earth model frame:
 * +Y = North Pole, -X = 0° (Greenwich), +Z = 90°E.
 *
 * Backed by [Ephemeris] (arcsecond-level accuracy), which eclipses need.
 */
object SunPosition {

    /** Pure calculation for one explicitly supplied UTC instant. */
    fun calculate(timeMs: Long): FloatArray = Ephemeris.sunDirection(timeMs)
}
