package com.globe.app.camera

import android.opengl.Matrix
import java.util.TimeZone
import kotlin.math.pow

/**
 * Simple orbit camera defined by azimuth, elevation, and distance from origin.
 * Thread-safe: touch events mutate from the UI thread, getViewMatrix() is called
 * from the GL thread.
 */
class OrbitCamera {
    @Volatile var reduceMotion: Boolean = false

    @Volatile var azimuth: Float = run {
        val tz = TimeZone.getDefault()
        val offsetMillis = tz.getOffset(System.currentTimeMillis())
        val longitude = (offsetMillis / 3600000f) * 15f
        longitude - 90f
    }
    @Volatile var elevation: Float = 20f    // degrees, vertical
    @Volatile var distance: Float = 8.0f    // Earth-radii from origin

    // Momentum / inertia
    @Volatile private var velocityAz: Float = 0f   // degrees per frame
    @Volatile private var velocityEl: Float = 0f
    @Volatile private var isDragging: Boolean = false

    // Fly-to animation (eased toward a target view)
    @Volatile private var flying: Boolean = false
    @Volatile private var targetAz: Float = 0f
    @Volatile private var targetEl: Float = 0f
    @Volatile private var targetDist: Float = 0f

    /**
     * Keeps the view on a moving point while exploring an eclipse. Azimuth and
     * elevation become offsets around [target], measured from the side that
     * looks along [forward]; drag, zoom and momentum still work, idle spin does not.
     */
    class Lock(val target: FloatArray, val forward: FloatArray)

    @Volatile var lock: Lock? = null

    /** Off while exploring an eclipse, so the globe holds still under the moving shadow. */
    @Volatile var idleSpin: Boolean = true

    // Idle auto-rotation
    @Volatile private var lastInteractionMs: Long = System.currentTimeMillis()
    private var lastUpdateNanos: Long = 0L

    companion object {
        private const val MIN_DISTANCE = 1.15f
        private const val MAX_DISTANCE = 20.0f
        private const val MAX_ELEVATION = 89f
        private const val ROTATE_SENSITIVITY = 0.15f
        private const val FRICTION = 0.985f
        private const val MIN_VELOCITY = 0.01f

        private const val FLY_EASE = 0.12f          // exponential smoothing per frame
        private const val FLY_DISTANCE = 2.8f       // zoom level when flying to a point
        private const val IDLE_DELAY_MS = 12_000L   // wait before idle spin kicks in
        private const val AUTO_ROTATE_SPEED = 0.04f // degrees per frame (~150 s / rev)
    }

    fun rotate(dx: Float, dy: Float) {
        val zoomScale = distance / MAX_DISTANCE
        val dAz = -dx * ROTATE_SENSITIVITY * zoomScale
        val dEl = dy * ROTATE_SENSITIVITY * zoomScale * 0.2f
        azimuth += dAz
        elevation = (elevation + dEl).coerceIn(-MAX_ELEVATION, MAX_ELEVATION)
        velocityAz = dAz
        velocityEl = dEl
        notifyInteraction()
    }

    fun startDrag() {
        isDragging = true
        flying = false
        velocityAz = 0f
        velocityEl = 0f
        notifyInteraction()
    }

    fun endDrag() {
        isDragging = false
    }

    /** Motion is scaled by elapsed time so different rendering rates move alike. */
    fun update() {
        val nowNanos = System.nanoTime()
        val dt = if (lastUpdateNanos == 0L) 1f / 60f
            else ((nowNanos - lastUpdateNanos) / 1_000_000_000f).coerceIn(0f, 0.2f)
        lastUpdateNanos = nowNanos
        val frames = dt * 60f
        if (isDragging) return

        if (flying) {
            val ease = 1f - (1f - FLY_EASE).pow(frames)
            azimuth += (targetAz - azimuth) * ease
            elevation = (elevation + (targetEl - elevation) * ease)
                .coerceIn(-MAX_ELEVATION, MAX_ELEVATION)
            distance = (distance + (targetDist - distance) * ease)
                .coerceIn(MIN_DISTANCE, MAX_DISTANCE)
            if (Math.abs(targetAz - azimuth) < 0.05f &&
                Math.abs(targetEl - elevation) < 0.05f &&
                Math.abs(targetDist - distance) < 0.01f
            ) {
                azimuth = targetAz
                elevation = targetEl
                distance = targetDist
                flying = false
            }
            return
        }

        // Momentum
        if (Math.abs(velocityAz) >= MIN_VELOCITY || Math.abs(velocityEl) >= MIN_VELOCITY) {
            azimuth += velocityAz * frames
            elevation = (elevation + velocityEl * frames).coerceIn(-MAX_ELEVATION, MAX_ELEVATION)
            val decay = FRICTION.pow(frames)
            velocityAz *= decay
            velocityEl *= decay
            return
        }

        // Idle auto-rotation — gentle spin once the user has been still a while
        if (lock == null && idleSpin && !reduceMotion && System.currentTimeMillis() - lastInteractionMs > IDLE_DELAY_MS) {
            azimuth += AUTO_ROTATE_SPEED * frames
        }
    }

    fun zoom(factor: Float) {
        distance = (distance * factor).coerceIn(MIN_DISTANCE, MAX_DISTANCE)
        flying = false
        notifyInteraction()
    }

    /** Reset the idle timer so auto-rotation pauses while the user is engaged. */
    fun notifyInteraction() {
        lastInteractionMs = System.currentTimeMillis()
    }

    /**
     * Smoothly rotate the globe so the given surface point faces the camera.
     *
     * Coordinate system: +Y = North pole, -X = 0° (Greenwich), +Z = 90° E, so
     * elevation maps directly to latitude and azimuth derives from longitude.
     */
    fun flyTo(latDeg: Double, lonDeg: Double) {
        val lonRad = Math.toRadians(lonDeg)
        targetEl = latDeg.toFloat().coerceIn(-MAX_ELEVATION, MAX_ELEVATION)

        var ta = Math.toDegrees(Math.atan2(-Math.cos(lonRad), Math.sin(lonRad))).toFloat()
        // Take the shortest angular path from the current azimuth.
        while (ta - azimuth > 180f) ta -= 360f
        while (ta - azimuth < -180f) ta += 360f
        targetAz = ta
        targetDist = FLY_DISTANCE

        velocityAz = 0f
        velocityEl = 0f
        notifyInteraction()
        flying = true
    }

    /**
     * Rotate so a sky body (given as a world-space direction, e.g. the Sun or
     * Moon) becomes visible. The camera always looks at Earth's centre, so we
     * position the eye nearly opposite the body. The Moon is lifted above Earth
     * by a fixed angular offset; the Sun keeps its horizontal framing.
     */
    fun faceSky(dirX: Float, dirY: Float, dirZ: Float, aboveGlobe: Boolean = false) {
        val len = Math.sqrt((dirX * dirX + dirY * dirY + dirZ * dirZ).toDouble())
        if (len < 1e-6) return
        val sx = dirX / len
        val sy = dirY / len
        val sz = dirZ / len

        // Pull back so Earth's disk is small, then offset the eye by only just
        // enough to clear that disk (plus a small margin). A large offset would
        // fling the body toward the frame edge; this keeps it near centre.
        val viewDist = 12.0
        val phi = if (aboveGlobe) Math.toRadians(10.0)
            else Math.asin(1.0 / viewDist) + Math.toRadians(2.5)
        val cp = Math.cos(phi)
        val sp = Math.sin(phi)
        val ax = -sx
        val ay = -sy
        val az0 = -sz
        // A Moon framed beside Earth could have half its disk hidden. Lift it
        // above the globe with a true angular offset, independent of latitude.
        val northLength = Math.sqrt(1.0 - ay * ay).coerceAtLeast(1e-6)
        val ex = if (aboveGlobe) ax * cp - ay * ax / northLength * sp else ax * cp + az0 * sp
        val ey = if (aboveGlobe) ay * cp + northLength * sp else ay
        val ez = if (aboveGlobe) az0 * cp - ay * az0 / northLength * sp else -ax * sp + az0 * cp

        targetEl = Math.toDegrees(Math.asin(ey.coerceIn(-1.0, 1.0))).toFloat()
            .coerceIn(-MAX_ELEVATION, MAX_ELEVATION)
        var ta = Math.toDegrees(Math.atan2(ex, ez)).toFloat()
        while (ta - azimuth > 180f) ta -= 360f
        while (ta - azimuth < -180f) ta += 360f
        targetAz = ta
        targetDist = viewDist.toFloat()

        velocityAz = 0f
        velocityEl = 0f
        notifyInteraction()
        flying = true
    }

    /** Restore a previously saved camera pose (used on app restart). */
    fun restore(az: Float, el: Float, dist: Float) {
        azimuth = az
        elevation = el.coerceIn(-MAX_ELEVATION, MAX_ELEVATION)
        distance = dist.coerceIn(MIN_DISTANCE, MAX_DISTANCE)
        velocityAz = 0f
        velocityEl = 0f
        flying = false
        notifyInteraction()
    }

    fun getViewMatrix(): FloatArray {
        val viewMatrix = FloatArray(16)
        val (eye, target, up) = pose()
        Matrix.setLookAtM(
            viewMatrix, 0,
            eye[0], eye[1], eye[2],
            target[0], target[1], target[2],
            up[0], up[1], up[2]
        )
        return viewMatrix
    }

    /**
     * Returns the camera's eye position in world space as [x, y, z].
     * Used for fresnel/atmosphere calculations in the Earth shader.
     */
    fun getPosition(): FloatArray = pose().first

    /** Eye, look-at point and up vector for the current angles (around Earth, or around a [lock]). */
    private fun pose(): Triple<FloatArray, FloatArray, FloatArray> {
        val azRad = Math.toRadians(azimuth.toDouble())
        val elRad = Math.toRadians(elevation.toDouble())
        val a = (Math.cos(elRad) * Math.sin(azRad)).toFloat()
        val b = Math.sin(elRad).toFloat()
        val c = (Math.cos(elRad) * Math.cos(azRad)).toFloat()
        val locked = lock ?: return Triple(
            floatArrayOf(distance * a, distance * b, distance * c), floatArrayOf(0f, 0f, 0f), floatArrayOf(0f, 1f, 0f)
        )
        val f = normalize(locked.forward)
        var right = cross(f, floatArrayOf(0f, 1f, 0f))
        if (length(right) < 1e-4f) right = cross(f, floatArrayOf(1f, 0f, 0f))
        right = normalize(right)
        val up = cross(right, f)
        val t = locked.target
        val eye = FloatArray(3) { i -> t[i] + distance * (-f[i] * c + right[i] * a + up[i] * b) }
        return Triple(eye, t, up)
    }

    private fun cross(u: FloatArray, v: FloatArray) = floatArrayOf(
        u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]
    )
    private fun length(v: FloatArray) = Math.sqrt((v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).toDouble()).toFloat()
    private fun normalize(v: FloatArray): FloatArray { val l = length(v); return floatArrayOf(v[0] / l, v[1] / l, v[2] / l) }
}
