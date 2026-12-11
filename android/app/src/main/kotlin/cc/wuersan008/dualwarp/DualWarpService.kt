package cc.wuersan008.dualwarp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.text.format.Formatter
import engine.Engine
import engine.SocketProtector
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors

internal class TunnelProfile(
    val clash: String,
    val relay: String,
    val warp: String,
    val ipv6Enabled: Boolean,
    val languageTag: String?,
    val showNotification: Boolean,
)

class DualWarpService : VpnService() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var stopping = false
    private var started = false
    private var tun: ParcelFileDescriptor? = null
    private var notificationContext: Context? = null
    private var showNotification = true
    private var notificationId = 0
    private var exit: String? = null
    private val refreshStatus = Runnable { publishNotification() }

    private fun setNotificationLocale(languageTag: String?) {
        notificationContext = languageTag?.let {
            val configuration = Configuration(resources.configuration)
            configuration.setLocale(Locale.forLanguageTag(it))
            createConfigurationContext(configuration)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            stopTunnel()
            return START_NOT_STICKY
        }
        if (started || stopping) return START_NOT_STICKY
        val profile = pending
        pending = null
        if (profile == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        started = true
        active = this
        showNotification = profile.showNotification
        setNotificationLocale(profile.languageTag)
        try {
            publishNotification()
            val builder = Builder()
                .setSession("DualWARP")
                .setMtu(1280)
                .addAddress("198.18.0.1", 30)
                .addRoute("0.0.0.0", 0)
                .addDnsServer("198.18.0.2")
            if (profile.ipv6Enabled) {
                builder.addAddress("fd12:2a4d:bee7::1", 126).addRoute("::", 0)
            }
            val descriptor = builder.establish() ?: throw IllegalStateException("VPN permission is unavailable.")
            tun = descriptor
            worker.execute {
                try {
                    val home = File(noBackupFilesDir, "mihomo")
                    Engine.start(profile.clash, profile.warp, profile.relay, home.path,
                        descriptor.fd.toLong(), profile.ipv6Enabled,
                        SocketProtector { fd -> protect(fd.toInt()) })
                    main.post { if (!stopping) verify() }
                } catch (error: Exception) {
                    main.post { if (!stopping) stopTunnel(error.message ?: "Could not start Mihomo.") }
                } catch (_: LinkageError) {
                    main.post { if (!stopping) stopTunnel("The VPN engine is unavailable for this Android architecture.") }
                }
            }
        } catch (_: Exception) {
            stopTunnel("Could not establish the Android VPN interface.")
        }
        return START_NOT_STICKY
    }

    private fun verify() {
        Thread({
            try {
                val exit = Engine.probe()
                main.post {
                    if (!stopping) {
                        snapshot = mapOf("status" to "connected", "exit" to exit)
                        this.exit = exit
                        publishNotification()
                    }
                }
            } catch (error: Exception) {
                main.post { if (!stopping) stopTunnel(error.message ?: "Could not verify the WARP exit.") }
            }
        }, "DualWARP verification").start()
    }

    override fun onRevoke() {
        main.post { stopTunnel("Android revoked the VPN connection.") }
    }

    override fun onDestroy() {
        if (active == this) active = null
        if (!stopping) stopTunnel()
        super.onDestroy()
    }

    private fun stopTunnel(error: String? = null) {
        if (stopping) return
        stopping = true
        main.removeCallbacks(refreshStatus)
        pending = null
        snapshot = mapOf("status" to "disconnecting")
        worker.execute {
            try {
                if (started) Engine.stop()
            } catch (_: LinkageError) {
                // No native tunnel was loaded.
            } finally {
                runCatching { tun?.close() }
                main.post {
                    tun = null
                    snapshot = if (error == null) mapOf("status" to "disconnected")
                        else mapOf("status" to "disconnected", "error" to error)
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
            }
        }
        worker.shutdown()
    }

    private fun publishNotification() {
        main.removeCallbacks(refreshStatus)
        if (stopping) return
        val strings = notificationContext ?: this
        val notifications = getSystemService(NotificationManager::class.java)
        val connectedExit = exit
        val detailed = showNotification && connectedExit != null && notifications.areNotificationsEnabled()
        val channel = if (detailed) STATUS_CHANNEL else SERVICE_CHANNEL
        val id = if (detailed) STATUS_NOTIFICATION else SERVICE_NOTIFICATION
        val channelName = if (detailed) R.string.vpn_status_notification else R.string.vpn_connection
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(channel, strings.getString(channelName), NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 0, Intent(this, DualWarpService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, channel)
            else Notification.Builder(this)
        val message = if (connectedExit == null) R.string.vpn_connecting else R.string.vpn_connected
        builder.setContentTitle(if (detailed) connectedExit else "DualWARP")
            .setContentText(strings.getString(message))
            .setContentIntent(open)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(Notification.CATEGORY_SERVICE)
            .addAction(Notification.Action.Builder(null, strings.getString(R.string.vpn_disconnect), stop).build())
        if (detailed) {
            val stats = Engine.traffic()
            val speed = strings.getString(
                R.string.vpn_speed,
                Formatter.formatShortFileSize(strings, stats?.upload ?: 0L),
                Formatter.formatShortFileSize(strings, stats?.download ?: 0L),
            )
            val traffic = strings.getString(
                R.string.vpn_traffic,
                Formatter.formatShortFileSize(strings, stats?.uploadTotal ?: 0L),
                Formatter.formatShortFileSize(strings, stats?.downloadTotal ?: 0L),
            )
            builder.setContentText(speed).setStyle(Notification.BigTextStyle().bigText("$speed\n$traffic"))
        }
        if (notificationId == id) {
            notifications.notify(id, builder.build())
        } else {
            val previous = notificationId
            startForeground(id, builder.build())
            notificationId = id
            if (previous != 0) notifications.cancel(previous)
        }
        if (detailed) main.postDelayed(refreshStatus, 1000)
    }

    companion object {
        private const val SERVICE_CHANNEL = "dualwarp_vpn"
        private const val STATUS_CHANNEL = "dualwarp_vpn_status"
        private const val SERVICE_NOTIFICATION = 1
        private const val STATUS_NOTIFICATION = 2
        private const val STOP = "cc.wuersan008.dualwarp.STOP"
        private var pending: TunnelProfile? = null
        private var snapshot = mapOf("status" to "disconnected")
        private var active: DualWarpService? = null

        fun updateNotification(enabled: Boolean, languageTag: String?) {
            active?.let {
                it.showNotification = enabled
                it.setNotificationLocale(languageTag)
                it.publishNotification()
            }
        }

        fun refreshNotification() { active?.publishNotification() }

        fun status(): Map<String, String> = snapshot
        fun isIdle(): Boolean = snapshot["status"] == "disconnected"

        internal fun connect(context: Context, profile: TunnelProfile) {
            check(isIdle())
            pending = profile
            snapshot = mapOf("status" to "connecting")
            try {
                val intent = Intent(context, DualWarpService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (error: RuntimeException) {
                pending = null
                snapshot = mapOf("status" to "disconnected")
                throw error
            }
        }

        fun disconnect(context: Context) {
            if (!isIdle()) context.startService(Intent(context, DualWarpService::class.java).setAction(STOP))
        }
    }
}
