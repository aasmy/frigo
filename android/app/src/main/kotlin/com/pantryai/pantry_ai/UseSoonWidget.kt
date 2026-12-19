package com.pantryai.pantry_ai

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import java.time.LocalDate
import org.json.JSONObject

class UseSoonWidget : AppWidgetProvider() {
    companion object {
        private const val STORE = "use_soon"
        private const val SCHEDULE = "days"

        fun save(context: Context, data: String) {
            val prefs = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
            if (prefs.getString(SCHEDULE, null) == data) return
            prefs.edit().putString(SCHEDULE, data).apply()
            val manager = AppWidgetManager.getInstance(context)
            val widget = ComponentName(context, UseSoonWidget::class.java)
            val ids = manager.getAppWidgetIds(widget)
            if (ids.isNotEmpty()) render(context, manager, ids, data)
        }

        private fun render(context: Context, manager: AppWidgetManager, ids: IntArray, data: String) {
            val schedule = runCatching { JSONObject(data) }.getOrNull()
            val today = schedule?.optJSONObject(LocalDate.now().toString())
            val count = today?.optInt("count") ?: 0
            val views = RemoteViews(context.packageName, R.layout.use_soon)
            val title = if (count > 0) {
                context.resources.getQuantityString(R.plurals.widget_soon, count, count)
            } else {
                context.getString(R.string.widget_clear)
            }
            val detail = if (count > 0) {
                today?.optString("names")
            } else {
                context.getString(R.string.widget_open)
            }
            views.setTextViewText(R.id.soon_count, title)
            views.setTextViewText(R.id.soon_food, detail)
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            views.setOnClickPendingIntent(
                R.id.use_soon,
                PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)
            )
            manager.updateAppWidget(ids, views)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val data = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
            .getString(SCHEDULE, null) ?: "{}"
        render(context, manager, ids, data)
    }
}
