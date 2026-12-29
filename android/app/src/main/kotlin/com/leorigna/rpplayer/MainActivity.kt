package com.leorigna.rpplayer

import android.app.SearchManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.graphics.Bitmap
import android.provider.MediaStore
import androidx.core.graphics.drawable.toBitmap
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "song_links").setMethodCallHandler { call, result ->
            when (call.method) {
                "share" -> result.success(share(call.argument<String>("text")!!, call.argument<String>("title")!!))
                "musicApps" -> result.success(musicApps())
                "openIn" -> result.success(openIn(call))
                else -> result.notImplemented()
            }
        }
    }

    private fun share(text: String, title: String): Boolean {
        val send = Intent(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, text)
            .putExtra(Intent.EXTRA_TITLE, title)
        return start(Intent.createChooser(send, null))
    }

    /** Every installed app that can look up a song by name. That is a standard Android request. */
    private fun musicApps(): List<Map<String, Any>> =
        packageManager.queryIntentActivities(Intent(MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH), 0)
            .map { it.activityInfo }
            .filter { it.exported && it.enabled && it.packageName != packageName }
            .distinctBy { it.packageName }
            .map {
                val app = it.applicationInfo
                mapOf(
                    "package" to it.packageName,
                    "activity" to it.name,
                    "name" to app.loadLabel(packageManager).toString(),
                    "icon" to png(app.loadIcon(packageManager).toBitmap(96, 96)),
                )
            }
            .sortedBy { (it["name"] as String).lowercase() }

    private fun png(bitmap: Bitmap): ByteArray =
        ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()

    private fun openIn(call: MethodCall): Boolean {
        val title = call.argument<String>("title")!!
        val artist = call.argument<String>("artist")!!
        val search = Intent(MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH)
            .setComponent(ComponentName(call.argument<String>("package")!!, call.argument<String>("activity")!!))
            .putExtra(MediaStore.EXTRA_MEDIA_FOCUS, "vnd.android.cursor.item/audio")
            .putExtra(MediaStore.EXTRA_MEDIA_TITLE, title)
            .putExtra(MediaStore.EXTRA_MEDIA_ARTIST, artist)
            .putExtra(MediaStore.EXTRA_MEDIA_ALBUM, call.argument<String>("album")!!)
            .putExtra(SearchManager.QUERY, "$title $artist")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return start(search)
    }

    private fun start(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}
