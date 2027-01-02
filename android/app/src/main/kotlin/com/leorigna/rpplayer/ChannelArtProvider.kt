package com.leorigna.rpplayer

import android.content.ContentProvider
import android.content.ContentValues
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Hands the channel pictures to Android Auto, which does not load web addresses in a list. A car asks from its own
 * process, so any app can ask. That is why it only serves the station's channel pictures.
 */
class ChannelArtProvider : ContentProvider() {
    override fun onCreate() = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        val path = uri.path.orEmpty()
        if (mode != "r" || !allowed.matches(path)) throw FileNotFoundException("$uri")
        val dir = File(context!!.cacheDir, "channel_art")
        val file = File(dir, path.trim('/').replace('/', '_'))
        if (System.currentTimeMillis() - file.lastModified() > maxAge) {
            try {
                dir.mkdirs()
                download(path, file)
            } catch (e: IOException) {
                // An old picture is better than none.
                if (!file.exists()) throw FileNotFoundException("$uri: $e")
            }
        }
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    private fun download(path: String, file: File) {
        val connection = URL("https://img.radioparadise.com$path").openConnection() as HttpURLConnection
        connection.connectTimeout = 8000
        connection.readTimeout = 8000
        val part = File.createTempFile("part", null, file.parentFile)
        try {
            if (connection.responseCode != 200) throw IOException("HTTP ${connection.responseCode}")
            connection.inputStream.use { from -> part.outputStream().use { from.copyTo(it) } }
            if (!part.renameTo(file)) throw IOException("Can't save $file")
        } finally {
            part.delete()
            connection.disconnect()
        }
    }

    override fun getType(uri: Uri) = if (uri.path.orEmpty().endsWith(".png")) "image/png" else "image/jpeg"

    override fun query(u: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?) = null

    override fun insert(uri: Uri, values: ContentValues?) = null

    override fun delete(uri: Uri, selection: String?, args: Array<String>?) = 0

    override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<String>?) = 0

    private companion object {
        /** No dots except the one before the extension, so a path can't lead out of the folder. */
        val allowed = Regex("/channels/[A-Za-z0-9_/-]+\\.(jpg|png)")
        val maxAge = TimeUnit.DAYS.toMillis(7)
    }
}
