package com.creatorcamera.creator_camera_app.camera

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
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

        val overlayEffects = if (request.isCircle) {
            val sq = minOf(outW, outH)
            listOf(
                Presentation.createForWidthAndHeight(
                    sq,
                    sq,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
                CircleMaskEffect(),
            )
        } else {
            listOf(
                Presentation.createForWidthAndHeight(
                    outW,
                    outH,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
            )
        }

        val secondaryItem = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(secondaryFile)))
            .setRemoveAudio(removeSecondaryAudio)
            .setEffects(Effects(emptyList(), overlayEffects))
            .build()

        // In Media3 Composition, index 0 is composited ON TOP of index 1.
        // Put the front PiP overlay at index 0 and the full-screen rear video at index 1.
        val overlaySequence = EditedMediaItemSequence.Builder(secondaryItem).build()
        val backgroundSequence = EditedMediaItemSequence.Builder(primaryItem).build()

        // Convert normalized top-left (0..1) into Media3 NDC (-1..1).
        val overlayScale = request.scale.toFloat().coerceIn(0.15f, 0.65f)
        val centerNormX = request.normalizedX.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
        val centerNormY = request.normalizedY.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
        val maxOffset = (1f - overlayScale).coerceAtLeast(0f)
        val ndcX = (centerNormX * 2f - 1f).coerceIn(-maxOffset, maxOffset)
        val ndcY = (1f - centerNormY * 2f).coerceIn(-maxOffset, maxOffset)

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
                            Thread { publishVideoToGallery(outFile) }.start()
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

    /**
     * Composes a frozen JPEG background image with a live reaction video overlay
     * using Media3 Transformer image duration matching the reaction video length.
     */
    fun exportFreezeFrameVideo(
        request: WireFreezeFrameExportRequest,
        callback: (Result<String>) -> Unit,
    ) {
        if (isExporting) {
            callback(Result.failure(IllegalStateException("An export is already in progress.")))
            return
        }

        val photoFile = File(request.backgroundPhotoPath)
        val reactionFile = File(request.reactionVideoPath)
        if (!photoFile.exists() || !reactionFile.exists()) {
            callback(
                Result.failure(
                    IllegalArgumentException("Background photo or reaction video does not exist."),
                ),
            )
            return
        }

        val durationMs = readDurationMs(reactionFile).coerceAtLeast(1000L)
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val outFile = File(mediaRootDir, "EXPORT_FREEZE_$stamp.mp4")

        val outW = request.outputWidth.toInt().coerceAtLeast(360)
        val outH = request.outputHeight.toInt().coerceAtLeast(640)

        val photoMediaItem = MediaItem.Builder()
            .setUri(Uri.fromFile(photoFile))
            .setImageDurationMs(durationMs)
            .build()

        val backgroundItem = EditedMediaItem.Builder(photoMediaItem)
            .setFrameRate(30)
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

        val overlayEffects = if (request.isCircle) {
            val sq = minOf(outW, outH)
            listOf(
                Presentation.createForWidthAndHeight(
                    sq,
                    sq,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
                CircleMaskEffect(),
            )
        } else {
            listOf(
                Presentation.createForWidthAndHeight(
                    outW,
                    outH,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
            )
        }

        val reactionItem = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(reactionFile)))
            .setRemoveAudio(request.muteReactionAudio)
            .setEffects(Effects(emptyList(), overlayEffects))
            .build()

        // Index 0 = live reaction overlay on top; index 1 = frozen background photo.
        val overlaySequence = EditedMediaItemSequence.Builder(reactionItem).build()
        val backgroundSequence = EditedMediaItemSequence.Builder(backgroundItem).build()

        val overlayScale = request.scale.toFloat().coerceIn(0.15f, 0.65f)
        val centerNormX = request.normalizedX.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
        val centerNormY = request.normalizedY.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
        val maxOffset = (1f - overlayScale).coerceAtLeast(0f)
        val ndcX = (centerNormX * 2f - 1f).coerceIn(-maxOffset, maxOffset)
        val ndcY = (1f - centerNormY * 2f).coerceIn(-maxOffset, maxOffset)

        val compositorSettings = object : VideoCompositorSettings {
            override fun getOutputSize(inputSizes: List<Size>): Size = Size(outW, outH)

            override fun getOverlaySettings(
                inputId: Int,
                presentationTimeUs: Long,
            ): OverlaySettings {
                return if (inputId == 0) {
                    object : OverlaySettings {
                        override fun getScale() = android.util.Pair(overlayScale, overlayScale)
                        override fun getBackgroundFrameAnchor() = android.util.Pair(ndcX, ndcY)
                        override fun getOverlayFrameAnchor() = android.util.Pair(0f, 0f)
                    }
                } else {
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
                            Thread { publishVideoToGallery(outFile) }.start()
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
                            lastError = exportException.message ?: "Freeze-frame export failed"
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

    private fun readDurationMs(videoFile: File): Long {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(videoFile.absolutePath)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 3000L
        } catch (_: Exception) {
            3000L
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
                // Safe teardown.
            }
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
            Log.i("MediaCompositor", "Published exported MP4 to MediaStore: $uri (${sourceFile.name})")
        } catch (e: Exception) {
            Log.e("MediaCompositor", "Failed to publish exported MP4 to MediaStore", e)
        }
    }
}
