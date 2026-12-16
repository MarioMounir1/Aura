package com.mario.aura

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Renders the values written by home_widget_service.dart. */
abstract class AuraWidget(private val layout: Int, private val medium: Boolean) : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val views = RemoteViews(context.packageName, layout)
        fun int(key: String) = (widgetData.all[key] as? Number)?.toInt() ?: 0

        val day = widgetData.getString("day", "") ?: ""
        val goal = int("calorie_goal")
        val loggedIn = day.isNotEmpty() && goal > 0
        val today = day == SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        fun eaten(key: String) = if (today) int(key) else 0

        views.setViewVisibility(R.id.content, if (loggedIn) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.logged_out, if (loggedIn) View.GONE else View.VISIBLE)
        views.setOnClickPendingIntent(
            R.id.root, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
        )

        if (loggedIn) {
            val left = goal - eaten("calories")
            val over = left < 0
            views.setTextViewText(R.id.value, NumberFormat.getIntegerInstance(Locale.US).format(kotlin.math.abs(left)))
            views.setTextColor(R.id.value, if (over) 0xFFF09595.toInt() else 0xFFF5EFEA.toInt())
            views.setTextViewText(R.id.label, if (over) "kcal over" else "kcal left")
            views.setImageViewBitmap(R.id.ring, ring(eaten("calories").toFloat() / goal, over))
            if (medium) {
                fun macro(key: String, text: Int, bar: Int) {
                    val max = int("${key}_goal")
                    views.setTextViewText(text, "${eaten(key)}/${max}g")
                    views.setProgressBar(bar, max.coerceAtLeast(1), eaten(key).coerceAtMost(max), false)
                }
                macro("protein", R.id.protein_text, R.id.protein_bar)
                macro("carbs", R.id.carbs_text, R.id.carbs_bar)
                macro("fats", R.id.fats_text, R.id.fats_bar)
                views.setOnClickPendingIntent(
                    R.id.log_button,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("aura://log"))
                )
            }
        }
        appWidgetIds.forEach { appWidgetManager.updateAppWidget(it, views) }
    }

    private fun ring(fraction: Float, over: Boolean): Bitmap {
        val size = 300
        val stroke = 28f
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = 0xFF332C28.toInt()
        }
        val inset = stroke / 2
        canvas.drawArc(inset, inset, size - inset, size - inset, 0f, 360f, false, paint)
        if (fraction > 0f) {
            paint.color = if (over) 0xFFE24B4A.toInt() else 0xFFFF8A5B.toInt()
            canvas.drawArc(inset, inset, size - inset, size - inset, -90f, 360f * fraction.coerceAtMost(1f), false, paint)
        }
        return bitmap
    }
}

class AuraSmallWidget : AuraWidget(R.layout.aura_widget_small, false)
class AuraMediumWidget : AuraWidget(R.layout.aura_widget_medium, true)
