package com.creatorcamera.creator_camera_app.camera

import android.content.Context
import android.graphics.Matrix
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.net.Uri
import android.view.Surface
import android.view.TextureView
import android.view.View
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File

/**
 * Lightweight native hardware video player PlatformView (`com.creatorcamera/video_player`).
 *
 * Used for both full-screen Gallery playback and dual-video PiP editor preview.
 */
class VideoPlayerViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    @Suppress("UNCHECKED_CAST")
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<String, Any?> ?: emptyMap()
        return NativeVideoPlayerView(context, messenger, viewId, params)
    }
}

private class NativeVideoPlayerView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    params: Map<String, Any?>,
) : PlatformView {

    private val textureView = TextureView(context)
    private val channel = MethodChannel(messenger, "com.creatorcamera/video_player_$viewId")

    private val path: String = params["path"] as? String ?: ""
    private var muted: Boolean = params["muted"] as? Boolean ?: false
    private val looping: Boolean = params["looping"] as? Boolean ?: false
    private val autoPlay: Boolean = params["autoPlay"] as? Boolean ?: true
    private val audioOnly: Boolean = params["audioOnly"] as? Boolean ?: false

    private var player: MediaPlayer? = null
    private var prepared: Boolean = false
    private var lastError: String? = null
    private var videoWidth: Int = 0
    private var videoHeight: Int = 0

    init {
        textureView.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(
                surface: SurfaceTexture,
                width: Int,
                height: Int,
            ) {
                initPlayer(surface)
            }

            override fun onSurfaceTextureSizeChanged(
                surface: SurfaceTexture,
                width: Int,
                height: Int,
            ) {
                applyCenterCropTransform(width, height)
            }

            override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
                releasePlayer()
                return true
            }

            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) = Unit
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    if (prepared) player?.start()
                    result.success(null)
                }
                "pause" -> {
                    if (prepared && player?.isPlaying == true) player?.pause()
                    result.success(null)
                }
                "seekTo" -> {
                    val ms = (call.arguments as? Number)?.toInt() ?: 0
                    if (prepared) player?.seekTo(ms)
                    result.success(null)
                }
                "setMuted" -> {
                    muted = call.arguments as? Boolean ?: false
                    val vol = if (muted) 0f else 1f
                    player?.setVolume(vol, vol)
                    result.success(null)
                }
                "setVolume" -> {
                    val v = (call.arguments as? Number)?.toFloat()?.coerceIn(0f, 1f) ?: 1f
                    muted = v <= 0.01f
                    player?.setVolume(v, v)
                    result.success(null)
                }
                "getState" -> {
                    result.success(
                        mapOf(
                            "positionMs" to (if (prepared) player?.currentPosition ?: 0 else 0),
                            "durationMs" to (if (prepared) player?.duration ?: 0 else 0),
                            "isPlaying" to (prepared && player?.isPlaying == true),
                            "prepared" to prepared,
                            "error" to lastError,
                        ),
                    )
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun initPlayer(surfaceTexture: SurfaceTexture) {
        val isContentUri = path.startsWith("content://")
        if (!isContentUri && !File(path).exists()) return
        releasePlayer()
        try {
            val mp = MediaPlayer().apply {
                if (isContentUri) {
                    setDataSource(context, Uri.parse(path))
                } else {
                    setDataSource(path)
                }
                if (!audioOnly) {
                    setSurface(Surface(surfaceTexture))
                }
                isLooping = looping
                val vol = if (muted) 0f else 1f
                setVolume(vol, vol)
                setOnVideoSizeChangedListener { _, w, h ->
                    this@NativeVideoPlayerView.videoWidth = w
                    this@NativeVideoPlayerView.videoHeight = h
                    textureView.post {
                        applyCenterCropTransform(textureView.width, textureView.height)
                    }
                }
                setOnPreparedListener {
                    prepared = true
                    lastError = null
                    if (autoPlay) it.start()
                }
                setOnErrorListener { _, what, extra ->
                    prepared = false
                    lastError = "Playback error (code $what/$extra)"
                    true
                }
                prepareAsync()
            }
            player = mp
        } catch (e: Exception) {
            lastError = e.message ?: "Failed to initialize video player"
            releasePlayer()
        }
    }

    private fun applyCenterCropTransform(viewW: Int, viewH: Int) {
        if (viewW == 0 || viewH == 0 || videoWidth == 0 || videoHeight == 0) return
        val matrix = Matrix()
        val viewRect = RectF(0f, 0f, viewW.toFloat(), viewH.toFloat())
        val videoAspect = videoWidth.toFloat() / videoHeight.toFloat()
        val viewAspect = viewW.toFloat() / viewH.toFloat()

        val scaleX: Float
        val scaleY: Float
        if (videoAspect > viewAspect) {
            scaleX = videoAspect / viewAspect
            scaleY = 1f
        } else {
            scaleX = 1f
            scaleY = viewAspect / videoAspect
        }
        matrix.setScale(scaleX, scaleY, viewRect.centerX(), viewRect.centerY())
        textureView.setTransform(matrix)
    }

    private fun releasePlayer() {
        prepared = false
        try {
            player?.release()
        } catch (_: Exception) {
            // Safe teardown.
        } finally {
            player = null
        }
    }

    override fun getView(): View = textureView

    override fun dispose() {
        channel.setMethodCallHandler(null)
        releasePlayer()
    }
}
