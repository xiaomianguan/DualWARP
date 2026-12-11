package cc.wuersan008.dualwarp

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import engine.Engine
import engine.RelayTest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var relayTest: RelayTest? = null
    private var permissionRequest: Pair<TunnelProfile, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cc.wuersan008.dualwarp/vpn")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "appVersion" -> {
                        @Suppress("DEPRECATION")
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(info.versionName)
                    }
                    "profileDirectory" -> result.success(filesDir.absolutePath)
                    "relayTestStart" -> {
                        val clash = call.argument<String>("clash")
                        val names = call.argument<String>("names")
                        if (clash.isNullOrEmpty() || names.isNullOrEmpty()) {
                            result.error("profile", "Select relays to test first.", null)
                        } else if (!DualWarpService.isIdle() || permissionRequest != null) {
                            result.error("state", "Disconnect the VPN before testing relays.", null)
                        } else {
                            relayTest?.cancel()
                            relayTest = Engine.startRelayTest(clash, names, File(noBackupFilesDir, "relay-tests").path)
                            result.success(null)
                        }
                    }
                    "relayTestSnapshot" -> result.success(relayTest?.snapshot())
                    "relayTestCancel" -> {
                        relayTest?.cancel()
                        result.success(null)
                    }
                    "registerMasque" -> Thread({
                        try {
                            val profile = Engine.registerMasque()
                            runOnUiThread { result.success(profile) }
                        } catch (error: Exception) {
                            runOnUiThread { result.error("masque", error.message, null) }
                        }
                    }, "DualWARP MASQUE registration").start()
                    "normalizeMasque" -> {
                        val profile = call.argument<String>("profile").orEmpty()
                        try {
                            result.success(Engine.normalizeMasqueProfile(profile))
                        } catch (error: Exception) {
                            result.error("masque", error.message, null)
                        }
                    }
                    "status" -> result.success(DualWarpService.status())
                    "setVpnNotification" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        DualWarpService.updateNotification(enabled, call.argument<String>("languageTag"))
                        if (enabled && call.argument<Boolean>("requestPermission") == true) {
                            requestVpnNotificationPermission(explicit = true)
                        }
                        result.success(null)
                    }
                    "stop" -> {
                        DualWarpService.disconnect(this)
                        result.success(null)
                    }
                    "start" -> {
                        val clash = call.argument<String>("clash")
                        val relay = call.argument<String>("relay")
                        val warp = call.argument<String>("warp")
                        if (clash.isNullOrEmpty() || relay.isNullOrEmpty() || warp.isNullOrEmpty()) {
                            result.error("profile", "Select a Clash relay and configure WARP first.", null)
                        } else if (permissionRequest != null || !DualWarpService.isIdle()) {
                            result.error("state", "A VPN connection is already in progress.", null)
                        } else {
                            relayTest?.cancel()
                            val profile = TunnelProfile(
                                clash, relay, warp,
                                call.argument<Boolean>("ipv6Enabled") ?: true,
                                call.argument<String>("languageTag"),
                                call.argument<Boolean>("showVpnNotification") ?: true,
                            )
                            val intent = VpnService.prepare(this)
                            if (intent == null) connect(profile, result)
                            else {
                                permissionRequest = profile to result
                                @Suppress("DEPRECATION")
                                startActivityForResult(intent, VPN_PERMISSION)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("VPN permission result for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != VPN_PERMISSION) return
        val (profile, result) = permissionRequest ?: return
        permissionRequest = null
        if (resultCode == Activity.RESULT_OK) connect(profile, result)
        else result.error("permission", "Allow VPN access to connect DualWARP.", null)
    }

    override fun onDestroy() {
        relayTest?.cancel()
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        if (requestCode == NOTIFICATION_PERMISSION) DualWarpService.refreshNotification()
    }

    private fun requestVpnNotificationPermission(explicit: Boolean = false) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        val preferences = getSharedPreferences("vpn-notifications", MODE_PRIVATE)
        if (!explicit && preferences.getBoolean("prompted", false)) return
        preferences.edit().putBoolean("prompted", true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_PERMISSION)
    }

    private fun connect(profile: TunnelProfile, result: MethodChannel.Result) {
        try {
            DualWarpService.connect(this, profile)
        } catch (_: RuntimeException) {
            result.error("start", "Android could not start the VPN service.", null)
            return
        }
        result.success(null)
        if (profile.showNotification) requestVpnNotificationPermission()
    }

    private companion object {
        const val VPN_PERMISSION = 1001
        const val NOTIFICATION_PERMISSION = 1002
    }
}
