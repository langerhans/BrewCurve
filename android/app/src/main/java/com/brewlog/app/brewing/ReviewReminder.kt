package com.brewlog.app.brewing

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import com.brewlog.app.MainActivity
import com.brewlog.app.R
import com.brewlog.app.domain.tr

/**
 * A nudge some time after a brew to rate it while you still remember the cup (same as iOS). The delay is set in
 * Settings → Brew assistant (0 = off); reviewing or discarding the brew cancels it; tapping it opens that brew.
 */
object ReviewReminder {
    val choices = listOf(0, 15, 30, 60, 120)
    private const val CHANNEL_ID = "review_reminder"
    private const val EXTRA_ID = "brewId"
    private const val EXTRA_NAME = "name"

    fun title(minutes: Int): String = when {
        minutes == 0 -> tr("Off")
        minutes == 60 -> tr("After 1 hour")
        minutes % 60 == 0 -> tr("After {n} hours", "n" to minutes / 60)
        else -> tr("After {n} min", "n" to minutes)
    }

    fun schedule(context: Context, brewId: String, name: String, minutes: Int) {
        if (minutes <= 0) return
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val at = System.currentTimeMillis() + minutes * 60_000L
        // Inexact is fine for a reminder and needs no exact-alarm permission.
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarmIntent(context, brewId, name))
    }

    fun cancel(context: Context, brewId: String) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        alarms?.cancel(alarmIntent(context, brewId, ""))
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)?.cancel(brewId, NOTIFICATION_ID)
    }

    private const val NOTIFICATION_ID = 2001

    private fun alarmIntent(context: Context, brewId: String, name: String): PendingIntent {
        val intent = Intent(context, ReviewReminderReceiver::class.java)
            .setData(Uri.parse("brewlog://review/$brewId"))
            .putExtra(EXTRA_ID, brewId)
            .putExtra(EXTRA_NAME, name)
        return PendingIntent.getBroadcast(context, brewId.hashCode(), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    internal fun show(context: Context, intent: Intent) {
        val brewId = intent.getStringExtra(EXTRA_ID) ?: return
        val name = intent.getStringExtra(EXTRA_NAME).orEmpty()
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, tr("Review reminder"), NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = tr("Reminds you to rate a brew a while after making it")
                },
            )
        }
        val open = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .setData(Uri.parse("brewlog://review/$brewId"))
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val content = PendingIntent.getActivity(context, brewId.hashCode(), open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val text = if (name.isEmpty()) tr("Rate your brew while you still taste it. BrewCurve turns it into a tip for next time.")
        else tr("Rate your {name} while you still taste it. BrewCurve turns it into a tip for next time.", "name" to name)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(0xFF6B35C9.toInt())
            .setContentTitle(tr("How was it?"))
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setContentIntent(content)
            .build()
        try {
            manager.notify(brewId, NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Notification permission withheld (Android 13+).
        }
    }
}

/** Fires the review reminder. */
class ReviewReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = ReviewReminder.show(context, intent)
}
