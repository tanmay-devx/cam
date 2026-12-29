package com.creatorcamera.creator_camera_app.camera

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoCompositorSettings
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Real offline PiP video compositor & MP4 exporter backed by Jetpack Media3 Transformer.
 */
@OptIn(UnstableApi::class)
class MediaCompositor(private val context: Context) {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var activeTransformer: Transformer? = null
    private var progressRunnable: Runnable? = null

    @Volatile
    private var isExporting: Boolean = false

    @Volatile
    private var progress: Double = 0.0

    @Volatile
    private var outputPath: String? = null

    @Volatile
    private var lastError: String? = null

    private val mediaRootDir: File by lazy {
        val base = context.getExternalFilesDir(null) ?: context.filesDir
        File(base, "CreatorCamera").apply { mkdirs() }
    }

    fun exportPipVideo(
        request: WirePipExportRequest,
        callback: (Result<String>) -> Unit,
    ) {
        if (isExporting) {
            callback(Result.failure(IllegalStateException("An export is already in progress.")))
            return
        }

        val primaryFile = File(request.primaryPath)
        val secondaryFile = File(request.secondaryPath)
        if (!primaryFile.exists() || !secondaryFile.exists()) {
            callback(
                Result.failure(
                    IllegalArgumentException("Primary or secondary video file does not exist."),
                ),
            )
            return
        }

        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val outFile = File(mediaRootDir, "EXPORT_PIP_$stamp.mp4")

        val outW = request.outputWidth.toInt().coerceAtLeast(360)
        val outH = request.outputHeight.toInt().coerceAtLeast(640)

        val removePrimaryAudio = request.audioMix == WireAudioMixMode.SECONDARY_ONLY
        val removeSecondaryAudio = request.audioMix == WireAudioMixMode.PRIMARY_ONLY

        val primaryItem = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(primaryFile)))
            .setRemoveAudio(removePrimaryAudio)
            .setEffects(
                Effects(
                    emptyList(),
                    listOf(
                        Presentation.createForWidthAndHeight(
                            outW,
                            outH,
                            Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                        ),
                    ),
                ),
            )
            .build()

        val secondaryItem = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(secondaryFile)))
            .setRemoveAudio(removeSecondaryAudio)
            .build()

        // In Media3 Composition, index 0 is composited ON TOP of index 1.
        // Put the front PiP overlay at index 0 and the full-screen rear video at index 1.
        val overlaySequence = EditedMediaItemSequence.Builder(secondaryItem).build()
        val backgroundSequence = EditedMediaItemSequence.Builder(primaryItem).build()

        // Convert normalized top-left (0..1) into Media3 NDC (-1..1).
        val overlayScale = request.scale.toFloat().coerceIn(0.15f, 0.65f)
        val centerNormX = request.normalizedX.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
        val centerNormY = request.normalizedY.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
        val ndcX = (centerNormX * 2f - 1f).coerceIn(-0.9f, 0.9f)
        val ndcY = (1f - centerNormY * 2f).coerceIn(-0.9f, 0.9f)

        val compositorSettings = object : VideoCompositorSettings {
            override fun getOutputSize(inputSizes: List<Size>): Size = Size(outW, outH)

            override fun getOverlaySettings(
                inputId: Int,
                presentationTimeUs: Long,
            ): OverlaySettings {
                return if (inputId == 0) {
                    // Front PiP overlay (top layer)
                    object : OverlaySettings {
                        override fun getScale() = android.util.Pair(overlayScale, overlayScale)
                        override fun getBackgroundFrameAnchor() = android.util.Pair(ndcX, ndcY)
                        override fun getOverlayFrameAnchor() = android.util.Pair(0f, 0f)
                    }
                } else {
                    // Rear background video (bottom layer, full frame)
                    object : OverlaySettings {
                        override fun getScale() = android.util.Pair(1f, 1f)
                        override fun getBackgroundFrameAnchor() = android.util.Pair(0f, 0f)
                        override fun getOverlayFrameAnchor() = android.util.Pair(0f, 0f)
                    }
                }
            }
        }

        val composition = Composition.Builder(overlaySequence, backgroundSequence)
            .setVideoCompositorSettings(compositorSettings)
            .build()

        mainHandler.post {
            isExporting = true
            progress = 0.0
            outputPath = outFile.absolutePath
            lastError = null

            var resolved = false
            val transformer = Transformer.Builder(context)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .addListener(
                    object : Transformer.Listener {
                        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                            stopProgressPolling()
                            isExporting = false
                            progress = 1.0
                            activeTransformer = null
                            publishVideoToGallery(outFile)
                            if (!resolved) {
                                resolved = true
                                callback(Result.success(outFile.absolutePath))
                            }
                        }

                        override fun onError(
                            composition: Composition,
                            exportResult: ExportResult,
                            exportException: ExportException,
                        ) {
                            stopProgressPolling()
                            isExporting = false
                            lastError = exportException.message ?: "Export failed"
                            activeTransformer = null
                            if (!resolved) {
                                resolved = true
                                callback(Result.failure(exportException))
                            }
                        }
                    },
                )
                .build()

            activeTransformer = transformer
            transformer.start(composition, outFile.absolutePath)
            startProgressPolling(transformer)
        }
    }

    fun getExportStatus(): WireExportStatus {
        return WireExportStatus(
            isExporting = isExporting,
            progress = progress,
            outputPath = outputPath,
            error = lastError,
        )
    }

    fun cancelExport() {
        mainHandler.post {
            stopProgressPolling()
            try {
                activeTransformer?.cancel()
            } catch (_: Exception) {
                // Safe teardown.
            } finally {
                activeTransformer = null
                isExporting = false
                lastError = "Export cancelled"
            }
        }
    }

    private fun startProgressPolling(transformer: Transformer) {
        stopProgressPolling()
        val holder = ProgressHolder()
        val runnable = object : Runnable {
            override fun run() {
                if (!isExporting) return
                val state = transformer.getProgress(holder)
                if (state == Transformer.PROGRESS_STATE_AVAILABLE) {
                    progress = (holder.progress / 100.0).coerceIn(0.0, 1.0)
                }
                mainHandler.postDelayed(this, 250L)
            }
        }
        progressRunnable = runnable
        mainHandler.post(runnable)
    }

    private fun stopProgressPolling() {
        progressRunnable?.let { mainHandler.removeCallbacks(it) }
        progressRunnable = null
    }

    /**
     * Copies the exported MP4 into Android's public Movies/CreatorCamera gallery
     * folder via MediaStore so it appears immediately in Photos / Gallery apps.
     */
    private fun publishVideoToGallery(sourceFile: File) {
        if (!sourceFile.exists()) return
        try {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, sourceFile.name)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(
                        MediaStore.Video.Media.RELATIVE_PATH,
                        "${Environment.DIRECTORY_MOVIES}/CreatorCamera",
                    )
                    put(MediaStore.Video.Media.IS_PENDING, 1)
                }
            }
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: return
            resolver.openOutputStream(uri)?.use { out ->
                sourceFile.inputStream().use { input -> input.copyTo(out) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                values.clear()
                values.put(MediaStore.Video.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            }
        } catch (_: Exception) {
            // App-private copy remains available even if MediaStore publish fails.
        }
    }
}
