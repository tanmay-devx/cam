package com.creatorcamera.creator_camera_app.camera

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileOutputStream

/**
 * Offline media utilities: video metadata extraction, JPEG thumbnail caching,
 * safe file deletion, native share sheet, and local JSON project persistence.
 */
class MediaToolsController(private val context: Context) {

    private val mediaRootDir: File by lazy {
        val base = context.getExternalFilesDir(null) ?: context.filesDir
        File(base, "CreatorCamera").apply { mkdirs() }
    }

    private val thumbsDir: File by lazy {
        File(mediaRootDir, ".thumbs").apply { mkdirs() }
    }

    private val projectsDir: File by lazy {
        File(mediaRootDir, "projects").apply { mkdirs() }
    }

    private val scriptsDir: File by lazy {
        File(mediaRootDir, "scripts").apply { mkdirs() }
    }

    fun getVideoMetadata(path: String): WireVideoMetadata {
        val file = File(path)
        if (!file.exists()) {
            throw IllegalArgumentException("Video file not found: $path")
        }

        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            val rawW = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toLongOrNull() ?: 0L
            val rawH = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toLongOrNull() ?: 0L
            val rotation = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
            val hasAudio = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"

            val (width, height) = if (rotation == 90 || rotation == 270) {
                rawH to rawW
            } else {
                rawW to rawH
            }

            val thumbFile = File(thumbsDir, "${file.nameWithoutExtension}.jpg")
            if (!thumbFile.exists()) {
                val frame = retriever.getFrameAtTime(
                    0L,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                )
                if (frame != null) {
                    val maxDim = 480f
                    val scale = minOf(1f, maxDim / maxOf(frame.width, frame.height).toFloat())
                    val scaled = if (scale < 1f) {
                        Bitmap.createScaledBitmap(
                            frame,
                            (frame.width * scale).toInt().coerceAtLeast(1),
                            (frame.height * scale).toInt().coerceAtLeast(1),
                            true,
                        )
                    } else {
                        frame
                    }
                    FileOutputStream(thumbFile).use { out ->
                        scaled.compress(Bitmap.CompressFormat.JPEG, 80, out)
                    }
                    if (scaled !== frame) scaled.recycle()
                    frame.recycle()
                }
            }

            WireVideoMetadata(
                width = width,
                height = height,
                durationMs = durationMs,
                hasAudio = hasAudio,
                thumbnailPath = if (thumbFile.exists()) thumbFile.absolutePath else null,
            )
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
                // Safe teardown.
            }
        }
    }

    fun deleteMedia(path: String): Boolean {
        val file = File(path)
        val deleted = if (file.exists()) file.delete() else false
        val thumb = File(thumbsDir, "${file.nameWithoutExtension}.jpg")
        if (thumb.exists()) {
            thumb.delete()
        }
        return deleted
    }

    fun shareMedia(path: String) {
        val file = File(path)
        if (!file.exists()) {
            throw IllegalArgumentException("File not found: $path")
        }
        val uri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            file,
        )
        val mime = if (file.extension.equals("mp4", true)) "video/mp4" else "image/jpeg"
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(intent, "Share media").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(chooser)
    }

    fun saveProjectJson(projectId: String, json: String) {
        val safeId = projectId.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        val file = File(projectsDir, "$safeId.json")
        file.writeText(json)
    }

    fun loadAllProjectsJson(): List<String> {
        return projectsDir.listFiles().orEmpty()
            .filter { it.isFile && it.extension.equals("json", true) }
            .sortedByDescending { it.lastModified() }
            .mapNotNull { file ->
                try {
                    file.readText()
                } catch (_: Exception) {
                    null
                }
            }
    }

    fun deleteProjectJson(projectId: String): Boolean {
        val safeId = projectId.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        val file = File(projectsDir, "$safeId.json")
        return if (file.exists()) file.delete() else false
    }

    fun saveScriptJson(scriptId: String, json: String) {
        val safeId = scriptId.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        val file = File(scriptsDir, "$safeId.json")
        file.writeText(json)
    }

    fun loadAllScriptsJson(): List<String> {
        return scriptsDir.listFiles().orEmpty()
            .filter { it.isFile && it.extension.equals("json", true) }
            .sortedByDescending { it.lastModified() }
            .mapNotNull { file ->
                try {
                    file.readText()
                } catch (_: Exception) {
                    null
                }
            }
    }

    fun deleteScriptJson(scriptId: String): Boolean {
        val safeId = scriptId.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        val file = File(scriptsDir, "$safeId.json")
        return if (file.exists()) file.delete() else false
    }
}
