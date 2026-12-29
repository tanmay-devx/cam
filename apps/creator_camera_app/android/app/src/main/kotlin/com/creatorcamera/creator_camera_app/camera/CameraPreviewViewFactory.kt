package com.creatorcamera.creator_camera_app.camera

import android.content.Context
import android.view.TextureView
import android.view.View
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Hosts a native Android [TextureView] inside Flutter's [AndroidView]
 * so Camera2 can render live frames directly into its [android.graphics.SurfaceTexture].
 */
class CameraPreviewViewFactory(
    private val controller: Camera2SessionController,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return CameraPreviewPlatformView(context, controller)
    }
}

private class CameraPreviewPlatformView(
    context: Context,
    private val controller: Camera2SessionController,
) : PlatformView {

    private val textureView: TextureView = TextureView(context).also { view ->
        controller.attachTextureView(view)
    }

    override fun getView(): View = textureView

    override fun dispose() {
        controller.detachTextureView(textureView)
    }
}
