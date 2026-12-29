package com.creatorcamera.creator_camera_app.camera

import android.content.Context
import android.opengl.GLES20
import androidx.annotation.OptIn
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram

/**
 * Real OpenGL ES 2.0 circular alpha-mask [GlEffect] for Jetpack Media3 1.6.1.
 *
 * Cuts a smooth anti-aliased circle with true transparent alpha (RGBA = 0,0,0,0)
 * outside the radius so the background video or freeze-frame photo remains
 * visible behind it during composition.
 */
@OptIn(UnstableApi::class)
class CircleMaskEffect : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram {
        return CircleMaskShaderProgram(useHdr)
    }
}

@OptIn(UnstableApi::class)
private class CircleMaskShaderProgram(useHdr: Boolean) :
    BaseGlShaderProgram(useHdr, /* inputTexturePoolCapacity = */ 1) {

    private val vertexShader = """
        attribute vec4 aFramePosition;
        varying vec2 vTexCoord;
        void main() {
          gl_Position = aFramePosition;
          vTexCoord = (aFramePosition.xy + 1.0) * 0.5;
        }
    """.trimIndent()

    private val fragmentShader = """
        precision mediump float;
        uniform sampler2D uTexSampler;
        varying vec2 vTexCoord;
        void main() {
          vec2 delta = vTexCoord - vec2(0.5, 0.5);
          float dist = length(delta);
          float radius = 0.49;
          float feather = 0.015;
          float alpha = smoothstep(radius, radius - feather, dist);
          vec4 color = texture2D(uTexSampler, vTexCoord);
          // Premultiplied alpha so Media3 compositor blends cleanly.
          gl_FragColor = vec4(color.rgb * alpha, color.a * alpha);
        }
    """.trimIndent()

    private val glProgram: GlProgram = GlProgram(vertexShader, fragmentShader).apply {
        setBufferAttribute(
            "aFramePosition",
            GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
        )
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        try {
            glProgram.use()
            glProgram.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
            glProgram.bindAttributesAndUniforms()
            GLES20.glClearColor(0f, 0f, 0f, 0f)
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
    }

    override fun release() {
        super.release()
        try {
            glProgram.delete()
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
    }
}
