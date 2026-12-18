package com.globe.app.eclipse

import com.globe.app.astro.Ephemeris

/**
 * Reports whether an eclipse is happening, from the real shadow geometry:
 * the Moon's penumbra on Earth (solar) or the Moon inside Earth's penumbra
 * (lunar). "Near" means the shadow passes within half an Earth radius
 * (solar) or one Moon diameter (lunar) of touching.
 */
object EclipseDetector {

    enum class EclipseState {
        NONE,
        NEAR_SOLAR,
        NEAR_LUNAR,
        SOLAR,
        LUNAR
    }

    /** Call this every frame from the GL thread. */
    fun detect(timeMs: Long): EclipseState {
        val bodies = Ephemeris.at(timeMs)
        val sunDot = EclipseGeometry.dot(bodies.sun, bodies.moon)
        if (sunDot > 0) {
            val shadow = EclipseGeometry.shadow(bodies)
            val margin = kotlin.math.abs(shadow.gamma) - 1.0 - shadow.penumbraRadius
            return when {
                margin < 0 -> EclipseState.SOLAR
                margin < 0.5 -> EclipseState.NEAR_SOLAR
                else -> EclipseState.NONE
            }
        }
        val lunar = EclipseGeometry.lunarShadow(bodies)
        val margin = lunar.offset - lunar.penumbraRadius - lunar.moonRadius
        return when {
            margin < 0 -> EclipseState.LUNAR
            margin < 2 * lunar.moonRadius -> EclipseState.NEAR_LUNAR
            else -> EclipseState.NONE
        }
    }
}
