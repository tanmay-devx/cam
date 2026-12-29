package com.creatorcamera.creator_camera_app.camera

import android.annotation.SuppressLint
import android.content.ContentValues
import android.content.Context
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.MeteringRectangle
import android.media.ImageReader
import android.media.MediaRecorder
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.HandlerThread
import android.os.PowerManager
import android.os.SystemClock
import android.provider.MediaStore
import android.util.Log
import android.util.Range
import android.util.Size
import android.view.Surface
import android.view.TextureView
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Real Android Camera2 session controller supporting:
 * - Live preview into a [TextureView] SurfaceTexture
 * - Front/rear camera switching
 * - JPEG photo capture via [ImageReader]
 * - H.264/AAC MP4 video recording via [MediaRecorder]
 * - Torch/flash toggle
 * - Safe lifecycle cleanup with zero leaked handles
 */
class Camera2SessionController(private val context: Context) {

    private val cameraManager: CameraManager =
        context.applicationContext.getSystemService(Context.CAMERA_SERVICE) as CameraManager

    private var backgroundThread: HandlerThread? = null
    private var backgroundHandler: Handler? = null

    private var textureView: TextureView? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var previewRequestBuilder: CaptureRequest.Builder? = null
    private var imageReader: ImageReader? = null
    private var mediaRecorder: MediaRecorder? = null

    private var currentCameraId: String = "0"
    private var targetSize: Size = Size(1920, 1080)
    private var targetFps: Int = 30
    private var flashEnabled: Boolean = false
    private var sensorOrientation: Int = 90
    private var isFrontCamera: Boolean = false
    private var hasFlash: Boolean = false

    // Phase B1 pro control state & detected hardware limits.
    private var activeArraySize: Rect? = null
    private var usesZoomRatio: Boolean = false
    private var minZoom: Float = 1.0f
    private var maxZoom: Float = 1.0f
    private var currentZoom: Float = 1.0f

    private var minExposureIndex: Int = 0
    private var maxExposureIndex: Int = 0
    private var exposureStep: Float = 0.0f
    private var currentExposureIndex: Int = 0

    private var maxAfRegions: Int = 0
    private var maxAeRegions: Int = 0

    // Milestone E manual controls & lens capabilities.
    private var supportsManualFocus: Boolean = false
    private var minFocusDistance: Float = 0.0f
    private var manualFocusDiopters: Float? = null

    private var availableAwbModes: List<String> = listOf("auto")
    private var currentAwbMode: String = "auto"

    private var supportsManualSensor: Boolean = false
    private var minIso: Int = 100
    private var maxIso: Int = 1600
    private var minExposureTimeNs: Long = 100_000L
    private var maxExposureTimeNs: Long = 33_000_000L
    private var manualIso: Int? = null
    private var manualExposureTimeNs: Long? = null

    private var supportsVideoStabilization: Boolean = false
    private var videoStabilizationEnabled: Boolean = false

    private var isRecording: Boolean = false
    private var recordingStartRealtimeMs: Long = 0L
    private var currentRecordingPath: String? = null

    private var pendingStartCallback: ((Result<Unit>) -> Unit)? = null
    private var pendingPhotoCallback: ((Result<String>) -> Unit)? = null
    private var pendingPhotoFile: File? = null
    private val sessionGeneration = AtomicInteger(0)
    private val mediaPublishExecutor = Executors.newSingleThreadExecutor()

    private val mediaRootDir: File by lazy {
        val base = context.getExternalFilesDir(null) ?: context.filesDir
        File(base, "CreatorCamera").apply { mkdirs() }
    }

    private fun ensureBackgroundThread() {
        if (backgroundThread == null) {
            backgroundThread = HandlerThread("CameraBackground").also { it.start() }
            backgroundHandler = Handler(backgroundThread!!.looper)
        }
    }

    private fun stopBackgroundThread() {
        backgroundThread?.quitSafely()
        try {
            backgroundThread?.join(1500)
        } catch (_: InterruptedException) {
            // Ignored during teardown.
        } finally {
            backgroundThread = null
            backgroundHandler = null
        }
    }

    fun attachTextureView(view: TextureView) {
        textureView = view
        view.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(
                surface: SurfaceTexture,
                width: Int,
                height: Int,
            ) {
                configurePreviewTransform(width, height)
                val cb = pendingStartCallback
                if (cb != null) {
                    pendingStartCallback = null
                    openAndStartPreview(cb)
                }
            }

            override fun onSurfaceTextureSizeChanged(
                surface: SurfaceTexture,
                width: Int,
                height: Int,
            ) {
                configurePreviewTransform(width, height)
            }

            override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
                stopPreviewInternal()
                return true
            }

            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) = Unit
        }
    }

    fun detachTextureView(view: TextureView) {
        if (textureView === view) {
            stopPreviewInternal()
            textureView = null
        }
    }

    fun initialize(
        cameraId: String,
        width: Int,
        height: Int,
        fps: Int,
        callback: (Result<Unit>) -> Unit,
    ) {
        currentCameraId = cameraId
        targetFps = fps.coerceAtLeast(15)
        loadCameraMetadata(cameraId, width, height)
        ensureBackgroundThread()
        callback(Result.success(Unit))
    }

    fun startPreview(callback: (Result<Unit>) -> Unit) {
        ensureBackgroundThread()
        val view = textureView
        if (view == null || !view.isAvailable) {
            pendingStartCallback = callback
            return
        }
        openAndStartPreview(callback)
    }

    fun stopPreview() {
        pendingStartCallback = null
        stopPreviewInternal()
    }

    fun switchCamera(cameraId: String, callback: (Result<Unit>) -> Unit) {
        ensureBackgroundThread()
        sessionGeneration.incrementAndGet()
        if (isRecording) {
            stopRecordingInternal()
        }
        closeCameraObjects()
        currentCameraId = cameraId
        currentZoom = 1.0f
        currentExposureIndex = 0
        loadCameraMetadata(cameraId, targetSize.width, targetSize.height)
        startPreview(callback)
    }

    fun getControlCapabilities(): WireCameraControlCapabilities {
        return WireCameraControlCapabilities(
            minZoom = minZoom.toDouble(),
            maxZoom = maxZoom.toDouble(),
            usesZoomRatio = usesZoomRatio,
            minExposureIndex = minExposureIndex.toLong(),
            maxExposureIndex = maxExposureIndex.toLong(),
            exposureStep = exposureStep.toDouble(),
            supportsFocusMetering = maxAfRegions > 0,
            supportsExposureMetering = maxAeRegions > 0,
        )
    }

    fun setZoom(zoom: Double) {
        currentZoom = zoom.toFloat().coerceIn(minZoom, maxZoom)
        val builder = previewRequestBuilder ?: return
        val session = captureSession ?: return
        try {
            applyZoom(builder)
            session.setRepeatingRequest(builder.build(), null, backgroundHandler)
        } catch (_: Exception) {
            // Safe ignore if closing.
        }
    }

    fun setExposureCompensation(index: Int) {
        if (maxExposureIndex <= minExposureIndex) return
        currentExposureIndex = index.coerceIn(minExposureIndex, maxExposureIndex)
        val builder = previewRequestBuilder ?: return
        val session = captureSession ?: return
        try {
            applyExposure(builder)
            session.setRepeatingRequest(builder.build(), null, backgroundHandler)
        } catch (_: Exception) {
            // Safe ignore if closing.
        }
    }

    fun focusAndMeter(normalizedX: Double, normalizedY: Double) {
        val builder = previewRequestBuilder ?: return
        val session = captureSession ?: return
        val array = activeArraySize ?: return
        if (maxAfRegions <= 0 && maxAeRegions <= 0) return

        val rect = mapNormalizedPointToMeteringRect(
            nx = normalizedX.toFloat().coerceIn(0f, 1f),
            ny = normalizedY.toFloat().coerceIn(0f, 1f),
            array = array,
        )
        val meteringRect = MeteringRectangle(rect, MeteringRectangle.METERING_WEIGHT_MAX)

        try {
            if (maxAfRegions > 0) {
                builder.set(CaptureRequest.CONTROL_AF_REGIONS, arrayOf(meteringRect))
                builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_AUTO)
            }
            if (maxAeRegions > 0) {
                builder.set(CaptureRequest.CONTROL_AE_REGIONS, arrayOf(meteringRect))
            }

            // Trigger single AF scan, then return repeating request to continuous AF.
            builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_START)
            session.capture(builder.build(), null, backgroundHandler)
            builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_IDLE)
            session.setRepeatingRequest(builder.build(), null, backgroundHandler)

            backgroundHandler?.postDelayed({
                val activeBuilder = previewRequestBuilder ?: return@postDelayed
                val activeSession = captureSession ?: return@postDelayed
                try {
                    activeBuilder.set(
                        CaptureRequest.CONTROL_AF_MODE,
                        if (isRecording) CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO
                        else CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                    )
                    activeSession.setRepeatingRequest(
                        activeBuilder.build(),
                        null,
                        backgroundHandler,
                    )
                } catch (_: Exception) {
                    // Safe teardown ignore.
                }
            }, 2500L)
        } catch (_: Exception) {
            // Safe ignore if camera closed mid-focus.
        }
    }

    fun getRecordingAmplitude(): Int {
        if (!isRecording) return 0
        return try {
            mediaRecorder?.maxAmplitude ?: 0
        } catch (_: Exception) {
            0
        }
    }

    fun getAvailableLenses(): List<WireLensInfo> {
        val lenses = mutableListOf<WireLensInfo>()
        try {
            var backIndex = 0
            for (id in cameraManager.cameraIdList) {
                val chars = cameraManager.getCameraCharacteristics(id)
                val facingInt = chars.get(CameraCharacteristics.LENS_FACING)
                val facing = when (facingInt) {
                    CameraCharacteristics.LENS_FACING_FRONT -> WireCameraLensFacing.FRONT
                    CameraCharacteristics.LENS_FACING_BACK -> WireCameraLensFacing.BACK
                    CameraCharacteristics.LENS_FACING_EXTERNAL -> WireCameraLensFacing.EXTERNAL
                    else -> WireCameraLensFacing.UNKNOWN
                }
                val focalLengths = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                val focalMm = focalLengths?.firstOrNull()?.toDouble() ?: 0.0
                val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
                    ?: intArrayOf()
                val isPhysical = !caps.contains(
                    CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA,
                )
                val label = when (facing) {
                    WireCameraLensFacing.FRONT -> "Front"
                    WireCameraLensFacing.EXTERNAL -> "External"
                    WireCameraLensFacing.BACK -> {
                        val base = when {
                            focalMm in 0.1..2.4 -> "0.6x Wide"
                            focalMm >= 6.0 -> "2x Tele"
                            else -> "1x Main"
                        }
                        if (backIndex == 0) base else "$base ($id)"
                    }
                    else -> "Lens $id"
                }
                if (facing == WireCameraLensFacing.BACK) {
                    backIndex += 1
                }
                lenses.add(
                    WireLensInfo(
                        cameraId = id,
                        lensFacing = facing,
                        focalLengthMm = focalMm,
                        label = label,
                        isPhysical = isPhysical,
                    ),
                )
            }
        } catch (e: Exception) {
            Log.w("Camera2Session", "Failed to enumerate camera lenses", e)
        }
        return lenses
    }

    fun getManualControlCapabilities(): WireManualControlCapabilities {
        return WireManualControlCapabilities(
            supportsManualFocus = supportsManualFocus,
            minFocusDistance = minFocusDistance.toDouble(),
            availableWhiteBalanceModes = availableAwbModes,
            supportsManualSensor = supportsManualSensor,
            minIso = minIso.toLong(),
            maxIso = maxIso.toLong(),
            minExposureTimeNs = minExposureTimeNs,
            maxExposureTimeNs = maxExposureTimeNs,
            supportsVideoStabilization = supportsVideoStabilization,
        )
    }

    fun setFocusDistance(diopters: Double?) {
        manualFocusDiopters = if (diopters == null || !supportsManualFocus) {
            null
        } else {
            diopters.toFloat().coerceIn(0f, minFocusDistance)
        }
        reapplyRepeatingRequest()
    }

    fun setWhiteBalanceMode(mode: String) {
        currentAwbMode = if (mode in availableAwbModes) mode else "auto"
        reapplyRepeatingRequest()
    }

    fun setManualExposure(iso: Int?, exposureTimeNs: Long?) {
        if (!supportsManualSensor || (iso == null && exposureTimeNs == null)) {
            manualIso = null
            manualExposureTimeNs = null
        } else {
            manualIso = (iso ?: minIso.coerceAtLeast(100)).coerceIn(minIso, maxIso)
            manualExposureTimeNs = (exposureTimeNs ?: 16_666_667L)
                .coerceIn(minExposureTimeNs, maxExposureTimeNs)
        }
        reapplyRepeatingRequest()
    }

    fun setVideoStabilizationEnabled(enabled: Boolean) {
        videoStabilizationEnabled = enabled && supportsVideoStabilization
        reapplyRepeatingRequest()
    }

    fun getThermalStatus(): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0
        return try {
            val pm = context.applicationContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.currentThermalStatus ?: 0
        } catch (_: Exception) {
            0
        }
    }

    fun setFlashEnabled(enabled: Boolean) {
        flashEnabled = enabled && hasFlash
        val builder = previewRequestBuilder ?: return
        val session = captureSession ?: return
        try {
            applyFlashMode(builder)
            session.setRepeatingRequest(builder.build(), null, backgroundHandler)
        } catch (_: Exception) {
            // Device may reject repeating request if closing.
        }
    }

    fun capturePhoto(callback: (Result<String>) -> Unit) {
        val device = cameraDevice
        val session = captureSession
        val reader = imageReader
        if (device == null || session == null || reader == null) {
            callback(Result.failure(IllegalStateException("Camera preview is not active.")))
            return
        }
        if (pendingPhotoCallback != null) {
            callback(Result.failure(IllegalStateException("A photo capture is already in progress.")))
            return
        }

        val photoFile = createOutputFile(isVideo = false)
        pendingPhotoFile = photoFile
        pendingPhotoCallback = callback

        try {
            val captureBuilder =
                device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                    addTarget(reader.surface)
                    set(
                        CaptureRequest.CONTROL_AF_MODE,
                        CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                    )
                    set(CaptureRequest.JPEG_ORIENTATION, computeJpegOrientation())
                    if (hasFlash) {
                        set(
                            CaptureRequest.FLASH_MODE,
                            if (flashEnabled) CaptureRequest.FLASH_MODE_TORCH
                            else CaptureRequest.FLASH_MODE_OFF,
                        )
                    }
                }

            session.capture(
                captureBuilder.build(),
                object : CameraCaptureSession.CaptureCallback() {
                    override fun onCaptureCompleted(
                        session: CameraCaptureSession,
                        request: CaptureRequest,
                        result: TotalCaptureResult,
                    ) {
                        // ImageReader callback delivers the JPEG bytes and resolves pendingPhotoCallback.
                    }
                },
                backgroundHandler,
            )
        } catch (e: Exception) {
            pendingPhotoCallback = null
            pendingPhotoFile = null
            callback(Result.failure(e))
        }
    }

    fun startRecording(callback: (Result<String>) -> Unit) {
        if (isRecording) {
            callback(Result.failure(IllegalStateException("Recording is already active.")))
            return
        }
        val device = cameraDevice
        val view = textureView
        val surfaceTexture = view?.surfaceTexture
        if (device == null || view == null || surfaceTexture == null) {
            callback(Result.failure(IllegalStateException("Camera preview is not active.")))
            return
        }

        ensureBackgroundThread()
        val handler = backgroundHandler ?: run {
            callback(Result.failure(IllegalStateException("Camera background thread unavailable.")))
            return
        }

        // Run session teardown + MediaRecorder.prepare() off the UI thread
        // so starting video recording stays instant and never blocks Flutter.
        handler.post {
            closeCaptureSession()
            val outputFile = createOutputFile(isVideo = true)
            currentRecordingPath = outputFile.absolutePath

            try {
                val recorder = createMediaRecorder(outputFile)
                mediaRecorder = recorder

                surfaceTexture.setDefaultBufferSize(targetSize.width, targetSize.height)
                val previewSurface = Surface(surfaceTexture)
                val recorderSurface = recorder.surface

                val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                    addTarget(previewSurface)
                    addTarget(recorderSurface)
                    set(
                        CaptureRequest.CONTROL_AF_MODE,
                        CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO,
                    )
                    set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, selectFpsRange(targetFps))
                    applyFlashMode(this)
                    applyZoom(this)
                    applyExposure(this)
                }
                previewRequestBuilder = builder

                @Suppress("DEPRECATION")
                device.createCaptureSession(
                    listOf(previewSurface, recorderSurface),
                    object : CameraCaptureSession.StateCallback() {
                        override fun onConfigured(session: CameraCaptureSession) {
                            captureSession = session
                            try {
                                session.setRepeatingRequest(builder.build(), null, handler)
                                recorder.start()
                                isRecording = true
                                recordingStartRealtimeMs = SystemClock.elapsedRealtime()
                                callback(Result.success(outputFile.absolutePath))
                            } catch (e: Exception) {
                                releaseRecorder()
                                callback(Result.failure(e))
                            }
                        }

                        override fun onConfigureFailed(session: CameraCaptureSession) {
                            releaseRecorder()
                            callback(
                                Result.failure(
                                    IllegalStateException("Failed to configure video recording session."),
                                ),
                            )
                        }
                    },
                    handler,
                )
            } catch (e: Exception) {
                releaseRecorder()
                callback(Result.failure(e))
            }
        }
    }

    fun stopRecording(callback: (Result<String>) -> Unit) {
        if (!isRecording) {
            callback(Result.failure(IllegalStateException("No active recording.")))
            return
        }
        val path = stopRecordingInternal()
        if (cameraDevice != null && textureView?.isAvailable == true) {
            createPreviewSession(sessionGeneration.get()) { _ -> }
        }
        if (path != null) {
            callback(Result.success(path))
        } else {
            callback(Result.failure(IllegalStateException("Recording stopped without output file.")))
        }
    }

    fun getRecordingStatus(): Triple<Boolean, Long, String?> {
        val elapsed = if (isRecording) {
            (SystemClock.elapsedRealtime() - recordingStartRealtimeMs).coerceAtLeast(0L)
        } else {
            0L
        }
        return Triple(isRecording, elapsed, currentRecordingPath)
    }

    fun listCapturedMedia(): List<Triple<String, Boolean, Pair<Long, Long>>> {
        val files = mediaRootDir.listFiles().orEmpty()
            .filter { it.isFile && (it.extension.equals("jpg", true) || it.extension.equals("mp4", true)) }
            .sortedByDescending { it.lastModified() }

        return files.map { file ->
            val isVideo = file.extension.equals("mp4", true)
            Triple(file.absolutePath, isVideo, file.lastModified() to file.length())
        }
    }

    fun releaseAll() {
        stopPreviewInternal()
        stopBackgroundThread()
        mediaPublishExecutor.shutdown()
    }

    @SuppressLint("MissingPermission")
    private fun openAndStartPreview(callback: (Result<Unit>) -> Unit) {
        val gen = sessionGeneration.incrementAndGet()
        closeCameraObjects()
        ensureBackgroundThread()

        try {
            cameraManager.openCamera(
                currentCameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        if (gen != sessionGeneration.get()) {
                            camera.close()
                            return
                        }
                        cameraDevice = camera
                        createPreviewSession(gen, callback)
                    }

                    override fun onDisconnected(camera: CameraDevice) {
                        camera.close()
                        if (cameraDevice === camera) {
                            cameraDevice = null
                        }
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        camera.close()
                        if (cameraDevice === camera) {
                            cameraDevice = null
                        }
                        if (gen != sessionGeneration.get()) return
                        callback(
                            Result.failure(
                                IllegalStateException("CameraDevice error code: $error"),
                            ),
                        )
                    }
                },
                backgroundHandler,
            )
        } catch (e: Exception) {
            if (gen == sessionGeneration.get()) {
                callback(Result.failure(e))
            }
        }
    }

    private fun createPreviewSession(gen: Int, callback: (Result<Unit>) -> Unit) {
        if (gen != sessionGeneration.get()) return
        val device = cameraDevice ?: run {
            callback(Result.failure(IllegalStateException("CameraDevice is null.")))
            return
        }
        val view = textureView ?: run {
            callback(Result.failure(IllegalStateException("TextureView is not attached.")))
            return
        }
        val surfaceTexture = view.surfaceTexture ?: run {
            callback(Result.failure(IllegalStateException("SurfaceTexture is unavailable.")))
            return
        }

        surfaceTexture.setDefaultBufferSize(targetSize.width, targetSize.height)
        val previewSurface = Surface(surfaceTexture)

        val reader = ImageReader.newInstance(
            targetSize.width,
            targetSize.height,
            ImageFormat.JPEG,
            2,
        ).apply {
            setOnImageAvailableListener({ r ->
                val image = r.acquireLatestImage() ?: return@setOnImageAvailableListener
                val cb = pendingPhotoCallback
                val file = pendingPhotoFile
                pendingPhotoCallback = null
                pendingPhotoFile = null
                try {
                    val buffer = image.planes[0].buffer
                    val bytes = ByteArray(buffer.remaining())
                    buffer.get(bytes)
                    if (file != null) {
                        FileOutputStream(file).use { it.write(bytes) }
                        publishToGalleryAsync(file, isVideo = false)
                        cb?.invoke(Result.success(file.absolutePath))
                    } else {
                        cb?.invoke(Result.failure(IllegalStateException("Photo target file missing.")))
                    }
                } catch (e: Exception) {
                    cb?.invoke(Result.failure(e))
                } finally {
                    image.close()
                }
            }, backgroundHandler)
        }
        imageReader?.close()
        imageReader = reader

        val builder = try {
            device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(previewSurface)
                set(
                    CaptureRequest.CONTROL_AF_MODE,
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                )
                set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, selectFpsRange(targetFps))
                applyFlashMode(this)
                applyZoom(this)
                applyExposure(this)
            }
        } catch (e: Exception) {
            if (gen == sessionGeneration.get()) {
                callback(Result.failure(e))
            }
            return
        }
        previewRequestBuilder = builder

        try {
            @Suppress("DEPRECATION")
            device.createCaptureSession(
                listOf(previewSurface, reader.surface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        if (gen != sessionGeneration.get()) {
                            try {
                                session.close()
                            } catch (_: Exception) {
                                // Stale session teardown.
                            }
                            return
                        }
                        captureSession = session
                        try {
                            session.setRepeatingRequest(builder.build(), null, backgroundHandler)
                            view.post { configurePreviewTransform(view.width, view.height) }
                            callback(Result.success(Unit))
                        } catch (e: Exception) {
                            if (gen == sessionGeneration.get()) {
                                callback(Result.failure(e))
                            }
                        }
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {
                        if (gen != sessionGeneration.get()) return
                        callback(
                            Result.failure(
                                IllegalStateException("CameraCaptureSession configuration failed."),
                            ),
                        )
                    }
                },
                backgroundHandler,
            )
        } catch (e: Exception) {
            if (gen == sessionGeneration.get()) {
                callback(Result.failure(e))
            }
        }
    }

    private fun stopPreviewInternal() {
        sessionGeneration.incrementAndGet()
        if (isRecording) {
            stopRecordingInternal()
        }
        closeCameraObjects()
    }

    private fun stopRecordingInternal(): String? {
        val outputPath = currentRecordingPath
        isRecording = false
        try {
            captureSession?.stopRepeating()
        } catch (_: Exception) {
            // Safe teardown.
        }
        try {
            mediaRecorder?.stop()
        } catch (_: Exception) {
            // Ignore short/empty stop failures.
        } finally {
            releaseRecorder()
            closeCaptureSession()
        }
        if (outputPath != null) {
            publishToGalleryAsync(File(outputPath), isVideo = true)
        }
        return outputPath
    }

    private fun releaseRecorder() {
        try {
            mediaRecorder?.reset()
            mediaRecorder?.release()
        } catch (_: Exception) {
            // Safe teardown.
        } finally {
            mediaRecorder = null
        }
    }

    private fun closeCaptureSession() {
        try {
            captureSession?.close()
        } catch (_: Exception) {
            // Safe teardown.
        } finally {
            captureSession = null
        }
    }

    private fun closeCameraObjects() {
        closeCaptureSession()
        try {
            cameraDevice?.close()
        } catch (_: Exception) {
            // Safe teardown.
        } finally {
            cameraDevice = null
        }
        try {
            imageReader?.close()
        } catch (_: Exception) {
            // Safe teardown.
        } finally {
            imageReader = null
        }
        previewRequestBuilder = null
    }

    private fun createMediaRecorder(outputFile: File): MediaRecorder {
        val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(context)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }

        return recorder.apply {
            setAudioSource(MediaRecorder.AudioSource.MIC)
            setVideoSource(MediaRecorder.VideoSource.SURFACE)
            setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            setOutputFile(outputFile.absolutePath)
            setVideoEncodingBitRate(8_000_000)
            setVideoFrameRate(targetFps)
            setVideoSize(targetSize.width, targetSize.height)
            setVideoEncoder(MediaRecorder.VideoEncoder.H264)
            setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            setAudioEncodingBitRate(128_000)
            setAudioSamplingRate(44_100)
            setOrientationHint(computeJpegOrientation())
            prepare()
        }
    }

    private fun loadCameraMetadata(cameraId: String, requestedWidth: Int, requestedHeight: Int) {
        val chars = cameraManager.getCameraCharacteristics(cameraId)
        sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        isFrontCamera =
            chars.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_FRONT
        hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) ?: false

        val streamMap = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val supported = streamMap?.getOutputSizes(SurfaceTexture::class.java).orEmpty().toList()
            .filterNotNull()
        targetSize = pickBestSize(supported, requestedWidth, requestedHeight)

        // Load real zoom, exposure, and AF/AE metering capabilities.
        activeArraySize = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
        maxAfRegions = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
        maxAeRegions = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0

        val expRange = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE)
        val expStep = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)
        if (expRange != null && expStep != null) {
            minExposureIndex = expRange.lower
            maxExposureIndex = expRange.upper
            exposureStep = expStep.toFloat()
        } else {
            minExposureIndex = 0
            maxExposureIndex = 0
            exposureStep = 0f
        }
        currentExposureIndex = currentExposureIndex.coerceIn(minExposureIndex, maxExposureIndex)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val zoomRange = chars.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)
            if (zoomRange != null && zoomRange.upper > zoomRange.lower) {
                usesZoomRatio = true
                minZoom = zoomRange.lower
                maxZoom = zoomRange.upper
            } else {
                usesZoomRatio = false
                minZoom = 1.0f
                maxZoom = (chars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1.0f)
                    .coerceAtLeast(1.0f)
            }
        } else {
            usesZoomRatio = false
            minZoom = 1.0f
            maxZoom = (chars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1.0f)
                .coerceAtLeast(1.0f)
        }
        currentZoom = currentZoom.coerceIn(minZoom, maxZoom)

        // Milestone E manual AF, AWB, ISO/shutter, and video stabilization discovery.
        minFocusDistance = chars.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
        val afModes = chars.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: intArrayOf()
        supportsManualFocus =
            minFocusDistance > 0f && afModes.contains(CameraCharacteristics.CONTROL_AF_MODE_OFF)
        manualFocusDiopters = null

        val awbInts = chars.get(CameraCharacteristics.CONTROL_AWB_AVAILABLE_MODES) ?: intArrayOf()
        val mappedAwb = mutableListOf<String>()
        if (awbInts.contains(CameraCharacteristics.CONTROL_AWB_MODE_AUTO)) mappedAwb.add("auto")
        if (awbInts.contains(CameraCharacteristics.CONTROL_AWB_MODE_DAYLIGHT)) mappedAwb.add("daylight")
        if (awbInts.contains(CameraCharacteristics.CONTROL_AWB_MODE_CLOUDY_DAYLIGHT)) mappedAwb.add("cloudy")
        if (awbInts.contains(CameraCharacteristics.CONTROL_AWB_MODE_FLUORESCENT)) mappedAwb.add("fluorescent")
        if (awbInts.contains(CameraCharacteristics.CONTROL_AWB_MODE_INCANDESCENT)) mappedAwb.add("incandescent")
        availableAwbModes = if (mappedAwb.isEmpty()) listOf("auto") else mappedAwb
        if (currentAwbMode !in availableAwbModes) currentAwbMode = "auto"

        val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: intArrayOf()
        val hasManualSensor =
            caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR)
        val isoRange = chars.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)
        val expTimeRange = chars.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
        if (hasManualSensor && isoRange != null && expTimeRange != null) {
            supportsManualSensor = true
            minIso = isoRange.lower
            maxIso = isoRange.upper
            minExposureTimeNs = expTimeRange.lower
            maxExposureTimeNs = expTimeRange.upper
        } else {
            supportsManualSensor = false
            minIso = 100
            maxIso = 1600
            minExposureTimeNs = 100_000L
            maxExposureTimeNs = 33_000_000L
        }
        manualIso = null
        manualExposureTimeNs = null

        val stabModes = chars.get(CameraCharacteristics.CONTROL_AVAILABLE_VIDEO_STABILIZATION_MODES)
            ?: intArrayOf()
        supportsVideoStabilization =
            stabModes.contains(CameraCharacteristics.CONTROL_VIDEO_STABILIZATION_MODE_ON)
        if (!supportsVideoStabilization) {
            videoStabilizationEnabled = false
        }
    }

    private fun applyZoom(builder: CaptureRequest.Builder) {
        if (usesZoomRatio && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, currentZoom.coerceIn(minZoom, maxZoom))
            return
        }
        val array = activeArraySize ?: return
        val zoom = currentZoom.coerceIn(1.0f, maxZoom)
        val cropW = (array.width() / zoom).toInt().coerceAtLeast(1)
        val cropH = (array.height() / zoom).toInt().coerceAtLeast(1)
        val left = (array.width() - cropW) / 2
        val top = (array.height() - cropH) / 2
        builder.set(
            CaptureRequest.SCALER_CROP_REGION,
            Rect(left, top, left + cropW, top + cropH),
        )
    }

    private fun applyExposure(builder: CaptureRequest.Builder) {
        if (maxExposureIndex > minExposureIndex) {
            builder.set(
                CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION,
                currentExposureIndex.coerceIn(minExposureIndex, maxExposureIndex),
            )
        }
        applyManualControls(builder, isVideo = isRecording)
    }

    private fun applyManualControls(builder: CaptureRequest.Builder, isVideo: Boolean) {
        val focusDiopters = manualFocusDiopters
        if (supportsManualFocus && focusDiopters != null) {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_OFF)
            builder.set(
                CaptureRequest.LENS_FOCUS_DISTANCE,
                focusDiopters.coerceIn(0f, minFocusDistance),
            )
        } else {
            builder.set(
                CaptureRequest.CONTROL_AF_MODE,
                if (isVideo) {
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO
                } else {
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
                },
            )
        }

        if (supportsManualSensor && (manualIso != null || manualExposureTimeNs != null)) {
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_OFF)
            val iso = (manualIso ?: minIso.coerceAtLeast(100)).coerceIn(minIso, maxIso)
            val expNs = (manualExposureTimeNs ?: 16_666_667L)
                .coerceIn(minExposureTimeNs, maxExposureTimeNs)
            builder.set(CaptureRequest.SENSOR_SENSITIVITY, iso)
            builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, expNs)
        } else {
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
        }

        val awbInt = when (currentAwbMode) {
            "daylight" -> CameraMetadata.CONTROL_AWB_MODE_DAYLIGHT
            "cloudy" -> CameraMetadata.CONTROL_AWB_MODE_CLOUDY_DAYLIGHT
            "fluorescent" -> CameraMetadata.CONTROL_AWB_MODE_FLUORESCENT
            "incandescent" -> CameraMetadata.CONTROL_AWB_MODE_INCANDESCENT
            else -> CameraMetadata.CONTROL_AWB_MODE_AUTO
        }
        builder.set(CaptureRequest.CONTROL_AWB_MODE, awbInt)

        if (supportsVideoStabilization) {
            builder.set(
                CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE,
                if (videoStabilizationEnabled) {
                    CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_ON
                } else {
                    CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_OFF
                },
            )
        }
    }

    private fun reapplyRepeatingRequest() {
        val session = captureSession ?: return
        val builder = previewRequestBuilder ?: return
        val handler = backgroundHandler ?: return
        handler.post {
            try {
                applyExposure(builder)
                session.setRepeatingRequest(builder.build(), null, handler)
            } catch (e: Exception) {
                Log.w("Camera2Session", "Failed to reapply camera controls", e)
            }
        }
    }

    private fun mapNormalizedPointToMeteringRect(
        nx: Float,
        ny: Float,
        array: Rect,
    ): Rect {
        val sx: Float
        val sy: Float
        when (sensorOrientation) {
            90 -> {
                sx = ny
                sy = 1f - nx
            }
            270 -> {
                sx = 1f - ny
                sy = if (isFrontCamera) 1f - nx else nx
            }
            180 -> {
                sx = 1f - nx
                sy = 1f - ny
            }
            else -> {
                sx = if (isFrontCamera) 1f - nx else nx
                sy = ny
            }
        }
        val centerX = (sx.coerceIn(0f, 1f) * array.width()).toInt()
        val centerY = (sy.coerceIn(0f, 1f) * array.height()).toInt()
        val half = (minOf(array.width(), array.height()) * 0.08f).toInt().coerceAtLeast(32)
        val left = (centerX - half).coerceIn(0, array.width() - 1)
        val top = (centerY - half).coerceIn(0, array.height() - 1)
        val right = (centerX + half).coerceIn(left + 1, array.width())
        val bottom = (centerY + half).coerceIn(top + 1, array.height())
        return Rect(left, top, right, bottom)
    }

    private fun pickBestSize(supported: List<Size>, reqW: Int, reqH: Int): Size {
        if (supported.isEmpty()) return Size(1280, 720)
        val exact = supported.firstOrNull { it.width == reqW && it.height == reqH }
        if (exact != null) return exact
        return supported
            .filter { it.width <= 1920 && it.height <= 1080 }
            .maxByOrNull { it.width * it.height }
            ?: supported.minByOrNull { kotlin.math.abs(it.width * it.height - reqW * reqH) }
            ?: supported.first()
    }

    private fun selectFpsRange(desiredFps: Int): Range<Int> {
        return try {
            val chars = cameraManager.getCameraCharacteristics(currentCameraId)
            val ranges = chars.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
                ?: return Range(desiredFps, desiredFps)
            ranges.firstOrNull { it.lower == desiredFps && it.upper == desiredFps }
                ?: ranges.firstOrNull { it.upper == desiredFps }
                ?: ranges.maxByOrNull { it.upper }
                ?: Range(desiredFps, desiredFps)
        } catch (_: Exception) {
            Range(desiredFps, desiredFps)
        }
    }

    private fun applyFlashMode(builder: CaptureRequest.Builder) {
        if (!hasFlash) {
            builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
            return
        }
        builder.set(
            CaptureRequest.FLASH_MODE,
            if (flashEnabled) CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF,
        )
    }

    private fun computeJpegOrientation(): Int {
        return if (isFrontCamera) {
            (sensorOrientation + 0) % 360
        } else {
            (sensorOrientation + 0) % 360
        }
    }

    private fun configurePreviewTransform(viewWidth: Int, viewHeight: Int) {
        val view = textureView ?: return
        if (viewWidth == 0 || viewHeight == 0) return

        val matrix = Matrix()
        val viewRect = RectF(0f, 0f, viewWidth.toFloat(), viewHeight.toFloat())
        val bufferRect = RectF(0f, 0f, targetSize.height.toFloat(), targetSize.width.toFloat())
        val centerX = viewRect.centerX()
        val centerY = viewRect.centerY()

        bufferRect.offset(centerX - bufferRect.centerX(), centerY - bufferRect.centerY())
        matrix.setRectToRect(viewRect, bufferRect, Matrix.ScaleToFit.FILL)

        val scale = maxOf(
            viewHeight.toFloat() / targetSize.width.toFloat(),
            viewWidth.toFloat() / targetSize.height.toFloat(),
        )
        matrix.postScale(scale, scale, centerX, centerY)
        view.setTransform(matrix)
    }

    private fun createOutputFile(isVideo: Boolean): File {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val ext = if (isVideo) "mp4" else "jpg"
        val prefix = if (isVideo) "VID" else "IMG"
        return File(mediaRootDir, "${prefix}_$stamp.$ext")
    }

    /**
     * Publishes captured photos to Pictures/CreatorCamera and videos to Movies/CreatorCamera
     * asynchronously on [mediaPublishExecutor] so photo shutter and video stop never block the UI.
     */
    private fun publishToGalleryAsync(sourceFile: File, isVideo: Boolean) {
        mediaPublishExecutor.execute {
            publishToGallery(sourceFile, isVideo)
        }
    }

    private fun publishToGallery(sourceFile: File, isVideo: Boolean) {
        if (!sourceFile.exists()) return
        try {
            val resolver = context.contentResolver
            val collection = if (isVideo) {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, sourceFile.name)
                put(MediaStore.MediaColumns.MIME_TYPE, if (isVideo) "video/mp4" else "image/jpeg")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val dir = if (isVideo) {
                        "${Environment.DIRECTORY_MOVIES}/CreatorCamera"
                    } else {
                        "${Environment.DIRECTORY_PICTURES}/CreatorCamera"
                    }
                    put(MediaStore.MediaColumns.RELATIVE_PATH, dir)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
            }
            val uri = resolver.insert(collection, values) ?: return
            resolver.openOutputStream(uri)?.use { out ->
                sourceFile.inputStream().use { input -> input.copyTo(out) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            }
            Log.i("Camera2Session", "Published media to MediaStore: $uri (${sourceFile.name})")
        } catch (e: Exception) {
            Log.e("Camera2Session", "Failed to publish media to MediaStore", e)
        }
    }
}
