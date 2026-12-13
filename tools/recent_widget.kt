package com.islamws.all_in_one

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray

/**
 * The home-screen widget: the last few things the user played, newest first.
 * Tapping a row opens that item; tapping anywhere else opens the app.
 */
class RecentWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            try {
                manager.updateAppWidget(id, build(context))
            } catch (_: Exception) {
            }
        }
    }

    companion object {
        private const val PREFS = "allinone_widget"
        private const val KEY = "recent"

        /** Stores the list the app sent and redraws every widget on the screen. */
        fun save(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString(KEY, json).apply()
            refresh(context)
        }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, RecentWidgetProvider::class.java))
            for (id in ids) {
                try {
                    manager.updateAppWidget(id, build(context))
                } catch (_: Exception) {
                }
            }
        }

        private fun build(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.recent_widget)
            val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY, "[]") ?: "[]"
            val items = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }

            val openApp = Intent(context, MainActivity::class.java)
            openApp.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(
                    context, 0, openApp,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )

            val rows = intArrayOf(R.id.row1, R.id.row2, R.id.row3, R.id.row4)
            val titles = intArrayOf(R.id.row1_title, R.id.row2_title, R.id.row3_title, R.id.row4_title)
            val subs = intArrayOf(R.id.row1_sub, R.id.row2_sub, R.id.row3_sub, R.id.row4_sub)

            views.setViewVisibility(R.id.widget_empty, if (items.length() == 0) View.VISIBLE else View.GONE)

            for (i in rows.indices) {
                if (i >= items.length()) {
                    views.setViewVisibility(rows[i], View.GONE)
                    continue
                }
                val item = try {
                    items.getJSONObject(i)
                } catch (_: Exception) {
                    views.setViewVisibility(rows[i], View.GONE)
                    continue
                }
                views.setViewVisibility(rows[i], View.VISIBLE)
                views.setTextViewText(titles[i], item.optString("title"))
                val sub = item.optString("subtitle")
                views.setTextViewText(subs[i], sub)
                views.setViewVisibility(subs[i], if (sub.isEmpty()) View.GONE else View.VISIBLE)

                val open = Intent(context, MainActivity::class.java)
                open.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                open.putExtra("widget_path", item.optString("path"))
                open.putExtra("widget_kind", item.optString("kind"))
                views.setOnClickPendingIntent(
                    rows[i],
                    PendingIntent.getActivity(
                        context, 100 + i, open,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
            }
            return views
        }
    }
}
