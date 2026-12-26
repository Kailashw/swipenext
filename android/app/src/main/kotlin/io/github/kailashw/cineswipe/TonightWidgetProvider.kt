package io.github.kailashw.cineswipe

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.io.File

/**
 * "Pick for Tonight" home screen widget.
 *
 * The app stores up to [MAX_PICKS] watchlist titles on the phone. This widget
 * shows one of them and moves to the next each day, so it changes without the
 * app being opened, without notifications and without a server. It makes no
 * network requests: posters are files the app already saved.
 */
class TonightWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val count = widgetData.getInt("tonight_count", 0).coerceIn(0, MAX_PICKS)
        val views = RemoteViews(context.packageName, R.layout.tonight_widget)

        if (count == 0) {
            views.setTextViewText(R.id.tonight_title, context.getString(R.string.tonight_empty))
            views.setViewVisibility(R.id.tonight_meta, View.GONE)
            views.setViewVisibility(R.id.tonight_poster, View.GONE)
        } else {
            val day = System.currentTimeMillis() / DAY_MILLIS
            val index = (day % count).toInt()
            views.setTextViewText(
                R.id.tonight_title,
                widgetData.getString("tonight_title_$index", "").orEmpty().take(120),
            )
            val meta = widgetData.getString("tonight_meta_$index", "").orEmpty().take(120)
            views.setTextViewText(R.id.tonight_meta, meta)
            views.setViewVisibility(R.id.tonight_meta, if (meta.isEmpty()) View.GONE else View.VISIBLE)

            val poster = loadPoster(context, widgetData.getString("tonight_poster_$index", ""))
            if (poster == null) {
                views.setViewVisibility(R.id.tonight_poster, View.GONE)
            } else {
                views.setImageViewBitmap(R.id.tonight_poster, poster)
                views.setViewVisibility(R.id.tonight_poster, View.VISIBLE)
            }
        }

        // Tapping anywhere opens the app.
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(R.id.tonight_root, open)

        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    /**
     * Reads a poster the app saved in its own files folder. Anything outside
     * that folder is ignored, and the image is scaled down so it stays well
     * under the size limit for widget updates.
     */
    private fun loadPoster(context: Context, path: String?): Bitmap? {
        if (path.isNullOrEmpty()) return null
        return try {
            val file = File(path).canonicalFile
            val folder = File(context.filesDir.parentFile, "").canonicalPath + File.separator
            if (!file.path.startsWith(folder) || !file.isFile) return null

            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sample = 1
            while (bounds.outWidth / sample > MAX_POSTER_WIDTH) sample *= 2
            BitmapFactory.decodeFile(
                file.path,
                BitmapFactory.Options().apply { inSampleSize = sample },
            )
        } catch (_: Exception) {
            null
        }
    }

    private companion object {
        const val MAX_PICKS = 7
        const val MAX_POSTER_WIDTH = 360
        const val DAY_MILLIS = 24L * 60 * 60 * 1000
    }
}
