package com.oeditus.mammoth

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Lightweight native Android background poller (invoked by both WorkManager
 * and Doze-resistant AlarmManager every ~15 minutes) that checks all signed-in
 * Mastodon accounts for new notifications even when Mammoth is backgrounded or
 * the phone is locked, posting high-importance public notifications directly to
 * the Android notification tray and lock screen.
 */
class NotificationPollWorker(
    appContext: Context,
    workerParams: WorkerParameters,
) : CoroutineWorker(appContext, workerParams) {

    override suspend fun doWork(): Result {
        pollNow(applicationContext)
        // Keep the Doze-resistant alarm armed whenever WorkManager runs.
        scheduleNextAlarm(applicationContext)
        return Result.success()
    }

    companion object {
        const val CHANNEL_ID = "mammoth_activity_v2"
        const val CHANNEL_NAME = "ActivityPub Notifications"
        const val CHANNEL_DESCRIPTION = "Mentions, replies, boosts, favourites, and follows"
        const val GROUP_KEY = "com.oeditus.mammoth.ACTIVITY"
        const val SUMMARY_NOTIFICATION_ID = 0
        const val DEFAULT_POLL_INTERVAL_MINUTES = 15L
        const val ACTION_POLL_NOTIFICATIONS = "com.oeditus.mammoth.ACTION_POLL_NOTIFICATIONS"
        private const val UNIQUE_WORK_NAME = "mammoth_notification_poll"
        private const val ALARM_REQUEST_CODE = 15001

        private val isPolling = AtomicBoolean(false)

        /**
         * Reads the user-configured notification polling interval (in minutes)
         * from Flutter's SharedPreferences (`0` = never, default `15`).
         */
        fun configuredPollIntervalMinutes(context: Context): Long {
            return try {
                val prefs = context.applicationContext.getSharedPreferences(
                    "FlutterSharedPreferences",
                    Context.MODE_PRIVATE,
                )
                val raw = prefs.getString("flutter.mammoth_spartan_settings_v1", null)
                    ?: return DEFAULT_POLL_INTERVAL_MINUTES
                val json = JSONObject(raw)
                if (!json.has("notificationPollMinutes")) {
                    return DEFAULT_POLL_INTERVAL_MINUTES
                }
                val mins = json.optLong("notificationPollMinutes", DEFAULT_POLL_INTERVAL_MINUTES)
                if (mins < 0L) 0L else mins
            } catch (_: Exception) {
                DEFAULT_POLL_INTERVAL_MINUTES
            }
        }

        internal fun notificationIdFor(rawId: String): Int {
            val id = rawId.hashCode() and 0x7FFFFFFF
            return if (id == SUMMARY_NOTIFICATION_ID) 1 else id
        }

        internal fun compareActivityIds(a: String, b: String): Int {
            if (a.length != b.length) return a.length.compareTo(b.length)
            return a.compareTo(b)
        }

        private fun maxId(a: String?, b: String?): String? {
            if (a.isNullOrEmpty()) return b?.takeIf { it.isNotEmpty() }
            if (b.isNullOrEmpty()) return a
            return if (compareActivityIds(a, b) >= 0) a else b
        }

        fun ensureNotificationChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = CHANNEL_DESCRIPTION
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
                enableVibration(true)
                setShowBadge(true)
            }
            manager.createNotificationChannel(channel)
        }

        fun cancelAlarm(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                ?: return
            val intent = Intent(context, NotificationPollAlarmReceiver::class.java).apply {
                action = ACTION_POLL_NOTIFICATIONS
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                ALARM_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            try {
                alarmManager.cancel(pendingIntent)
            } catch (_: Exception) {
                // Ignore cancel errors.
            }
        }

        fun cancelAll(context: Context) {
            val appCtx = context.applicationContext
            WorkManager.getInstance(appCtx).cancelUniqueWork(UNIQUE_WORK_NAME)
            cancelAlarm(appCtx)
        }

        fun schedule(context: Context) {
            val minutes = configuredPollIntervalMinutes(context)
            if (minutes <= 0L) {
                WorkManager.getInstance(context).cancelUniqueWork(UNIQUE_WORK_NAME)
                return
            }
            val workMinutes = maxOf(minutes, 15L)
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()

            val request = PeriodicWorkRequestBuilder<NotificationPollWorker>(
                workMinutes,
                TimeUnit.MINUTES,
            )
                .setConstraints(constraints)
                .build()

            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                UNIQUE_WORK_NAME,
                ExistingPeriodicWorkPolicy.UPDATE,
                request,
            )
        }

        /**
         * Schedules an inexact Doze-resistant alarm using the configured
         * interval ([AlarmManager.setAndAllowWhileIdle]), or cancels any
         * existing alarm if polling is disabled (`0` minutes).
         */
        fun scheduleNextAlarm(context: Context) {
            val minutes = configuredPollIntervalMinutes(context)
            if (minutes <= 0L) {
                cancelAlarm(context)
                return
            }
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                ?: return
            val intent = Intent(context, NotificationPollAlarmReceiver::class.java).apply {
                action = ACTION_POLL_NOTIFICATIONS
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                ALARM_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val triggerAtMillis = SystemClock.elapsedRealtime() + (minutes * 60L * 1000L)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.ELAPSED_REALTIME_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                } else {
                    alarmManager.set(
                        AlarmManager.ELAPSED_REALTIME_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                }
            } catch (_: Exception) {
                // Fall back silently to WorkManager if alarm scheduling is restricted.
            }
        }

        fun scheduleAll(context: Context) {
            val appCtx = context.applicationContext
            if (configuredPollIntervalMinutes(appCtx) <= 0L) {
                cancelAll(appCtx)
                return
            }
            ensureNotificationChannel(appCtx)
            schedule(appCtx)
            scheduleNextAlarm(appCtx)
        }

        /**
         * Polls all signed-in Mastodon accounts and posts any new notifications
         * to the Android tray & lock screen. Safe to call from both WorkManager
         * and [NotificationPollAlarmReceiver].
         */
        fun pollNow(context: Context) {
            val appContext = context.applicationContext
            if (configuredPollIntervalMinutes(appContext) <= 0L) return
            if (!isPolling.compareAndSet(false, true)) return
            try {
                if (!hasNotificationPermission(appContext)) return
                if (!isNetworkConnected(appContext)) return

                val prefs = appContext.getSharedPreferences(
                    "FlutterSharedPreferences",
                    Context.MODE_PRIVATE,
                )
                val rawAccounts = prefs.getString("flutter.mammoth_accounts_v1", null)
                    ?: return

                val accounts = try {
                    JSONArray(rawAccounts)
                } catch (_: Exception) {
                    return
                }

                ensureNotificationChannel(appContext)
                val deliveredLines = mutableListOf<String>()

                for (i in 0 until accounts.length()) {
                    val acct = accounts.optJSONObject(i) ?: continue
                    val kind = acct.optString("kind", "")
                    val isReadOnly = acct.optBoolean("isReadOnly", false)
                    val accessToken = acct.optString("accessToken", "")
                    val instanceUrl = acct.optString("instanceUrl", "").trimEnd('/')
                    val accountId = acct.optString("id", "")

                    if (kind != "mastodon" || isReadOnly || accessToken.isEmpty() ||
                        instanceUrl.isEmpty() || accountId.isEmpty()
                    ) {
                        continue
                    }

                    val lastNotifiedKey = "flutter.mammoth_notif_last_notified_$accountId"
                    val lastReadKey = "flutter.mammoth_notif_last_read_$accountId"
                    val lastNotified = prefs.getString(lastNotifiedKey, null)
                        ?.takeIf { it.isNotEmpty() }
                    val lastRead = prefs.getString(lastReadKey, null)
                        ?.takeIf { it.isNotEmpty() }
                    val sinceId = maxId(lastNotified, lastRead)

                    try {
                        val items = fetchNotifications(instanceUrl, accessToken, sinceId)
                        if (items.length() == 0) continue

                        var newestId = ""
                        for (j in 0 until items.length()) {
                            val candidate = items.optJSONObject(j)?.optString("id", "") ?: ""
                            if (candidate.isNotEmpty() &&
                                (newestId.isEmpty() || compareActivityIds(candidate, newestId) > 0)
                            ) {
                                newestId = candidate
                            }
                        }

                        if (sinceId == null) {
                            // First-ever background seed: record watermark without spamming old alerts.
                            if (newestId.isNotEmpty()) {
                                prefs.edit().putString(lastNotifiedKey, newestId).apply()
                            }
                            continue
                        }

                        var deliveredCount = 0
                        for (j in 0 until items.length()) {
                            if (deliveredCount >= 5) break
                            val item = items.optJSONObject(j) ?: continue
                            val id = item.optString("id", "")
                            if (id.isEmpty() || compareActivityIds(id, sinceId) <= 0) continue
                            deliveredLines.add(postSystemNotification(appContext, item))
                            deliveredCount++
                        }

                        val nextWatermark = maxId(sinceId, newestId)
                        if (!nextWatermark.isNullOrEmpty()) {
                            prefs.edit().putString(lastNotifiedKey, nextWatermark).apply()
                        }
                    } catch (_: Exception) {
                        // Keep quiet on transient network errors; next 15-min cycle retries.
                    }
                }

                if (deliveredLines.isNotEmpty()) {
                    postGroupSummary(appContext, deliveredLines)
                }
            } finally {
                isPolling.set(false)
            }
        }

        private fun hasNotificationPermission(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
            return ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        }

        private fun isNetworkConnected(context: Context): Boolean {
            return try {
                val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE)
                    as? ConnectivityManager ?: return true
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val network = cm.activeNetwork ?: return false
                    val caps = cm.getNetworkCapabilities(network) ?: return false
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                } else {
                    @Suppress("DEPRECATION")
                    cm.activeNetworkInfo?.isConnected == true
                }
            } catch (_: Exception) {
                true
            }
        }

        private fun fetchNotifications(
            instanceUrl: String,
            accessToken: String,
            sinceId: String?,
        ): JSONArray {
            val query = buildString {
                append("?limit=10")
                if (!sinceId.isNullOrEmpty()) {
                    append("&since_id=")
                    append(URLEncoder.encode(sinceId, "UTF-8"))
                }
            }
            val conn = (URL("$instanceUrl/api/v1/notifications$query").openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 10_000
                setRequestProperty("Accept", "application/json")
                setRequestProperty("Authorization", "Bearer $accessToken")
            }
            return try {
                if (conn.responseCode !in 200..299) {
                    JSONArray()
                } else {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    JSONArray(body)
                }
            } finally {
                conn.disconnect()
            }
        }

        private fun postSystemNotification(context: Context, item: JSONObject): String {
            val id = item.optString("id", "")
            val type = item.optString("type", "")
            val account = item.optJSONObject("account")
            val displayName = account?.optString("display_name", "")?.trim().orEmpty()
            val username = account?.optString("username", "")?.trim().orEmpty()
            val actor = displayName.ifEmpty { username.ifEmpty { "Someone" } }

            val title = when (type) {
                "mention" -> "$actor mentioned you"
                "reblog" -> "$actor boosted your post"
                "favourite" -> "$actor liked your post"
                "follow" -> "$actor followed you"
                "follow_request" -> "$actor requested to follow you"
                "poll" -> "A poll has ended"
                else -> "$actor interacted with your post"
            }

            val status = item.optJSONObject("status")
            val rawHtml = status?.optString("content", "").orEmpty()
            val plainBody = stripHtml(rawHtml).ifEmpty {
                account?.optString("acct", "")?.let { "@$it" }.orEmpty()
            }

            val notificationId = notificationIdFor(id)
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_tab", "notifications")
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                notificationId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(plainBody)
                .setStyle(NotificationCompat.BigTextStyle().bigText(plainBody))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_SOCIAL)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setGroup(GROUP_KEY)
                .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_SUMMARY)
                .setContentIntent(pendingIntent)
                .build()

            NotificationManagerCompat.from(context)
                .notify(notificationId, notification)

            return if (plainBody.isNotEmpty()) "$title: $plainBody" else title
        }

        private fun postGroupSummary(context: Context, fallbackLines: List<String>) {
            val lines = mutableListOf<String>()
            var totalCount = 0

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                try {
                    val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
                        as NotificationManager
                    val activeChildren = manager.activeNotifications
                        .filter { it.id != SUMMARY_NOTIFICATION_ID && it.notification.group == GROUP_KEY }
                        .sortedByDescending { it.postTime }
                    if (activeChildren.isNotEmpty()) {
                        totalCount = activeChildren.size
                        for (sbn in activeChildren.take(5)) {
                            val extras = sbn.notification.extras
                            val title = extras.getCharSequence(NotificationCompat.EXTRA_TITLE)
                                ?.toString()?.trim().orEmpty()
                            val text = extras.getCharSequence(NotificationCompat.EXTRA_TEXT)
                                ?.toString()?.trim().orEmpty()
                            val line = when {
                                title.isNotEmpty() && text.isNotEmpty() -> "$title: $text"
                                title.isNotEmpty() -> title
                                else -> text
                            }
                            if (line.isNotEmpty()) {
                                lines.add(line)
                            }
                        }
                    }
                } catch (_: Exception) {
                    // Fall back to the batch lines if querying active notifications fails.
                }
            }

            if (lines.isEmpty()) {
                lines.addAll(fallbackLines.take(5))
            }
            if (totalCount == 0) {
                totalCount = fallbackLines.size.coerceAtLeast(1)
            }

            val summaryTitle = if (totalCount == 1) {
                "1 new notification"
            } else {
                "$totalCount new notifications"
            }

            val inboxStyle = NotificationCompat.InboxStyle()
                .setBigContentTitle(summaryTitle)
                .setSummaryText("Mammoth")
            for (line in lines.take(5)) {
                inboxStyle.addLine(line)
            }

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_tab", "notifications")
            }
            val summaryPendingIntent = PendingIntent.getActivity(
                context,
                SUMMARY_NOTIFICATION_ID,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val summary = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("Mammoth")
                .setContentText(summaryTitle)
                .setStyle(inboxStyle)
                .setNumber(totalCount)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setCategory(NotificationCompat.CATEGORY_SOCIAL)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setGroup(GROUP_KEY)
                .setGroupSummary(true)
                .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_SUMMARY)
                .setContentIntent(summaryPendingIntent)
                .build()

            NotificationManagerCompat.from(context)
                .notify(SUMMARY_NOTIFICATION_ID, summary)
        }

        private fun stripHtml(html: String): String {
            if (html.isEmpty()) return ""
            return html
                .replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), " ")
                .replace(Regex("</p\\s*>", RegexOption.IGNORE_CASE), " ")
                .replace(Regex("<[^>]+>"), "")
                .replace("&amp;", "&")
                .replace("&lt;", "<")
                .replace("&gt;", ">")
                .replace("&quot;", "\"")
                .replace("&#39;", "'")
                .replace(Regex("\\s+"), " ")
                .trim()
                .take(180)
        }
    }
}
