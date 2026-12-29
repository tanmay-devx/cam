package com.creatorcamera.creator_camera_app.camera

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.SessionConfiguration
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.util.Size
import android.view.Surface
import androidx.annotation.RequiresApi
import java.util.concurrent.Executor

/**
 * Capability-gated Android 11+ (API 30+) Concurrent Dual Camera controller.
 *
 * Uses [CameraManager.getConcurrentCameraIds] and
 * [CameraManager.isConcurrentSessionConfigurationSupported] so concurrent
 * front+back sessions are only opened when verified supported by device firmware.
 * On devices reporting an empty concurrent set (such as realme RMX3612), this
 * controller strictly refuses concurrent open so callers fall back to Sequential Studio.
 */
class Camera2ConcurrentController(private val context: Context) {

    data class ConcurrentPair(
        val backCameraId: String,
        val frontCameraId: String,
    )

    private val cameraManager: CameraManager =
        context.applicationContext.getSystemService(Context.CAMERA_SERVICE) as CameraManager

    private var thread: HandlerThread? = null
    private var handler: Handler? = null
    private var backDevice: CameraDevice? = null
    private var frontDevice: CameraDevice? = null
    private var backSession: CameraCaptureSession? = null
    private var frontSession: CameraCaptureSession? = null

    fun findFrontAndBackConcurrentPair(): ConcurrentPair? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        return try {
            for (group in cameraManager.concurrentCameraIds) {
                var backId: String? = null
                var frontId: String? = null
                for (id in group) {
                    val facing = cameraManager.getCameraCharacteristics(id)
                        .get(CameraCharacteristics.LENS_FACING)
                    when (facing) {
                        CameraCharacteristics.LENS_FACING_BACK -> if (backId == null) backId = id
                        CameraCharacteristics.LENS_FACING_FRONT -> if (frontId == null) frontId = id
                    }
                }
                if (backId != null && frontId != null) {
                    return ConcurrentPair(backCameraId = backId, frontCameraId = frontId)
                }
            }
            null
        } catch (e: Exception) {
            Log.w("ConcurrentCamera", "Failed querying concurrent camera IDs", e)
            null
        }
    }

    @RequiresApi(Build.VERSION_CODES.R)
    fun isConfigurationSupported(
        pair: ConcurrentPair,
        backSurface: Surface,
        frontSurface: Surface,
    ): Boolean {
        return try {
            val noopExecutor = Executor { runnable -> runnable.run() }
            val noopCallback = object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {}
                override fun onConfigureFailed(session: CameraCaptureSession) {}
            }
            val configs = mapOf(
                pair.backCameraId to SessionConfiguration(
                    SessionConfiguration.SESSION_REGULAR,
                    listOf(OutputConfiguration(backSurface)),
                    noopExecutor,
                    noopCallback,
                ),
                pair.frontCameraId to SessionConfiguration(
                    SessionConfiguration.SESSION_REGULAR,
                    listOf(OutputConfiguration(frontSurface)),
                    noopExecutor,
                    noopCallback,
                ),
            )
            cameraManager.isConcurrentSessionConfigurationSupported(configs)
        } catch (e: Exception) {
            Log.w("ConcurrentCamera", "isConcurrentSessionConfigurationSupported threw", e)
            false
        }
    }

    @SuppressLint("MissingPermission")
    fun startDualPreview(
        backTexture: SurfaceTexture,
        frontTexture: SurfaceTexture,
        streamSize: Size = Size(1280, 720),
        callback: (Result<ConcurrentPair>) -> Unit,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            callback(
                Result.failure(
                    UnsupportedOperationException("Concurrent dual camera requires Android 11+."),
                ),
            )
            return
        }
        val pair = findFrontAndBackConcurrentPair()
        if (pair == null) {
            callback(
                Result.failure(
                    UnsupportedOperationException(
                        "Device firmware does not report concurrent front+back cameras.",
                    ),
                ),
            )
            return
        }

        stopDualPreview()
        backTexture.setDefaultBufferSize(streamSize.width, streamSize.height)
        frontTexture.setDefaultBufferSize(streamSize.width, streamSize.height)
        val backSurface = Surface(backTexture)
        val frontSurface = Surface(frontTexture)

        if (!isConfigurationSupported(pair, backSurface, frontSurface)) {
            callback(
                Result.failure(
                    UnsupportedOperationException(
                        "Concurrent session configuration is unsupported at requested size.",
                    ),
                ),
            )
            return
        }

        val bgThread = HandlerThread("ConcurrentCameraBg").apply { start() }
        thread = bgThread
        val bgHandler = Handler(bgThread.looper)
        handler = bgHandler
        val executor = Executor { cmd -> bgHandler.post(cmd) }

        cameraManager.openCamera(
            pair.backCameraId,
            object : CameraDevice.StateCallback() {
                override fun onOpened(device: CameraDevice) {
                    backDevice = device
                    openSecondCamera(
                        pair = pair,
                        backDev = device,
                        backSurface = backSurface,
                        frontSurface = frontSurface,
                        executor = executor,
                        bgHandler = bgHandler,
                        callback = callback,
                    )
                }

                override fun onDisconnected(device: CameraDevice) {
                    device.close()
                    stopDualPreview()
                }

                override fun onError(device: CameraDevice, error: Int) {
                    device.close()
                    stopDualPreview()
                    callback(
                        Result.failure(
                            IllegalStateException("Back concurrent camera error: $error"),
                        ),
                    )
                }
            },
            bgHandler,
        )
    }

    @SuppressLint("MissingPermission")
    @RequiresApi(Build.VERSION_CODES.R)
    private fun openSecondCamera(
        pair: ConcurrentPair,
        backDev: CameraDevice,
        backSurface: Surface,
        frontSurface: Surface,
        executor: Executor,
        bgHandler: Handler,
        callback: (Result<ConcurrentPair>) -> Unit,
    ) {
        cameraManager.openCamera(
            pair.frontCameraId,
            object : CameraDevice.StateCallback() {
                override fun onOpened(frontDev: CameraDevice) {
                    frontDevice = frontDev
                    configureRepeating(backDev, backSurface, executor, bgHandler) { backSess ->
                        backSession = backSess
                        configureRepeating(frontDev, frontSurface, executor, bgHandler) { frontSess ->
                            frontSession = frontSess
                            callback(Result.success(pair))
                        }
                    }
                }

                override fun onDisconnected(device: CameraDevice) {
                    device.close()
                    stopDualPreview()
                }

                override fun onError(device: CameraDevice, error: Int) {
                    device.close()
                    stopDualPreview()
                    callback(
                        Result.failure(
                            IllegalStateException("Front concurrent camera error: $error"),
                        ),
                    )
                }
            },
            bgHandler,
        )
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun configureRepeating(
        device: CameraDevice,
        surface: Surface,
        executor: Executor,
        bgHandler: Handler,
        onReady: (CameraCaptureSession) -> Unit,
    ) {
        val request = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
            addTarget(surface)
        }.build()
        val sessionConfig = SessionConfiguration(
            SessionConfiguration.SESSION_REGULAR,
            listOf(OutputConfiguration(surface)),
            executor,
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    try {
                        session.setRepeatingRequest(request, null, bgHandler)
                        onReady(session)
                    } catch (e: Exception) {
                        Log.e("ConcurrentCamera", "Failed starting repeating request", e)
                        stopDualPreview()
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    stopDualPreview()
                }
            },
        )
        device.createCaptureSession(sessionConfig)
    }

    fun stopDualPreview() {
        try {
            backSession?.close()
        } catch (_: Exception) {
        } finally {
            backSession = null
        }
        try {
            frontSession?.close()
        } catch (_: Exception) {
        } finally {
            frontSession = null
        }
        try {
            backDevice?.close()
        } catch (_: Exception) {
        } finally {
            backDevice = null
        }
        try {
            frontDevice?.close()
        } catch (_: Exception) {
        } finally {
            frontDevice = null
        }
        try {
            thread?.quitSafely()
        } catch (_: Exception) {
        } finally {
            thread = null
            handler = null
        }
    }
}
