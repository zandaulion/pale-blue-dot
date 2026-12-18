package com.globe.app.moon

import com.globe.app.astro.Ephemeris

/**
 * Direction from Earth's centre toward the Moon (unit length) in the Earth
 * model frame: +Y = North Pole, -X = 0° (Greenwich), +Z = 90°E.
 *
 * Backed by [Ephemeris] (arcsecond-level accuracy), which eclipses need.
 */
object MoonPosition {

    /** Pure calculation for one explicitly supplied UTC instant. */
    fun calculate(timeMs: Long): FloatArray = Ephemeris.moonDirection(timeMs)
}
