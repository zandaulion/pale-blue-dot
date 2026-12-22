package com.globe.app.earth

import android.content.Context
import android.graphics.Bitmap
import android.opengl.GLES30
import android.opengl.GLUtils
import android.opengl.Matrix
import android.util.Log
import com.globe.app.astro.Ephemeris
import com.globe.app.eclipse.EclipseShading
import com.globe.app.render.TextureLoader
import com.globe.app.render.TextureQuality
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicReference

/**
 * High-level renderer that ties together the sphere mesh, shader programme,
 * sun position, and textures to draw a slowly-rotating Earth.
 *
 * Typical usage inside a [android.opengl.GLSurfaceView.Renderer]:
 *
 * ```
 * override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
 *     earthRenderer.onSurfaceCreated(context)
 * }
 * override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
 *     earthRenderer.onSurfaceChanged(width, height)
 * }
 * override fun onDrawFrame(gl: GL10?) {
 *     earthRenderer.onDrawFrame()
 * }
 * ```
 */
class EarthRenderer {

    companion object {
        private const val TAG = "EarthRenderer"
    }

    /** How clouds are drawn — cycled by the user. */
    enum class CloudMode { OFF, GENERATED, LIVE }

    // GL resources
    private var gpuBuffers: EarthModel.GpuBuffers? = null
    private var shader: EarthShader? = null
    private var dayTextureId: Int = 0
    private var nightTextureId: Int = 0
    private var cloudTextureId: Int = 0        // procedural (generated) clouds
    private var liveCloudTextureId: Int = 0    // NASA clouds (0 until downloaded)

    private var startTimeMs: Long = 0L
    @Volatile private var liveCloudsAvailable = false

    // Cloud mode + other visibility toggles
    @Volatile var cloudMode: CloudMode = CloudMode.LIVE
    @Volatile var terminatorVisible = true
    @Volatile var auroraVisible = true
    @Volatile var reduceMotion = false
    /** Set each frame by the scene; draws the Moon's shadow during solar eclipses. */
    @Volatile var eclipse: EclipseShading = EclipseShading.NONE
    /** Set while exploring a lunar eclipse; highlights where on Earth it is visible. */
    @Volatile var lunarVisibility: EclipseShading.LunarVisibility? = null

    // Pending real cloud bitmap from background download (consumed on GL thread)
    private val pendingCloudBitmap = AtomicReference<Bitmap?>(null)

    // Matrices
    private val modelMatrix = FloatArray(16)

    // Externally provided matrices (set via setMatrices before each draw)
    private var viewMatrix = FloatArray(16).also { Matrix.setIdentityM(it, 0) }
    private var projectionMatrix = FloatArray(16).also { Matrix.setIdentityM(it, 0) }
    private var cameraPosition = floatArrayOf(0f, 0f, 3f)

    // ------------------------------------------------------------------
    // Lifecycle
    // ------------------------------------------------------------------

    /**
     * Initialise GPU resources. Call from `onSurfaceCreated`.
     *
     * @param context          Android context used for loading texture resources.
     * @param dayTextureResId  Optional drawable resource ID for the daytime Earth texture.
     *                         Pass 0 to use a generated placeholder.
     * @param nightTextureResId Optional drawable resource ID for the nighttime texture.
     *                          Pass 0 to use a generated placeholder.
     */
    fun onSurfaceCreated(
        context: Context,
        dayTextureResId: Int = 0,
        nightTextureResId: Int = 0,
        maxTextureWidth: Int = TextureQuality.FULL.earthMaxWidth
    ) {
        liveCloudTextureId = 0
        liveCloudsAvailable = false
        // --- Shader ---
        val s = EarthShader()
        s.create()
        shader = s

        // --- Mesh ---
        val model = EarthModel()
        gpuBuffers = model.uploadToGpu()

        // --- Textures ---
        dayTextureId = if (dayTextureResId != 0) {
            TextureLoader.load(context, dayTextureResId, maxTextureWidth)
        } else {
            createPlaceholderTexture(isDay = true)
        }

        nightTextureId = if (nightTextureResId != 0) {
            TextureLoader.load(context, nightTextureResId, maxTextureWidth)
        } else {
            createPlaceholderTexture(isDay = false)
        }

        // --- Cloud texture (always procedural) ---
        cloudTextureId = createCloudTexture()
        startTimeMs = System.currentTimeMillis()
    }

    /**
     * Set the view and projection matrices for the next draw call.
     * Called each frame by the parent renderer before [onDrawFrame].
     *
     * @param view       4x4 view matrix from the orbit camera.
     * @param projection 4x4 projection matrix.
     * @param camPos     Camera position in world space (for fresnel calculation).
     */
    fun setMatrices(view: FloatArray, projection: FloatArray, camPos: FloatArray) {
        viewMatrix = view
        projectionMatrix = projection
        cameraPosition = camPos
    }

    /**
     * Queue a real cloud-cover bitmap to replace the procedural texture.
     * Thread-safe; the actual GL upload happens on the next frame.
     */
    fun setCloudBitmap(bitmap: Bitmap) {
        pendingCloudBitmap.getAndSet(bitmap)?.recycle()
    }

    /**
     * Render one frame. Call from `onDrawFrame`.
     * The caller must have called [setMatrices] before this.
     * GL clear and viewport are the caller's responsibility.
     */
    fun onDrawFrame(timeMs: Long) {
        // Upload pending NASA cloud texture into its own slot if available
        pendingCloudBitmap.getAndSet(null)?.let { bitmap ->
            uploadLiveCloudBitmap(bitmap)
            bitmap.recycle()
            liveCloudsAvailable = true
            Log.d(TAG, "Real cloud map applied")
        }

        val s = shader ?: return
        val buffers = gpuBuffers ?: return

        GLES30.glEnable(GLES30.GL_DEPTH_TEST)
        GLES30.glEnable(GLES30.GL_CULL_FACE)
        GLES30.glCullFace(GLES30.GL_BACK)

        s.use()

        // ---- Model matrix (identity — sun vector already encodes Earth rotation) ----
        Matrix.setIdentityM(modelMatrix, 0)

        // ---- Uniforms ----
        GLES30.glUniformMatrix4fv(s.uModelLoc, 1, false, modelMatrix, 0)
        GLES30.glUniformMatrix4fv(s.uViewLoc, 1, false, viewMatrix, 0)
        GLES30.glUniformMatrix4fv(s.uProjectionLoc, 1, false, projectionMatrix, 0)

        // Sun direction (points toward the sun in world space)
        val sunDir = SunPosition.calculate(timeMs)
        GLES30.glUniform3f(s.uSunDirectionLoc, sunDir[0], sunDir[1], sunDir[2])

        // Camera position for fresnel calculation
        GLES30.glUniform3f(s.uCameraPositionLoc, cameraPosition[0], cameraPosition[1], cameraPosition[2])

        // Bind textures
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, dayTextureId)
        GLES30.glUniform1i(s.uDayTextureLoc, 0)

        GLES30.glActiveTexture(GLES30.GL_TEXTURE1)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, nightTextureId)
        GLES30.glUniform1i(s.uNightTextureLoc, 1)

        // Choose cloud texture, opacity, and drift from the current mode.
        // Procedural clouds drift slowly; the fixed NASA map renders at 50%.
        val drift = if (reduceMotion) 0f else (timeMs - startTimeMs) / 1000.0f * 0.0017f
        var cloudTex = cloudTextureId
        var opacity = 0f
        var rotation = 0f
        when (cloudMode) {
            CloudMode.OFF -> opacity = 0f
            CloudMode.GENERATED -> { opacity = 1.0f; rotation = drift }
            CloudMode.LIVE -> if (liveCloudsAvailable) {
                cloudTex = liveCloudTextureId; opacity = 0.5f; rotation = 0f
            } else {
                // Live selected but not downloaded yet: show procedural meanwhile.
                opacity = 1.0f; rotation = drift
            }
        }
        GLES30.glActiveTexture(GLES30.GL_TEXTURE2)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, cloudTex)
        GLES30.glUniform1i(s.uCloudTextureLoc, 2)
        GLES30.glUniform1f(s.uCloudOpacityLoc, opacity)
        GLES30.glUniform1f(s.uCloudRotationLoc, rotation)

        // Terminator line
        GLES30.glUniform1f(s.uShowTerminatorLoc, if (terminatorVisible) 1.0f else 0.0f)

        // Aurora zones
        GLES30.glUniform1f(s.uShowAuroraLoc, if (auroraVisible) 1.0f else 0.0f)
        val elapsedSec2 = if (reduceMotion) 0f else (System.currentTimeMillis() - startTimeMs) / 1000.0f
        GLES30.glUniform1f(s.uTimeLoc, elapsedSec2)

        // Solar eclipse shadow (true geometry; off unless the penumbra reaches Earth)
        val e = eclipse
        val lv = lunarVisibility
        GLES30.glUniform1f(s.uEclipseLoc, if (e.solar) 1f else 0f)
        GLES30.glUniform3f(s.uSunPositionLoc, e.sun[0], e.sun[1], e.sun[2])
        if (lv != null && !e.lunar) {
            val m = Ephemeris.at(timeMs).moon
            GLES30.glUniform3f(s.uMoonPositionLoc, m[0].toFloat(), m[1].toFloat(), m[2].toFloat())
        } else {
            GLES30.glUniform3f(s.uMoonPositionLoc, e.moon[0], e.moon[1], e.moon[2])
        }
        GLES30.glUniform1f(s.uLunarVisibilityLoc, if (lv != null) 1f else 0f)
        if (lv != null) {
            GLES30.glUniform3f(s.uLunarMoonStartLoc, lv.startMoon[0], lv.startMoon[1], lv.startMoon[2])
            GLES30.glUniform3f(s.uLunarMoonMidLoc, lv.midMoon[0], lv.midMoon[1], lv.midMoon[2])
            GLES30.glUniform3f(s.uLunarMoonEndLoc, lv.endMoon[0], lv.endMoon[1], lv.endMoon[2])
        }

        // ---- Draw ----
        GLES30.glBindVertexArray(buffers.vao)
        GLES30.glDrawElements(
            GLES30.GL_TRIANGLES,
            buffers.indexCount,
            GLES30.GL_UNSIGNED_INT,
            0
        )
        GLES30.glBindVertexArray(0)
    }

    /** Release all GPU resources. */
    fun release() {
        pendingCloudBitmap.getAndSet(null)?.recycle()
        gpuBuffers?.release()
        gpuBuffers = null

        shader?.release()
        shader = null

        val textures = intArrayOf(dayTextureId, nightTextureId, cloudTextureId, liveCloudTextureId)
        GLES30.glDeleteTextures(4, textures, 0)
        dayTextureId = 0
        nightTextureId = 0
        cloudTextureId = 0
        liveCloudTextureId = 0
    }

    // ------------------------------------------------------------------
    // Texture loading
    // ------------------------------------------------------------------

    /**
     * Creates a small procedural placeholder texture so the app can run
     * before real texture assets are added.
     *
     * Day placeholder: blue/green Earth-ish tones.
     * Night placeholder: mostly black with faint orange dots (city lights).
     */
    private fun createPlaceholderTexture(isDay: Boolean): Int {
        val width = 256
        val height = 128
        val pixels = ByteBuffer.allocateDirect(width * height * 4)
            .order(ByteOrder.nativeOrder())

        for (y in 0 until height) {
            val v = y.toFloat() / height
            for (x in 0 until width) {
                val u = x.toFloat() / width

                val r: Int
                val g: Int
                val b: Int

                if (isDay) {
                    // Simple latitude-based colouring: poles = white, mid = green, equator = blue
                    val lat = Math.abs(v - 0.5f) * 2f   // 0 at equator, 1 at poles
                    if (lat > 0.85f) {
                        // Polar ice
                        r = 230; g = 235; b = 240
                    } else if (lat > 0.3f) {
                        // Land-ish green with longitude variation
                        val t = ((Math.sin((u * 12.0).toDouble()) * 0.5 + 0.5) * 0.3).toFloat()
                        r = (60 + (t * 40).toInt()).coerceIn(0, 255)
                        g = (120 + (t * 50).toInt()).coerceIn(0, 255)
                        b = (50 + (t * 20).toInt()).coerceIn(0, 255)
                    } else {
                        // Ocean blue
                        r = 30; g = 80; b = 170
                    }
                } else {
                    // Night texture: mostly black with scattered "city" dots
                    val hash = ((x * 7919 + y * 104729) and 0xFFFF).toFloat() / 0xFFFF
                    if (hash > 0.97f && Math.abs(v - 0.5f) < 0.35f) {
                        // Faint orange city light
                        val brightness = ((hash - 0.97f) / 0.03f * 200).toInt()
                        r = brightness.coerceIn(0, 255)
                        g = (brightness * 0.7f).toInt().coerceIn(0, 255)
                        b = (brightness * 0.2f).toInt().coerceIn(0, 255)
                    } else {
                        r = 0; g = 0; b = 0
                    }
                }

                pixels.put(r.toByte())
                pixels.put(g.toByte())
                pixels.put(b.toByte())
                pixels.put(0xFF.toByte()) // alpha
            }
        }
        pixels.flip()

        val textureIds = IntArray(1)
        GLES30.glGenTextures(1, textureIds, 0)
        val texId = textureIds[0]

        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texId)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR_MIPMAP_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_REPEAT)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)

        GLES30.glTexImage2D(
            GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA,
            width, height, 0,
            GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixels
        )
        GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, 0)

        return texId
    }

    // ------------------------------------------------------------------
    // Cloud texture generation
    // ------------------------------------------------------------------

    /**
     * Creates a procedural cloud texture using layered value noise.
     * Stored in the alpha channel (RGB is white); alpha controls opacity.
     */
    private fun createCloudTexture(): Int {
        val width = 512
        val height = 256
        val pixels = ByteBuffer.allocateDirect(width * height * 4)
            .order(ByteOrder.nativeOrder())

        for (y in 0 until height) {
            val v = y.toFloat() / height
            // Reduce clouds near poles (latitude fade)
            val lat = Math.abs(v - 0.5f) * 2f
            val latFade = if (lat > 0.85f) 0f
            else if (lat > 0.7f) 1f - (lat - 0.7f) / 0.15f
            else 1f

            for (x in 0 until width) {
                val u = x.toFloat() / width

                // Layered noise (fBm-like) with 5 octaves, tileable in X
                var noise = 0f
                var amplitude = 0.5f
                var period = 4
                for (octave in 0 until 5) {
                    noise += amplitude * tileableNoise(u * period, v * period, period)
                    amplitude *= 0.5f
                    period *= 2
                }

                // Shape into cloud-like coverage: threshold and soften
                val cloud = ((noise - 0.25f) / 0.4f).coerceIn(0f, 1f)
                val alpha = (cloud * latFade * 0.7f * 255f).toInt().coerceIn(0, 255)

                pixels.put(alpha.toByte()) // R = cloud coverage
                pixels.put(alpha.toByte()) // G
                pixels.put(alpha.toByte()) // B
                pixels.put(0xFF.toByte()) // A
            }
        }
        pixels.flip()

        val textureIds = IntArray(1)
        GLES30.glGenTextures(1, textureIds, 0)
        val texId = textureIds[0]

        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texId)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR_MIPMAP_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_REPEAT)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)

        GLES30.glTexImage2D(
            GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA,
            width, height, 0,
            GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixels
        )
        GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, 0)

        return texId
    }

    /**
     * Uploads the NASA cloud bitmap into its own texture (kept separate from the
     * procedural one so the user can switch back to "generated"). GL thread only.
     */
    private fun uploadLiveCloudBitmap(bitmap: Bitmap) {
        if (liveCloudTextureId == 0) {
            val ids = IntArray(1)
            GLES30.glGenTextures(1, ids, 0)
            liveCloudTextureId = ids[0]
        }
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, liveCloudTextureId)

        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR_MIPMAP_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_REPEAT)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)

        GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, bitmap, 0)
        GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, 0)
    }

    /**
     * 2D value noise that tiles seamlessly in X with the given [periodX].
     * The X grid coordinates are wrapped modulo [periodX] so that
     * noise(0, y) == noise(periodX, y), eliminating the horizontal seam.
     */
    private fun tileableNoise(x: Float, y: Float, periodX: Int): Float {
        val ix = kotlin.math.floor(x).toInt()
        val iy = kotlin.math.floor(y).toInt()
        val fx = x - kotlin.math.floor(x)
        val fy = y - kotlin.math.floor(y)

        val sx = fx * fx * (3f - 2f * fx)
        val sy = fy * fy * (3f - 2f * fy)

        val ix0 = ((ix % periodX) + periodX) % periodX
        val ix1 = ((ix + 1) % periodX + periodX) % periodX

        val n00 = hash2d(ix0, iy)
        val n10 = hash2d(ix1, iy)
        val n01 = hash2d(ix0, iy + 1)
        val n11 = hash2d(ix1, iy + 1)

        val nx0 = n00 + sx * (n10 - n00)
        val nx1 = n01 + sx * (n11 - n01)
        return nx0 + sy * (nx1 - nx0)
    }

    /** Simple integer hash returning a float in [0, 1]. */
    private fun hash2d(x: Int, y: Int): Float {
        var h = x * 374761393 + y * 668265263
        h = (h xor (h ushr 13)) * 1274126177
        return (h and 0x7FFFFFFF).toFloat() / 0x7FFFFFFF.toFloat()
    }
}
