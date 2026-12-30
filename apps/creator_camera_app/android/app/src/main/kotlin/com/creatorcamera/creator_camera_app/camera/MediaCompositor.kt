package com.creatorcamera.creator_camera_app.camera

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaCodecList
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.text.Spannable
import android.text.SpannableString
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoCompositorSettings
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Brightness
import androidx.media3.effect.Contrast
import androidx.media3.effect.HslAdjustment
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.effect.TextOverlay
import androidx.media3.effect.TextureOverlay
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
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

        if (!existsPath(request.primaryPath) || !existsPath(request.secondaryPath)) {
            callback(
                Result.failure(
                    IllegalArgumentException("Primary or secondary video file does not exist."),
                ),
            )
            return
        }

        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val prefix = if (request.isSplitScreen) "EXPORT_SPLIT" else "EXPORT_PIP"
        val outFile = File(mediaRootDir, "${prefix}_$stamp.mp4")

        val outW = (request.outputWidth.toInt().coerceAtLeast(360)) and 1.inv()
        val outH = (request.outputHeight.toInt().coerceAtLeast(640)) and 1.inv()

        val removePrimaryAudio = request.audioMix == WireAudioMixMode.SECONDARY_ONLY
        val removeSecondaryAudio = request.audioMix == WireAudioMixMode.PRIMARY_ONLY

        val composition = if (request.isSplitScreen) {
            val halfH = ((outH / 2).coerceAtLeast(240)) and 1.inv()
            val topItem = EditedMediaItem.Builder(MediaItem.fromUri(resolveUri(request.primaryPath)))
                .setRemoveAudio(removePrimaryAudio)
                .setEffects(
                    Effects(
                        emptyList(),
                        listOf(
                            Presentation.createForWidthAndHeight(
                                outW,
                                halfH,
                                Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                            ),
                        ),
                    ),
                )
                .build()
            val bottomItem = EditedMediaItem.Builder(MediaItem.fromUri(resolveUri(request.secondaryPath)))
                .setRemoveAudio(removeSecondaryAudio)
                .setEffects(
                    Effects(
                        emptyList(),
                        listOf(
                            Presentation.createForWidthAndHeight(
                                outW,
                                halfH,
                                Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                            ),
                        ),
                    ),
                )
                .build()
            val topSeq = EditedMediaItemSequence.Builder(topItem).build()
            val bottomSeq = EditedMediaItemSequence.Builder(bottomItem).build()
            val splitSettings = object : VideoCompositorSettings {
                override fun getOutputSize(inputSizes: List<Size>): Size = Size(outW, outH)
                override fun getOverlaySettings(
                    inputId: Int,
                    presentationTimeUs: Long,
                ): OverlaySettings {
                    val yAnchor = if (inputId == 0) 0.5f else -0.5f
                    return object : OverlaySettings {
                        override fun getScale() = android.util.Pair(1f, 1f)
                        override fun getBackgroundFrameAnchor() = android.util.Pair(0f, yAnchor)
                        override fun getOverlayFrameAnchor() = android.util.Pair(0f, 0f)
                    }
                }
            }
            Composition.Builder(topSeq, bottomSeq)
                .setVideoCompositorSettings(splitSettings)
                .build()
        } else {
            val primaryItem = EditedMediaItem.Builder(MediaItem.fromUri(resolveUri(request.primaryPath)))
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

            val secondaryItem = EditedMediaItem.Builder(MediaItem.fromUri(resolveUri(request.secondaryPath)))
                .setRemoveAudio(removeSecondaryAudio)
                .setEffects(Effects(emptyList(), overlayEffects))
                .build()

            // In Media3 Composition, index 0 is composited ON TOP of index 1.
            val overlaySequence = EditedMediaItemSequence.Builder(secondaryItem).build()
            val backgroundSequence = EditedMediaItemSequence.Builder(primaryItem).build()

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

            Composition.Builder(overlaySequence, backgroundSequence)
                .setVideoCompositorSettings(compositorSettings)
                .build()
        }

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
                            lastError = "${exportException.errorCodeName}: ${exportException.message ?: "Export failed"}"
                            Log.e("MediaCompositor", "Export failed: $lastError", exportException)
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

        val outW = (request.outputWidth.toInt().coerceAtLeast(360)) and 1.inv()
        val outH = (request.outputHeight.toInt().coerceAtLeast(640)) and 1.inv()

        val photoMediaItem = MediaItem.Builder()
            .setUri(Uri.fromFile(photoFile))
            .setImageDurationMs(durationMs)
            .build()

        val colorEffects = buildColorEffectsForPreset(request.filterPreset)
        val bgEffects = mutableListOf<Effect>(
            Presentation.createForWidthAndHeight(
                outW,
                outH,
                Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
            ),
        ).apply {
            addAll(colorEffects)
            buildTextOverlayEffect(request.textOverlays, yShiftHalf = 0)?.let { add(it) }
        }

        val backgroundItem = EditedMediaItem.Builder(photoMediaItem)
            .setFrameRate(30)
            .setEffects(Effects(emptyList(), bgEffects))
            .build()

        val overlayEffects = mutableListOf<Effect>().apply {
            if (request.isCircle) {
                val sq = minOf(outW, outH)
                add(
                    Presentation.createForWidthAndHeight(
                        sq,
                        sq,
                        Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                    ),
                )
                add(CircleMaskEffect())
            } else {
                add(
                    Presentation.createForWidthAndHeight(
                        outW,
                        outH,
                        Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                    ),
                )
            }
            addAll(colorEffects)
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

    /**
     * Concatenates multiple recorded camera-flip video segments sequentially into
     * one normalized H.264/AAC MP4 and publishes it to Movies/CreatorCamera/.
     */
    fun concatVideoSegments(
        segmentPaths: List<String>,
        callback: (Result<String>) -> Unit,
    ) {
        if (isExporting) {
            callback(Result.failure(IllegalStateException("An export is already in progress.")))
            return
        }
        val valid = segmentPaths.filter(::existsPath)
        if (valid.isEmpty()) {
            callback(Result.failure(IllegalArgumentException("No valid video segments to join.")))
            return
        }
        if (valid.size == 1) {
            callback(Result.success(valid.first()))
            return
        }

        val outW = 720
        val outH = 1280
        val items = valid.map { path ->
            EditedMediaItem.Builder(MediaItem.fromUri(resolveUri(path)))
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
        }

        val sequence = EditedMediaItemSequence.Builder(items).build()
        val composition = Composition.Builder(sequence).build()
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val outFile = File(mediaRootDir, "EXPORT_FLIP_$stamp.mp4")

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
                            lastError = exportException.message ?: "Concatenation failed"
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
     * Queries real MediaCodec encoders for HEVC, 4K, and 60fps hardware capability.
     */
    fun getExportCapabilities(): WireExportCapability {
        var supportsHevc = false
        var supports4k = false
        var supports60Fps = false

        try {
            for (info in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) {
                if (!info.isEncoder) continue
                val isHardware = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    info.isHardwareAccelerated
                } else {
                    !info.name.startsWith("OMX.google.", ignoreCase = true) &&
                        !info.name.startsWith("c2.android.", ignoreCase = true)
                }
                for (type in info.supportedTypes) {
                    if (type.equals(MimeTypes.VIDEO_H265, ignoreCase = true) && isHardware) {
                        supportsHevc = true
                    }
                    if (type.equals(MimeTypes.VIDEO_H264, ignoreCase = true) ||
                        type.equals(MimeTypes.VIDEO_H265, ignoreCase = true)
                    ) {
                        val videoCaps = try {
                            info.getCapabilitiesForType(type)?.videoCapabilities
                        } catch (_: Exception) {
                            null
                        }
                        if (videoCaps != null) {
                            if (videoCaps.isSizeSupported(3840, 2160) ||
                                videoCaps.isSizeSupported(2160, 3840)
                            ) {
                                supports4k = true
                            }
                            if (videoCaps.areSizeAndRateSupported(1920, 1080, 60.0) ||
                                videoCaps.areSizeAndRateSupported(1080, 1920, 60.0)
                            ) {
                                supports60Fps = true
                            }
                        }
                    }
                }
            }
        } catch (e: Exception) {
            Log.w("MediaCompositor", "Failed to query MediaCodec capabilities", e)
        }

        return WireExportCapability(
            supportsHevc = supportsHevc,
            supports4k = supports4k,
            supports60Fps = supports60Fps,
        )
    }

    /**
     * Pro Editor export supporting clip trimming, color adjustments & filters,
     * static text overlays, per-track audio gain + looping background music,
     * PiP/Split-Screen layout, target bitrate, and capability-gated H.264/HEVC.
     */
    fun exportProVideo(
        request: WireProVideoExportRequest,
        callback: (Result<String>) -> Unit,
    ) {
        if (isExporting) {
            callback(Result.failure(IllegalStateException("An export is already in progress.")))
            return
        }
        if (!existsPath(request.primaryPath) || !existsPath(request.secondaryPath)) {
            callback(Result.failure(IllegalArgumentException("Source clip not found.")))
            return
        }

        val caps = getExportCapabilities()
        var outW = (request.outputWidth.toInt().coerceIn(360, 3840)) and 1.inv()
        var outH = (request.outputHeight.toInt().coerceIn(640, 3840)) and 1.inv()
        if (!caps.supports4k && maxOf(outW, outH) > 1920) {
            val scaleDown = 1920f / maxOf(outW, outH).toFloat()
            outW = ((outW * scaleDown).toInt().coerceAtLeast(360)) and 1.inv()
            outH = ((outH * scaleDown).toInt().coerceAtLeast(640)) and 1.inv()
        }

        val colorEffects = buildColorEffects(request)
        val sequences = mutableListOf<EditedMediaItemSequence>()

        val singleVideoMode = !request.isSplitScreen &&
            request.scale <= 0.01 &&
            request.primaryPath == request.secondaryPath

        val compositorSettings = if (singleVideoMode) {
            val singleEffects = mutableListOf<Effect>(
                Presentation.createForWidthAndHeight(
                    outW,
                    outH,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
            ).apply {
                addAll(colorEffects)
                buildTextOverlayEffect(request.textOverlays, yShiftHalf = 0)?.let { add(it) }
            }
            val singleItem = buildClippedMediaItem(
                path = request.primaryPath,
                trimStartMs = request.primaryTrimStartMs,
                trimEndMs = request.primaryTrimEndMs,
                volume = request.primaryVolume,
                videoEffects = singleEffects,
            )
            sequences.add(EditedMediaItemSequence.Builder(singleItem).build())
            VideoCompositorSettings.DEFAULT
        } else if (request.isSplitScreen) {
            val halfH = ((outH / 2).coerceAtLeast(240)) and 1.inv()
            val topEffects = mutableListOf<Effect>(
                Presentation.createForWidthAndHeight(
                    outW,
                    halfH,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
            ).apply {
                addAll(colorEffects)
                buildTextOverlayEffect(request.textOverlays, yShiftHalf = 1)?.let { add(it) }
            }
            val bottomEffects = mutableListOf<Effect>(
                Presentation.createForWidthAndHeight(
                    outW,
                    halfH,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
            ).apply {
                addAll(colorEffects)
                buildTextOverlayEffect(request.textOverlays, yShiftHalf = 2)?.let { add(it) }
            }

            val topItem = buildClippedMediaItem(
                path = request.primaryPath,
                trimStartMs = request.primaryTrimStartMs,
                trimEndMs = request.primaryTrimEndMs,
                volume = request.primaryVolume,
                videoEffects = topEffects,
            )
            val bottomItem = buildClippedMediaItem(
                path = request.secondaryPath,
                trimStartMs = request.secondaryTrimStartMs,
                trimEndMs = request.secondaryTrimEndMs,
                volume = request.secondaryVolume,
                videoEffects = bottomEffects,
            )
            sequences.add(EditedMediaItemSequence.Builder(topItem).build())
            sequences.add(EditedMediaItemSequence.Builder(bottomItem).build())

            object : VideoCompositorSettings {
                override fun getOutputSize(inputSizes: List<Size>): Size = Size(outW, outH)
                override fun getOverlaySettings(
                    inputId: Int,
                    presentationTimeUs: Long,
                ): OverlaySettings {
                    val yAnchor = if (inputId == 0) 0.5f else -0.5f
                    return object : OverlaySettings {
                        override fun getScale() = android.util.Pair(1f, 1f)
                        override fun getBackgroundFrameAnchor() = android.util.Pair(0f, yAnchor)
                        override fun getOverlayFrameAnchor() = android.util.Pair(0f, 0f)
                    }
                }
            }
        } else {
            val primaryEffects = mutableListOf<Effect>(
                Presentation.createForWidthAndHeight(
                    outW,
                    outH,
                    Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                ),
            ).apply {
                addAll(colorEffects)
                buildTextOverlayEffect(request.textOverlays, yShiftHalf = 0)?.let { add(it) }
            }
            val primaryItem = buildClippedMediaItem(
                path = request.primaryPath,
                trimStartMs = request.primaryTrimStartMs,
                trimEndMs = request.primaryTrimEndMs,
                volume = request.primaryVolume,
                videoEffects = primaryEffects,
            )

            val overlayEffects = mutableListOf<Effect>().apply {
                if (request.isCircle) {
                    val sq = minOf(outW, outH)
                    add(
                        Presentation.createForWidthAndHeight(
                            sq,
                            sq,
                            Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                        ),
                    )
                    add(CircleMaskEffect())
                } else {
                    add(
                        Presentation.createForWidthAndHeight(
                            outW,
                            outH,
                            Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
                        ),
                    )
                }
                addAll(colorEffects)
            }
            val secondaryItem = buildClippedMediaItem(
                path = request.secondaryPath,
                trimStartMs = request.secondaryTrimStartMs,
                trimEndMs = request.secondaryTrimEndMs,
                volume = request.secondaryVolume,
                videoEffects = overlayEffects,
            )

            // Index 0 composites on top of index 1.
            sequences.add(EditedMediaItemSequence.Builder(secondaryItem).build())
            sequences.add(EditedMediaItemSequence.Builder(primaryItem).build())

            val overlayScale = request.scale.toFloat().coerceIn(0.15f, 0.65f)
            val centerNormX = request.normalizedX.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
            val centerNormY = request.normalizedY.toFloat().coerceIn(0f, 1f) + overlayScale / 2f
            val maxOffset = (1f - overlayScale).coerceAtLeast(0f)
            val ndcX = (centerNormX * 2f - 1f).coerceIn(-maxOffset, maxOffset)
            val ndcY = (1f - centerNormY * 2f).coerceIn(-maxOffset, maxOffset)

            object : VideoCompositorSettings {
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
        }

        val musicPath = request.musicPath
        if (musicPath != null && existsPath(musicPath) && request.musicVolume > 0.01 && hasAudioTrack(musicPath)) {
            val musicVol = request.musicVolume.toFloat().coerceIn(0f, 2f)
            val musicProcessors: List<AudioProcessor> =
                if (kotlin.math.abs(musicVol - 1f) > 0.02f) {
                    listOf(VolumeAudioProcessor(musicVol))
                } else {
                    emptyList()
                }
            val musicItem = EditedMediaItem.Builder(MediaItem.fromUri(resolveUri(musicPath)))
                .setRemoveVideo(true)
                .setEffects(Effects(musicProcessors, emptyList()))
                .build()
            sequences.add(
                EditedMediaItemSequence.Builder(musicItem)
                    .setIsLooping(true)
                    .build(),
            )
        }

        val composition = Composition.Builder(sequences)
            .setVideoCompositorSettings(compositorSettings)
            .build()

        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val prefix = if (request.isSplitScreen) "EXPORT_SPLIT" else "EXPORT_PRO"
        val outFile = File(mediaRootDir, "${prefix}_$stamp.mp4")

        val mimeType = if (request.useHevc && caps.supportsHevc) {
            MimeTypes.VIDEO_H265
        } else {
            MimeTypes.VIDEO_H264
        }
        val targetBitrate = request.videoBitrateBps.toInt().coerceIn(1_500_000, 50_000_000)
        val encoderFactory = DefaultEncoderFactory.Builder(context)
            .setRequestedVideoEncoderSettings(
                VideoEncoderSettings.Builder()
                    .setBitrate(targetBitrate)
                    .build(),
            )
            .build()

        mainHandler.post {
            isExporting = true
            progress = 0.0
            outputPath = outFile.absolutePath
            lastError = null

            var resolved = false
            val transformer = Transformer.Builder(context)
                .setEncoderFactory(encoderFactory)
                .setVideoMimeType(mimeType)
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
                            lastError = "${exportException.errorCodeName}: ${exportException.message ?: "Pro export failed"}"
                            Log.e("MediaCompositor", "Pro export failed: $lastError", exportException)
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

    private fun buildClippedMediaItem(
        path: String,
        trimStartMs: Long,
        trimEndMs: Long,
        volume: Double,
        videoEffects: List<Effect>,
    ): EditedMediaItem {
        val builder = MediaItem.Builder().setUri(resolveUri(path))
        val actualDurationMs = readUriDurationMs(path)
        val startMs = trimStartMs.coerceAtLeast(0L)
        val clampedEndMs = if (actualDurationMs > 0L) {
            trimEndMs.coerceIn(0L, actualDurationMs)
        } else {
            trimEndMs.coerceAtLeast(0L)
        }
        val needsTrim = startMs > 50L ||
            (clampedEndMs > startMs + 200L && actualDurationMs > 0L && clampedEndMs < actualDurationMs - 100L)
        if (needsTrim) {
            val clipBuilder = MediaItem.ClippingConfiguration.Builder()
            if (startMs > 50L) clipBuilder.setStartPositionMs(startMs)
            if (clampedEndMs > startMs + 200L) clipBuilder.setEndPositionMs(clampedEndMs)
            builder.setClippingConfiguration(clipBuilder.build())
        }
        val hasAudio = hasAudioTrack(path)
        val vol = volume.toFloat().coerceIn(0f, 2f)
        val removeAudio = !hasAudio || vol <= 0.01f
        val audioProcessors: List<AudioProcessor> =
            if (!removeAudio && kotlin.math.abs(vol - 1f) > 0.02f) {
                listOf(VolumeAudioProcessor(vol))
            } else {
                emptyList()
            }
        return EditedMediaItem.Builder(builder.build())
            .setRemoveAudio(removeAudio)
            .setEffects(Effects(audioProcessors, videoEffects))
            .build()
    }

    private fun readUriDurationMs(path: String): Long {
        val retriever = MediaMetadataRetriever()
        return try {
            if (path.startsWith("content://")) {
                retriever.setDataSource(context, Uri.parse(path))
            } else {
                retriever.setDataSource(path)
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
        } catch (_: Exception) {
            0L
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
                // Safe teardown.
            }
        }
    }

    private fun buildColorEffectsForPreset(preset: String): List<Effect> {
        return when (preset) {
            "mono" -> listOf(HslAdjustment.Builder().adjustSaturation(-100f).build())
            "warm" -> listOf(HslAdjustment.Builder().adjustHue(-10f).adjustSaturation(12f).build())
            "cool" -> listOf(HslAdjustment.Builder().adjustHue(12f).adjustSaturation(-5f).build())
            "vivid" -> listOf(
                Contrast(0.10f),
                HslAdjustment.Builder().adjustSaturation(28f).build(),
            )
            else -> emptyList()
        }
    }

    private fun buildColorEffects(request: WireProVideoExportRequest): List<Effect> {
        val effects = mutableListOf<Effect>()
        val brightness = request.brightness.toFloat().coerceIn(-0.8f, 0.8f)
        if (kotlin.math.abs(brightness) > 0.01f) {
            effects.add(Brightness(brightness))
        }
        val presetContrast = if (request.filterPreset == "vivid") 0.10f else 0f
        val contrast = (request.contrast.toFloat() + presetContrast).coerceIn(-0.8f, 0.8f)
        if (kotlin.math.abs(contrast) > 0.01f) {
            effects.add(Contrast(contrast))
        }
        val satDelta = (request.saturation.toFloat() - 1f) * 100f
        when (request.filterPreset) {
            "mono" -> effects.add(HslAdjustment.Builder().adjustSaturation(-100f).build())
            "warm" -> effects.add(
                HslAdjustment.Builder()
                    .adjustHue(-10f)
                    .adjustSaturation((satDelta + 12f).coerceIn(-100f, 100f))
                    .build(),
            )
            "cool" -> effects.add(
                HslAdjustment.Builder()
                    .adjustHue(12f)
                    .adjustSaturation((satDelta - 5f).coerceIn(-100f, 100f))
                    .build(),
            )
            "vivid" -> effects.add(
                HslAdjustment.Builder()
                    .adjustSaturation((satDelta + 28f).coerceIn(-100f, 100f))
                    .build(),
            )
            else -> {
                if (kotlin.math.abs(satDelta) > 1f) {
                    effects.add(
                        HslAdjustment.Builder()
                            .adjustSaturation(satDelta.coerceIn(-100f, 100f))
                            .build(),
                    )
                }
            }
        }
        return effects
    }

    private fun buildTextOverlayEffect(
        specs: List<WireTextOverlaySpec>,
        yShiftHalf: Int,
    ): OverlayEffect? {
        val overlays = mutableListOf<TextureOverlay>()
        for (spec in specs) {
            if (spec.text.isBlank()) continue
            val ny = spec.normalizedY.toFloat().coerceIn(0.05f, 0.95f)
            if (yShiftHalf == 1 && ny >= 0.5f) continue
            if (yShiftHalf == 2 && ny < 0.5f) continue

            val localNormY = when (yShiftHalf) {
                1 -> (ny * 2f).coerceIn(0.08f, 0.92f)
                2 -> ((ny - 0.5f) * 2f).coerceIn(0.08f, 0.92f)
                else -> ny
            }
            val localNormX = spec.normalizedX.toFloat().coerceIn(0.10f, 0.90f)
            val ndcX = localNormX * 2f - 1f
            val ndcY = 1f - localNormY * 2f

            val sizeRatio = ((spec.fontSize.toFloat() / 22f).coerceIn(0.6f, 2.8f)) *
                if (yShiftHalf > 0) 1.35f else 1f
            val wrappedText = spec.text.trim()
                .chunked(26)
                .joinToString("\n") { " ${it.trim()} " }
            val spannable = SpannableString(wrappedText).apply {
                setSpan(
                    RelativeSizeSpan(sizeRatio),
                    0,
                    length,
                    Spannable.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                setSpan(
                    ForegroundColorSpan(spec.colorValue.toInt()),
                    0,
                    length,
                    Spannable.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                val bgArgb = spec.backgroundColorValue.toInt()
                val bgAlpha = (bgArgb ushr 24) and 0xFF
                if (bgAlpha > 0) {
                    setSpan(
                        BackgroundColorSpan(bgArgb),
                        0,
                        length,
                        Spannable.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                }
            }
            val settings = StaticOverlaySettings.Builder()
                .setBackgroundFrameAnchor(ndcX, ndcY)
                .setOverlayFrameAnchor(0f, 0f)
                .build()
            if (spec.startMs > 0L || spec.endMs > 0L) {
                val startUs = spec.startMs.coerceAtLeast(0L) * 1000L
                val endUs = if (spec.endMs > spec.startMs) spec.endMs * 1000L else Long.MAX_VALUE
                overlays.add(
                    object : TextOverlay() {
                        override fun getText(presentationTimeUs: Long): SpannableString {
                            return if (presentationTimeUs in startUs..endUs) {
                                spannable
                            } else {
                                SpannableString("")
                            }
                        }

                        override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
                            return settings
                        }
                    },
                )
            } else {
                overlays.add(TextOverlay.createStaticTextOverlay(spannable, settings))
            }
        }
        return if (overlays.isEmpty()) null else OverlayEffect(overlays)
    }

    private fun hasAudioTrack(path: String): Boolean {
        val retriever = MediaMetadataRetriever()
        return try {
            if (path.startsWith("content://")) {
                retriever.setDataSource(context, Uri.parse(path))
            } else {
                retriever.setDataSource(path)
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"
        } catch (_: Exception) {
            false
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
                // Safe teardown.
            }
        }
    }

    private fun resolveUri(path: String): Uri =
        if (path.startsWith("content://")) Uri.parse(path) else Uri.fromFile(File(path))

    private fun existsPath(path: String): Boolean =
        path.startsWith("content://") || File(path).exists()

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
