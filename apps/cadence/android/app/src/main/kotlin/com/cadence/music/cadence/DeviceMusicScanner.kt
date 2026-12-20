package com.cadence.music.cadence

import android.content.ContentUris
import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.OpenableColumns
import java.io.File
import java.util.Locale
import java.util.UUID

/**
 * Battle-tested native Android local audio importer & device MediaStore scanner.
 * Handles content:// URIs from ANY Android file manager, copies safely to app storage,
 * and extracts real title, artist, album, duration, year, and embedded cover art via
 * MediaMetadataRetriever.
 */
class DeviceMusicScanner(private val context: Context) {

    fun scanDeviceMusic(artworkDir: File): List<Map<String, Any?>> {
        artworkDir.mkdirs()
        val results = mutableListOf<Map<String, Any?>>()

        val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }

        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.DATE_ADDED,
            MediaStore.Audio.Media.DATA,
        )

        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        val sortOrder = "${MediaStore.Audio.Media.DATE_ADDED} DESC"

        val cursor = try {
            context.contentResolver.query(collection, projection, selection, null, sortOrder)
        } catch (_: Exception) {
            return emptyList()
        }

        cursor?.use { c ->
            val idCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val albumIdCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
            val durCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val sizeCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
            val mimeCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
            val addedCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            val dataCol = c.getColumnIndex(MediaStore.Audio.Media.DATA)

            while (c.moveToNext()) {
                val mediaId = c.getLong(idCol)
                val durationMs = c.getLong(durCol)
                // Skip tiny notification tones / ringtones under 5 seconds
                if (durationMs in 1..4999) continue

                val rawPath = if (dataCol >= 0) c.getString(dataCol) else null
                val contentUri = ContentUris.withAppendedId(collection, mediaId)
                val filePath = if (!rawPath.isNullOrBlank() && File(rawPath).canRead()) {
                    rawPath
                } else {
                    contentUri.toString()
                }

                val title = c.getString(titleCol)?.trim().takeUnless { it.isNullOrEmpty() } ?: "Untitled"
                val rawArtist = c.getString(artistCol)?.trim()
                val artist = if (rawArtist.isNullOrEmpty() || rawArtist == "<unknown>") "Unknown Artist" else rawArtist
                val rawAlbum = c.getString(albumCol)?.trim()
                val album = if (rawAlbum.isNullOrEmpty() || rawAlbum == "<unknown>") "" else rawAlbum
                val albumId = c.getLong(albumIdCol)
                val size = c.getLong(sizeCol)
                val mime = c.getString(mimeCol) ?: ""
                val addedMs = c.getLong(addedCol) * 1000L

                val codec = codecFromMimeOrPath(mime, rawPath ?: "")
                val artPath = extractAlbumArtSafely(contentUri, albumId, "ms_$mediaId", artworkDir)

                results.add(
                    mapOf(
                        "id" to "ms_$mediaId",
                        "sourceId" to "mediastore:$mediaId",
                        "title" to title,
                        "artist" to artist,
                        "album" to album,
                        "filePath" to filePath,
                        "artworkPath" to artPath,
                        "durationMs" to durationMs,
                        "fileSizeBytes" to size,
                        "codec" to codec,
                        "addedAtMs" to if (addedMs > 0) addedMs else System.currentTimeMillis(),
                    ),
                )
            }
        }
        return results
    }

    fun importContentUris(
        uris: List<Uri>,
        musicDir: File,
        artworkDir: File,
    ): List<Map<String, Any?>> {
        musicDir.mkdirs()
        artworkDir.mkdirs()
        val imported = mutableListOf<Map<String, Any?>>()

        for (uri in uris) {
            runCatching {
                importSingleUri(uri, musicDir, artworkDir)
            }.getOrNull()?.let { imported.add(it) }
        }
        return imported
    }

    private fun importSingleUri(
        uri: Uri,
        musicDir: File,
        artworkDir: File,
    ): Map<String, Any?>? {
        val displayName = queryDisplayName(uri) ?: "imported_track.m4a"
        val mime = context.contentResolver.getType(uri) ?: ""
        val ext = extensionFromNameOrMime(displayName, mime)
        val rawStem = displayName.substringBeforeLast('.').trim().ifEmpty { "Imported Track" }

        val destFile = uniqueFile(musicDir, rawStem, ext)
        context.contentResolver.openInputStream(uri)?.use { input ->
            destFile.outputStream().use { output ->
                input.copyTo(output, bufferSize = 64 * 1024)
            }
        } ?: return null

        if (!destFile.exists() || destFile.length() == 0L) {
            destFile.delete()
            return null
        }

        val trackId = UUID.randomUUID().toString()
        var title = rawStem
        var artist = "Unknown Artist"
        var album = ""
        var durationMs = 0L
        var year: Int? = null
        var artPath: String? = null

        // Split "Artist - Title" fallback if metadata tags are blank
        if (rawStem.contains(" - ")) {
            val parts = rawStem.split(" - ", limit = 2)
            if (parts.size == 2) {
                artist = parts[0].trim().ifEmpty { "Unknown Artist" }
                title = parts[1].trim().ifEmpty { rawStem }
            }
        }

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(destFile.absolutePath)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
                ?.trim()?.takeIf { it.isNotEmpty() }?.let { title = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                ?.trim()?.takeIf { it.isNotEmpty() && it != "<unknown>" }?.let { artist = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM)
                ?.trim()?.takeIf { it.isNotEmpty() && it != "<unknown>" }?.let { album = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()?.let { durationMs = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR)
                ?.take(4)?.toIntOrNull()?.let { year = it }

            val artBytes = retriever.embeddedPicture
            if (artBytes != null && artBytes.isNotEmpty()) {
                val artFile = File(artworkDir, "$trackId.jpg")
                artFile.writeBytes(artBytes)
                artPath = artFile.absolutePath
            }
        } catch (_: Exception) {
            // Keep filename-derived metadata if container has unreadable tags
        } finally {
            runCatching { retriever.release() }
        }

        return mapOf(
            "id" to trackId,
            "title" to title,
            "artist" to artist,
            "album" to album,
            "filePath" to destFile.absolutePath,
            "artworkPath" to artPath,
            "durationMs" to durationMs,
            "fileSizeBytes" to destFile.length(),
            "codec" to ext.uppercase(Locale.US),
            "year" to year,
            "addedAtMs" to System.currentTimeMillis(),
        )
    }

    private fun extractAlbumArtSafely(
        contentUri: Uri,
        albumId: Long,
        cacheKey: String,
        artworkDir: File,
    ): String? {
        val target = File(artworkDir, "$cacheKey.jpg")
        if (target.exists() && target.length() > 0L) return target.absolutePath

        // Fast path: Android albumart content URI
        if (albumId > 0L) {
            val albumArtUri = ContentUris.withAppendedId(
                Uri.parse("content://media/external/audio/albumart"),
                albumId,
            )
            runCatching {
                context.contentResolver.openInputStream(albumArtUri)?.use { input ->
                    target.outputStream().use { out -> input.copyTo(out) }
                }
            }
            if (target.exists() && target.length() > 0L) return target.absolutePath
            target.delete()
        }

        // Fallback: embedded cover via MediaMetadataRetriever
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(context, contentUri)
            val bytes = retriever.embeddedPicture
            if (bytes != null && bytes.isNotEmpty()) {
                target.writeBytes(bytes)
                target.absolutePath
            } else {
                null
            }
        } catch (_: Exception) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { c ->
                    if (c.moveToFirst()) c.getString(0) else null
                }
        }.getOrNull()
    }

    private fun extensionFromNameOrMime(name: String, mime: String): String {
        val fromName = name.substringAfterLast('.', "").lowercase(Locale.US)
        if (fromName in setOf("mp3", "m4a", "aac", "opus", "ogg", "flac", "wav", "webm", "wma")) {
            return fromName
        }
        return when {
            mime.contains("mpeg") || mime.contains("mp3") -> "mp3"
            mime.contains("mp4") || mime.contains("m4a") || mime.contains("aac") -> "m4a"
            mime.contains("opus") -> "opus"
            mime.contains("ogg") -> "ogg"
            mime.contains("flac") -> "flac"
            mime.contains("wav") -> "wav"
            mime.contains("webm") -> "webm"
            else -> "m4a"
        }
    }

    private fun codecFromMimeOrPath(mime: String, path: String): String {
        val ext = path.substringAfterLast('.', "").uppercase(Locale.US)
        if (ext.length in 2..4 && ext != path.uppercase(Locale.US)) return ext
        return when {
            mime.contains("mpeg") -> "MP3"
            mime.contains("mp4") || mime.contains("aac") -> "M4A"
            mime.contains("flac") -> "FLAC"
            mime.contains("opus") -> "OPUS"
            mime.contains("ogg") -> "OGG"
            mime.contains("wav") -> "WAV"
            else -> "AUDIO"
        }
    }

    private fun uniqueFile(dir: File, rawStem: String, ext: String): File {
        val clean = rawStem
            .replace(Regex("""[\\/:*?"<>|]"""), "")
            .replace(Regex("""\s+"""), " ")
            .trim()
            .take(120)
            .ifEmpty { "imported_track" }
        var candidate = File(dir, "$clean.$ext")
        var i = 1
        while (candidate.exists()) {
            candidate = File(dir, "$clean ($i).$ext")
            i++
        }
        return candidate
    }
}
