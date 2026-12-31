package com.pyaephyoaung.kyatflow

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val CHANNEL = "kyatflow/bills"
private const val REQUEST = 201

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "request" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        if (pending != null) result.success(false)
                        else {
                            pending = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
                        }
                    } else result.success(notificationsAllowed(this))
                }
                "schedule" -> {
                    val times = call.argument<List<Number>>("times").orEmpty().map { it.toLong() }
                    BillReceiver.schedule(this, times, call.argument<String>("body").orEmpty())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == REQUEST) {
            pending?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pending = null
        }
    }
}

private fun notificationsAllowed(context: Context): Boolean {
    val manager = context.getSystemService(NotificationManager::class.java)
    return (Build.VERSION.SDK_INT < 24 || manager.areNotificationsEnabled()) &&
        (Build.VERSION.SDK_INT < 26 || manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
}

class BillReceiver : BroadcastReceiver() {
    companion object {
        private fun alarm(context: Context, index: Int, time: Long) = PendingIntent.getBroadcast(
            context, index, Intent(context, BillReceiver::class.java).setAction(CHANNEL).putExtra("time", time),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        fun schedule(context: Context, times: List<Long>, body: String, reboot: Boolean = false) {
            val prefs = context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
            val encoded = times.joinToString(",")
            if (!reboot && prefs.getString("times", "") == encoded && prefs.getString("body", "") == body) return
            val alarms = context.getSystemService(AlarmManager::class.java)
            repeat(prefs.getInt("count", 0)) { alarms.cancel(alarm(context, it, 0)) }
            times.forEachIndexed { i, time ->
                if (time > System.currentTimeMillis()) {
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, alarm(context, i, time))
                }
            }
            prefs.edit().putString("times", encoded).putString("body", body).putInt("count", times.size).apply()
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
        val times = prefs.getString("times", "").orEmpty().split(",").mapNotNull { it.toLongOrNull() }
        val body = prefs.getString("body", "").orEmpty()
        if (intent.action != CHANNEL) {
            schedule(context, times, body, true)
            return
        }
        if (intent.getLongExtra("time", 0) !in times || !notificationsAllowed(context)) return
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Bill reminders", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        manager.notify(REQUEST, builder.setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle("Kyat Flow").setContentText(body).setAutoCancel(true).setContentIntent(open).build())
    }
}
