package com.brewlog.app.brewing

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import com.brewlog.app.MainActivity
import com.brewlog.app.R
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.tr

/**
 * Ongoing notification from "Start brew" to the end of the brew: first what to do, then the timer and the step.
 * Equivalent to iOS BrewLiveActivity (Lock Screen timer and Dynamic Island).
 */
object BrewNotificationManager {
    private const val CHANNEL_ID = "brew_session"
    private const val NOTIFICATION_ID = 1001

    fun show(context: Context, recipe: Recipe, content: String, brewingFor: Double?) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                tr("Brew Assistant"),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = tr("Shows live timer, step and weight while brewing")
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }

        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(0xFF6B35C9.toInt())
            .setContentTitle(recipe.name)
            .setContentText(content)
            // The system ticks the brew timer itself, so it runs every second even between updates.
            .setUsesChronometer(brewingFor != null)
            .setShowWhen(brewingFor != null)
            .setWhen(System.currentTimeMillis() - ((brewingFor ?: 0.0) * 1000).toLong())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()

        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Notification permission might be withheld on Android 13+
        }
    }

    fun dismiss(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        manager.cancel(NOTIFICATION_ID)
    }
}
