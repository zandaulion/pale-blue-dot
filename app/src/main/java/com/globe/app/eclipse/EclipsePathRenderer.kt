package com.globe.app.eclipse

import android.opengl.GLES30
import android.opengl.Matrix
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.cos
import kotlin.math.sin

/** The path of totality or annularity on the globe: a centre line and its two limits. */
class EclipsePathRenderer {
    private var program = 0
    private var vao = 0
    private var vbo = 0
    private var colorLoc = -1
    private var mvpLoc = -1
    private var centerCount = 0
    private var limitCount = 0
    private val pending = AtomicReference<Pair<FloatArray, Int>?>(null)
    /** What the current context shows, re-queued when a new context starts empty. */
    private var lastUpload: Pair<FloatArray, Int>? = null

    /** Any thread. An empty list clears the path. */
    fun setPath(samples: List<EclipseGeometry.PathSample>) {
        val center = segments(samples.map { it.center })
        val limits = segments(samples.map { it.limitA }) + segments(samples.map { it.limitB })
        // Second value: how many of the floats belong to the centre line.
        pending.set((center + limits) to center.size)
    }

    /** Line segments between consecutive known points, slightly above the surface. */
    private fun segments(points: List<DoubleArray?>): FloatArray = buildList {
        for (i in 1 until points.size) {
            val a = points[i - 1] ?: continue
            val b = points[i] ?: continue
            for (p in listOf(a, b)) {
                val lat = Math.toRadians(p[0]); val lon = Math.toRadians(p[1])
                add((-1.006 * cos(lat) * cos(lon)).toFloat())
                add((1.006 * sin(lat)).toFloat())
                add((1.006 * cos(lat) * sin(lon)).toFloat())
            }
        }
    }.toFloatArray()

    fun init() {
        val vert = compile(GLES30.GL_VERTEX_SHADER, """
            #version 300 es
            layout(location=0) in vec3 position;
            uniform mat4 mvp;
            void main() { gl_Position=mvp*vec4(position,1.0); }
        """.trimIndent())
        val frag = compile(GLES30.GL_FRAGMENT_SHADER, """
            #version 300 es
            precision mediump float;
            uniform vec4 lineColor;
            out vec4 color;
            void main() { color=lineColor; }
        """.trimIndent())
        program = GLES30.glCreateProgram()
        GLES30.glAttachShader(program, vert); GLES30.glAttachShader(program, frag)
        GLES30.glLinkProgram(program)
        val status = IntArray(1)
        GLES30.glGetProgramiv(program, GLES30.GL_LINK_STATUS, status, 0)
        check(status[0] != 0) { GLES30.glGetProgramInfoLog(program) }
        GLES30.glDeleteShader(vert); GLES30.glDeleteShader(frag)
        mvpLoc = GLES30.glGetUniformLocation(program, "mvp")
        colorLoc = GLES30.glGetUniformLocation(program, "lineColor")
        val ids = IntArray(1)
        GLES30.glGenVertexArrays(1, ids, 0); vao = ids[0]
        GLES30.glGenBuffers(1, ids, 0); vbo = ids[0]
        GLES30.glBindVertexArray(vao); GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, vbo)
        GLES30.glEnableVertexAttribArray(0)
        GLES30.glVertexAttribPointer(0, 3, GLES30.GL_FLOAT, false, 12, 0)
        GLES30.glBindVertexArray(0)
        centerCount = 0; limitCount = 0
        lastUpload?.let { pending.compareAndSet(null, it) }
    }

    fun draw(view: FloatArray, projection: FloatArray) {
        if (program == 0) return
        pending.getAndSet(null)?.let { upload(it) }
        if (centerCount + limitCount == 0) return
        val mvp = FloatArray(16)
        Matrix.multiplyMM(mvp, 0, projection, 0, view, 0)
        GLES30.glUseProgram(program)
        GLES30.glUniformMatrix4fv(mvpLoc, 1, false, mvp, 0)
        GLES30.glEnable(GLES30.GL_DEPTH_TEST)
        GLES30.glEnable(GLES30.GL_BLEND)
        GLES30.glBlendFunc(GLES30.GL_SRC_ALPHA, GLES30.GL_ONE_MINUS_SRC_ALPHA)
        GLES30.glDepthMask(false)
        GLES30.glBindVertexArray(vao)
        GLES30.glUniform4f(colorLoc, 1.0f, 0.78f, 0.35f, 0.95f)
        GLES30.glDrawArrays(GLES30.GL_LINES, 0, centerCount)
        GLES30.glUniform4f(colorLoc, 1.0f, 0.78f, 0.35f, 0.5f)
        GLES30.glDrawArrays(GLES30.GL_LINES, centerCount, limitCount)
        GLES30.glBindVertexArray(0)
        GLES30.glDepthMask(true)
        GLES30.glDisable(GLES30.GL_BLEND)
    }

    private fun upload(path: Pair<FloatArray, Int>) {
        lastUpload = path
        val (vertices, centerFloats) = path
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, vbo)
        val data = ByteBuffer.allocateDirect(maxOf(vertices.size, 3) * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
        data.put(vertices).position(0)
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER, maxOf(vertices.size, 3) * 4, data, GLES30.GL_DYNAMIC_DRAW)
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, 0)
        centerCount = centerFloats / 3
        limitCount = (vertices.size - centerFloats) / 3
    }

    fun destroy() {
        if (vbo != 0) GLES30.glDeleteBuffers(1, intArrayOf(vbo), 0)
        if (vao != 0) GLES30.glDeleteVertexArrays(1, intArrayOf(vao), 0)
        if (program != 0) GLES30.glDeleteProgram(program)
        vbo = 0; vao = 0; program = 0
    }

    private fun compile(type: Int, source: String): Int {
        val shader = GLES30.glCreateShader(type)
        GLES30.glShaderSource(shader, source); GLES30.glCompileShader(shader)
        val status = IntArray(1)
        GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, status, 0)
        check(status[0] != 0) { GLES30.glGetShaderInfoLog(shader) }
        return shader
    }
}
