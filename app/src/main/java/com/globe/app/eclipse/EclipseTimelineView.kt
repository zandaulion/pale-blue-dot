package com.globe.app.eclipse

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import com.globe.app.R
import com.globe.app.eclipse.EclipseGeometry.ContactKind

/**
 * A scrubber spanning one eclipse: coloured bands for its phases, ticks at
 * each contact, and a thumb for the scene time. Dragging seeks the scene.
 */
class EclipseTimelineView(context: Context) : View(context) {

    var onSeek: ((Long) -> Unit)? = null
    var onScrub: ((Boolean) -> Unit)? = null

    private var start = 0L
    private var end = 1L
    private var lunar = false
    private var contacts: Map<ContactKind, Long> = emptyMap()
    private var current = 0L

    private val density = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(190, 205, 222)
        textSize = android.util.TypedValue.applyDimension(android.util.TypedValue.COMPLEX_UNIT_SP, 11f, resources.displayMetrics)
        textAlign = Paint.Align.CENTER
    }
    private val pad = 14f * density

    init {
        isFocusable = true
        contentDescription = context.getString(R.string.eclipse_timeline_description)
        minimumHeight = (52 * density).toInt()
    }

    fun setEclipse(rangeStart: Long, rangeEnd: Long, isLunar: Boolean, contactList: List<EclipseGeometry.Contact>) {
        start = rangeStart; end = rangeEnd; lunar = isLunar
        contacts = contactList.associate { it.kind to it.timeMs }
        invalidate()
    }

    fun setTime(timeMs: Long) {
        if (timeMs != current) { current = timeMs; invalidate() }
    }

    private fun x(t: Long): Float = pad + (width - 2 * pad) * ((t - start).toFloat() / (end - start).coerceAtLeast(1))

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val y = 18f * density
        val h = 8f * density
        paint.style = Paint.Style.FILL
        paint.color = Color.argb(70, 160, 180, 205)
        canvas.drawRoundRect(pad, y - h / 2, width - pad, y + h / 2, h / 2, h / 2, paint)
        fun band(a: ContactKind, b: ContactKind, color: Int) {
            val t0 = contacts[a] ?: return
            val t1 = contacts[b] ?: return
            paint.color = color
            canvas.drawRoundRect(x(t0), y - h / 2, x(t1), y + h / 2, h / 2, h / 2, paint)
        }
        if (lunar) {
            band(ContactKind.P1, ContactKind.P4, Color.rgb(96, 112, 138))
            band(ContactKind.U1, ContactKind.U4, Color.rgb(165, 92, 62))
            band(ContactKind.U2, ContactKind.U3, Color.rgb(214, 74, 38))
        } else {
            band(ContactKind.P1, ContactKind.P4, Color.rgb(108, 128, 158))
            band(ContactKind.U1, ContactKind.U4, Color.rgb(255, 190, 80))
        }
        paint.color = Color.argb(200, 230, 238, 248)
        paint.strokeWidth = 1.5f * density
        for ((kind, t) in contacts) {
            val px = x(t)
            canvas.drawLine(px, y - h, px, y + h, paint)
            val label = when (kind) {
                ContactKind.P1 -> context.getString(R.string.eclipse_mark_start)
                ContactKind.GREATEST -> context.getString(R.string.eclipse_mark_greatest)
                ContactKind.P4 -> context.getString(R.string.eclipse_mark_end)
                else -> null
            } ?: continue
            canvas.drawText(label, px.coerceIn(pad + text.measureText(label) / 2, width - pad - text.measureText(label) / 2),
                y + h + text.textSize + 2 * density, text)
        }
        val tx = x(current.coerceIn(start, end))
        paint.color = Color.WHITE
        canvas.drawCircle(tx, y, 9f * density, paint)
        paint.color = Color.rgb(17, 27, 41)
        canvas.drawCircle(tx, y, 4f * density, paint)
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> { parent?.requestDisallowInterceptTouchEvent(true); onScrub?.invoke(true); seekTo(event.x) }
            MotionEvent.ACTION_MOVE -> seekTo(event.x)
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> { seekTo(event.x); onScrub?.invoke(false) }
        }
        return true
    }

    private fun seekTo(px: Float) {
        val f = ((px - pad) / (width - 2 * pad).coerceAtLeast(1f)).coerceIn(0f, 1f)
        val t = start + ((end - start) * f).toLong()
        current = t
        invalidate()
        onSeek?.invoke(t)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val step = (end - start) / 60
        val t = when (keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> current - step
            KeyEvent.KEYCODE_DPAD_RIGHT -> current + step
            else -> return super.onKeyDown(keyCode, event)
        }.coerceIn(start, end)
        current = t; invalidate(); onSeek?.invoke(t)
        return true
    }
}
