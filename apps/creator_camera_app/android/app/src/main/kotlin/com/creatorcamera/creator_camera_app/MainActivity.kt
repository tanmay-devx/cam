package com.creatorcamera.creator_camera_app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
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
    private val pickVideoRequestCode = 4002
    private val pickAudioRequestCode = 4003
    private val pickImageRequestCode = 4004
    private val pickTextRequestCode = 4005
    private var pendingPermissionCallback: ((Result<WirePermissionStatus>) -> Unit)? = null
    private var pendingPickVideoCallback: ((Result<String?>) -> Unit)? = null
    private var pendingPickAudioCallback: ((Result<String?>) -> Unit)? = null
    private var pendingPickImageCallback: ((Result<String?>) -> Unit)? = null
    private var pendingPickTextCallback: ((Result<String?>) -> Unit)? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private var pendingSpeechCallback: ((Result<String>) -> Unit)? = null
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
                videoPicker = ::launchVideoPicker,
                audioPicker = ::launchAudioPicker,
                imagePicker = ::launchImagePicker,
                textFilePicker = ::launchTextPicker,
                speechDictator = ::startSpeechDictation,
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

    private fun launchVideoPicker(callback: (Result<String?>) -> Unit) {
        launchDocumentPicker("video/*", pickVideoRequestCode, callback) {
            pendingPickVideoCallback = it
        }
    }

    private fun launchAudioPicker(callback: (Result<String?>) -> Unit) {
        launchDocumentPicker("audio/*", pickAudioRequestCode, callback) {
            pendingPickAudioCallback = it
        }
    }

    private fun launchImagePicker(callback: (Result<String?>) -> Unit) {
        launchDocumentPicker("image/*", pickImageRequestCode, callback) {
            pendingPickImageCallback = it
        }
    }

    private fun launchTextPicker(callback: (Result<String?>) -> Unit) {
        launchDocumentPicker("*/*", pickTextRequestCode, callback) {
            pendingPickTextCallback = it
        }
    }

    private fun startSpeechDictation(localeTag: String, callback: (Result<String>) -> Unit) {
        val micGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        if (!micGranted) {
            callback(Result.failure(SecurityException("Microphone permission required for voice dictation.")))
            return
        }

        runOnUiThread {
            pendingSpeechCallback?.invoke(Result.failure(IllegalStateException("Superseded by new dictation.")))
            pendingSpeechCallback = callback
            try {
                speechRecognizer?.destroy()
            } catch (_: Exception) {
            }

            val recognizer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
            ) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
            } else if (SpeechRecognizer.isRecognitionAvailable(this)) {
                SpeechRecognizer.createSpeechRecognizer(this)
            } else {
                pendingSpeechCallback = null
                callback(
                    Result.failure(
                        UnsupportedOperationException(
                            "No on-device/system speech recognizer available on this phone.",
                        ),
                    ),
                )
                return@runOnUiThread
            }

            speechRecognizer = recognizer
            recognizer.setRecognitionListener(
                object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) = Unit
                    override fun onBeginningOfSpeech() = Unit
                    override fun onRmsChanged(rmsdB: Float) = Unit
                    override fun onBufferReceived(buffer: ByteArray?) = Unit
                    override fun onEndOfSpeech() = Unit
                    override fun onPartialResults(partialResults: Bundle?) = Unit
                    override fun onEvent(eventType: Int, params: Bundle?) = Unit

                    override fun onResults(results: Bundle?) {
                        val cb = pendingSpeechCallback.also { pendingSpeechCallback = null }
                        val spoken = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                            ?.firstOrNull()
                            .orEmpty()
                        recognizer.destroy()
                        if (speechRecognizer === recognizer) speechRecognizer = null
                        cb?.invoke(Result.success(spoken))
                    }

                    override fun onError(error: Int) {
                        val cb = pendingSpeechCallback.also { pendingSpeechCallback = null }
                        recognizer.destroy()
                        if (speechRecognizer === recognizer) speechRecognizer = null
                        val reason = when (error) {
                            SpeechRecognizer.ERROR_NO_MATCH -> "No speech recognized. Speak clearly and try again."
                            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "No speech heard before timeout."
                            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Microphone permission required."
                            else -> "Speech recognizer error ($error)."
                        }
                        cb?.invoke(Result.failure(IllegalStateException(reason)))
                    }
                },
            )

            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                )
                if (localeTag.isNotBlank()) {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, localeTag)
                }
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            recognizer.startListening(intent)
        }
    }

    private fun launchDocumentPicker(
        mime: String,
        code: Int,
        callback: (Result<String?>) -> Unit,
        assign: (((Result<String?>) -> Unit)) -> Unit,
    ) {
        assign(callback)
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, code)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val callback = when (requestCode) {
            pickVideoRequestCode -> pendingPickVideoCallback.also { pendingPickVideoCallback = null }
            pickAudioRequestCode -> pendingPickAudioCallback.also { pendingPickAudioCallback = null }
            pickImageRequestCode -> pendingPickImageCallback.also { pendingPickImageCallback = null }
            pickTextRequestCode -> pendingPickTextCallback.also { pendingPickTextCallback = null }
            else -> return
        } ?: return

        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri != null) {
            try {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: Exception) {
                // Provider may not support persistable grants; temporary grant still works.
            }
            if (requestCode == pickImageRequestCode) {
                val base = getExternalFilesDir(null) ?: filesDir
                val importDir = java.io.File(base, "CreatorCamera/Imports").apply { mkdirs() }
                val outFile = java.io.File(importDir, "IMG_IMPORT_${System.currentTimeMillis()}.jpg")
                try {
                    contentResolver.openInputStream(uri)?.use { input ->
                        outFile.outputStream().use { output -> input.copyTo(output) }
                    }
                    callback(Result.success(outFile.absolutePath))
                } catch (e: Exception) {
                    callback(Result.failure(e))
                }
            } else if (requestCode == pickTextRequestCode) {
                try {
                    val text = contentResolver.openInputStream(uri)?.use { input ->
                        input.bufferedReader(Charsets.UTF_8).readText()
                    }
                    callback(Result.success(text))
                } catch (e: Exception) {
                    callback(Result.failure(e))
                }
            } else {
                callback(Result.success(uri.toString()))
            }
        } else {
            callback(Result.success(null))
        }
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
        pendingSpeechCallback = null
        try {
            speechRecognizer?.destroy()
        } catch (_: Exception) {
        } finally {
            speechRecognizer = null
        }
        mediaCompositor?.cancelExport()
        mediaCompositor = null
        cameraController?.releaseAll()
        cameraController = null
        super.onDestroy()
    }
}
