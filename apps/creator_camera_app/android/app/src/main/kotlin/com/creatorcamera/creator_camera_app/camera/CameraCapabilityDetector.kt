package com.creatorcamera.creator_camera_app.camera

import android.content.Context
import android.graphics.ImageFormat
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Build

/**
 * Real Android Camera2 capability detector.
 *
 * Queries [CameraManager] directly for physical cameras, characteristics,
 * stream output sizes, FPS ranges, and concurrent camera ID sets.
 * Never fakes hardware support.
 */
class CameraCapabilityDetector(context: Context) {

    private val cameraManager: CameraManager =
        context.applicationContext.getSystemService(Context.CAMERA_SERVICE) as CameraManager

    private var cachedCapabilities: Map<String, Any?>? = null

    fun getCameraCapabilities(forceRefresh: Boolean = false): Map<String, Any?> {
        if (!forceRefresh) {
            cachedCapabilities?.let { return it }
        }

        val cameraList = mutableListOf<Map<String, Any?>>()
        val facingById = mutableMapOf<String, String>()
        var hasFront = false
        var hasBack = false
        var hasExternal = false

        for (cameraId in cameraManager.cameraIdList) {
            val chars = cameraManager.getCameraCharacteristics(cameraId)
            val facing = mapLensFacing(chars.get(CameraCharacteristics.LENS_FACING))
            facingById[cameraId] = facing

            when (facing) {
                "front" -> hasFront = true
                "back" -> hasBack = true
                "external" -> hasExternal = true
            }

            val sensorOrientation =
                chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
            val hardwareLevel =
                mapHardwareLevel(chars.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL))
            val hasFlash =
                chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) ?: false

            val outputSizes = extractOutputSizes(chars)
            val fpsRanges = extractFpsRanges(chars)
            val capabilities = extractCapabilities(chars)

            cameraList.add(
                mapOf(
                    "cameraId" to cameraId,
                    "lensFacing" to facing,
                    "sensorOrientation" to sensorOrientation,
                    "hardwareLevel" to hardwareLevel,
                    "hasFlash" to hasFlash,
                    "outputSizes" to outputSizes,
                    "fpsRanges" to fpsRanges,
                    "capabilities" to capabilities,
                )
            )
        }

        val concurrent = detectConcurrentCameras(facingById)
        val supportsLiveFlip = hasFront && hasBack

        val result = mapOf(
            "backend" to "camera2",
            "hasFrontCamera" to hasFront,
            "hasBackCamera" to hasBack,
            "hasExternalCamera" to hasExternal,
            "cameras" to cameraList,
            "concurrent" to concurrent,
            "supportsLiveCameraFlip" to supportsLiveFlip,
            "apiLevel" to Build.VERSION.SDK_INT,
            "deviceModel" to "${Build.MANUFACTURER} ${Build.MODEL}",
        )

        cachedCapabilities = result
        return result
    }

    fun getConcurrentCameraCapabilities(): Map<String, Any?> {
        val full = getCameraCapabilities(forceRefresh = false)
        @Suppress("UNCHECKED_CAST")
        return (full["concurrent"] as? Map<String, Any?>)
            ?: mapOf(
                "isSupported" to false,
                "supportsTrueDualCamera" to false,
                "concurrentGroups" to emptyList<Map<String, Any?>>(),
                "reason" to "Concurrent camera information unavailable.",
            )
    }

    fun refreshCapabilities(): Map<String, Any?> {
        cachedCapabilities = null
        return getCameraCapabilities(forceRefresh = true)
    }

    private fun detectConcurrentCameras(facingById: Map<String, String>): Map<String, Any?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return mapOf(
                "isSupported" to false,
                "supportsTrueDualCamera" to false,
                "concurrentGroups" to emptyList<Map<String, Any?>>(),
                "reason" to "CameraManager.getConcurrentCameraIds() requires Android 11 (API 30)+.",
            )
        }

        val groups = mutableListOf<Map<String, Any?>>()
        var supportsFrontAndBack = false

        val concurrentSets = cameraManager.concurrentCameraIds
        for (idSet in concurrentSets) {
            val ids = idSet.toList().sorted()
            val hasFrontInGroup = ids.any { facingById[it] == "front" }
            val hasBackInGroup = ids.any { facingById[it] == "back" }
            val includesBoth = hasFrontInGroup && hasBackInGroup
            if (includesBoth) {
                supportsFrontAndBack = true
            }
            groups.add(
                mapOf(
                    "cameraIds" to ids,
                    "includesFrontAndBack" to includesBoth,
                )
            )
        }

        val reason = when {
            groups.isEmpty() ->
                "Device firmware reports no concurrent camera ID combinations."
            !supportsFrontAndBack ->
                "Device supports concurrent cameras, but not front+back simultaneously."
            else -> null
        }

        return mapOf(
            "isSupported" to groups.isNotEmpty(),
            "supportsTrueDualCamera" to supportsFrontAndBack,
            "concurrentGroups" to groups,
            "reason" to reason,
        )
    }

    private fun extractOutputSizes(chars: CameraCharacteristics): List<Map<String, Int>> {
        val streamMap = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            ?: return emptyList()

        val surfaceSizes = streamMap.getOutputSizes(SurfaceTexture::class.java).orEmpty().toList()
        val yuvSizes = streamMap.getOutputSizes(ImageFormat.YUV_420_888).orEmpty().toList()
        val combined = (surfaceSizes + yuvSizes)
            .filterNotNull()
            .distinctBy { "${it.width}x${it.height}" }
            .sortedByDescending { it.width * it.height }

        return combined.map { size ->
            mapOf("width" to size.width, "height" to size.height)
        }
    }

    private fun extractFpsRanges(chars: CameraCharacteristics): List<Map<String, Int>> {
        val ranges = chars.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?: return emptyList()

        return ranges
            .sortedWith(compareBy({ it.upper }, { it.lower }))
            .map { range ->
                mapOf("minFps" to range.lower, "maxFps" to range.upper)
            }
    }

    private fun extractCapabilities(chars: CameraCharacteristics): List<String> {
        val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
            ?: return emptyList()

        return caps.map { cap ->
            when (cap) {
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE ->
                    "BACKWARD_COMPATIBLE"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR ->
                    "MANUAL_SENSOR"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_POST_PROCESSING ->
                    "MANUAL_POST_PROCESSING"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_RAW ->
                    "RAW"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_PRIVATE_REPROCESSING ->
                    "PRIVATE_REPROCESSING"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_READ_SENSOR_SETTINGS ->
                    "READ_SENSOR_SETTINGS"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BURST_CAPTURE ->
                    "BURST_CAPTURE"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_YUV_REPROCESSING ->
                    "YUV_REPROCESSING"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_DEPTH_OUTPUT ->
                    "DEPTH_OUTPUT"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_CONSTRAINED_HIGH_SPEED_VIDEO ->
                    "CONSTRAINED_HIGH_SPEED_VIDEO"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA ->
                    "LOGICAL_MULTI_CAMERA"
                CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_ULTRA_HIGH_RESOLUTION_SENSOR ->
                    "ULTRA_HIGH_RESOLUTION_SENSOR"
                else -> "CAP_$cap"
            }
        }
    }

    private fun mapLensFacing(facing: Int?): String = when (facing) {
        CameraCharacteristics.LENS_FACING_FRONT -> "front"
        CameraCharacteristics.LENS_FACING_BACK -> "back"
        CameraCharacteristics.LENS_FACING_EXTERNAL -> "external"
        else -> "unknown"
    }

    private fun mapHardwareLevel(level: Int?): String = when (level) {
        CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY -> "legacy"
        CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "limited"
        CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "full"
        CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "level3"
        CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL -> "external"
        else -> "unknown"
    }
}
