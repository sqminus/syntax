package com.yuanjiasu.syntax.integrations

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import com.yuanjiasu.syntax.MainActivity
import com.yuanjiasu.syntax.R
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow

class RestTimerService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val tick = Runnable { if (!foregroundStartPending) stop() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        val now = SystemClock.elapsedRealtime()
        val restored = prefs(this).getLong("end", 0L)
        val end = when (action) {
            START -> restored
            MINUS -> if (restored > now) restored - 15_000L else 0L
            PLUS -> if (restored > now) restored + 15_000L else 0L
            SKIP -> 0L
            else -> restored
        }
        val remaining = end - now
        if (remaining > 0 || action == START || foregroundStartPending) {
            promote(remaining.coerceAtLeast(0))
            foregroundStartPending = false
        }
        if (remaining <= 0) {
            stop()
            return START_NOT_STICKY
        }
        rememberEnd(this, end, prefs(this).getLong("start", now))
        handler.removeCallbacks(tick)
        handler.postDelayed(tick, remaining)
        return START_STICKY
    }

    private fun promote(remaining: Long) {
        val notification = notification(remaining)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else startForeground(NOTIFICATION_ID, notification)
    }

    private fun stop() {
        rememberEnd(this, 0)
        handler.removeCallbacks(tick)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(tick)
        super.onDestroy()
    }

    private fun notification(remaining: Long): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Workout rest timer", NotificationManager.IMPORTANCE_DEFAULT).apply {
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)
                enableVibration(false)
            },
        )
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP), pendingFlags)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_syntax)
            .setContentTitle("Workout rest timer")
            .setWhen(System.currentTimeMillis() + remaining)
            .setUsesChronometer(true)
            .setChronometerCountDown(true)
            .setOnlyAlertOnce(true)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setOngoing(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setContentIntent(open)
            .addAction(0, "−15s", action(MINUS, 1))
            .addAction(0, "+15s", action(PLUS, 2))
            .addAction(0, "Skip", action(SKIP, 3))
            .build()
    }

    private fun action(action: String, id: Int) = PendingIntent.getService(this, id,
        Intent(this, RestTimerService::class.java).setAction(action), pendingFlags)

    companion object {
        private const val CHANNEL = "rest_timer"
        private const val NOTIFICATION_ID = 41
        private const val START = "rest.start"
        private const val MINUS = "rest.minus"
        private const val PLUS = "rest.plus"
        private const val SKIP = "rest.skip"
        private const val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        internal data class RestWindow(val start: Long = 0, val end: Long = 0)

        private val mutableWindow = MutableStateFlow(RestWindow())
        internal val window = mutableWindow.asStateFlow()
        private var foregroundStartPending = false

        fun restore(context: Context) {
            val stored = prefs(context).getLong("end", 0L)
            val now = SystemClock.elapsedRealtime()
            val boot = android.provider.Settings.Global.getInt(context.contentResolver,
                android.provider.Settings.Global.BOOT_COUNT, -1)
            if (stored > now && prefs(context).getInt("boot", -2) == boot) mutableWindow.value = RestWindow(prefs(context).getLong("start", now), stored)
            else rememberEnd(context, 0)
        }

        fun start(context: Context, seconds: Int) {
            val start = SystemClock.elapsedRealtime()
            rememberEnd(context, start + seconds * 1000L, start)
            requestForegroundStart(context)
        }

        fun adjust(context: Context, seconds: Int) {
            val now = SystemClock.elapsedRealtime()
            if (window.value.end <= now) return
            val updated = (window.value.end + seconds * 1000L).takeIf { it > now } ?: 0L
            if (updated == 0L) cancel(context)
            else {
                rememberEnd(context, updated)
                requestForegroundStart(context)
            }
        }

        fun cancel(context: Context) {
            rememberEnd(context, 0)
            // WHY: A pending foreground start must promote itself before it can stop.
            if (!foregroundStartPending) context.stopService(Intent(context, RestTimerService::class.java))
            context.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        }

        private fun requestForegroundStart(context: Context) {
            runCatching {
                val started = context.startForegroundService(
                    Intent(context, RestTimerService::class.java).setAction(START))
                if (started != null) foregroundStartPending = true
            }
        }

        private fun prefs(context: Context) = context.getSharedPreferences("rest_timer", Context.MODE_PRIVATE)
        private fun rememberEnd(context: Context, value: Long, start: Long = window.value.start) {
            val boot = android.provider.Settings.Global.getInt(context.contentResolver,
                android.provider.Settings.Global.BOOT_COUNT, -1)
            prefs(context).edit().putLong("end", value).putLong("start", start).putInt("boot", boot).apply()
            mutableWindow.value = if (value > 0) RestWindow(start, value) else RestWindow()
        }
    }
}
