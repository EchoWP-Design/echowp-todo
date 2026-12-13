package de.echowp.echowp_todo

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Color
import android.net.Uri
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray

/** Startbildschirm-Widget: offene Einträge einer Liste, farbiger Punkt = wer es eingetragen hat. */
abstract class ListWidgetBase(private val kind: String, private val title: String, private val empty: String) :
    HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val joined = widgetData.getBoolean("joined", false)
        val items = try {
            JSONArray(widgetData.getString("${kind}_json", "[]") ?: "[]")
        } catch (e: Exception) {
            JSONArray()
        }
        val count = widgetData.getString("${kind}_count", null)?.toIntOrNull() ?: items.length()

        val body = SpannableStringBuilder()
        if (!joined) {
            body.append("App öffnen und Familie einrichten")
        } else if (items.length() == 0) {
            body.append(empty)
        } else {
            for (i in 0 until items.length()) {
                val o = items.getJSONObject(i)
                if (i > 0) body.append("\n")
                val start = body.length
                body.append("● ")
                body.setSpan(
                    ForegroundColorSpan(o.optLong("c", 0xFFFFD400).toInt()),
                    start, body.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                body.append(o.optString("t"))
            }
            if (count > items.length()) body.append("\n… und ${count - items.length()} weitere")
        }

        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.list_widget)
            views.setTextViewText(R.id.widget_title, if (joined && count > 0) "$title · $count" else title)
            views.setTextViewText(R.id.widget_body, body)
            views.setTextColor(R.id.widget_body, Color.WHITE)
            views.setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("echowptodo://$kind")),
            )
            views.setOnClickPendingIntent(
                R.id.widget_add,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("echowptodo://add/$kind")),
            )
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

class TodoWidgetProvider : ListWidgetBase("todo", "ToDo", "Nichts zu tun 🎉")

class ShopWidgetProvider : ListWidgetBase("shop", "Einkauf", "Einkaufsliste ist leer")
