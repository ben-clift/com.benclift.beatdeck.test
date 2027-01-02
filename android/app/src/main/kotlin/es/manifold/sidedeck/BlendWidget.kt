package es.manifold.sidedeck

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/// Home screen widget that blends BeatDeck under the radio (or any other app).
/// Widgets cannot hold a slider, so it is a row of five positions. Android does
/// not let one app change another's volume: only BeatDeck's own level moves.
class BlendWidget : AppWidgetProvider() {
    companion object {
        private const val ACTION = "es.manifold.sidedeck.BLEND"
        private val ids = intArrayOf(R.id.blend0, R.id.blend1, R.id.blend2, R.id.blend3, R.id.blend4)
        private val levels = doubleArrayOf(0.0, 0.12, 0.3, 0.6, 1.0)

        /// Set while the app is running; the level is forgotten when it closes.
        var send: ((Double) -> Unit)? = null
        var position = 4

        fun redraw(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val mine = manager.getAppWidgetIds(ComponentName(context, BlendWidget::class.java))
            if (mine.isNotEmpty()) manager.updateAppWidget(mine, views(context))
        }

        private fun views(context: Context): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blend_widget)
            for (i in ids.indices) {
                v.setInt(ids[i], "setBackgroundResource",
                    if (i == position) R.drawable.blend_on else R.drawable.blend_off)
                val tap = Intent(context, BlendWidget::class.java).setAction(ACTION).putExtra("at", i)
                v.setOnClickPendingIntent(ids[i], PendingIntent.getBroadcast(
                    context, i, tap, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            }
            v.setTextViewText(R.id.blend_note,
                if (send == null) "Tap here to open BeatDeck" else "Slide towards RADIO to lower the music")
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                v.setOnClickPendingIntent(R.id.blend_note,
                    PendingIntent.getActivity(context, 9, it, PendingIntent.FLAG_IMMUTABLE))
            }
            return v
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        manager.updateAppWidget(appWidgetIds, views(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION) {
            super.onReceive(context, intent)
            return
        }
        val to = send
        if (to != null) {
            position = intent.getIntExtra("at", 4).coerceIn(0, 4)
            to(levels[position])
        }
        redraw(context)
    }
}
