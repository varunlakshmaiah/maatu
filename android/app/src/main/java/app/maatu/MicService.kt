package app.maatu

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * Android only lets a background app use the microphone while it runs a microphone foreground service.
 * This service does nothing else: it holds that right, and keeps the process alive, for the bubble.
 */
class MicService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, getString(R.string.dictation), NotificationManager.IMPORTANCE_MIN))
        val notification = Notification.Builder(this, CHANNEL)
            .setContentTitle(getString(R.string.maatu_dictation_is_ready))
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(1, notification)
            }
        } catch (e: Exception) {
            // Android refuses a microphone service started from the background. Opening the app starts it again.
            Log.w("Maatu", "microphone service not started: ${e.message}")
            stopSelf()
        }
        return START_STICKY
    }

    companion object {
        private const val CHANNEL = "dictation"

        fun start(context: Context) {
            try {
                context.startForegroundService(Intent(context, MicService::class.java))
            } catch (e: Exception) {
                Log.w("Maatu", "microphone service not started: ${e.message}")
            }
        }
    }
}
