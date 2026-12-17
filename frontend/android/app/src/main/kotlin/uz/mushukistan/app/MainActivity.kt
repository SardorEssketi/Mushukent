package uz.mushukistan.app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Share menu (frontend/lib/core/share/instagram_story.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mushukistan/share")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isInstagramInstalled" -> result.success(isInstagramInstalled())
                    "shareInstagramStory" -> result.success(
                        shareInstagramStory(call.argument<String>("path"), call.argument<String>("appId"))
                    )
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mushukistan/notification_settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "notificationPermissionStatus") {
                    val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    val enabled = Build.VERSION.SDK_INT < Build.VERSION_CODES.N || manager.areNotificationsEnabled()
                    result.success(if (enabled) "allowed" else "denied")
                    return@setMethodCallHandler
                }
                if (call.method != "openNotificationSettings") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    } else {
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:$packageName"))
                    }
                    try {
                        startActivity(intent)
                    } catch (_: ActivityNotFoundException) {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:$packageName")))
                    }
                    result.success(null)
                } catch (error: Exception) {
                    result.error("SETTINGS_UNAVAILABLE", "Could not open Android settings", null)
                }
            }
    }

    private fun isInstagramInstalled(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(INSTAGRAM_PACKAGE, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(INSTAGRAM_PACKAGE, 0)
        }
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    /** Opens Instagram's story editor with the PNG at [path] as the background. Only files in
     * the cache's share/ folder are sent. False when Instagram cannot take it. */
    private fun shareInstagramStory(path: String?, appId: String?): Boolean {
        if (path.isNullOrBlank() || appId.isNullOrBlank()) return false
        return try {
            val shareDir = File(cacheDir, "share").canonicalFile
            val file = File(path).canonicalFile
            if (!file.isFile || file.parentFile != shareDir) return false
            val uri = FileProvider.getUriForFile(this, "$packageName.share_images", file)
            val intent = Intent("com.instagram.share.ADD_TO_STORY").apply {
                setDataAndType(uri, "image/png")
                setPackage(INSTAGRAM_PACKAGE)
                putExtra("source_application", appId)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            if (intent.resolveActivity(packageManager) == null) return false
            grantUriPermission(INSTAGRAM_PACKAGE, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private companion object {
        const val INSTAGRAM_PACKAGE = "com.instagram.android"
    }
}
