package com.cadence.music.cadence

import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import org.schabi.newpipe.extractor.Image
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.exceptions.AgeRestrictedContentException
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.PaidContentException
import org.schabi.newpipe.extractor.exceptions.PrivateContentException
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import java.io.File
import java.io.RandomAccessFile
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Production native Android engine powered by NewPipeExtractor v0.27.2 + OkHttp 4.12.
 * Features:
 *  - YouTube & YouTube Music search, single-track info, and playlist extraction
 *  - Chunked 9.5 MB HTTP Range downloading (defeats YouTube throttling & 403 cutoffs)
 *  - Automatic resume (.part) + exponential backoff retry
 *  - High-res offline cover art download
 *  - Native MediaStore device music scan + content:// audio importer
 *  - Foreground service + WakeLock + MediaScannerConnection
 *  - Zero Python / zero FFmpeg bloat (~2 MB DEX footprint!)
 */
class YtDlpBridge(
    private val appContext: Context,
    private val onRequestAudioPicker: (MethodChannel.Result) -> Unit,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val METHOD_CHANNEL = "com.cadence.music/ytdlp"
        const val EVENT_CHANNEL = "com.cadence.music/ytdlp_events"
        private const val CHUNK_SIZE_BYTES = 9_500_000L // ~9.5 MB avoids YouTube throttle
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val initMutex = Mutex()
    private val initialized = AtomicBoolean(false)

    private val downloader = NewPipeDownloader()
    private val scanner = DeviceMusicScanner(appContext)

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private val activeJobs = ConcurrentHashMap<String, Job>()
    private val canceledIds = ConcurrentHashMap.newKeySet<String>()
    private val keepPartialIds = ConcurrentHashMap.newKeySet<String>()
    private val lastEmitTime = ConcurrentHashMap<String, Long>()

    private var wakeLock: PowerManager.WakeLock? = null
    private val wakeLockGuard = Any()

    fun attach(messenger: BinaryMessenger) {
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL).also {
            it.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
        }
    }

    fun detach() {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        eventSink = null
        activeJobs.values.forEach { it.cancel() }
        activeJobs.clear()
        canceledIds.clear()
        keepPartialIds.clear()
        lastEmitTime.clear()
        releaseWakeLock()
        DownloadForegroundService.stop(appContext)
        scope.cancel()
    }

    fun handlePickedUris(uris: List<Uri>, pendingResult: MethodChannel.Result) {
        scope.launch {
            try {
                val musicDir = File(appContext.getExternalFilesDir(null) ?: appContext.filesDir, "Music")
                val artworkDir = File(appContext.filesDir, "artwork")
                val imported = scanner.importContentUris(uris, musicDir, artworkDir)
                mainHandler.post { pendingResult.success(imported) }
            } catch (e: Exception) {
                mainHandler.post { pendingResult.error("IMPORT_FAILED", e.message ?: "Import failed", null) }
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> runAsync(result) {
                ensureInitialized()
                mapOf(
                    "ready" to true,
                    "ytDlpVersion" to "NewPipe 0.27.2 · ${Build.SUPPORTED_ABIS.firstOrNull() ?: "android"}",
                )
            }

            "getVersion" -> runAsync(result) {
                ensureInitialized()
                mapOf(
                    "ytDlpVersion" to "NewPipe 0.27.2",
                    "abi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"),
                )
            }

            "search" -> {
                val query = call.argument<String>("query") ?: ""
                val limit = (call.argument<Int>("limit") ?: 18).coerceIn(1, 35)
                runAsync(result) {
                    ensureInitialized()
                    searchYouTube(query, limit)
                }
            }

            "fetchInfo" -> {
                val url = call.argument<String>("url") ?: ""
                runAsync(result) {
                    ensureInitialized()
                    fetchInfo(url)
                }
            }

            "startDownload" -> {
                val args = call.arguments as? Map<*, *>
                if (args == null) {
                    result.error("INVALID_ARGS", "Expected download config map", null)
                    return
                }
                startDownloadTask(args, result)
            }

            "cancelDownload" -> {
                val taskId = call.argument<String>("taskId") ?: ""
                val keepPartial = call.argument<Boolean>("keepPartial") ?: false
                cancelTask(taskId, keepPartial)
                result.success(true)
            }

            "scanDeviceMusic" -> runAsync(result) {
                val artworkDir = File(appContext.filesDir, "artwork")
                scanner.scanDeviceMusic(artworkDir)
            }

            "pickAndImportAudio" -> {
                onRequestAudioPicker(result)
            }

            "scanMediaFile" -> {
                val filePath = call.argument<String>("path") ?: ""
                if (filePath.isNotEmpty()) {
                    MediaScannerConnection.scanFile(appContext, arrayOf(filePath), null, null)
                }
                result.success(true)
            }

            "getCacheSize" -> runAsync(result) {
                val staging = File(appContext.getExternalFilesDir(null), "cadence_staging")
                dirSizeBytes(staging)
            }

            "clearStagingCache" -> runAsync(result) {
                val staging = File(appContext.getExternalFilesDir(null), "cadence_staging")
                if (staging.exists()) {
                    staging.listFiles()?.forEach { child ->
                        if (!activeJobs.containsKey(child.name.removeSuffix(".part"))) {
                            child.deleteRecursively()
                        }
                    }
                }
                true
            }

            else -> result.notImplemented()
        }
    }

    private suspend fun ensureInitialized() {
        if (initialized.get()) return
        initMutex.withLock {
            if (initialized.get()) return
            NewPipe.init(downloader, Localization.DEFAULT, ContentCountry.DEFAULT)
            initialized.set(true)
        }
    }

    private fun searchYouTube(query: String, limit: Int): String {
        val trimmed = query.trim()
        require(trimmed.isNotEmpty()) { "Search query cannot be empty" }
        val service = ServiceList.YouTube

        // Try YouTube Music songs first, fall back cleanly to general YouTube videos.
        val items = mutableListOf<StreamInfoItem>()
        val filtersToTry = listOf(listOf("music_songs"), listOf("videos"))
        for (filter in filtersToTry) {
            try {
                val extractor = service.getSearchExtractor(trimmed, filter, "")
                extractor.fetchPage()
                val pageItems = extractor.initialPage.items
                    .filterIsInstance<StreamInfoItem>()
                for (item in pageItems) {
                    if (items.none { it.url == item.url }) {
                        items.add(item)
                    }
                    if (items.size >= limit) break
                }
                if (items.size >= limit / 2) break
            } catch (_: Exception) {
                // Fall back to next filter
            }
        }

        val entries = JSONArray()
        for (item in items.take(limit)) {
            entries.put(
                JSONObject()
                    .put("id", extractVideoId(item.url))
                    .put("title", item.name)
                    .put("url", item.url)
                    .put("artist", cleanArtist(item.uploaderName ?: ""))
                    .put("thumbnailUrl", pickBestThumbnail(item.thumbnails))
                    .put("durationSeconds", item.duration.coerceAtLeast(0))
                    .put("viewCount", item.viewCount.takeIf { it >= 0 } ?: JSONObject.NULL),
            )
        }
        return JSONObject().put("entries", entries).toString()
    }

    private fun fetchInfo(rawUrl: String): String {
        val url = rawUrl.trim()
        require(url.isNotEmpty()) { "URL cannot be empty" }
        val service = ServiceList.YouTube
        val isPlaylistUrl = url.contains("/playlist", ignoreCase = true) ||
            (url.contains("list=", ignoreCase = true) && !url.contains("v=", ignoreCase = true) && !url.contains("youtu.be/", ignoreCase = true))

        if (isPlaylistUrl) {
            val pl = service.getPlaylistExtractor(url)
            pl.fetchPage()
            val entries = JSONArray()
            for (item in pl.initialPage.items.filterIsInstance<StreamInfoItem>().take(120)) {
                entries.put(
                    JSONObject()
                        .put("id", extractVideoId(item.url))
                        .put("title", item.name)
                        .put("url", item.url)
                        .put("artist", cleanArtist(item.uploaderName ?: ""))
                        .put("album", pl.name)
                        .put("thumbnailUrl", pickBestThumbnail(item.thumbnails))
                        .put("durationSeconds", item.duration.coerceAtLeast(0))
                        .put("viewCount", item.viewCount.takeIf { it >= 0 } ?: JSONObject.NULL),
                )
            }
            return JSONObject()
                .put("id", pl.id)
                .put("title", pl.name)
                .put("url", pl.url)
                .put("artist", cleanArtist(pl.uploaderName))
                .put("album", pl.name)
                .put("thumbnailUrl", pickBestThumbnail(pl.thumbnails).ifEmpty {
                    entries.optJSONObject(0)?.optString("thumbnailUrl") ?: ""
                })
                .put("isPlaylist", true)
                .put("entries", entries)
                .toString()
        }

        val extractor = service.getStreamExtractor(url)
        extractor.fetchPage()
        val audioStreams = extractor.audioStreams
        val bestKbps = audioStreams.maxOfOrNull { it.averageBitrate } ?: 0

        val year = runCatching { extractor.uploadDate?.offsetDateTime()?.year }.getOrNull()
        return JSONObject()
            .put("id", extractor.id)
            .put("title", extractor.name)
            .put("url", extractor.url)
            .put("artist", cleanArtist(extractor.uploaderName))
            .put("thumbnailUrl", pickBestThumbnail(extractor.thumbnails))
            .put("durationSeconds", extractor.length.coerceAtLeast(0))
            .put("viewCount", extractor.viewCount.takeIf { it >= 0 } ?: JSONObject.NULL)
            .put("uploadYear", year ?: JSONObject.NULL)
            .put("isPlaylist", false)
            .put("estimatedBestKbps", bestKbps)
            .toString()
    }

    private fun startDownloadTask(args: Map<*, *>, result: MethodChannel.Result) {
        val taskId = args["taskId"] as? String ?: ""
        val url = args["url"] as? String ?: ""
        val title = args["title"] as? String ?: "Audio track"
        val artist = args["artist"] as? String ?: "Unknown Artist"
        val album = args["album"] as? String ?: ""
        val format = (args["format"] as? String ?: "m4a").lowercase(Locale.US)
        val bitrateKbps = (args["bitrateKbps"] as? Number)?.toInt() ?: 256
        val embedThumbnail = args["embedThumbnail"] as? Boolean ?: true
        val outputDirPath = args["outputDir"] as? String ?: ""
        val artworkDirPath = args["artworkDir"] as? String ?: ""
        val retries = (args["retries"] as? Number)?.toInt()?.coerceIn(0, 6) ?: 3

        if (taskId.isBlank() || url.isBlank()) {
            result.error("INVALID_ARGS", "taskId and url are required", null)
            return
        }
        if (activeJobs.containsKey(taskId)) {
            result.success(true)
            return
        }

        canceledIds.remove(taskId)
        keepPartialIds.remove(taskId)
        acquireWakeLock()

        val job = scope.launch {
            val stagingDir = File(appContext.getExternalFilesDir(null) ?: appContext.filesDir, "cadence_staging")
            val finalDir = if (outputDirPath.isNotBlank()) File(outputDirPath) else File(appContext.getExternalFilesDir(null) ?: appContext.filesDir, "Music")
            val artworkDir = if (artworkDirPath.isNotBlank()) File(artworkDirPath) else File(appContext.filesDir, "artwork")
            val partFile = File(stagingDir, "$taskId.part")

            try {
                stagingDir.mkdirs()
                finalDir.mkdirs()
                artworkDir.mkdirs()

                emitEvent(taskId, "preparing", 0.0, -1, line = "Resolving audio stream...", force = true)
                updateNotification(title, "Preparing...", 0, force = true)

                ensureInitialized()
                if (!isActive || canceledIds.contains(taskId)) throw CancellationException()

                // Fetch fresh stream URLs right before downloading
                val extractor = ServiceList.YouTube.getStreamExtractor(url)
                extractor.fetchPage()
                val audioStream = pickAudioStream(extractor.audioStreams, format, bitrateKbps)
                    ?: throw IllegalStateException("No compatible audio stream found.")

                val streamUrl = audioStream.content
                val ext = when {
                    audioStream.format?.suffix?.equals("m4a", true) == true -> "m4a"
                    audioStream.format?.suffix?.equals("webm", true) == true -> "webm"
                    audioStream.format?.suffix?.equals("opus", true) == true -> "opus"
                    audioStream.format?.mimeType?.contains("mp4", true) == true -> "m4a"
                    else -> "webm"
                }
                val thumbUrl = pickBestThumbnail(extractor.thumbnails)

                // Probe exact Content-Length via lightweight HEAD/Range request
                var totalBytes = probeContentLength(streamUrl)

                // Chunked HTTP Range download with automatic resume & retry backoff
                var downloaded = if (partFile.exists()) partFile.length() else 0L
                RandomAccessFile(partFile, "rw").use { raf ->
                    if (downloaded > 0 && (totalBytes <= 0 || downloaded < totalBytes)) {
                        raf.seek(downloaded)
                    } else if (totalBytes > 0 && downloaded > totalBytes) {
                        raf.setLength(0L)
                        downloaded = 0L
                    }

                    var attempt = 0
                    val maxAttempts = (retries + 2).coerceIn(2, 8)
                    val buffer = ByteArray(32 * 1024)
                    var lastBytes = downloaded
                    var lastTickMs = System.currentTimeMillis()

                    while (totalBytes <= 0L || downloaded < totalBytes) {
                        if (!isActive || canceledIds.contains(taskId)) throw CancellationException()
                        val rangeEnd = if (totalBytes > 0L) {
                            minOf(downloaded + CHUNK_SIZE_BYTES - 1L, totalBytes - 1L)
                        } else {
                            downloaded + CHUNK_SIZE_BYTES - 1L
                        }

                        val req = Request.Builder()
                            .url(streamUrl)
                            .header("User-Agent", NewPipeDownloader.USER_AGENT)
                            .header("Range", "bytes=$downloaded-$rangeEnd")
                            .build()

                        try {
                            downloader.httpClient.newCall(req).execute().use { resp ->
                                if (resp.code == 416) {
                                    // Requested range not satisfiable -> file is already complete
                                    totalBytes = downloaded
                                    return@use
                                }
                                if (resp.code !in 200..299) {
                                    throw IllegalStateException("HTTP ${resp.code}")
                                }
                                if (totalBytes <= 0L) {
                                    resp.header("Content-Range")?.substringAfter('/')?.toLongOrNull()?.let {
                                        totalBytes = it
                                    } ?: resp.header("Content-Length")?.toLongOrNull()?.let { len ->
                                        if (resp.code == 200) totalBytes = len
                                    }
                                }

                                val bodyStream = resp.body?.byteStream()
                                    ?: throw IllegalStateException("Empty response body")

                                var chunkRead = 0L
                                while (true) {
                                    if (!isActive || canceledIds.contains(taskId)) throw CancellationException()
                                    val n = bodyStream.read(buffer)
                                    if (n == -1) break
                                    raf.write(buffer, 0, n)
                                    downloaded += n
                                    chunkRead += n

                                    val now = System.currentTimeMillis()
                                    val elapsed = now - lastTickMs
                                    if (elapsed >= 180L || (totalBytes > 0 && downloaded >= totalBytes)) {
                                        val delta = (downloaded - lastBytes).coerceAtLeast(0L)
                                        val bytesPerSec = if (elapsed > 0) delta * 1000.0 / elapsed else 0.0
                                        val pct = if (totalBytes > 0) (downloaded * 100.0 / totalBytes).coerceIn(0.0, 99.0) else 0.0
                                        val eta = if (bytesPerSec > 0 && totalBytes > downloaded) {
                                            ((totalBytes - downloaded) / bytesPerSec).toLong()
                                        } else {
                                            -1L
                                        }
                                        val speedStr = formatSpeed(bytesPerSec)
                                        lastBytes = downloaded
                                        lastTickMs = now

                                        emitEvent(
                                            taskId = taskId,
                                            phase = "downloading",
                                            progress = pct,
                                            etaSeconds = eta,
                                            speed = speedStr,
                                            line = "${pct.toInt()}% · $speedStr",
                                        )
                                        updateNotification(
                                            title,
                                            if (speedStr.isNotEmpty()) "${pct.toInt()}% • $speedStr" else "${pct.toInt()}%",
                                            pct.toInt(),
                                        )
                                    }
                                }
                                // If server ignored Range and returned 200 full body, we're done
                                if (resp.code == 200 && chunkRead > 0) {
                                    totalBytes = downloaded
                                }
                                if (chunkRead == 0L) {
                                    totalBytes = downloaded
                                }
                                attempt = 0
                            }
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            attempt++
                            if (attempt >= maxAttempts) throw e
                            emitEvent(
                                taskId,
                                "retrying",
                                if (totalBytes > 0) (downloaded * 100.0 / totalBytes).coerceIn(0.0, 99.0) else 0.0,
                                -1,
                                line = "Retrying ($attempt/${maxAttempts - 1})...",
                                force = true,
                            )
                            delay(minOf(10_000L, 1000L shl attempt))
                        }
                    }
                }

                if (!partFile.exists() || partFile.length() == 0L) {
                    throw IllegalStateException("Download produced an empty file.")
                }

                emitEvent(taskId, "finalizing", 99.0, 0, line = "Saving track...", force = true)

                val destFile = buildUniqueAudioFile(finalDir, artist, title, ext)
                moveFileSafely(partFile, destFile)

                // Download crisp high-res cover art offline
                var localArtPath: String? = null
                if (embedThumbnail && thumbUrl.isNotEmpty()) {
                    runCatching {
                        val artFile = File(artworkDir, "$taskId.jpg")
                        val artReq = Request.Builder()
                            .url(thumbUrl)
                            .header("User-Agent", NewPipeDownloader.USER_AGENT)
                            .build()
                        downloader.httpClient.newCall(artReq).execute().use { r ->
                            if (r.isSuccessful) {
                                r.body?.byteStream()?.use { input ->
                                    artFile.outputStream().use { out -> input.copyTo(out) }
                                }
                            }
                        }
                        if (artFile.exists() && artFile.length() > 0L) {
                            localArtPath = artFile.absolutePath
                        }
                    }
                }

                MediaScannerConnection.scanFile(appContext, arrayOf(destFile.absolutePath), null, null)

                emitEvent(
                    taskId = taskId,
                    phase = "completed",
                    progress = 100.0,
                    etaSeconds = 0,
                    filePath = destFile.absolutePath,
                    fileSize = destFile.length(),
                    codec = ext.uppercase(Locale.US),
                    artworkPath = localArtPath,
                    title = title,
                    artist = artist,
                    album = album,
                    line = "Saved ${destFile.name}",
                    force = true,
                )
            } catch (_: CancellationException) {
                val keep = keepPartialIds.contains(taskId)
                if (!keep && partFile.exists()) partFile.delete()
                emitEvent(
                    taskId,
                    if (keep) "paused" else "canceled",
                    0.0,
                    -1,
                    line = if (keep) "Paused" else "Canceled",
                    force = true,
                )
            } catch (e: Exception) {
                val (code, msg) = classifyError(e)
                emitEvent(
                    taskId = taskId,
                    phase = "failed",
                    progress = 0.0,
                    etaSeconds = -1,
                    errorCode = code,
                    errorMessage = msg,
                    line = msg,
                    force = true,
                )
            } finally {
                activeJobs.remove(taskId)
                canceledIds.remove(taskId)
                keepPartialIds.remove(taskId)
                lastEmitTime.remove(taskId)
                if (activeJobs.isEmpty()) {
                    releaseWakeLock()
                    DownloadForegroundService.stop(appContext)
                }
            }
        }

        activeJobs[taskId] = job
        result.success(true)
    }

    private fun cancelTask(taskId: String, keepPartial: Boolean) {
        if (taskId.isBlank()) return
        canceledIds.add(taskId)
        if (keepPartial) keepPartialIds.add(taskId) else keepPartialIds.remove(taskId)
        activeJobs[taskId]?.cancel()
        if (!keepPartial) {
            scope.launch {
                val part = File(File(appContext.getExternalFilesDir(null) ?: appContext.filesDir, "cadence_staging"), "$taskId.part")
                runCatching { part.delete() }
            }
        }
    }

    private fun pickAudioStream(
        streams: List<AudioStream>,
        preferredFormat: String,
        targetKbps: Int,
    ): AudioStream? {
        if (streams.isEmpty()) return null
        val wantM4a = preferredFormat == "m4a"
        val filtered = streams.filter { s ->
            val suf = s.format?.suffix?.lowercase(Locale.US) ?: ""
            val mime = s.format?.mimeType?.lowercase(Locale.US) ?: ""
            val isM4a = suf == "m4a" || mime.contains("mp4")
            if (wantM4a) isM4a else !isM4a
        }
        val pool = filtered.ifEmpty { streams }
        return if (targetKbps in 1..140) {
            pool.filter { it.averageBitrate >= 64 }.minByOrNull { it.averageBitrate }
                ?: pool.minByOrNull { it.averageBitrate }
        } else {
            pool.maxByOrNull { it.averageBitrate }
        }
    }

    private fun probeContentLength(url: String): Long {
        return runCatching {
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", NewPipeDownloader.USER_AGENT)
                .header("Range", "bytes=0-0")
                .build()
            downloader.httpClient.newCall(req).execute().use { resp ->
                resp.header("Content-Range")?.substringAfter('/')?.toLongOrNull()
                    ?: resp.header("Content-Length")?.toLongOrNull()
                    ?: -1L
            }
        }.getOrDefault(-1L)
    }

    private fun pickBestThumbnail(images: List<Image>): String {
        if (images.isEmpty()) return ""
        return images.maxByOrNull { it.width * it.height }?.url ?: images.last().url
    }

    private fun extractVideoId(url: String): String {
        val m = Regex("""(?:v=|youtu\.be/|shorts/)([A-Za-z0-9_-]{11})""").find(url)
        return m?.groupValues?.getOrNull(1) ?: url.hashCode().toString()
    }

    private fun cleanArtist(raw: String): String =
        raw.replace(Regex("""\s*-\s*Topic$"""), "").trim().ifEmpty { "Unknown Artist" }

    private fun buildUniqueAudioFile(dir: File, artist: String, title: String, ext: String): File {
        val base = if (artist.isNotBlank() && artist != "Unknown Artist") "$artist - $title" else title
        val clean = base
            .replace(Regex("""[\\/:*?"<>|]"""), "")
            .replace(Regex("""\s+"""), " ")
            .trim()
            .take(120)
            .ifEmpty { "cadence_track" }
        var candidate = File(dir, "$clean.$ext")
        var idx = 1
        while (candidate.exists()) {
            candidate = File(dir, "$clean ($idx).$ext")
            idx++
        }
        return candidate
    }

    private fun moveFileSafely(src: File, dst: File) {
        if (src.renameTo(dst)) return
        src.inputStream().use { input ->
            dst.outputStream().use { output -> input.copyTo(output, bufferSize = 64 * 1024) }
        }
        src.delete()
    }

    private fun formatSpeed(bytesPerSec: Double): String {
        if (bytesPerSec <= 0) return ""
        return when {
            bytesPerSec >= 1024 * 1024 -> String.format(Locale.US, "%.1f MB/s", bytesPerSec / (1024 * 1024))
            bytesPerSec >= 1024 -> String.format(Locale.US, "%.0f KB/s", bytesPerSec / 1024)
            else -> "${bytesPerSec.toInt()} B/s"
        }
    }

    private fun dirSizeBytes(dir: File): Long {
        if (!dir.exists()) return 0L
        var total = 0L
        dir.walkTopDown().forEach { if (it.isFile) total += it.length() }
        return total
    }

    private fun emitEvent(
        taskId: String,
        phase: String,
        progress: Double,
        etaSeconds: Long,
        speed: String = "",
        line: String = "",
        filePath: String? = null,
        fileSize: Long? = null,
        codec: String? = null,
        artworkPath: String? = null,
        title: String? = null,
        artist: String? = null,
        album: String? = null,
        errorCode: String? = null,
        errorMessage: String? = null,
        force: Boolean = false,
    ) {
        val now = System.currentTimeMillis()
        val last = lastEmitTime[taskId] ?: 0L
        if (!force && now - last < 160L) return
        lastEmitTime[taskId] = now

        val payload = HashMap<String, Any?>()
        payload["taskId"] = taskId
        payload["phase"] = phase
        payload["progress"] = progress
        payload["etaSeconds"] = etaSeconds
        payload["speed"] = speed
        payload["line"] = line
        if (filePath != null) payload["filePath"] = filePath
        if (fileSize != null) payload["fileSize"] = fileSize
        if (codec != null) payload["codec"] = codec
        if (artworkPath != null) payload["artworkPath"] = artworkPath
        if (title != null) payload["title"] = title
        if (artist != null) payload["artist"] = artist
        if (album != null) payload["album"] = album
        if (errorCode != null) payload["errorCode"] = errorCode
        if (errorMessage != null) payload["errorMessage"] = errorMessage

        mainHandler.post { eventSink?.success(payload) }
    }

    private fun updateNotification(title: String, subtitle: String, progress: Int, force: Boolean = false) {
        DownloadForegroundService.updateProgress(
            context = appContext,
            title = title,
            subtitle = subtitle,
            progressPercent = progress,
            activeCount = activeJobs.size.coerceAtLeast(1),
            force = force,
        )
    }

    private fun acquireWakeLock() {
        synchronized(wakeLockGuard) {
            if (wakeLock?.isHeld == true) return
            val pm = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Cadence:DownloadWakeLock").apply {
                setReferenceCounted(false)
                acquire(30 * 60 * 1000L)
            }
        }
    }

    private fun releaseWakeLock() {
        synchronized(wakeLockGuard) {
            runCatching { if (wakeLock?.isHeld == true) wakeLock?.release() }
            wakeLock = null
        }
    }

    private fun <T> runAsync(result: MethodChannel.Result, block: suspend () -> T) {
        scope.launch {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: CancellationException) {
                mainHandler.post { result.error("CANCELED", "Canceled", null) }
            } catch (e: Exception) {
                val (code, msg) = classifyError(e)
                mainHandler.post { result.error(code, msg, e.message) }
            }
        }
    }

    private fun classifyError(e: Throwable): Pair<String, String> = when (e) {
        is AgeRestrictedContentException -> "AUTH_REQUIRED" to "Age-restricted track."
        is PrivateContentException, is PaidContentException -> "PRIVATE_MEDIA" to "Private or members-only track."
        is ContentNotAvailableException -> "UNAVAILABLE" to "Track unavailable or removed."
        is ReCaptchaException -> "RATE_LIMITED" to "Rate-limited by YouTube. Retry shortly."
        else -> {
            val m = e.message?.lowercase(Locale.US) ?: ""
            when {
                m.contains("timeout") || m.contains("unable to resolve") || m.contains("network") ->
                    "NETWORK" to "Network error. Check connection and retry."
                m.contains("no space") -> "STORAGE_FULL" to "Not enough storage space."
                else -> "DOWNLOAD_FAILED" to (e.message?.take(180) ?: "Extraction failed.")
            }
        }
    }
}
