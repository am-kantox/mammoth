package com.oeditus.mammoth

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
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
import java.util.concurrent.TimeUnit

/**
 * Lightweight native Android WorkManager poller that checks signed-in Mastodon
 * accounts for new notifications even when Mammoth is backgrounded or the
 * device is on the lock screen, posting high-importance public notifications
 * directly to the Android notification tray and lock screen.
 */
class NotificationPollWorker(
    appContext: Context,
    workerParams: WorkerParameters,
) : CoroutineWorker(appContext, workerParams) {

    override suspend fun doWork(): Result {
        if (!hasNotificationPermission()) {
            return Result.success()
        }

        val prefs = applicationContext.getSharedPreferences(
            "FlutterSharedPreferences",
            Context.MODE_PRIVATE,
        )
        val rawAccounts = prefs.getString("flutter.mammoth_accounts_v1", null)
            ?: return Result.success()

        val accounts = try {
            JSONArray(rawAccounts)
        } catch (_: Exception) {
            return Result.success()
        }

        ensureNotificationChannel()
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
            val sinceId = prefs.getString(lastNotifiedKey, null)
                ?.takeIf { it.isNotEmpty() }
                ?: prefs.getString(lastReadKey, null)?.takeIf { it.isNotEmpty() }

            try {
                val items = fetchNotifications(instanceUrl, accessToken, sinceId)
                if (items.length() == 0) continue

                val newestId = items.optJSONObject(0)?.optString("id", "") ?: ""
                if (sinceId == null) {
                    // First-ever background seed: record watermark without spamming old alerts.
                    if (newestId.isNotEmpty()) {
                        prefs.edit().putString(lastNotifiedKey, newestId).apply()
                    }
                    continue
                }

                val toDeliver = minOf(items.length(), 5)
                for (j in 0 until toDeliver) {
                    val item = items.optJSONObject(j) ?: continue
                    val id = item.optString("id", "")
                    if (id.isEmpty() || id == sinceId) continue
                    deliveredLines.add(postSystemNotification(item))
                }

                if (newestId.isNotEmpty()) {
                    prefs.edit().putString(lastNotifiedKey, newestId).apply()
                }
            } catch (_: Exception) {
                // Keep quiet on transient network errors; WorkManager retries next cycle.
            }
        }

        if (deliveredLines.isNotEmpty()) {
            postGroupSummary(deliveredLines)
        }

        return Result.success()
    }

    private fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            applicationContext,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE)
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

    private fun fetchNotifications(
        instanceUrl: String,
        accessToken: String,
        sinceId: String?,
    ): JSONArray {
        val query = buildString {
            append("?limit=10")
            if (!sinceId.isNullOrEmpty()) {
                append("&since_id=")
                append(sinceId)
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

    private fun postSystemNotification(item: JSONObject): String {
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
        val launchIntent = Intent(applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("open_tab", "notifications")
        }
        val pendingIntent = PendingIntent.getActivity(
            applicationContext,
            notificationId,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val notification = NotificationCompat.Builder(applicationContext, CHANNEL_ID)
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

        NotificationManagerCompat.from(applicationContext)
            .notify(notificationId, notification)

        return if (plainBody.isNotEmpty()) "$title: $plainBody" else title
    }

    private fun postGroupSummary(fallbackLines: List<String>) {
        val lines = mutableListOf<String>()
        var totalCount = 0

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE)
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

        val launchIntent = Intent(applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("open_tab", "notifications")
        }
        val summaryPendingIntent = PendingIntent.getActivity(
            applicationContext,
            SUMMARY_NOTIFICATION_ID,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val summary = NotificationCompat.Builder(applicationContext, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Mammoth")
            .setContentText(summaryTitle)
            .setStyle(inboxStyle)
            .setNumber(totalCount)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_SOCIAL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setGroup(GROUP_KEY)
            .setGroupSummary(true)
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_SUMMARY)
            .setContentIntent(summaryPendingIntent)
            .build()

        NotificationManagerCompat.from(applicationContext)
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

    companion object {
        const val CHANNEL_ID = "mammoth_activity_v2"
        const val CHANNEL_NAME = "ActivityPub Notifications"
        const val CHANNEL_DESCRIPTION = "Mentions, replies, boosts, favourites, and follows"
        const val GROUP_KEY = "com.oeditus.mammoth.ACTIVITY"
        const val SUMMARY_NOTIFICATION_ID = 0
        private const val UNIQUE_WORK_NAME = "mammoth_notification_poll"

        internal fun notificationIdFor(rawId: String): Int {
            val id = rawId.hashCode() and 0x7FFFFFFF
            return if (id == SUMMARY_NOTIFICATION_ID) 1 else id
        }

        fun schedule(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()

            val request = PeriodicWorkRequestBuilder<NotificationPollWorker>(
                15,
                TimeUnit.MINUTES,
            )
                .setConstraints(constraints)
                .build()

            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                UNIQUE_WORK_NAME,
                ExistingPeriodicWorkPolicy.KEEP,
                request,
            )
        }
    }
}
