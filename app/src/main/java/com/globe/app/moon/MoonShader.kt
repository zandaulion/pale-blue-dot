package com.globe.app.moon

import android.opengl.GLES30
import com.globe.app.eclipse.EclipseShading

/**
 * Shader for rendering the Moon as a lit sphere.
 * The phase is produced naturally by diffuse sun lighting.
 *
 * One instance per GL context: program ids are only valid in the context that created them.
 */
class MoonShader {

    var programId: Int = 0; private set
    var uMVPLoc: Int = -1; private set
    var uModelLoc: Int = -1; private set
    var uSunDirectionLoc: Int = -1; private set
    var uMoonTextureLoc: Int = -1; private set
    var uOutlinePassLoc: Int = -1; private set
    var uOutlineStrengthLoc: Int = -1; private set
    var uViewportLoc: Int = -1; private set
    var uOutlineWidthLoc: Int = -1; private set
    var uEclipseLoc: Int = -1; private set
    var uSunPositionLoc: Int = -1; private set
    var uMoonPositionLoc: Int = -1; private set

    val VERTEX_SOURCE = """#version 300 es
precision highp float;

layout(location = 0) in vec3 aPosition;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec2 aTexCoord;

uniform mat4 uMVP;
uniform mat4 uModel;
uniform bool uOutlinePass;
uniform vec2 uViewport;
uniform float uOutlineWidth;

out vec3 vWorldNormal;
out vec2 vTexCoord;

void main() {
    vWorldNormal = normalize(mat3(uModel) * aNormal);
    vTexCoord = aTexCoord;
    vec4 clip = uMVP * vec4(aPosition, 1.0);
    if (uOutlinePass && clip.w > 0.0) {
        // Expand the silhouette by a constant screen width, independent of zoom.
        vec4 direction = uMVP * vec4(aNormal, 0.0);
        vec2 pixelNormal = (direction.xy * clip.w - clip.xy * direction.w) * uViewport;
        float len = length(pixelNormal);
        if (len > 0.00001) {
            clip.xy += pixelNormal / len * (2.0 * uOutlineWidth / uViewport) * clip.w;
        }
    }
    gl_Position = clip;
}
"""

    val FRAGMENT_SOURCE = """#version 300 es
precision highp float;

in vec3 vWorldNormal;
in vec2 vTexCoord;

uniform vec3 uSunDirection;
uniform sampler2D uMoonTexture;
uniform bool uOutlinePass;
uniform float uOutlineStrength;
uniform float uEclipse;       // 1.0 while the Moon is in or near Earth's penumbra
uniform vec3 uSunPosition;    // true Sun position, Earth radii
uniform vec3 uMoonPosition;   // true Moon centre, Earth radii

out vec4 fragColor;
${EclipseShading.GLSL}
void main() {
    if (uOutlinePass) {
        // Neutral UI stroke: no glow, texture, or simulated sunlight.
        fragColor = vec4(0.55, 0.63, 0.72, 0.9 * uOutlineStrength);
        return;
    }
    vec3 normal = normalize(vWorldNormal);
    vec3 sunDir = normalize(uSunDirection);

    float NdotL = dot(normal, sunDir);
    float diffuse = max(NdotL, 0.0);

    // ---- Lunar eclipse: how much of the Sun Earth hides from this point ----
    float sunlight = 1.0;
    vec3 umbraGlow = vec3(0.0);
    float umbraEdge = 0.0;
    if (uEclipse > 0.5) {
        vec3 point = uMoonPosition + normal * ${EclipseShading.MOON_RADIUS};
        vec3 toSun = uSunPosition - point;
        float rs = asin(${EclipseShading.SUN_RADIUS} / length(toSun));
        float re = asin(${EclipseShading.EARTH_SHADOW_RADIUS} / length(point));
        float sep = angleBetween(toSun, -point);
        sunlight = 1.0 - discOverlap(rs, re, sep);
        // Sunlight bent through Earth's atmosphere turns the umbra copper red,
        // darker toward the shadow's centre.
        float depth = clamp((re - rs - sep) / (re - rs), 0.0, 1.0);
        umbraGlow = vec3(0.62, 0.24, 0.10) * (0.75 - 0.35 * depth) * (1.0 - smoothstep(0.0, 0.06, sunlight));
        umbraEdge = 1.0 - smoothstep(0.0, 1.5 * fwidth(sep), abs(sep - (re - rs)));
    }

    // Subtle ambient so the dark side isn't fully black
    float lighting = 0.03 + 0.97 * diffuse * sunlight;

    // The mesh runs westward like Earth's, so flip u to keep the Moon unmirrored.
    vec3 baseColor = texture(uMoonTexture, vec2(0.5 - vTexCoord.x, vTexCoord.y)).rgb;
    vec3 color = baseColor * (lighting + umbraGlow * diffuse);
    color = mix(color, vec3(1.0, 0.75, 0.3), umbraEdge * 0.5 * step(0.0, NdotL));
    fragColor = vec4(color, 1.0);
}
"""

    fun init() {
        val vert = compileShader(GLES30.GL_VERTEX_SHADER, VERTEX_SOURCE)
        val frag = compileShader(GLES30.GL_FRAGMENT_SHADER, FRAGMENT_SOURCE)

        programId = GLES30.glCreateProgram()
        GLES30.glAttachShader(programId, vert)
        GLES30.glAttachShader(programId, frag)
        GLES30.glLinkProgram(programId)

        val status = IntArray(1)
        GLES30.glGetProgramiv(programId, GLES30.GL_LINK_STATUS, status, 0)
        if (status[0] == 0) {
            val log = GLES30.glGetProgramInfoLog(programId)
            GLES30.glDeleteProgram(programId)
            throw RuntimeException("Failed to link moon shader:\n$log")
        }

        GLES30.glDeleteShader(vert)
        GLES30.glDeleteShader(frag)

        uMVPLoc = GLES30.glGetUniformLocation(programId, "uMVP")
        uModelLoc = GLES30.glGetUniformLocation(programId, "uModel")
        uSunDirectionLoc = GLES30.glGetUniformLocation(programId, "uSunDirection")
        uMoonTextureLoc = GLES30.glGetUniformLocation(programId, "uMoonTexture")
        uOutlinePassLoc = GLES30.glGetUniformLocation(programId, "uOutlinePass")
        uOutlineStrengthLoc = GLES30.glGetUniformLocation(programId, "uOutlineStrength")
        uViewportLoc = GLES30.glGetUniformLocation(programId, "uViewport")
        uOutlineWidthLoc = GLES30.glGetUniformLocation(programId, "uOutlineWidth")
        uEclipseLoc = GLES30.glGetUniformLocation(programId, "uEclipse")
        uSunPositionLoc = GLES30.glGetUniformLocation(programId, "uSunPosition")
        uMoonPositionLoc = GLES30.glGetUniformLocation(programId, "uMoonPosition")
    }

    fun destroy() {
        if (programId != 0) {
            GLES30.glDeleteProgram(programId)
            programId = 0
        }
    }

    private fun compileShader(type: Int, source: String): Int {
        val shader = GLES30.glCreateShader(type)
        GLES30.glShaderSource(shader, source)
        GLES30.glCompileShader(shader)
        val status = IntArray(1)
        GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, status, 0)
        if (status[0] == 0) {
            val log = GLES30.glGetShaderInfoLog(shader)
            GLES30.glDeleteShader(shader)
            throw RuntimeException("Failed to compile moon shader:\n$log")
        }
        return shader
    }
}
