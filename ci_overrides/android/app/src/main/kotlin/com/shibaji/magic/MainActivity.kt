package com.shibaji.magic

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.net.VpnService
import android.provider.Settings
import android.os.Build
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val updaterChannel = "com.shibaji.magic/updater"
    private val vpnChannel = "com.shibaji.magic/vpn"
    private val mediaBgChannelName = "com.shibaji.magic/media_bg"
    private var mediaBgChannel: MethodChannel? = null
    private val vpnPrepareRequestCode = 9042
    private var pendingVpnPrepareResult: MethodChannel.Result? = null

    /**
     * Returns a FileProvider content:// URI guaranteed to work on every Android
     * version/OEM. If the file lives outside configured FileProvider roots
     * (such as Flutter's app_flutter/ directory), it copies it into cacheDir
     * first so installApk and shareFile never fail with IllegalArgumentException.
     */
    private fun resolveShareableUri(source: File, cacheSubDir: String): Uri {
        val authority = "${applicationContext.packageName}.fileprovider"
        return try {
            FileProvider.getUriForFile(this, authority, source)
        } catch (_: IllegalArgumentException) {
            val targetDir = File(cacheDir, cacheSubDir)
            if (!targetDir.exists()) targetDir.mkdirs()
            val staged = File(targetDir, source.name)
            source.copyTo(staged, overwrite = true)
            FileProvider.getUriForFile(this, authority, staged)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
                            if (!file.exists()) {
                                result.error("FILE_NOT_FOUND", "APK file not found: $path", null)
                                return@setMethodCallHandler
                            }
                            val uri = resolveShareableUri(file, "updates")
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
                            if (!file.exists()) {
                                result.error("FILE_NOT_FOUND", "File not found: $path", null)
                                return@setMethodCallHandler
                            }
                            val uri = resolveShareableUri(file, "shared")
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = mimeType
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(shareIntent, "Share media"))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        mediaBgChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaBgChannelName)
        BackgroundMediaService.onRemoteAction = { action ->
            runOnUiThread {
                mediaBgChannel?.invokeMethod("onMediaAction", action)
            }
        }
        mediaBgChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val intent = Intent(this, BackgroundMediaService::class.java).apply {
                        action = BackgroundMediaService.ACTION_START
                        putExtra(
                            BackgroundMediaService.EXTRA_TITLE,
                            call.argument<String>("title") ?: "Magic Browser"
                        )
                        putExtra(
                            BackgroundMediaService.EXTRA_SUBTITLE,
                            call.argument<String>("subtitle") ?: "Playing in background"
                        )
                        putExtra(
                            BackgroundMediaService.EXTRA_IS_PLAYING,
                            call.argument<Boolean>("isPlaying") ?: true
                        )
                    }
                    try { ContextCompat.startForegroundService(this, intent); result.success(true) } catch (_: Exception) { result.success(false) }
                }

                "update" -> {
                    val intent = Intent(this, BackgroundMediaService::class.java).apply {
                        action = BackgroundMediaService.ACTION_UPDATE
                        putExtra(
                            BackgroundMediaService.EXTRA_TITLE,
                            call.argument<String>("title") ?: "Magic Browser"
                        )
                        putExtra(
                            BackgroundMediaService.EXTRA_SUBTITLE,
                            call.argument<String>("subtitle") ?: "Playing in background"
                        )
                        putExtra(
                            BackgroundMediaService.EXTRA_IS_PLAYING,
                            call.argument<Boolean>("isPlaying") ?: true
                        )
                    }
                    try { startService(intent); result.success(true) } catch (_: Exception) { result.success(false) }
                }

                "stop" -> {
                    val intent = Intent(this, BackgroundMediaService::class.java).apply {
                        action = BackgroundMediaService.ACTION_STOP
                    }
                    try { startService(intent); result.success(true) } catch (_: Exception) { result.success(false) }
                }

                "isRunning" -> result.success(BackgroundMediaService.isRunning)

                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.shibaji.magic/download_bg")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        val intent = Intent(this, BackgroundDownloadService::class.java).apply {
                            action = BackgroundDownloadService.ACTION_UPDATE
                            putExtra(
                                BackgroundDownloadService.EXTRA_TITLE,
                                call.argument<String>("title") ?: "Downloading media..."
                            )
                            putExtra(
                                BackgroundDownloadService.EXTRA_SUBTITLE,
                                call.argument<String>("subtitle") ?: "In progress"
                            )
                            putExtra(
                                BackgroundDownloadService.EXTRA_PROGRESS,
                                call.argument<Int>("progress") ?: -1
                            )
                        }
                        try {
                            if (!BackgroundDownloadService.isRunning) {
                                ContextCompat.startForegroundService(this, intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "stop" -> {
                        val intent = Intent(this, BackgroundDownloadService::class.java).apply {
                            action = BackgroundDownloadService.ACTION_STOP
                        }
                        try { startService(intent); result.success(true) } catch (_: Exception) { result.success(false) }
                    }

                    "isRunning" -> result.success(BackgroundDownloadService.isRunning)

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
                        try { ContextCompat.startForegroundService(this, serviceIntent); result.success(true) } catch (_: Exception) { result.success(false) }
                    }

                    "stop" -> {
                        val stopIntent = Intent(this, MagicVpnService::class.java).apply {
                            action = MagicVpnService.ACTION_STOP
                        }
                        try { startService(stopIntent); result.success(true) } catch (_: Exception) { result.success(false) }
                    }

                    "isRunning" -> result.success(MagicVpnService.isRunning)

                    else -> result.notImplemented()
                }
            }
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
