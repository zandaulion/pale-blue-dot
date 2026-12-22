package com.globe.app.explore

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import com.globe.app.R

/**
 * Building blocks for the Explore hub: a wide hero card, two-column cards with
 * a live line and optional progress, list rows, section headings and compact
 * event rows. Colours follow the companion panel.
 */
class ExploreHub(private val context: Context) {

    private val density = context.resources.displayMetrics.density
    private fun dp(v: Float) = (v * density).toInt()

    private val cardColor = Color.rgb(22, 36, 58)
    private val cardStroke = Color.rgb(43, 64, 88)
    private val subColor = Color.rgb(170, 186, 204)
    val amber = Color.rgb(255, 210, 120)

    fun hero(icon: Int, title: String, line: String, chip: String?, action: () -> Unit): View =
        LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = pressable(GradientDrawable(GradientDrawable.Orientation.TL_BR,
                intArrayOf(Color.rgb(29, 43, 69), cardColor)).apply {
                cornerRadius = dp(14f).toFloat(); setStroke(dp(1f), Color.rgb(74, 95, 120))
            })
            setPadding(dp(14f), dp(14f), dp(14f), dp(14f))
            addView(icon(icon, 46f))
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(12f), 0, 0, 0)
                addView(text(title, 17f, Color.WHITE, bold = true))
                addView(text(line, 13f, subColor))
                chip?.let { addView(chipView(it)) }
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            clickable(this, listOfNotNull(title, line, chip).joinToString(". "), action)
        }

    /** Cards two to a row; a lone last card keeps half the width. */
    fun grid(cards: List<View>): View = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        cards.chunked(2).forEach { pair ->
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.HORIZONTAL
                pair.forEachIndexed { i, card ->
                    addView(card, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f).apply {
                        if (i == 0) marginEnd = dp(5f) else marginStart = dp(5f)
                    })
                }
                if (pair.size == 1) addView(View(context), LinearLayout.LayoutParams(0, 0, 1f).apply { marginStart = dp(5f) })
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(10f)
            })
        }
    }

    /** [progress] is done/total, shown as a thin amber bar. */
    fun card(icon: Int, title: String, line: String, lineColor: Int = subColor,
        progress: Pair<Int, Int>? = null, action: () -> Unit): View =
        LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            minimumHeight = dp(118f)
            background = pressable(GradientDrawable().apply {
                setColor(cardColor); cornerRadius = dp(14f).toFloat(); setStroke(dp(1f), cardStroke)
            })
            setPadding(dp(12f), dp(12f), dp(12f), dp(12f))
            addView(icon(icon, 34f))
            addView(text(title, 15f, Color.WHITE, bold = true).apply { setPadding(0, dp(6f), 0, dp(2f)) })
            addView(text(line, 13f, lineColor))
            progress?.let { (done, total) ->
                addView(ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal).apply {
                    max = total.coerceAtLeast(1); this.progress = done
                    progressTintList = ColorStateList.valueOf(amber)
                    progressBackgroundTintList = ColorStateList.valueOf(Color.rgb(36, 54, 76))
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(6f)).apply { topMargin = dp(8f) })
            }
            clickable(this, "$title. $line", action)
        }

    fun row(icon: Int, title: String, line: String?, action: () -> Unit): View =
        LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(56f)
            background = pressable(null)
            setPadding(dp(2f), dp(6f), dp(2f), dp(6f))
            addView(icon(icon, 34f))
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(12f), 0, dp(8f), 0)
                addView(text(title, 15f, Color.rgb(233, 241, 250)))
                line?.let { addView(text(it, 13f, subColor)) }
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(icon(R.drawable.ic_explore_chevron, 18f))
            clickable(this, listOfNotNull(title, line).joinToString(". "), action)
        }

    /** A small uppercase heading, with an optional link on the right. */
    fun section(title: String, link: String? = null, action: (() -> Unit)? = null): View =
        LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2f), dp(18f), dp(2f), dp(4f))
            addView(text(title.uppercase(context.resources.configuration.locales[0]), 12f, Color.rgb(142, 164, 188), bold = true).apply {
                letterSpacing = 0.08f
                isFocusable = false
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            if (link != null && action != null) {
                addView(text("$link ›", 13f, Color.rgb(173, 215, 255)).apply {
                    minHeight = dp(40f); gravity = Gravity.CENTER_VERTICAL
                    background = pressable(null)
                    setPadding(dp(8f), 0, dp(4f), 0)
                    contentDescription = link
                    setOnClickListener { action() }
                })
            }
        }

    fun event(dotColor: Int, label: String, time: String, action: () -> Unit): View =
        LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(44f)
            background = pressable(null)
            setPadding(dp(2f), 0, dp(2f), 0)
            addView(View(context).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(dotColor) }
            }, LinearLayout.LayoutParams(dp(9f), dp(9f)).apply { marginEnd = dp(10f) })
            addView(text(label, 14f, Color.rgb(232, 238, 245)).apply { maxLines = 2 },
                LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(text(time, 12f, Color.rgb(142, 164, 188)).apply { setPadding(dp(8f), 0, 0, 0) })
            clickable(this, "$label. $time", action)
        }

    fun quietLink(icon: Int, label: String, action: () -> Unit): View =
        LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(48f)
            background = pressable(null)
            setPadding(dp(2f), dp(8f), dp(2f), 0)
            addView(icon(icon, 22f))
            addView(text(label, 14f, Color.rgb(142, 164, 188)).apply { setPadding(dp(10f), 0, 0, 0) })
            clickable(this, label, action)
        }

    // ------------------------------------------------------------- helpers

    private fun icon(res: Int, size: Float) = ImageView(context).apply {
        setImageResource(res)
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        layoutParams = LinearLayout.LayoutParams(dp(size), dp(size))
    }

    private fun text(value: String, size: Float, color: Int, bold: Boolean = false) = TextView(context).apply {
        text = value
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(color)
        if (bold) typeface = Typeface.DEFAULT_BOLD
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    private fun chipView(value: String) = text(value, 12f, amber).apply {
        background = GradientDrawable().apply { setColor(Color.rgb(42, 61, 86)); cornerRadius = dp(10f).toFloat() }
        setPadding(dp(8f), dp(2f), dp(8f), dp(2f))
        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            .apply { topMargin = dp(6f) }
    }

    /** Ripple over the card shape, so a tap shows where it landed. */
    private fun pressable(shape: GradientDrawable?): android.graphics.drawable.Drawable {
        val mask = GradientDrawable().apply { setColor(Color.WHITE); cornerRadius = dp(14f).toFloat() }
        return RippleDrawable(ColorStateList.valueOf(Color.argb(60, 173, 215, 255)), shape, mask)
    }

    private fun clickable(view: View, description: String, action: () -> Unit) {
        view.isClickable = true
        view.isFocusable = true
        view.contentDescription = description
        view.setOnClickListener { action() }
    }
}
