package com.creatorcamera.creator_camera_app

import android.Manifest
import android.content.pm.PackageManager
import android.view.KeyEvent
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.creatorcamera.creator_camera_app.camera.Camera2SessionController
import com.creatorcamera.creator_camera_app.camera.CameraCapabilityDetector
import com.creatorcamera.creator_camera_app.camera.CameraEngineHostApi
import com.creatorcamera.creator_camera_app.camera.CameraEngineHostApiImpl
import com.creatorcamera.creator_camera_app.camera.CameraHardwareEventsApi
import com.creatorcamera.creator_camera_app.camera.CameraPreviewViewFactory
import com.creatorcamera.creator_camera_app.camera.MediaCompositor
import com.creatorcamera.creator_camera_app.camera.MediaToolsController
import com.creatorcamera.creator_camera_app.camera.VideoPlayerViewFactory
import com.creatorcamera.creator_camera_app.camera.WirePermissionStatus
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private val permissionRequestCode = 4001
    private var pendingPermissionCallback: ((Result<WirePermissionStatus>) -> Unit)? = null
    private var cameraController: Camera2SessionController? = null
    private var mediaCompositor: MediaCompositor? = null
    private var hardwareEventsApi: CameraHardwareEventsApi? = null

    @Volatile
    private var volumeShutterEnabled: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val detector = CameraCapabilityDetector(this)
        val controller = Camera2SessionController(this)
        val mediaTools = MediaToolsController(this)
        val compositor = MediaCompositor(this)
        cameraController = controller
        mediaCompositor = compositor
        hardwareEventsApi = CameraHardwareEventsApi(flutterEngine.dartExecutor.binaryMessenger)

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.creatorcamera/camera_preview",
            CameraPreviewViewFactory(controller),
        )
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.creatorcamera/video_player",
            VideoPlayerViewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )

        CameraEngineHostApi.setUp(
            flutterEngine.dartExecutor.binaryMessenger,
            CameraEngineHostApiImpl(
                detector = detector,
                controller = controller,
                mediaTools = mediaTools,
                compositor = compositor,
                volumeShutterToggle = { enabled -> volumeShutterEnabled = enabled },
                permissionRequester = ::requestCameraAndMicPermissions,
            ),
        )
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (volumeShutterEnabled && event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    hardwareEventsApi?.onVolumeShutterPressed("up") {}
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    hardwareEventsApi?.onVolumeShutterPressed("down") {}
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun requestCameraAndMicPermissions(callback: (Result<WirePermissionStatus>) -> Unit) {
        val camGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA,
        ) == PackageManager.PERMISSION_GRANTED
        val micGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED

        if (camGranted && micGranted) {
            callback(Result.success(WirePermissionStatus(cameraGranted = true, microphoneGranted = true)))
            return
        }

        val toRequest = buildList {
            if (!camGranted) add(Manifest.permission.CAMERA)
            if (!micGranted) add(Manifest.permission.RECORD_AUDIO)
        }.toTypedArray()

        pendingPermissionCallback = callback
        ActivityCompat.requestPermissions(this, toRequest, permissionRequestCode)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != permissionRequestCode) return

        val callback = pendingPermissionCallback ?: return
        pendingPermissionCallback = null

        val camGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA,
        ) == PackageManager.PERMISSION_GRANTED
        val micGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED

        callback(
            Result.success(
                WirePermissionStatus(
                    cameraGranted = camGranted,
                    microphoneGranted = micGranted,
                ),
            ),
        )
    }

    override fun onPause() {
        volumeShutterEnabled = false
        cameraController?.stopPreview()
        super.onPause()
    }

    override fun onDestroy() {
        volumeShutterEnabled = false
        hardwareEventsApi = null
        mediaCompositor?.cancelExport()
        mediaCompositor = null
        cameraController?.releaseAll()
        cameraController = null
        super.onDestroy()
    }
}
