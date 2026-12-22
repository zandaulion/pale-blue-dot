package com.globe.app.eclipse

import com.globe.app.astro.Ephemeris
import kotlin.math.abs

/**
 * What the Earth and Moon shaders need to draw eclipse shadows for one frame.
 * Positions are true geocentric distances in Earth radii (see [Ephemeris]);
 * shading is skipped entirely unless a shadow is actually near its target.
 */
class EclipseShading private constructor(
    /** The Moon's penumbra reaches Earth. */
    val solar: Boolean,
    /** The Moon is inside, or nearly inside, Earth's penumbra. */
    val lunar: Boolean,
    val sun: FloatArray,
    val moon: FloatArray
) {
    /** Moon positions (Earth radii, app frame) defining where a lunar eclipse is visible on Earth. */
    class LunarVisibility(
        val startMoon: FloatArray,
        val midMoon: FloatArray,
        val endMoon: FloatArray
    ) {
        companion object {
            fun forContacts(contacts: List<EclipseGeometry.Contact>): LunarVisibility {
                val w = EclipseGeometry.lunarVisibilityWindow(contacts)
                return LunarVisibility(
                    startMoon = toFloat(Ephemeris.at(w.startMs).moon),
                    midMoon = toFloat(Ephemeris.at(w.midMs).moon),
                    endMoon = toFloat(Ephemeris.at(w.endMs).moon)
                )
            }
        }
    }

    companion object {
        val NONE = EclipseShading(false, false, FloatArray(3), FloatArray(3))

        fun at(timeMs: Long): EclipseShading {
            val bodies = Ephemeris.at(timeMs)
            val solar = EclipseGeometry.dot(bodies.sun, bodies.moon) > 0 &&
                EclipseGeometry.shadow(bodies).let { abs(it.gamma) < 1.0 + it.penumbraRadius + 0.02 }
            val lunar = !solar && EclipseGeometry.lunarShadow(bodies).let {
                it.offset < it.penumbraRadius + it.moonRadius + 0.02
            }
            if (!solar && !lunar) return NONE
            return EclipseShading(solar, lunar, toFloat(bodies.sun), toFloat(bodies.moon))
        }

        private fun toFloat(v: DoubleArray) = floatArrayOf(v[0].toFloat(), v[1].toFloat(), v[2].toFloat())

        const val SUN_RADIUS = Ephemeris.SUN_RADIUS.toFloat()
        const val MOON_RADIUS = Ephemeris.MOON_RADIUS.toFloat()
        const val EARTH_SHADOW_RADIUS = EclipseGeometry.EARTH_SHADOW_RADIUS.toFloat()

        /**
         * GLSL twin of [EclipseGeometry.discOverlap] and [EclipseGeometry.separation].
         * Angles are rescaled by the first radius so single-precision maths stays exact.
         */
        const val GLSL = """
float discOverlap(float r1, float r2, float d) {
    float q = r2 / r1;
    float e = d / r1;
    if (e >= 1.0 + q) return 0.0;
    if (e <= abs(1.0 - q)) return q >= 1.0 ? 1.0 : q * q;
    float a1 = acos(clamp((e * e + 1.0 - q * q) / (2.0 * e), -1.0, 1.0));
    float a2 = q * q * acos(clamp((e * e + q * q - 1.0) / (2.0 * e * q), -1.0, 1.0));
    float k = sqrt(max(0.0, (-e + 1.0 + q) * (e + 1.0 - q) * (e - 1.0 + q) * (e + 1.0 + q)));
    return clamp((a1 + a2 - 0.5 * k) / 3.14159265, 0.0, 1.0);
}

float angleBetween(vec3 a, vec3 b) {
    return 2.0 * asin(min(0.5 * length(normalize(a) - normalize(b)), 1.0));
}
"""
    }
}
