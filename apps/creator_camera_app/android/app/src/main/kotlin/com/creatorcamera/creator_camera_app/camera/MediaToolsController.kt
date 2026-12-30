package com.creatorcamera.creator_camera_app.camera

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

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

    private val backupsDir: File by lazy {
        File(mediaRootDir, "Backups").apply { mkdirs() }
    }

    private val prefs by lazy {
        context.applicationContext.getSharedPreferences(
            "creator_camera_app_prefs",
            Context.MODE_PRIVATE,
        )
    }

    fun saveAppPrefsJson(json: String) {
        prefs.edit().putString("app_prefs_json", json).apply()
    }

    fun loadAppPrefsJson(): String? {
        return prefs.getString("app_prefs_json", null)
    }

    fun shareTextFile(fileName: String, content: String) {
        val safeName = fileName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val file = File(backupsDir, safeName)
        file.writeText(content, Charsets.UTF_8)
        val uri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            file,
        )
        val mime = when {
            safeName.endsWith(".json", true) -> "application/json"
            safeName.endsWith(".srt", true) -> "application/x-subrip"
            else -> "text/plain"
        }
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val chooser = Intent.createChooser(intent, "Export $safeName").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(chooser)
    }

    fun getVideoMetadata(path: String): WireVideoMetadata {
        val isContentUri = path.startsWith("content://")
        val file = if (!isContentUri) File(path) else null
        if (file != null && !file.exists()) {
            throw IllegalArgumentException("Video file not found: $path")
        }

        val retriever = MediaMetadataRetriever()
        return try {
            if (isContentUri) {
                retriever.setDataSource(context, Uri.parse(path))
            } else {
                retriever.setDataSource(path)
            }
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

            val thumbKey = if (isContentUri) {
                "uri_${path.hashCode()}"
            } else {
                file?.nameWithoutExtension ?: "vid_${path.hashCode()}"
            }
            val thumbFile = File(thumbsDir, "$thumbKey.jpg")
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

    /**
     * Composes real rear + front JPEGs into a PiP (circle or rounded-rect) or
     * Split-Screen JPEG, preserving originals and publishing to Pictures/CreatorCamera/.
     */
    fun exportDualPhoto(request: WireDualPhotoExportRequest): String {
        val rearFile = File(request.rearPhotoPath)
        val frontFile = File(request.frontPhotoPath)
        if (!rearFile.exists() || !frontFile.exists()) {
            throw IllegalArgumentException("Rear or front photo file does not exist.")
        }

        val outW = request.outputWidth.toInt().coerceIn(720, 2160)
        val outH = request.outputHeight.toInt().coerceIn(960, 2880)

        val rearBitmap = decodeOrientedBitmap(rearFile, outW, outH)
        val frontBitmap = decodeOrientedBitmap(frontFile, outW, outH)
        val output = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        canvas.drawColor(Color.BLACK)

        try {
            if (request.isSplitScreen) {
                val halfH = outH / 2
                drawCenterCrop(canvas, rearBitmap, RectF(0f, 0f, outW.toFloat(), halfH.toFloat()))
                drawCenterCrop(
                    canvas,
                    frontBitmap,
                    RectF(0f, halfH.toFloat(), outW.toFloat(), outH.toFloat()),
                )
                val divider = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.WHITE
                    strokeWidth = 4f
                }
                canvas.drawLine(0f, halfH.toFloat(), outW.toFloat(), halfH.toFloat(), divider)
            } else {
                drawCenterCrop(canvas, rearBitmap, RectF(0f, 0f, outW.toFloat(), outH.toFloat()))

                val scale = request.scale.toFloat().coerceIn(0.18f, 0.55f)
                val pipW = outW * scale
                val pipH = if (request.isCircle) pipW else pipW * (4f / 3f)
                val left = (request.normalizedX.toFloat() * outW).coerceIn(0f, outW - pipW)
                val top = (request.normalizedY.toFloat() * outH).coerceIn(0f, outH - pipH)
                val destRect = RectF(left, top, left + pipW, top + pipH)

                val croppedOverlay = createCenterCropBitmap(
                    frontBitmap,
                    pipW.toInt().coerceAtLeast(1),
                    pipH.toInt().coerceAtLeast(1),
                )
                try {
                    val shaderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = BitmapShader(
                            croppedOverlay,
                            Shader.TileMode.CLAMP,
                            Shader.TileMode.CLAMP,
                        )
                    }
                    val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = Color.parseColor("#FFB300")
                        style = Paint.Style.STROKE
                        strokeWidth = (outW * 0.008f).coerceAtLeast(4f)
                    }

                    canvas.save()
                    canvas.translate(left, top)
                    val localRect = RectF(0f, 0f, pipW, pipH)
                    if (request.isCircle) {
                        val r = minOf(pipW, pipH) / 2f
                        canvas.drawCircle(r, r, r, shaderPaint)
                        canvas.drawCircle(r, r, r, borderPaint)
                    } else {
                        val corner = (pipW * 0.08f).coerceAtLeast(18f)
                        canvas.drawRoundRect(localRect, corner, corner, shaderPaint)
                        canvas.drawRoundRect(localRect, corner, corner, borderPaint)
                    }
                    canvas.restore()
                } finally {
                    croppedOverlay.recycle()
                }
            }

            val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
            val outFile = File(mediaRootDir, "DUAL_IMG_$stamp.jpg")
            FileOutputStream(outFile).use { stream ->
                output.compress(Bitmap.CompressFormat.JPEG, 92, stream)
            }
            publishImageToGallery(outFile)
            return outFile.absolutePath
        } finally {
            rearBitmap.recycle()
            frontBitmap.recycle()
            output.recycle()
        }
    }

    private fun decodeOrientedBitmap(file: File, targetW: Int, targetH: Int): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, bounds)
        var sampleSize = 1
        val maxTarget = maxOf(targetW, targetH)
        while ((bounds.outWidth / sampleSize) > maxTarget * 2 ||
            (bounds.outHeight / sampleSize) > maxTarget * 2
        ) {
            sampleSize *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val decoded = BitmapFactory.decodeFile(file.absolutePath, opts)
            ?: throw IllegalStateException("Failed to decode image: ${file.name}")

        val exif = ExifInterface(file.absolutePath)
        val orientation = exif.getAttributeInt(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_NORMAL,
        )
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            else -> return decoded
        }
        val rotated = Bitmap.createBitmap(
            decoded,
            0,
            0,
            decoded.width,
            decoded.height,
            matrix,
            true,
        )
        if (rotated !== decoded) decoded.recycle()
        return rotated
    }

    private fun drawCenterCrop(canvas: Canvas, bitmap: Bitmap, dest: RectF) {
        val srcAspect = bitmap.width.toFloat() / bitmap.height.toFloat()
        val dstAspect = dest.width() / dest.height()
        val srcRect = if (srcAspect > dstAspect) {
            val cropW = (bitmap.height * dstAspect).toInt()
            val x = (bitmap.width - cropW) / 2
            Rect(x, 0, x + cropW, bitmap.height)
        } else {
            val cropH = (bitmap.width / dstAspect).toInt()
            val y = (bitmap.height - cropH) / 2
            Rect(0, y, bitmap.width, y + cropH)
        }
        canvas.drawBitmap(bitmap, srcRect, dest, Paint(Paint.FILTER_BITMAP_FLAG))
    }

    private fun createCenterCropBitmap(bitmap: Bitmap, dstW: Int, dstH: Int): Bitmap {
        val out = Bitmap.createBitmap(dstW, dstH, Bitmap.Config.ARGB_8888)
        drawCenterCrop(Canvas(out), bitmap, RectF(0f, 0f, dstW.toFloat(), dstH.toFloat()))
        return out
    }

    private fun publishImageToGallery(sourceFile: File) {
        if (!sourceFile.exists()) return
        try {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, sourceFile.name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(
                        MediaStore.Images.Media.RELATIVE_PATH,
                        "${Environment.DIRECTORY_PICTURES}/CreatorCamera",
                    )
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
            }
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: return
            resolver.openOutputStream(uri)?.use { out ->
                sourceFile.inputStream().use { input -> input.copyTo(out) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            }
            Log.i("MediaTools", "Published dual photo to MediaStore: $uri (${sourceFile.name})")
        } catch (e: Exception) {
            Log.e("MediaTools", "Failed to publish dual photo to MediaStore", e)
        }
    }
}
