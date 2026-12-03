package com.ninebolt.atlas

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Home screen widget: a search bar and a New Tab button. */
class AtlasWidget : AppWidgetProvider() {
    companion object {
        const val SEARCH = "com.ninebolt.atlas.SEARCH"
        const val NEW_TAB = "com.ninebolt.atlas.NEW_TAB"
    }

    override fun onUpdate(ctx: Context, manager: AppWidgetManager, ids: IntArray) {
        fun open(action: String, code: Int) = PendingIntent.getActivity(
            ctx, code, Intent(ctx, MainActivity::class.java).setAction(action).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val views = RemoteViews(ctx.packageName, R.layout.widget).apply {
            setOnClickPendingIntent(R.id.widget_search, open(SEARCH, 1))
            setOnClickPendingIntent(R.id.widget_new, open(NEW_TAB, 2))
        }
        ids.forEach { manager.updateAppWidget(it, views) }
    }
}
