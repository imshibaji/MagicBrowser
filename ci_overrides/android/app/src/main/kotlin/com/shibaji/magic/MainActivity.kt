package com.shibaji.magic

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.net.VpnService
import android.provider.Settings
import android.os.Build
import android.util.Rational
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val pipChannelName = "com.vidbrowser/pip"
    private val updaterChannel = "com.shibaji.magic/updater"
    private val vpnChannel = "com.shibaji.magic/vpn"
    private val vpnPrepareRequestCode = 9042
    private var pendingVpnPrepareResult: MethodChannel.Result? = null
    private var pipMethodChannel: MethodChannel? = null

    /**
     * Clamps the aspect ratio into Android's allowed PiP range [0.42, 2.39]
     * so portrait, square, widescreen, and ultrawide videos never crash PiP.
     */
    private fun safePipAspectRatio(rawW: Int, rawH: Int): Rational {
        var w = if (rawW > 0) rawW else 16
        var h = if (rawH > 0) rawH else 9
        val ratio = w.toDouble() / h.toDouble()
        return when {
            ratio < 0.42 -> Rational(42, 100)
            ratio > 2.39 -> Rational(239, 100)
            else -> Rational(w, h)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        pipMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pipChannelName)
        pipMethodChannel?.setMethodCallHandler { call, result ->
            if (call.method == "enterPip") {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val w = call.argument<Int>("width") ?: 16
                    val h = call.argument<Int>("height") ?: 9
                    val params = PictureInPictureParams.Builder()
                        .setAspectRatio(safePipAspectRatio(w, h))
                        .build()
                    val entered = enterPictureInPictureMode(params)
                    result.success(entered)
                } else {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_PATH", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                val permIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(permIntent)
                                result.success("PERMISSION_REQUIRED")
                                return@setMethodCallHandler
                            }
                            val file = File(path)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(intent)
                            result.success("OPENED")
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }

                    "shareFile" -> {
                        val path = call.argument<String>("path")
                        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_PATH", "File path is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(path)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                file
                            )
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = mimeType
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(shareIntent, "Share video"))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, vpnChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "prepare" -> {
                        val intent = VpnService.prepare(this)
                        if (intent == null) {
                            result.success(true)
                        } else {
                            pendingVpnPrepareResult = result
                            startActivityForResult(intent, vpnPrepareRequestCode)
                        }
                    }

                    "start" -> {
                        val serviceIntent = Intent(this, MagicVpnService::class.java).apply {
                            action = MagicVpnService.ACTION_START
                            putExtra(
                                MagicVpnService.EXTRA_SERVER_NAME,
                                call.argument<String>("serverName") ?: "Magic Browser VPN"
                            )
                            putExtra(
                                MagicVpnService.EXTRA_DNS,
                                call.argument<String>("dns") ?: "1.1.1.1"
                            )
                            putExtra(
                                MagicVpnService.EXTRA_KILL_SWITCH,
                                call.argument<Boolean>("killSwitch") ?: false
                            )
                        }
                        ContextCompat.startForegroundService(this, serviceIntent)
                        result.success(true)
                    }

                    "stop" -> {
                        val stopIntent = Intent(this, MagicVpnService::class.java).apply {
                            action = MagicVpnService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    }

                    "isRunning" -> result.success(MagicVpnService.isRunning)

                    else -> result.notImplemented()
                }
            }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipMethodChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == vpnPrepareRequestCode) {
            pendingVpnPrepareResult?.success(resultCode == Activity.RESULT_OK)
            pendingVpnPrepareResult = null
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
