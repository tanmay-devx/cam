package com.creatorcamera.creator_camera_app.camera

/**
 * Generated Pigeon [CameraEngineHostApi] implementation backed by:
 * - [CameraCapabilityDetector] (unchanged real Camera2 discovery)
 * - [Camera2SessionController] (real preview, photo capture, video recording)
 */
class CameraEngineHostApiImpl(
    private val detector: CameraCapabilityDetector,
    private val controller: Camera2SessionController,
    private val mediaTools: MediaToolsController,
    private val compositor: MediaCompositor,
    private val volumeShutterToggle: (Boolean) -> Unit,
    private val videoPicker: ((Result<String?>) -> Unit) -> Unit,
    private val audioPicker: ((Result<String?>) -> Unit) -> Unit,
    private val imagePicker: ((Result<String?>) -> Unit) -> Unit,
    private val textFilePicker: ((Result<String?>) -> Unit) -> Unit,
    private val speechDictator: (String, (Result<String>) -> Unit) -> Unit,
    private val permissionRequester: ((Result<WirePermissionStatus>) -> Unit) -> Unit,
) : CameraEngineHostApi {

    override fun getCameraCapabilities(): WireDeviceCameraCapabilities {
        return try {
            toWireDeviceCapabilities(detector.getCameraCapabilities(forceRefresh = false))
        } catch (e: Exception) {
            throw FlutterError(
                "CAMERA_CAPABILITY_ERROR",
                e.message ?: "Unexpected Camera2 error",
                null,
            )
        }
    }

    override fun getConcurrentCameraCapabilities(): WireConcurrentCameraCapabilities {
        return try {
            toWireConcurrentCapabilities(detector.getConcurrentCameraCapabilities())
        } catch (e: Exception) {
            throw FlutterError(
                "CAMERA_CAPABILITY_ERROR",
                e.message ?: "Unexpected Camera2 concurrent capability error",
                null,
            )
        }
    }

    override fun refreshCapabilities(): WireDeviceCameraCapabilities {
        return try {
            toWireDeviceCapabilities(detector.refreshCapabilities())
        } catch (e: Exception) {
            throw FlutterError(
                "CAMERA_CAPABILITY_ERROR",
                e.message ?: "Unexpected Camera2 refresh error",
                null,
            )
        }
    }

    override fun requestPermissions(callback: (Result<WirePermissionStatus>) -> Unit) {
        permissionRequester(callback)
    }

    override fun initializeCamera(
        config: WireCameraConfig,
        callback: (Result<Unit>) -> Unit,
    ) {
        controller.initialize(
            cameraId = config.cameraId,
            width = config.width.toInt(),
            height = config.height.toInt(),
            fps = config.fps.toInt(),
            callback = { result ->
                callback(result.mapError("CAMERA_INIT_ERROR"))
            },
        )
    }

    override fun startPreview(callback: (Result<Unit>) -> Unit) {
        controller.startPreview { result ->
            callback(result.mapError("CAMERA_PREVIEW_ERROR"))
        }
    }

    override fun stopPreview() {
        controller.stopPreview()
    }

    override fun switchCamera(cameraId: String, callback: (Result<Unit>) -> Unit) {
        controller.switchCamera(cameraId) { result ->
            callback(result.mapError("CAMERA_SWITCH_ERROR"))
        }
    }

    override fun capturePhoto(callback: (Result<String>) -> Unit) {
        controller.capturePhoto { result ->
            callback(result.mapError("PHOTO_CAPTURE_ERROR"))
        }
    }

    override fun startRecording(callback: (Result<String>) -> Unit) {
        controller.startRecording { result ->
            callback(result.mapError("VIDEO_RECORD_START_ERROR"))
        }
    }

    override fun stopRecording(callback: (Result<String>) -> Unit) {
        controller.stopRecording { result ->
            callback(result.mapError("VIDEO_RECORD_STOP_ERROR"))
        }
    }

    override fun setFlashEnabled(enabled: Boolean) {
        controller.setFlashEnabled(enabled)
    }

    override fun getRecordingStatus(): WireRecordingStatus {
        val (recording, elapsedMs, path) = controller.getRecordingStatus()
        return WireRecordingStatus(
            isRecording = recording,
            elapsedMs = elapsedMs,
            outputPath = path,
        )
    }

    override fun listCapturedMedia(): List<WireCapturedMediaItem> {
        return controller.listCapturedMedia().map { (path, isVideo, meta) ->
            WireCapturedMediaItem(
                path = path,
                type = if (isVideo) WireMediaType.VIDEO else WireMediaType.PHOTO,
                timestampMs = meta.first,
                sizeBytes = meta.second,
            )
        }
    }

    override fun getVideoMetadata(path: String, callback: (Result<WireVideoMetadata>) -> Unit) {
        Thread {
            try {
                callback(Result.success(mediaTools.getVideoMetadata(path)))
            } catch (e: Exception) {
                callback(Result.failure(FlutterError("VIDEO_META_ERROR", e.message, null)))
            }
        }.start()
    }

    override fun deleteMedia(path: String): Boolean {
        return mediaTools.deleteMedia(path)
    }

    override fun shareMedia(path: String) {
        try {
            mediaTools.shareMedia(path)
        } catch (e: Exception) {
            throw FlutterError("SHARE_MEDIA_ERROR", e.message ?: "Share failed", null)
        }
    }

    override fun exportPipVideo(
        request: WirePipExportRequest,
        callback: (Result<String>) -> Unit,
    ) {
        compositor.exportPipVideo(request) { result ->
            callback(result.mapError("EXPORT_ERROR"))
        }
    }

    override fun getExportStatus(): WireExportStatus {
        return compositor.getExportStatus()
    }

    override fun cancelExport() {
        compositor.cancelExport()
    }

    override fun saveProjectJson(projectId: String, json: String) {
        mediaTools.saveProjectJson(projectId, json)
    }

    override fun loadAllProjectsJson(): List<String> {
        return mediaTools.loadAllProjectsJson()
    }

    override fun deleteProjectJson(projectId: String): Boolean {
        return mediaTools.deleteProjectJson(projectId)
    }

    override fun exportFreezeFrameVideo(
        request: WireFreezeFrameExportRequest,
        callback: (Result<String>) -> Unit,
    ) {
        compositor.exportFreezeFrameVideo(request) { result ->
            callback(result.mapError("FREEZE_EXPORT_ERROR"))
        }
    }

    override fun saveScriptJson(scriptId: String, json: String) {
        mediaTools.saveScriptJson(scriptId, json)
    }

    override fun loadAllScriptsJson(): List<String> {
        return mediaTools.loadAllScriptsJson()
    }

    override fun deleteScriptJson(scriptId: String): Boolean {
        return mediaTools.deleteScriptJson(scriptId)
    }

    override fun getCameraControlCapabilities(): WireCameraControlCapabilities {
        return controller.getControlCapabilities()
    }

    override fun setZoom(zoom: Double) {
        controller.setZoom(zoom)
    }

    override fun setExposureCompensation(index: Long) {
        controller.setExposureCompensation(index.toInt())
    }

    override fun focusAndMeter(normalizedX: Double, normalizedY: Double) {
        controller.focusAndMeter(normalizedX, normalizedY)
    }

    override fun getRecordingAmplitude(): Long {
        return controller.getRecordingAmplitude().toLong()
    }

    override fun setVolumeShutterEnabled(enabled: Boolean) {
        volumeShutterToggle(enabled)
    }

    override fun exportDualPhoto(
        request: WireDualPhotoExportRequest,
        callback: (Result<String>) -> Unit,
    ) {
        Thread {
            try {
                callback(Result.success(mediaTools.exportDualPhoto(request)))
            } catch (e: Exception) {
                callback(Result.failure(FlutterError("DUAL_PHOTO_EXPORT_ERROR", e.message, null)))
            }
        }.start()
    }

    override fun pickVideoFile(callback: (Result<String?>) -> Unit) {
        videoPicker(callback)
    }

    override fun concatVideoSegments(
        segmentPaths: List<String>,
        callback: (Result<String>) -> Unit,
    ) {
        compositor.concatVideoSegments(segmentPaths) { result ->
            callback(result.mapError("CONCAT_ERROR"))
        }
    }

    override fun getExportCapabilities(): WireExportCapability {
        return compositor.getExportCapabilities()
    }

    override fun pickAudioFile(callback: (Result<String?>) -> Unit) {
        audioPicker(callback)
    }

    override fun exportProVideo(
        request: WireProVideoExportRequest,
        callback: (Result<String>) -> Unit,
    ) {
        compositor.exportProVideo(request) { result ->
            callback(result.mapError("PRO_EXPORT_ERROR"))
        }
    }

    override fun getAvailableLenses(): List<WireLensInfo> {
        return controller.getAvailableLenses()
    }

    override fun getManualControlCapabilities(): WireManualControlCapabilities {
        return controller.getManualControlCapabilities()
    }

    override fun setFocusDistance(diopters: Double?) {
        controller.setFocusDistance(diopters)
    }

    override fun setWhiteBalanceMode(mode: String) {
        controller.setWhiteBalanceMode(mode)
    }

    override fun setManualExposure(iso: Long?, exposureTimeNs: Long?) {
        controller.setManualExposure(iso?.toInt(), exposureTimeNs)
    }

    override fun setVideoStabilizationEnabled(enabled: Boolean) {
        controller.setVideoStabilizationEnabled(enabled)
    }

    override fun getThermalStatus(): Long {
        return controller.getThermalStatus().toLong()
    }

    override fun pickImageFile(callback: (Result<String?>) -> Unit) {
        imagePicker(callback)
    }

    override fun saveAppPrefsJson(json: String) {
        mediaTools.saveAppPrefsJson(json)
    }

    override fun loadAppPrefsJson(): String? {
        return mediaTools.loadAppPrefsJson()
    }

    override fun shareTextFile(fileName: String, content: String) {
        mediaTools.shareTextFile(fileName, content)
    }

    override fun pickTextFileContent(callback: (Result<String?>) -> Unit) {
        textFilePicker(callback)
    }

    override fun dictateSpeechOnce(localeTag: String, callback: (Result<String>) -> Unit) {
        speechDictator(localeTag, callback)
    }

    private fun <T> Result<T>.mapError(code: String): Result<T> {
        val error = exceptionOrNull() ?: return this
        return Result.failure(FlutterError(code, error.message ?: "Camera error", null))
    }

    @Suppress("UNCHECKED_CAST")
    private fun toWireDeviceCapabilities(map: Map<String, Any?>): WireDeviceCameraCapabilities {
        val rawCameras = (map["cameras"] as? List<Map<String, Any?>>).orEmpty()
        val rawConcurrent = map["concurrent"] as? Map<String, Any?>

        return WireDeviceCameraCapabilities(
            backend = mapBackend(map["backend"] as? String),
            hasFrontCamera = map["hasFrontCamera"] as? Boolean ?: false,
            hasBackCamera = map["hasBackCamera"] as? Boolean ?: false,
            hasExternalCamera = map["hasExternalCamera"] as? Boolean ?: false,
            cameras = rawCameras.map(::toWireCameraDevice),
            concurrent = if (rawConcurrent != null) {
                toWireConcurrentCapabilities(rawConcurrent)
            } else {
                WireConcurrentCameraCapabilities(
                    isSupported = false,
                    supportsTrueDualCamera = false,
                    concurrentGroups = emptyList(),
                    reason = "Concurrent camera information unavailable.",
                )
            },
            supportsLiveCameraFlip = map["supportsLiveCameraFlip"] as? Boolean ?: false,
            apiLevel = (map["apiLevel"] as? Number)?.toLong() ?: 0L,
            deviceModel = map["deviceModel"] as? String ?: "Unknown device",
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun toWireCameraDevice(map: Map<String, Any?>): WireCameraDeviceInfo {
        val rawSizes = (map["outputSizes"] as? List<Map<String, Any?>>).orEmpty()
        val rawFps = (map["fpsRanges"] as? List<Map<String, Any?>>).orEmpty()
        val rawCaps = (map["capabilities"] as? List<String>).orEmpty()

        return WireCameraDeviceInfo(
            cameraId = map["cameraId"] as? String ?: "unknown",
            lensFacing = mapLensFacing(map["lensFacing"] as? String),
            sensorOrientation = (map["sensorOrientation"] as? Number)?.toLong() ?: 0L,
            hardwareLevel = mapHardwareLevel(map["hardwareLevel"] as? String),
            hasFlash = map["hasFlash"] as? Boolean ?: false,
            outputSizes = rawSizes.map { size ->
                WireOutputSize(
                    width = (size["width"] as? Number)?.toLong() ?: 0L,
                    height = (size["height"] as? Number)?.toLong() ?: 0L,
                )
            },
            fpsRanges = rawFps.map { range ->
                WireFpsRange(
                    minFps = (range["minFps"] as? Number)?.toLong() ?: 0L,
                    maxFps = (range["maxFps"] as? Number)?.toLong() ?: 0L,
                )
            },
            capabilities = rawCaps,
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun toWireConcurrentCapabilities(
        map: Map<String, Any?>,
    ): WireConcurrentCameraCapabilities {
        val rawGroups = (map["concurrentGroups"] as? List<Map<String, Any?>>).orEmpty()
        return WireConcurrentCameraCapabilities(
            isSupported = map["isSupported"] as? Boolean ?: false,
            supportsTrueDualCamera = map["supportsTrueDualCamera"] as? Boolean ?: false,
            concurrentGroups = rawGroups.map { group ->
                WireConcurrentCameraGroup(
                    cameraIds = (group["cameraIds"] as? List<String>).orEmpty(),
                    includesFrontAndBack = group["includesFrontAndBack"] as? Boolean ?: false,
                )
            },
            reason = map["reason"] as? String,
        )
    }

    private fun mapBackend(value: String?): WireCameraBackend = when (value) {
        "camera2" -> WireCameraBackend.CAMERA2
        "cameraX" -> WireCameraBackend.CAMERA_X
        "avFoundation" -> WireCameraBackend.AV_FOUNDATION
        else -> WireCameraBackend.CAMERA2
    }

    private fun mapLensFacing(value: String?): WireCameraLensFacing = when (value) {
        "front" -> WireCameraLensFacing.FRONT
        "back" -> WireCameraLensFacing.BACK
        "external" -> WireCameraLensFacing.EXTERNAL
        else -> WireCameraLensFacing.UNKNOWN
    }

    private fun mapHardwareLevel(value: String?): WireHardwareLevel = when (value) {
        "legacy" -> WireHardwareLevel.LEGACY
        "limited" -> WireHardwareLevel.LIMITED
        "full" -> WireHardwareLevel.FULL
        "level3" -> WireHardwareLevel.LEVEL3
        "external" -> WireHardwareLevel.EXTERNAL
        else -> WireHardwareLevel.UNKNOWN
    }
}
