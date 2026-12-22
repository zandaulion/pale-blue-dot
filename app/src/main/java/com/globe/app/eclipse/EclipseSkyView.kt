package com.globe.app.eclipse

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.util.TypedValue
import android.view.View
import com.globe.app.R
import kotlin.math.min
import kotlin.math.pow

/**
 * The close-up for the sky view.
 *
 * Solar: the Sun and Moon at their true sizes as seen from the pin, zenith up,
 * with the sky darkening and the corona appearing at totality.
 * Lunar: the Moon's path through Earth's umbra and penumbra, celestial north up.
 */
class EclipseSkyView(context: Context) : View(context) {

    private var solar: EclipseGeometry.SolarView? = null
    private var lunar: EclipseGeometry.LunarShadow? = null
    private var track: List<DoubleArray> = emptyList()
    private var moonUp = true
    private var speedLabel: String? = null
    private var speedHighlighted = false

    private val density = resources.displayMetrics.density
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.5f * density }
    private val dashed = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 1.5f * density
        color = Color.argb(150, 210, 220, 235)
        pathEffect = DashPathEffect(floatArrayOf(6 * density, 5 * density), 0f)
    }
    private val label = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(205, 218, 232)
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12f, resources.displayMetrics)
    }
    private val clip = Path()

    fun showSolar(view: EclipseGeometry.SolarView, speed: String? = null, slowMo: Boolean = false) {
        solar = view; lunar = null
        speedLabel = speed; speedHighlighted = slowMo
        contentDescription = context.getString(R.string.eclipse_sky_description)
        invalidate()
    }

    /** [path] holds the Moon's centre (x, y in Earth radii) through the eclipse. */
    fun showLunar(shadow: EclipseGeometry.LunarShadow, path: List<DoubleArray>, moonAboveHorizon: Boolean, speed: String? = null) {
        lunar = shadow; solar = null; track = path; moonUp = moonAboveHorizon
        speedLabel = speed; speedHighlighted = false
        contentDescription = context.getString(R.string.eclipse_sky_lunar_description)
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        solar?.let { drawSolar(canvas, it) }
        lunar?.let { drawLunar(canvas, it) }
        speedLabel?.let { drawSpeedBadge(canvas, it) }
    }

    private fun drawSpeedBadge(canvas: Canvas, text: String) {
        val w = width.toFloat(); val h = height.toFloat()
        if (w <= 0f || h <= 0f) return
        val padH = 10f * density
        val padV = 4f * density
        label.textAlign = Paint.Align.CENTER
        val fm = label.fontMetrics
        val textW = label.measureText(text)
        val textH = fm.descent - fm.ascent
        val pillW = textW + padH * 2f
        val pillH = textH + padV * 2f
        val cx = w / 2f
        val bottom = h - 10f * density
        val top = bottom - pillH
        val left = cx - pillW / 2f
        val right = cx + pillW / 2f
        val r = pillH / 2f

        fill.shader = null
        fill.color = Color.argb(155, 12, 20, 34)
        canvas.drawRoundRect(left, top, right, bottom, r, r, fill)
        stroke.strokeWidth = 1f * density
        stroke.color = if (speedHighlighted) Color.argb(160, 255, 210, 120) else Color.argb(95, 173, 215, 255)
        canvas.drawRoundRect(left, top, right, bottom, r, r, stroke)
        stroke.strokeWidth = 1.5f * density

        val savedColor = label.color
        label.color = if (speedHighlighted) Color.rgb(255, 225, 160) else Color.rgb(220, 232, 245)
        canvas.drawText(text, cx, top + padV - fm.ascent, label)
        label.color = savedColor
    }

    private fun drawSolar(canvas: Canvas, v: EclipseGeometry.SolarView) {
        val w = width.toFloat(); val h = height.toFloat()
        val cx = w / 2; val cy = h / 2
        val scale = min(w, h) * 0.2f / v.sunRadius.toFloat()
        val up = v.sunAltitudeDeg > -0.5
        // The sky dims steadily as the Sun is covered and turns to night at totality.
        val dark = when {
            !up || v.isTotal -> 1f
            else -> 0.85f * v.obscuration.pow(1.5).toFloat()
        }
        val day = Color.rgb(64, 118, 182); val night = Color.rgb(7, 11, 26)
        canvas.drawColor(mix(day, night, dark))

        // Horizon, when it falls inside the frame (altitude 0 is below the Sun by its altitude).
        val horizonY = cy + Math.toRadians(v.sunAltitudeDeg).toFloat() * scale
        if (horizonY < h) {
            fill.color = Color.rgb(26, 34, 30)
            canvas.drawRect(0f, horizonY.coerceAtLeast(0f), w, h, fill)
        }

        val rs = v.sunRadius.toFloat() * scale
        val mx = cx + v.moonX.toFloat() * scale
        val my = cy - v.moonY.toFloat() * scale
        val rm = v.moonRadius.toFloat() * scale
        if (v.isTotal) {
            fill.shader = RadialGradient(cx, cy, rs * 3.2f,
                intArrayOf(Color.argb(235, 245, 248, 255), Color.argb(90, 190, 210, 255), Color.TRANSPARENT),
                floatArrayOf(0.3f, 0.5f, 1f), Shader.TileMode.CLAMP)
            canvas.drawCircle(cx, cy, rs * 3.2f, fill)
            fill.shader = null
        } else {
            // Soft glow around the bright Sun
            val glow = (90 * (1 - dark)).toInt()
            fill.shader = RadialGradient(cx, cy, rs * 1.7f, intArrayOf(Color.argb(glow, 255, 240, 200), Color.TRANSPARENT),
                floatArrayOf(rs / (rs * 1.7f), 1f), Shader.TileMode.CLAMP)
            canvas.drawCircle(cx, cy, rs * 1.7f, fill)
            fill.shader = null
            fill.shader = RadialGradient(cx, cy, rs,
                intArrayOf(Color.rgb(255, 252, 235), Color.rgb(255, 230, 160), Color.rgb(242, 170, 80)),
                floatArrayOf(0f, 0.75f, 1f), Shader.TileMode.CLAMP)
            canvas.drawCircle(cx, cy, rs, fill)
            fill.shader = null
        }
        fill.color = mix(Color.rgb(22, 26, 36), night, dark)
        if (v.isTotal) {
            // At totality the Moon is a silhouette against the corona.
            canvas.drawCircle(mx, my, rm, fill)
        } else {
            // In daylight the Moon is lost in the sky: only the part over the Sun shows.
            canvas.save()
            clip.reset(); clip.addCircle(cx, cy, rs, Path.Direction.CW)
            canvas.clipPath(clip)
            canvas.drawCircle(mx, my, rm, fill)
            canvas.restore()
            // A faint outline shows where the rest of the Moon is.
            canvas.drawCircle(mx, my, rm, dashed)
        }
        if (!up) {
            fill.color = Color.argb(150, 5, 8, 18)
            canvas.drawRect(0f, 0f, w, h, fill)
        }
    }

    private fun drawLunar(canvas: Canvas, s: EclipseGeometry.LunarShadow) {
        val w = width.toFloat(); val h = height.toFloat()
        val cx = w / 2; val cy = h / 2
        canvas.drawColor(Color.rgb(7, 11, 26))
        val scale = min(w, h) * 0.44f / s.penumbraRadius.toFloat()
        val rp = s.penumbraRadius.toFloat() * scale
        val ru = s.umbraRadius.toFloat() * scale

        fill.color = Color.argb(46, 150, 160, 185)
        canvas.drawCircle(cx, cy, rp, fill)
        fill.color = Color.argb(120, 95, 32, 18)
        canvas.drawCircle(cx, cy, ru, fill)
        stroke.color = Color.argb(120, 170, 182, 205); canvas.drawCircle(cx, cy, rp, stroke)
        stroke.color = Color.argb(170, 220, 120, 80); canvas.drawCircle(cx, cy, ru, stroke)

        // The Moon moves west to east through the shadow; draw its whole track.
        if (track.size > 1) {
            val path = Path()
            track.forEachIndexed { i, p ->
                val x = cx + p[0].toFloat() * scale; val y = cy - p[1].toFloat() * scale
                if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
            }
            canvas.drawPath(path, dashed)
        }

        val mx = cx + s.moonX.toFloat() * scale
        val my = cy - s.moonY.toFloat() * scale
        val rm = s.moonRadius.toFloat() * scale
        canvas.save()
        clip.reset(); clip.addCircle(mx, my, rm, Path.Direction.CW)
        canvas.clipPath(clip)
        fill.color = Color.rgb(212, 210, 200)
        canvas.drawCircle(mx, my, rm, fill)
        // Penumbra: darker toward the umbra. Umbra: copper red.
        if (rp > ru) {
            fill.shader = RadialGradient(cx, cy, rp, intArrayOf(Color.argb(185, 10, 12, 20), Color.TRANSPARENT),
                floatArrayOf(ru / rp, 1f), Shader.TileMode.CLAMP)
            canvas.drawCircle(cx, cy, rp, fill)
            fill.shader = null
        }
        fill.shader = RadialGradient(cx, cy, ru.coerceAtLeast(1f), intArrayOf(Color.rgb(92, 28, 14), Color.rgb(168, 66, 34)),
            floatArrayOf(0f, 1f), Shader.TileMode.CLAMP)
        canvas.drawCircle(cx, cy, ru, fill)
        fill.shader = null
        canvas.restore()
        stroke.color = Color.argb(200, 235, 235, 225); canvas.drawCircle(mx, my, rm, stroke)

        label.textAlign = Paint.Align.CENTER
        canvas.drawText(context.getString(R.string.eclipse_sky_umbra), cx, cy - ru + label.textSize * 1.4f, label)
        canvas.drawText(context.getString(R.string.eclipse_sky_penumbra), cx, cy - rp + label.textSize * 1.4f, label)
        label.textAlign = Paint.Align.LEFT
        canvas.drawText(context.getString(R.string.eclipse_sky_north) + " ↑", 10 * density, label.textSize + 8 * density, label)
        if (!moonUp) {
            fill.color = Color.argb(140, 5, 8, 18)
            canvas.drawRect(0f, 0f, w, h, fill)
        }
    }

    private fun mix(a: Int, b: Int, t: Float): Int {
        val u = t.coerceIn(0f, 1f)
        return Color.rgb(
            (Color.red(a) + (Color.red(b) - Color.red(a)) * u).toInt(),
            (Color.green(a) + (Color.green(b) - Color.green(a)) * u).toInt(),
            (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * u).toInt()
        )
    }
}
