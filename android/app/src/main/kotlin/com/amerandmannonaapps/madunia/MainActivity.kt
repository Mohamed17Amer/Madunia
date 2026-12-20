package com.amerandmannonaapps.madunia

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// local_auth (face / fingerprint login) needs a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    private var pendingUssd: String? = null
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Payments from inside the app: wallet codes (USSD) and payment apps.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "madunia/pay").setMethodCallHandler { call, result ->
            when (call.method) {
                "ussd" -> {
                    val code = call.argument<String>("code") ?: ""
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED) {
                        result.success(runUssd(code))
                    } else {
                        pendingUssd = code
                        pendingResult = result
                        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CALL_PHONE), USSD_REQUEST)
                    }
                }
                "openApp" -> {
                    val pkg = call.argument<String>("package") ?: ""
                    val launch = packageManager.getLaunchIntentForPackage(pkg)
                    if (launch != null) {
                        startActivity(launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success("opened")
                    } else {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (e: Exception) {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        }
                        result.success("store")
                    }
                }
                else -> result.notImplemented()
            }
        }
        // Custom notification sounds (prayer tones picked by the person).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "madunia/sounds").setMethodCallHandler { call, result ->
            when (call.method) {
                "save" -> {
                    val name = call.argument<String>("name") ?: "tone.mp3"
                    val bytes = call.argument<ByteArray>("bytes")
                    val mime = call.argument<String>("mime") ?: "audio/mpeg"
                    if (bytes == null) {
                        result.error("args", "no bytes", null)
                        return@setMethodCallHandler
                    }
                    val main = Handler(Looper.getMainLooper())
                    Thread {
                        try {
                            val uri = saveSound(name, bytes, mime)
                            main.post { result.success(uri) }
                        } catch (e: Exception) {
                            main.post { result.error("save", e.message, null) }
                        }
                    }.start()
                }
                "delete" -> {
                    try {
                        val uri = Uri.parse(call.argument<String>("uri") ?: "")
                        if (uri.scheme == "content" && uri.authority == "$packageName.sounds") {
                            File(filesDir, "sounds/${uri.lastPathSegment}").delete()
                        } else {
                            contentResolver.delete(uri, null, null)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Runs the wallet code directly: the network's USSD window opens over the app. */
    private fun runUssd(code: String): String = try {
        startActivity(Intent(Intent.ACTION_CALL, Uri.parse("tel:" + Uri.encode(code))).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        "called"
    } catch (e: Exception) {
        "failed"
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != USSD_REQUEST) return
        val r = pendingResult ?: return
        val code = pendingUssd ?: ""
        pendingResult = null
        pendingUssd = null
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) r.success(runUssd(code)) else r.success("denied")
    }

    companion object {
        private const val USSD_REQUEST = 4107
    }

    /** Returns a content:// URI the notification system can play. */
    private fun saveSound(name: String, bytes: ByteArray, mime: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Android 10+: a real notification sound in Notifications/Madunia.
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, name)
                put(MediaStore.Audio.Media.MIME_TYPE, mime)
                put(MediaStore.Audio.Media.RELATIVE_PATH, Environment.DIRECTORY_NOTIFICATIONS + "/Madunia")
                put(MediaStore.Audio.Media.IS_NOTIFICATION, 1)
                put(MediaStore.Audio.Media.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("insert failed")
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: throw IllegalStateException("write failed")
            values.clear()
            values.put(MediaStore.Audio.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            return uri.toString()
        }
        // Android 7-9: private file shared through FileProvider with the system UI.
        val dir = File(filesDir, "sounds").apply { mkdirs() }
        val file = File(dir, name)
        file.writeBytes(bytes)
        val uri = FileProvider.getUriForFile(this, "$packageName.sounds", file)
        for (pkg in listOf("com.android.systemui", "android")) {
            grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return uri.toString()
    }
}
