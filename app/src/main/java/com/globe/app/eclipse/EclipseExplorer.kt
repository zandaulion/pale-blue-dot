package com.globe.app.eclipse

import android.app.Activity
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.globe.app.GlobeSurfaceView
import com.globe.app.R
import com.globe.app.astro.Ephemeris
import com.globe.app.camera.OrbitCamera
import com.globe.app.eclipse.EclipseCatalog.Eclipse
import com.globe.app.eclipse.EclipseCatalog.Kind
import com.globe.app.eclipse.EclipseCatalog.Type
import com.globe.app.eclipse.EclipseGeometry.ContactKind
import com.globe.app.moon.MoonGuide
import com.globe.app.places.CityCatalog
import com.globe.app.places.SavedPlace
import com.globe.app.places.TimeZoneSuggester
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Explore one eclipse: the scene time is held inside the eclipse, the camera
 * follows the Sun (solar) or the Moon (lunar), and a pin marks where you stand.
 * Space view shows the shadow from space; Sky view adds a close-up of what the
 * pin sees. The activity owns the rest of the screen through [Host].
 */
class EclipseExplorer(
    private val activity: Activity,
    private val globe: GlobeSurfaceView,
    private val host: Host
) {
    interface Host {
        fun onEclipseModeChanged(active: Boolean)
        fun onEclipseTimeChanged()
        fun locale(): Locale
    }

    /** What the scene looked like before, restored on exit and saved instead of the locked pose. */
    class Before(val azimuth: Float, val elevation: Float, val distance: Float,
        val exploring: Boolean, val timeMs: Long, val playing: Boolean)

    var eclipse: Eclipse? = null
        private set
    val active: Boolean get() = eclipse != null
    var before: Before? = null
        private set

    private var contacts: List<EclipseGeometry.Contact> = emptyList()
    private var playlist: List<Eclipse> = emptyList()
    private var playlistIndex = -1
    private var observerFor: ((Eclipse) -> Pair<Double, Double>?)? = null
    private var rangeStart = 0L
    private var rangeEnd = 0L
    private var lat = 0.0
    private var lon = 0.0
    private var sky = false
    private var speedIndex = 1
    private var manualSpeed = false
    private var scrubbing = false
    private var lunarTrack: List<DoubleArray> = emptyList()
    private var localPeakMs: Long? = null
    private var localSummary: String? = null
    private var placeName: String? = null
    private var pathGeneration = 0
    private var observerGeneration = 0

    private val worker = Executors.newSingleThreadExecutor()
    private val ui = Handler(Looper.getMainLooper())
    private val dp = { v: Float -> TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, activity.resources.displayMetrics) }
    private val cities: List<SavedPlace> by lazy { CityCatalog.search("", activity) }

    // ---------------------------------------------------------------- views

    private val title = text(17f, Color.WHITE).apply { typeface = Typeface.DEFAULT_BOLD }
    // Phase and time on separate lines: one ticking line would wrap and unwrap as it changes.
    private val phase = text(14f, Color.rgb(255, 225, 160)).apply {
        minLines = 2
        // Equal-width digits, so the ticking time does not shift the line.
        fontFeatureSettings = "tnum"
    }
    private val here = text(14f, Color.WHITE).apply {
        // Tapping where you stand brings the pin back to the middle of the view.
        setOnClickListener {
            if (eclipse?.kind == Kind.SOLAR || sky) {
                performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                centerOnPin(globe.camera.distance)
            }
        }
    }
    private val local = text(13f, Color.rgb(190, 205, 222))
    private val lunarLegend = LinearLayout(activity).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(0, dp(4f).toInt(), 0, 0)
        visibility = View.GONE
        fun item(dotColor: Int, ring: Boolean, labelRes: Int) = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(View(activity).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    if (ring) {
                        setColor(Color.TRANSPARENT)
                        setStroke(dp(1.5f).toInt(), dotColor)
                    } else {
                        setColor(dotColor)
                    }
                }
            }, LinearLayout.LayoutParams(dp(9f).toInt(), dp(9f).toInt()).apply { marginEnd = dp(5f).toInt() })
            addView(text(12f, Color.rgb(190, 205, 222)).apply {
                text = activity.getString(labelRes)
                setPadding(0, 0, 0, 0)
            })
        }
        val gap = { LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginEnd = dp(12f).toInt() } }
        addView(item(Color.rgb(245, 165, 92), false, R.string.eclipse_lunar_legend_all), gap())
        addView(item(Color.rgb(130, 185, 245), false, R.string.eclipse_lunar_legend_edge), gap())
        addView(item(Color.rgb(255, 244, 212), true, R.string.eclipse_lunar_legend_now))
    }
    private val timeline = EclipseTimelineView(activity)
    private val playButton = button("") { togglePlay() }
    private val speedButton = button("") { cycleSpeed() }
    private val viewButton = button("") { setSky(!sky) }.apply {
        typeface = Typeface.DEFAULT_BOLD
        compoundDrawablePadding = dp(5f).toInt()
        setPadding(dp(8f).toInt(), 0, dp(8f).toInt(), 0)
        ellipsize = android.text.TextUtils.TruncateAt.END
    }
    // In right-to-left layouts "previous" points right.
    private val rtl = activity.resources.configuration.layoutDirection == View.LAYOUT_DIRECTION_RTL
    private val prevEclipseButton = button(if (rtl) "›" else "‹") { stepEclipse(-1) }.apply {
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
        contentDescription = activity.getString(R.string.eclipse_prev)
    }
    private val nextEclipseButton = button(if (rtl) "‹" else "›") { stepEclipse(1) }.apply {
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
        contentDescription = activity.getString(R.string.eclipse_next)
    }
    private val skyView = EclipseSkyView(activity)
    private val skyCard = FrameLayout(activity).apply {
        background = card(); clipToOutline = true
        isClickable = true
        setPadding(dp(2f).toInt(), dp(2f).toInt(), dp(2f).toInt(), dp(2f).toInt())
        addView(skyView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        visibility = View.GONE
    }
    private val controls = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        background = card()
        setPadding(dp(16f).toInt(), dp(8f).toInt(), dp(16f).toInt(), dp(10f).toInt())
        isClickable = true
        val header = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(title, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(6f).toInt()
            })
            addView(prevEclipseButton, LinearLayout.LayoutParams(dp(48f).toInt(), dp(48f).toInt()).apply {
                marginEnd = dp(4f).toInt()
            })
            addView(nextEclipseButton, LinearLayout.LayoutParams(dp(48f).toInt(), dp(48f).toInt()).apply {
                marginEnd = dp(2f).toInt()
            })
            addView(text(28f, Color.WHITE).apply {
                text = "×"; gravity = Gravity.CENTER
                minWidth = dp(48f).toInt(); minHeight = dp(48f).toInt()
                contentDescription = activity.getString(R.string.eclipse_close)
                setOnClickListener { exit() }
            })
        }
        addView(header)
        addView(phase)
        addView(timeline, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(52f).toInt()))
        addView(LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            val jumpStart = button("⏮\uFE0E") { seek(contacts.firstOrNull()?.timeMs ?: rangeStart) }
                .apply { contentDescription = activity.getString(R.string.eclipse_jump_start) }
            val jumpMax = button(activity.getString(R.string.eclipse_mark_greatest)) { seek(greatest()) }
                .apply { contentDescription = activity.getString(R.string.eclipse_jump_greatest) }
            val weights = floatArrayOf(0.88f, 0.88f, 1.16f, 0.88f, 1.38f)
            val buttons = listOf(jumpStart, playButton, speedButton, jumpMax, viewButton)
            buttons.forEachIndexed { i, b ->
                addView(b, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, weights[i]).apply {
                    marginStart = if (i == buttons.lastIndex) dp(4f).toInt() else 0
                    marginEnd = if (i == buttons.lastIndex) 0 else dp(4f).toInt()
                })
            }
        })
        addView(here)
        addView(local)
        addView(lunarLegend)
    }
    private val pin = object : View(activity) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        var screen: FloatArray? = null
        override fun onDraw(canvas: Canvas) {
            val p = screen ?: return
            val r = dp(7f)
            paint.style = Paint.Style.FILL
            paint.color = Color.argb(90, 0, 0, 0)
            canvas.drawCircle(p[0], p[1], r * 1.9f, paint)
            paint.color = Color.rgb(255, 92, 92)
            canvas.drawCircle(p[0], p[1], r, paint)
            paint.style = Paint.Style.STROKE; paint.strokeWidth = dp(2f); paint.color = Color.WHITE
            canvas.drawCircle(p[0], p[1], r, paint)
        }
    }.apply { contentDescription = activity.getString(R.string.eclipse_observer_pin) }
    private val layer = FrameLayout(activity).apply { visibility = View.GONE }

    init {
        timeline.onSeek = { seek(it) }
        timeline.onScrub = { scrubbing = it; if (it) globe.sceneClock.setPlaying(false) }
        layer.addView(pin, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        layer.addView(skyCard)
        layer.addView(controls)
        layer.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> layout() }
    }

    /** Add the explorer's layer above the globe; the activity's panels should sit above it. */
    fun attach(root: FrameLayout) {
        root.addView(layer, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
    }

    // ------------------------------------------------------------- lifecycle

    fun enter(
        e: Eclipse,
        eclipses: List<Eclipse> = listOf(e),
        observerFor: ((Eclipse) -> Pair<Double, Double>?)? = null,
        preserveSky: Boolean? = null
    ) {
        if (active) exit(restore = false)
        val clock = globe.sceneClock
        val cam = globe.camera
        before = before ?: Before(cam.azimuth, cam.elevation, cam.distance, clock.isExploring, clock.nowMs(), clock.isPlaying)
        eclipse = e
        playlist = eclipses
        playlistIndex = eclipses.indexOfFirst { it === e }.takeIf { it >= 0 }
            ?: eclipses.indexOfFirst { it.greatestMs == e.greatestMs && it.kind == e.kind }
        this.observerFor = observerFor
        val solar = e.kind == Kind.SOLAR
        sky = preserveSky ?: solar
        val initial = observerFor?.invoke(e)
        lat = initial?.first ?: e.lat
        lon = initial?.second ?: e.lon
        contacts = if (solar) EclipseGeometry.solarContacts(e.greatestMs) else EclipseGeometry.lunarContacts(e.greatestMs)
        val first = contacts.first().timeMs
        val last = contacts.last().timeMs
        val margin = maxOf(15 * 60_000L, (last - first) / 12)
        rangeStart = first - margin
        rangeEnd = last + margin
        timeline.setEclipse(rangeStart, rangeEnd, !solar, contacts)
        title.text = "${typeName(activity, e)} · ${dateFormat().format(Date(e.greatestMs))}"
        lunarTrack = emptyList()
        globe.renderer.eclipsePathRenderer.setPath(emptyList())
        globe.renderer.earthRenderer.lunarVisibility = if (solar) null else EclipseShading.LunarVisibility.forContacts(contacts)

        val startTime = contacts.firstOrNull { it.kind == ContactKind.P1 }?.timeMs ?: rangeStart
        manualSpeed = false
        localPeakMs = null
        clock.enter(startTime)
        clock.setRate(effectiveSpeedMinPerSec(e, startTime) * 60.0)
        globe.renderer.showIndicators = false
        globe.renderer.showIss = false
        skyCard.visibility = if (sky) View.VISIBLE else View.GONE
        cam.lock = lockFor(e, clock.nowMs())
        framePose(e)
        globe.renderer.beforeFrame = { t -> eclipse?.let { globe.camera.lock = lockFor(it, t) } }
        globe.dragHandle = pinHandle
        cam.idleSpin = false

        layer.visibility = View.VISIBLE
        updateViewButton()
        updateStepButtons()
        host.onEclipseModeChanged(true)
        layout()
        computeInBackground(e)
        observerChanged()
        ui.removeCallbacks(tick); ui.post(tick)
    }

    fun exit(restore: Boolean = true) {
        if (!active) return
        eclipse = null
        pathGeneration++
        observerGeneration++
        ui.removeCallbacks(tick)
        globe.renderer.beforeFrame = null
        globe.dragHandle = null
        globe.camera.lock = null
        globe.camera.idleSpin = true
        globe.renderer.setFraming(0f, 0f)
        globe.renderer.eclipsePathRenderer.setPath(emptyList())
        globe.renderer.earthRenderer.lunarVisibility = null
        globe.renderer.showIndicators = true
        layer.visibility = View.GONE
        if (restore) {
            before?.let { b ->
                globe.camera.restore(b.azimuth, b.elevation, b.distance)
                val clock = globe.sceneClock
                if (b.exploring) { clock.enter(b.timeMs); clock.setPlaying(b.playing) } else clock.exit()
            }
            before = null
            host.onEclipseModeChanged(false)
        }
    }

    /** A tap on the globe moves the pin there. */
    fun onGlobeTap(x: Float, y: Float): Boolean {
        if (!active) return false
        val picked = globe.renderer.pick(x, y, globe.width, globe.height) ?: return true
        lat = picked[0]; lon = picked[1]
        globe.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        observerChanged()
        return true
    }

    private val pinHandle = object : GlobeSurfaceView.DragHandle {
        override fun claims(x: Float, y: Float): Boolean {
            val p = pin.screen ?: return false
            val dx = x - p[0]; val dy = y - p[1]
            return dx * dx + dy * dy < dp(32f) * dp(32f)
        }
        override fun moveTo(x: Float, y: Float) {
            val picked = globe.renderer.pick(x, y, globe.width, globe.height) ?: return
            lat = picked[0]; lon = picked[1]
            placeName = null
            pin.screen = floatArrayOf(x, y); pin.invalidate()
        }
        override fun release() { observerChanged() }
    }

    // --------------------------------------------------------------- actions

    private fun seek(t: Long) {
        globe.sceneClock.seek(t.coerceIn(rangeStart, rangeEnd))
        update()
    }

    private fun togglePlay() {
        val clock = globe.sceneClock
        if (!clock.isPlaying && clock.nowMs() >= rangeEnd) clock.seek(rangeStart)
        clock.setPlaying(!clock.isPlaying)
        update()
    }

    /** Solar: Auto → 1 → 5 → 20 → Auto (min/s). Lunar has no automatic slowdown: 1 → 5 → 20 → 1. */
    private fun cycleSpeed() {
        val e = eclipse ?: return
        if (e.kind == Kind.SOLAR) {
            when {
                !manualSpeed -> { manualSpeed = true; speedIndex = 0 }
                speedIndex == SPEEDS.lastIndex -> manualSpeed = false
                else -> speedIndex++
            }
        } else {
            manualSpeed = true
            speedIndex = (speedIndex + 1) % SPEEDS.size
        }
        globe.sceneClock.setRate(effectiveSpeedMinPerSec(e, globe.sceneClock.nowMs()) * 60.0)
        update()
    }

    private fun effectiveSpeedMinPerSec(e: Eclipse, t: Long): Double {
        return if (autoSpeed(e)) EclipseGeometry.solarPeakSpeed(contacts, t, localPeakMs)
        else SPEEDS[speedIndex].toDouble()
    }

    /** Solar eclipses start in Auto: 5 min/s, easing to 1 min/s around the maximum seen from the pin. */
    private fun autoSpeed(e: Eclipse) = !manualSpeed && e.kind == Kind.SOLAR

    private fun setSky(value: Boolean) {
        sky = value
        skyCard.visibility = if (sky) View.VISIBLE else View.GONE
        // Lunar Sky turns the camera to the half of Earth facing the Moon, where the pin is chosen.
        eclipse?.takeIf { it.kind == Kind.LUNAR }?.let { framePose(it) }
        updateViewButton()
        layout()
        update()
    }

    private fun updateViewButton() {
        val darkInk = Color.rgb(17, 27, 41)
        viewButton.text = activity.getString(if (sky) R.string.eclipse_view_space else R.string.eclipse_view_sky)
        viewButton.contentDescription = activity.getString(
            if (sky) R.string.eclipse_view_space_description else R.string.eclipse_view_sky_description)
        viewButton.setTextColor(darkInk)
        viewButton.background = GradientDrawable().apply {
            cornerRadius = dp(22f)
            setColor(if (sky) Color.rgb(255, 210, 120) else Color.rgb(173, 215, 255))
            setStroke(dp(1.5f).toInt(), if (sky) Color.rgb(255, 236, 190) else Color.rgb(225, 242, 255))
        }
        val icon = viewIcon(toSpace = sky, color = darkInk)
        viewButton.setCompoundDrawablesRelative(icon, null, null, null)
    }

    /** Crisp 14dp glyph for the Space/Sky toggle: ringed planet for Space, horizon arc + orb for Sky. */
    private fun viewIcon(toSpace: Boolean, color: Int): android.graphics.drawable.Drawable {
        val size = dp(15f).toInt()
        return object : android.graphics.drawable.Drawable() {
            private val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
            override fun draw(canvas: Canvas) {
                val s = bounds.width().toFloat()
                val cx = bounds.exactCenterX()
                val cy = bounds.exactCenterY()
                if (toSpace) {
                    p.style = Paint.Style.FILL
                    canvas.drawCircle(cx, cy, s * 0.28f, p)
                    p.style = Paint.Style.STROKE
                    p.strokeWidth = dp(1.4f)
                    canvas.save()
                    canvas.rotate(-22f, cx, cy)
                    canvas.drawOval(cx - s * 0.46f, cy - s * 0.16f, cx + s * 0.46f, cy + s * 0.16f, p)
                    canvas.restore()
                } else {
                    p.style = Paint.Style.FILL
                    canvas.drawCircle(cx, cy - s * 0.08f, s * 0.22f, p)
                    p.style = Paint.Style.STROKE
                    p.strokeWidth = dp(1.5f)
                    p.strokeCap = Paint.Cap.ROUND
                    val y = cy + s * 0.30f
                    canvas.drawLine(cx - s * 0.42f, y, cx + s * 0.42f, y, p)
                }
            }
            override fun setAlpha(alpha: Int) { p.alpha = alpha }
            override fun setColorFilter(cf: android.graphics.ColorFilter?) { p.colorFilter = cf }
            @Deprecated("Deprecated in Java")
            override fun getOpacity(): Int = android.graphics.PixelFormat.TRANSLUCENT
        }.apply { setBounds(0, 0, size, size) }
    }

    private fun stepEclipse(delta: Int) {
        val target = playlistIndex + delta
        if (target !in playlist.indices) return
        val list = playlist
        val obs = observerFor
        val next = list[target]
        val keepSky = if (next.kind == eclipse?.kind) sky else if (sky) true else null
        enter(next, list, obs, preserveSky = keepSky)
    }

    private fun updateStepButtons() {
        val hasList = playlist.size > 1 && playlistIndex >= 0
        val hasPrev = hasList && playlistIndex > 0
        val hasNext = hasList && playlistIndex < playlist.lastIndex
        val visibility = if (hasList) View.VISIBLE else View.GONE
        prevEclipseButton.visibility = visibility
        nextEclipseButton.visibility = visibility
        prevEclipseButton.isEnabled = hasPrev
        nextEclipseButton.isEnabled = hasNext
        prevEclipseButton.setTextColor(if (hasPrev) Color.rgb(173, 215, 255) else Color.rgb(90, 104, 122))
        nextEclipseButton.setTextColor(if (hasNext) Color.rgb(173, 215, 255) else Color.rgb(90, 104, 122))
    }

    private fun greatest(): Long = contacts.first { it.kind == ContactKind.GREATEST }.timeMs

    // ---------------------------------------------------------- per frame

    private val tick = object : Runnable {
        override fun run() {
            if (!active) return
            update()
            ui.postDelayed(this, 33L)
        }
    }

    private fun update() {
        val e = eclipse ?: return
        val clock = globe.sceneClock
        val t = clock.nowMs()
        if (clock.isPlaying && t >= rangeEnd) { clock.setPlaying(false); clock.seek(rangeEnd) }
        timeline.setTime(t)
        playButton.text = if (clock.isPlaying) "❚❚" else "▶\uFE0E"
        playButton.contentDescription = activity.getString(if (clock.isPlaying) R.string.eclipse_pause else R.string.eclipse_play)
        val speedMinPerSec = effectiveSpeedMinPerSec(e, t)
        val targetRate = speedMinPerSec * 60.0
        if (abs(clock.rate - targetRate) > 0.5) clock.setRate(targetRate)
        val displaySpeed = speedMinPerSec.roundToInt().coerceAtLeast(1)
        val auto = autoSpeed(e)
        val speedText = activity.getString(if (auto) R.string.eclipse_speed_auto else R.string.eclipse_speed, displaySpeed)
        val slowMo = auto && speedMinPerSec < 4.95
        speedButton.text = if (auto) activity.getString(R.string.eclipse_speed_auto_short) else speedText
        speedButton.contentDescription = activity.getString(
            if (auto) R.string.eclipse_speed_auto_description else R.string.eclipse_speed_description, displaySpeed)
        phase.text = phaseText(e, t)

        val bodies = Ephemeris.at(t)
        val where = placeName?.let { activity.getString(R.string.eclipse_observer_near, it) } ?: formatLatLon(lat, lon)
        if (e.kind == Kind.SOLAR) {
            val view = EclipseGeometry.solarView(bodies, lat, lon)
            here.text = "$where\n" + if (view.sunAltitudeDeg < -0.5) activity.getString(R.string.eclipse_here_sun_below)
                else activity.getString(R.string.eclipse_here_sun_covered, percent(view.obscuration), view.sunAltitudeDeg.roundToInt())
            if (sky) skyView.showSolar(view, speedText, slowMo)
        } else {
            val altitude = EclipseGeometry.moonAltitudeDeg(bodies, lat, lon)
            here.text = "$where\n" + if (altitude < -0.5) activity.getString(R.string.eclipse_here_moon_below)
                else activity.getString(R.string.eclipse_here_moon_up, altitude.roundToInt())
            if (sky) skyView.showLunar(EclipseGeometry.lunarShadow(bodies), lunarTrack, altitude >= -0.5, speedText)
        }
        local.text = when {
            e.kind == Kind.LUNAR && !sky -> activity.getString(R.string.eclipse_lunar_space_hint)
            localSummary != null -> localSummary
            e.kind == Kind.SOLAR -> activity.getString(R.string.eclipse_here_working)
            else -> activity.getString(R.string.eclipse_observer_hint)
        }
        lunarLegend.visibility = if (e.kind == Kind.LUNAR && sky) View.VISIBLE else View.GONE
        updatePin()
        host.onEclipseTimeChanged()
    }

    private fun updatePin() {
        val p = EclipseGeometry.surfacePoint(lat, lon)
        val world = floatArrayOf(p[0].toFloat() * 1.01f, p[1].toFloat() * 1.01f, p[2].toFloat() * 1.01f)
        val cam = globe.camera.getPosition()
        val facing = world[0] * (cam[0] - world[0]) + world[1] * (cam[1] - world[1]) + world[2] * (cam[2] - world[2]) > 0
        pin.screen = if (facing) globe.renderer.projectWorldToScreen(world, globe.width, globe.height)?.let {
            floatArrayOf(it[0] + globe.left - layer.left, it[1] + globe.top - layer.top)
        } else null
        pin.invalidate()
    }

    /**
     * Only the lunar Space view follows a moving body (the Moon, seen from Earth's side). Views of
     * Earth hold still with the globe, so the pin stays put while the shadow moves across it.
     */
    private fun lockFor(e: Eclipse, t: Long): OrbitCamera.Lock? {
        if (e.kind == Kind.SOLAR || sky) return null
        val m = Ephemeris.moonDirection(t)
        return OrbitCamera.Lock(floatArrayOf(m[0] * MoonGuide.DISTANCE, m[1] * MoonGuide.DISTANCE, m[2] * MoonGuide.DISTANCE), m)
    }

    /** Starting angles for the current view: the whole Moon, or the globe centred on the pin. */
    private fun framePose(e: Eclipse) {
        if (e.kind == Kind.LUNAR && !sky) {
            globe.camera.restore(0f, 0f, 8f)
        } else if (e.kind == Kind.LUNAR) {
            val wide = layer.width > layer.height && layer.width >= dp(600f)
            centerOnPin(if (wide) 5.2f else 7.8f)
        } else {
            centerOnPin(4.2f)
        }
    }

    /** Turn the still globe so the pin faces the camera (the same angles as OrbitCamera.flyTo). */
    private fun centerOnPin(distance: Float) {
        val lonRad = Math.toRadians(lon)
        val az = Math.toDegrees(kotlin.math.atan2(-cos(lonRad), sin(lonRad)))
        globe.camera.restore(az.toFloat(), lat.toFloat(), distance)
    }

    // ------------------------------------------------------ background work

    private fun computeInBackground(e: Eclipse) {
        val generation = ++pathGeneration
        val start = rangeStart; val end = rangeEnd
        val cs = contacts
        worker.execute {
            if (e.kind == Kind.SOLAR) {
                val u1 = cs.firstOrNull { it.kind == ContactKind.U1 }?.timeMs
                val u4 = cs.firstOrNull { it.kind == ContactKind.U4 }?.timeMs
                val path = if (u1 != null && u4 != null) EclipseGeometry.centralPath(u1, u4) else emptyList()
                ui.post { if (generation == pathGeneration) globe.renderer.eclipsePathRenderer.setPath(path) }
            } else {
                val track = ArrayList<DoubleArray>()
                var t = start
                while (t <= end) {
                    val s = EclipseGeometry.lunarShadow(Ephemeris.at(t))
                    track += doubleArrayOf(s.moonX, s.moonY)
                    t += 5 * 60_000L
                }
                ui.post { if (generation == pathGeneration) lunarTrack = track }
            }
        }
    }

    /** Recompute the place name and what the pin sees over the whole eclipse. */
    private fun observerChanged() {
        val e = eclipse ?: return
        val generation = ++observerGeneration
        val la = lat; val lo = lon
        placeName = nearestCity(la, lo)
        localPeakMs = null
        localSummary = if (e.kind == Kind.LUNAR) {
            activity.getString(when (EclipseGeometry.localLunar(contacts, la, lo)) {
                EclipseGeometry.LunarLocalVisibility.ALL -> R.string.eclipse_lunar_here_all
                EclipseGeometry.LunarLocalVisibility.RISING -> R.string.eclipse_lunar_here_rising
                EclipseGeometry.LunarLocalVisibility.SETTING -> R.string.eclipse_lunar_here_setting
                EclipseGeometry.LunarLocalVisibility.PARTIAL -> R.string.eclipse_lunar_here_partial
                EclipseGeometry.LunarLocalVisibility.NONE -> R.string.eclipse_here_none
            })
        } else null
        update()
        if (e.kind != Kind.SOLAR) return
        val start = rangeStart; val end = rangeEnd
        worker.execute {
            val circumstances = EclipseGeometry.localSolar(start, end, la, lo)
            val peak = circumstances.maximum?.takeIf { circumstances.sunAltitudeAtMaxDeg >= -0.5 }
            val zone = TimeZoneSuggester.suggest(activity, la, lo)?.let { TimeZone.getTimeZone(it) }
            val summary = summarize(circumstances, zone)
            ui.post { if (generation == observerGeneration) { localPeakMs = peak; localSummary = summary; update() } }
        }
    }

    private fun summarize(c: EclipseGeometry.LocalCircumstances, zone: TimeZone?): String {
        val max = c.maximum ?: return activity.getString(R.string.eclipse_here_none)
        if (c.sunAltitudeAtMaxDeg < -0.5) return activity.getString(R.string.eclipse_here_none)
        val clock = SimpleDateFormat(android.text.format.DateFormat.getBestDateTimePattern(host.locale(), "Hmz"), host.locale())
            .apply { timeZone = zone ?: TimeZone.getTimeZone("UTC") }
        val central = c.centralDurationMs
        return when {
            central != null && c.total -> activity.getString(R.string.eclipse_here_total, duration(activity, central), clock.format(Date(c.centralBegin!!)))
            central != null -> activity.getString(R.string.eclipse_here_annular, duration(activity, central), clock.format(Date(c.centralBegin!!)))
            else -> activity.getString(R.string.eclipse_here_partial, percent(c.maxObscuration), clock.format(Date(max)))
        }
    }

    private fun nearestCity(la: Double, lo: Double): String? {
        val a = Math.toRadians(la)
        var best: SavedPlace? = null
        var bestCos = cos(Math.toRadians(3.0))
        for (city in cities) {
            val b = Math.toRadians(city.lat)
            val c = sin(a) * sin(b) + cos(a) * cos(b) * cos(Math.toRadians(city.lon - lo))
            if (c > bestCos) { bestCos = c; best = city }
        }
        return best?.name?.substringBefore(',')
    }

    // ----------------------------------------------------------- formatting

    private fun phaseText(e: Eclipse, t: Long): String {
        val at = { k: ContactKind -> contacts.firstOrNull { it.kind == k }?.timeMs }
        val p1 = at(ContactKind.P1); val p4 = at(ContactKind.P4)
        val u1 = at(ContactKind.U1); val u4 = at(ContactKind.U4)
        val u2 = at(ContactKind.U2); val u3 = at(ContactKind.U3)
        fun inside(a: Long?, b: Long?) = a != null && b != null && t in a..b
        val name = when {
            p1 != null && t < p1 -> R.string.eclipse_phase_before
            p4 != null && t > p4 -> R.string.eclipse_phase_after
            e.kind == Kind.SOLAR && inside(u1, u4) ->
                if (EclipseGeometry.shadow(Ephemeris.at(t)).umbraAtCenter > 0) R.string.eclipse_phase_central_total
                else R.string.eclipse_phase_central_annular
            e.kind == Kind.SOLAR -> R.string.eclipse_phase_partial
            inside(u2, u3) -> R.string.eclipse_phase_totality
            inside(u1, u4) -> R.string.eclipse_phase_partial
            else -> R.string.eclipse_phase_penumbral
        }
        val g = greatest()
        val offset = t - g
        val relative = when {
            abs(offset) < 60_000L -> activity.getString(R.string.eclipse_at_greatest)
            offset < 0 -> activity.getString(R.string.eclipse_before_greatest, duration(activity, -offset))
            else -> activity.getString(R.string.eclipse_after_greatest, duration(activity, offset))
        }
        return "${activity.getString(name)}\n$relative"
    }

    private fun percent(value: Double): String = NumberFormat.getPercentInstance(host.locale()).format(value)

    private fun formatLatLon(la: Double, lo: Double): String = String.format(host.locale(), "%.1f°%s %.1f°%s",
        abs(la), if (la >= 0) "N" else "S", abs(lo), if (lo >= 0) "E" else "W")

    private fun dateFormat() = SimpleDateFormat(android.text.format.DateFormat.getBestDateTimePattern(host.locale(), "yMMMd"), host.locale())

    // ---------------------------------------------------------------- layout

    /** Sky card on top when shown, controls at the bottom, globe framed in what is left. */
    private fun layout() {
        val w = layer.width; val h = layer.height
        if (w == 0 || h == 0) return
        val gap = dp(12f).toInt()
        val wide = w > h && w >= dp(600f)
        val cardWidth = if (wide) minOf(dp(420f).toInt(), w / 2) else minOf(w - 2 * gap, dp(560f).toInt())
        setFrame(controls, cardWidth, FrameLayout.LayoutParams.WRAP_CONTENT,
            if (wide) Gravity.END or Gravity.BOTTOM else Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL, gap, gap)
        // Both layouts keep clear of the time label and Settings button along the top.
        val top = gap + dp(56f).toInt()
        val skyHeight = if (wide) h - top - controls.height - 2 * gap else (h * 0.36f).toInt()
        setFrame(skyCard, cardWidth, skyHeight.coerceAtLeast(dp(120f).toInt()),
            if (wide) Gravity.END or Gravity.TOP else Gravity.TOP or Gravity.CENTER_HORIZONTAL,
            gap, top)
        layer.post {
            if (!active) return@post
            if (wide) {
                // Centre the globe in the space left of the cards (a positive frame shifts it left).
                globe.renderer.setFraming((cardWidth + gap).toFloat() / w, 0f)
            } else {
                val visibleTop = if (sky) skyCard.bottom.toFloat() else dp(56f)
                val bottom = controls.top.toFloat().takeIf { it > 0 } ?: h.toFloat()
                val center = (visibleTop + bottom) / 2f / h
                globe.renderer.setFraming(0f, 2f * center - 1f)
            }
        }
    }

    /** Only touch layout params that changed: this runs from a layout listener. */
    private fun setFrame(view: View, width: Int, height: Int, gravity: Int, margin: Int, top: Int) {
        val current = view.layoutParams as? FrameLayout.LayoutParams
        if (current != null && current.width == width && current.height == height && current.gravity == gravity &&
            current.leftMargin == margin && current.topMargin == top) return
        view.layoutParams = FrameLayout.LayoutParams(width, height, gravity).apply { setMargins(margin, top, margin, margin) }
    }

    // --------------------------------------------------------------- helpers

    private fun text(size: Float, color: Int) = TextView(activity).apply {
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(color)
        setPadding(0, dp(2f).toInt(), 0, dp(2f).toInt())
    }

    private fun button(label: String, action: () -> Unit) = TextView(activity).apply {
        text = label
        gravity = Gravity.CENTER
        setTextColor(Color.rgb(173, 215, 255))
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
        minHeight = dp(44f).toInt()
        maxLines = 1
        background = GradientDrawable().apply {
            cornerRadius = dp(10f)
            setColor(Color.rgb(28, 43, 62))
        }
        setOnClickListener { performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); action() }
    }

    private fun card() = GradientDrawable().apply {
        cornerRadius = dp(18f)
        setColor(Color.argb(235, 17, 27, 41))
        setStroke(dp(1f).toInt(), Color.rgb(64, 86, 107))
    }

    companion object {
        /** Playback speeds, in simulated minutes per second. */
        private val SPEEDS = intArrayOf(1, 5, 20)

        fun typeName(context: android.content.Context, e: Eclipse): String = context.getString(
            when (e.kind) {
                Kind.SOLAR -> when (e.type) {
                    Type.TOTAL -> R.string.eclipse_total_solar
                    Type.ANNULAR -> R.string.eclipse_annular_solar
                    Type.HYBRID -> R.string.eclipse_hybrid_solar
                    else -> R.string.eclipse_partial_solar
                }
                Kind.LUNAR -> when (e.type) {
                    Type.TOTAL -> R.string.eclipse_total_lunar
                    Type.PARTIAL -> R.string.eclipse_partial_lunar
                    else -> R.string.eclipse_penumbral_lunar
                }
            }
        )

        fun duration(context: android.content.Context, ms: Long): String {
            val s = (ms / 1000).toInt()
            // The second number is zero-padded so a ticking readout keeps its width ("7 min 09 s").
            val pad = { n: Int -> String.format(context.resources.configuration.locales[0], "%02d", n) }
            return when {
                s >= 3600 -> context.getString(R.string.eclipse_hours_minutes, s / 3600, pad((s % 3600) / 60))
                s >= 60 -> context.getString(R.string.eclipse_minutes_seconds, s / 60, pad(s % 60))
                else -> context.getString(R.string.eclipse_seconds, s)
            }
        }

        /** One line describing how long or how deep an eclipse is, from the catalog. */
        fun summary(context: android.content.Context, e: Eclipse, locale: Locale): String? {
            val fmt = { s: Int? -> s?.let { duration(context, it * 1000L) } }
            return when {
                e.kind == Kind.SOLAR && e.type == Type.PARTIAL -> {
                    // NASA gives the magnitude (fraction of the Sun's diameter); show the area covered.
                    val covered = EclipseGeometry.discOverlap(1.0, 1.0, 2.0 - 2.0 * e.magnitude)
                    context.getString(R.string.eclipse_summary_partial_solar, NumberFormat.getPercentInstance(locale).format(covered))
                }
                e.kind == Kind.SOLAR && e.type == Type.ANNULAR -> fmt(e.durationS)?.let { context.getString(R.string.eclipse_summary_annularity, it) }
                e.kind == Kind.SOLAR -> fmt(e.durationS)?.let { context.getString(R.string.eclipse_summary_totality, it) }
                e.type == Type.TOTAL -> fmt(e.durationS)?.let { context.getString(R.string.eclipse_summary_lunar_total, it) }
                e.type == Type.PARTIAL -> fmt(e.partialS)?.let { context.getString(R.string.eclipse_summary_lunar_partial, it) }
                else -> fmt(e.penumbralS)?.let { context.getString(R.string.eclipse_summary_penumbral, it) }
            }
        }
    }
}
