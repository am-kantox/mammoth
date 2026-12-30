package com.oeditus.mammoth

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * Receives Doze-resistant 15-minute alarms as well as device boot / package
 * update broadcasts so Mammoth continues receiving and showing lock-screen
 * notifications even when the phone is locked for extended periods.
 */
class NotificationPollAlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        val appContext = context.applicationContext
        val action = intent?.action ?: return

        when (action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED -> {
                NotificationPollWorker.scheduleAll(appContext)
            }

            NotificationPollWorker.ACTION_POLL_NOTIFICATIONS -> {
                if (NotificationPollWorker.configuredPollIntervalMinutes(appContext) <= 0L) {
                    NotificationPollWorker.cancelAll(appContext)
                    return
                }
                // Always arm the next wakeup first so the cadence never stalls
                // even if the current poll times out.
                NotificationPollWorker.scheduleNextAlarm(appContext)

                val pendingResult = goAsync()
                val powerManager =
                    appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
                val wakeLock = powerManager?.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "mammoth:NotificationPollWakeLock",
                )?.apply {
                    setReferenceCounted(false)
                    acquire(25_000L)
                }

                CoroutineScope(Dispatchers.IO).launch {
                    try {
                        NotificationPollWorker.pollNow(appContext)
                    } finally {
                        try {
                            if (wakeLock?.isHeld == true) {
                                wakeLock.release()
                            }
                        } catch (_: Exception) {
                            // Ignore WakeLock release errors.
                        }
                        pendingResult.finish()
                    }
                }
            }
        }
    }
}
