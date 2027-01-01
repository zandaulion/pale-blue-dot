package com.globe.app.earth

import android.opengl.GLES30
import android.util.Log
import com.globe.app.eclipse.EclipseShading

/**
 * Compiles and links the GLSL shaders used for Earth rendering.
 *
 * The fragment shader blends between a daytime texture and a nighttime (city lights)
 * texture based on diffuse lighting from a directional sun, with a smooth terminator
 * transition and a fresnel-based atmosphere rim glow.
 */
class EarthShader {

    var program: Int = 0
        private set

    // Uniform locations (resolved once after linking)
    var uModelLoc: Int = -1; private set
    var uViewLoc: Int = -1; private set
    var uProjectionLoc: Int = -1; private set
    var uSunDirectionLoc: Int = -1; private set
    var uCameraPositionLoc: Int = -1; private set
    var uDayTextureLoc: Int = -1; private set
    var uNightTextureLoc: Int = -1; private set
    var uCloudTextureLoc: Int = -1; private set
    var uCloudRotationLoc: Int = -1; private set
    var uCloudOpacityLoc: Int = -1; private set
    var uShowTerminatorLoc: Int = -1; private set
    var uShowAuroraLoc: Int = -1; private set
    var uTimeLoc: Int = -1; private set
    var uEclipseLoc: Int = -1; private set
    var uSunPositionLoc: Int = -1; private set
    var uMoonPositionLoc: Int = -1; private set
    var uLunarVisibilityLoc: Int = -1; private set
    var uLunarMoonStartLoc: Int = -1; private set
    var uLunarMoonMidLoc: Int = -1; private set
    var uLunarMoonEndLoc: Int = -1; private set

    // ------------------------------------------------------------------
    // Public API
    // ------------------------------------------------------------------

    /** Compile, link, and resolve all uniform locations. */
    fun create() {
        val vertShader = compileShader(GLES30.GL_VERTEX_SHADER, VERTEX_SOURCE)
        val fragShader = compileShader(GLES30.GL_FRAGMENT_SHADER, FRAGMENT_SOURCE)
        program = linkProgram(vertShader, fragShader)

        // Shaders can be detached after linking
        GLES30.glDeleteShader(vertShader)
        GLES30.glDeleteShader(fragShader)

        resolveUniforms()
    }

    fun use() {
        GLES30.glUseProgram(program)
    }

    fun release() {
        if (program != 0) {
            GLES30.glDeleteProgram(program)
            program = 0
        }
    }

    // ------------------------------------------------------------------
    // Internals
    // ------------------------------------------------------------------

    private fun resolveUniforms() {
        uModelLoc = GLES30.glGetUniformLocation(program, "uModel")
        uViewLoc = GLES30.glGetUniformLocation(program, "uView")
        uProjectionLoc = GLES30.glGetUniformLocation(program, "uProjection")
        uSunDirectionLoc = GLES30.glGetUniformLocation(program, "uSunDirection")
        uCameraPositionLoc = GLES30.glGetUniformLocation(program, "uCameraPosition")
        uDayTextureLoc = GLES30.glGetUniformLocation(program, "uDayTexture")
        uNightTextureLoc = GLES30.glGetUniformLocation(program, "uNightTexture")
        uCloudTextureLoc = GLES30.glGetUniformLocation(program, "uCloudTexture")
        uCloudRotationLoc = GLES30.glGetUniformLocation(program, "uCloudRotation")
        uCloudOpacityLoc = GLES30.glGetUniformLocation(program, "uCloudOpacity")
        uShowTerminatorLoc = GLES30.glGetUniformLocation(program, "uShowTerminator")
        uShowAuroraLoc = GLES30.glGetUniformLocation(program, "uShowAurora")
        uTimeLoc = GLES30.glGetUniformLocation(program, "uTime")
        uEclipseLoc = GLES30.glGetUniformLocation(program, "uEclipse")
        uSunPositionLoc = GLES30.glGetUniformLocation(program, "uSunPosition")
        uMoonPositionLoc = GLES30.glGetUniformLocation(program, "uMoonPosition")
        uLunarVisibilityLoc = GLES30.glGetUniformLocation(program, "uLunarVisibility")
        uLunarMoonStartLoc = GLES30.glGetUniformLocation(program, "uLunarMoonStart")
        uLunarMoonMidLoc = GLES30.glGetUniformLocation(program, "uLunarMoonMid")
        uLunarMoonEndLoc = GLES30.glGetUniformLocation(program, "uLunarMoonEnd")
    }

    // ------------------------------------------------------------------
    // Shader compilation helpers
    // ------------------------------------------------------------------

    private fun compileShader(type: Int, source: String): Int {
        val shader = GLES30.glCreateShader(type)
        GLES30.glShaderSource(shader, source)
        GLES30.glCompileShader(shader)

        val status = IntArray(1)
        GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, status, 0)
        if (status[0] == 0) {
            val log = GLES30.glGetShaderInfoLog(shader)
            GLES30.glDeleteShader(shader)
            val typeName = if (type == GLES30.GL_VERTEX_SHADER) "vertex" else "fragment"
            throw RuntimeException("Failed to compile $typeName shader:\n$log")
        }
        return shader
    }

    private fun linkProgram(vertShader: Int, fragShader: Int): Int {
        val prog = GLES30.glCreateProgram()
        GLES30.glAttachShader(prog, vertShader)
        GLES30.glAttachShader(prog, fragShader)
        GLES30.glLinkProgram(prog)

        val status = IntArray(1)
        GLES30.glGetProgramiv(prog, GLES30.GL_LINK_STATUS, status, 0)
        if (status[0] == 0) {
            val log = GLES30.glGetProgramInfoLog(prog)
            GLES30.glDeleteProgram(prog)
            throw RuntimeException("Failed to link shader program:\n$log")
        }
        return prog
    }

    // ------------------------------------------------------------------
    // GLSL sources
    // ------------------------------------------------------------------

    companion object {
        private const val TAG = "EarthShader"

        /**
         * Vertex shader.
         *
         * Transforms vertices by Model-View-Projection and passes world-space
         * position, normal, and texture coordinates to the fragment stage.
         */
        const val VERTEX_SOURCE = """#version 300 es
precision highp float;

layout(location = 0) in vec3 aPosition;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec2 aTexCoord;

uniform mat4 uModel;
uniform mat4 uView;
uniform mat4 uProjection;

out vec3 vWorldPosition;
out vec3 vWorldNormal;
out vec2 vTexCoord;

void main() {
    vec4 worldPos = uModel * vec4(aPosition, 1.0);
    vWorldPosition = worldPos.xyz;

    // Transform normal by the model matrix (assumes uniform scale; for
    // non-uniform scale, use the inverse-transpose instead).
    vWorldNormal = normalize(mat3(uModel) * aNormal);

    vTexCoord = aTexCoord;
    gl_Position = uProjection * uView * worldPos;
}
"""

        /**
         * Fragment shader.
         *
         * - Samples day and night textures.
         * - Computes diffuse factor from a directional sun.
         * - Smoothly blends between day and night across the terminator.
         * - Adds a fresnel-like atmosphere rim glow.
         */
        const val FRAGMENT_SOURCE = """#version 300 es
precision highp float;

in vec3 vWorldPosition;
in vec3 vWorldNormal;
in vec2 vTexCoord;

uniform vec3 uSunDirection;   // normalised, pointing *toward* the sun
uniform vec3 uCameraPosition;
uniform sampler2D uDayTexture;
uniform sampler2D uNightTexture;
uniform sampler2D uCloudTexture;
uniform float uCloudRotation; // slow eastward offset for cloud drift
uniform float uCloudOpacity;  // overall cloud layer opacity (0.0–1.0)
uniform float uShowTerminator; // 1.0 = draw terminator line, 0.0 = off
uniform float uShowAurora;    // 1.0 = draw aurora zones, 0.0 = off
uniform float uTime;          // elapsed seconds for aurora animation
uniform float uEclipse;       // 1.0 while the Moon's penumbra reaches Earth
uniform vec3 uSunPosition;    // true Sun position, Earth radii
uniform vec3 uMoonPosition;   // true Moon position, Earth radii
uniform float uLunarVisibility; // 1.0 while exploring a lunar eclipse
uniform vec3 uLunarMoonStart;   // true Moon position at eclipse start, Earth radii
uniform vec3 uLunarMoonMid;     // true Moon position at greatest eclipse, Earth radii
uniform vec3 uLunarMoonEnd;     // true Moon position at eclipse end, Earth radii

out vec4 fragColor;
${EclipseShading.GLSL}
void main() {
    vec3 normal = normalize(vWorldNormal);
    vec3 sunDir = normalize(uSunDirection);

    // ---- Day / night lighting ------------------------------------------
    float NdotL = dot(normal, sunDir);

    // ---- Solar eclipse: how much of the Sun the Moon hides from here ----
    float hidden = 0.0;
    float umbraEdge = 0.0;
    float penumbraEdge = 0.0;
    if (uEclipse > 0.5) {
        vec3 toSun = uSunPosition - normal;
        vec3 toMoon = uMoonPosition - normal;
        float rs = asin(${EclipseShading.SUN_RADIUS} / length(toSun));
        float rm = asin(${EclipseShading.MOON_RADIUS} / length(toMoon));
        float sep = angleBetween(toSun, toMoon);
        hidden = discOverlap(rs, rm, sep);
        float w = 1.5 * fwidth(sep);
        umbraEdge = 1.0 - smoothstep(0.0, w, abs(sep - abs(rm - rs)));
        penumbraEdge = 1.0 - smoothstep(0.0, w, abs(sep - (rs + rm)));
    }
    float sunlight = 1.0 - hidden;

    // Smooth terminator: map the [-0.15, 0.15] band around the day/night
    // boundary to a [0, 1] blend factor.  Outside that band the value
    // saturates to 0 or 1, giving a gentle transition.
    // City lights show through only in the deepest shadow.
    float dayFactor = smoothstep(-0.15, 0.15, NdotL) * smoothstep(0.0, 0.08, sunlight);

    // The mesh maps u=0 to the -X axis (Greenwich in the sun calculation),
    // but the standard equirectangular texture has Greenwich at u=0.5.
    // Shift by 0.5 so the texture geography aligns with the lighting.
    vec2 geoCoord = vec2(0.5 - vTexCoord.x, vTexCoord.y);

    vec3 dayColor   = texture(uDayTexture,   geoCoord).rgb;
    vec3 nightColor = texture(uNightTexture, geoCoord).rgb;

    // Night side: show city lights at full brightness.
    // Day side:   lit by diffuse sunlight (clamped to avoid harsh shadows).
    float diffuse = max(NdotL, 0.0);
    float eclipseDim = mix(0.12, 1.0, sunlight);
    vec3 litDay   = dayColor * (0.1 + 0.9 * diffuse) * eclipseDim;   // subtle ambient

    vec3 surface = mix(nightColor, litDay, dayFactor);
    // Gentle moonlit relief on the night side while viewing lunar eclipse visibility,
    // so continents and coastlines stay legible underneath the visibility overlay.
    if (uLunarVisibility > 0.5) {
        surface += dayColor * 0.16 * (1.0 - dayFactor);
    }

    // ---- Cloud layer ---------------------------------------------------
    // Same mapping as the surface, so that satellite clouds lie over the right places.
    vec2 cloudUV = vec2(geoCoord.x - uCloudRotation, geoCoord.y);
    float cloudAlpha = texture(uCloudTexture, cloudUV).r * uCloudOpacity;

    // Clouds are white, lit by the sun on the day side, faintly visible at night
    float cloudBrightness = mix(0.06, (0.1 + 0.9 * diffuse) * eclipseDim, dayFactor);
    vec3 cloudColor = vec3(cloudBrightness);

    // Clouds also obscure city lights underneath
    surface = mix(surface, cloudColor, cloudAlpha);

    // ---- Atmosphere rim glow (fresnel) ---------------------------------
    vec3 viewDir = normalize(uCameraPosition - vWorldPosition);
    float fresnel = 1.0 - max(dot(normal, viewDir), 0.0);
    fresnel = pow(fresnel, 3.0);

    // Tint the glow blue; stronger on the dayside.
    vec3 atmosphereColor = vec3(0.3, 0.6, 1.0);
    float atmosphereIntensity = 0.45 * fresnel * (0.4 + 0.6 * dayFactor);

    vec3 finalColor = surface + atmosphereColor * atmosphereIntensity;

    // ---- Terminator line ------------------------------------------------
    if (uShowTerminator > 0.5) {
        // Thin glowing line at the day/night boundary (NdotL ≈ 0)
        float terminator = 1.0 - smoothstep(0.0, 0.018, abs(NdotL));
        vec3 terminatorColor = vec3(1.0, 0.6, 0.15); // warm amber
        finalColor = mix(finalColor, terminatorColor, terminator * 0.8);
    }

    // ---- Eclipse shadow outlines -----------------------------------------
    if (uEclipse > 0.5 && NdotL > 0.0) {
        finalColor = mix(finalColor, vec3(0.55, 0.7, 0.9), penumbraEdge * 0.35);
        finalColor = mix(finalColor, vec3(1.0, 0.75, 0.3), umbraEdge * 0.85);
    }

    // ---- Lunar eclipse visibility zones on Earth -------------------------
    if (uLunarVisibility > 0.5) {
        // -0.5° horizon threshold (matches EclipseExplorer's moonAltitudeDeg >= -0.5)
        const float lunarHorizon = -0.008727;
        float altNow   = dot(normal, normalize(uMoonPosition   - normal)) - lunarHorizon;
        float altStart = dot(normal, normalize(uLunarMoonStart - normal)) - lunarHorizon;
        float altMid   = dot(normal, normalize(uLunarMoonMid   - normal)) - lunarHorizon;
        float altEnd   = dot(normal, normalize(uLunarMoonEnd   - normal)) - lunarHorizon;
        float minAlt = min(altStart, min(altMid, altEnd));
        float maxAlt = max(altStart, max(altMid, altEnd));

        float wMin = max(1.5 * fwidth(minAlt), 0.002);
        float wMax = max(1.5 * fwidth(maxAlt), 0.002);
        float wNow = max(1.5 * fwidth(altNow), 0.002);

        float fullVis = smoothstep(-wMin, wMin, minAlt);
        float anyVis  = smoothstep(-wMax, wMax, maxAlt);
        float partVis = clamp(anyVis - fullVis, 0.0, 1.0);
        float nowVis  = smoothstep(-wNow, wNow, altNow);

        // Gently mute areas where the Moon stays below the horizon throughout
        finalColor *= mix(0.62, 1.0, anyVis);
        // Whole eclipse visible: warm copper-amber wash
        finalColor = mix(finalColor, vec3(0.86, 0.45, 0.25), fullVis * 0.28);
        // Visible at moonrise / moonset only: cool slate-blue wash
        finalColor = mix(finalColor, vec3(0.38, 0.62, 0.92), partVis * 0.20);
        // Subtle live brightness lift where the Moon is above the horizon right now
        finalColor += vec3(0.05, 0.04, 0.03) * nowVis * anyVis;

        // Crisp boundary lines: outer limit, full-visibility zone, and live Moon horizon
        float outerLine = 1.0 - smoothstep(0.0, wMax * 1.4, abs(maxAlt));
        finalColor = mix(finalColor, vec3(0.55, 0.78, 1.0), outerLine * 0.75);
        float fullLine = 1.0 - smoothstep(0.0, wMin * 1.6, abs(minAlt));
        finalColor = mix(finalColor, vec3(1.0, 0.70, 0.36), fullLine * 0.90);
        float nowLine = 1.0 - smoothstep(0.0, wNow * 1.5, abs(altNow));
        finalColor = mix(finalColor, vec3(1.0, 0.96, 0.85), nowLine * 0.85);
    }

    // ---- Aurora zones ---------------------------------------------------
    if (uShowAurora > 0.5) {
        // Geomagnetic pole directions (tilted ~11° from geographic poles)
        // North: ~80.7°N, 72.8°W  South: ~80.7°S, 107.2°E
        vec3 geomagNorth = normalize(vec3(-0.057, 0.986, -0.155));
        vec3 geomagSouth = -geomagNorth;

        // Geomagnetic latitude: angle from the geomagnetic equatorial plane
        float geomagLatN = dot(normal, geomagNorth);
        float geomagLatS = dot(normal, geomagSouth);

        // Aurora oval: band at ~65-75° geomagnetic latitude
        // dot = cos(colatitude) = sin(latitude)
        // sin(65°) ≈ 0.906, sin(75°) ≈ 0.966
        float auroraN = smoothstep(0.86, 0.92, geomagLatN) * (1.0 - smoothstep(0.95, 0.98, geomagLatN));
        float auroraS = smoothstep(0.86, 0.92, geomagLatS) * (1.0 - smoothstep(0.95, 0.98, geomagLatS));
        float auroraBase = max(auroraN, auroraS);

        // Only visible on the night side
        float nightMask = 1.0 - smoothstep(-0.1, 0.1, NdotL);
        auroraBase *= nightMask;

        if (auroraBase > 0.001) {
            // Animated shimmer using sine waves at different frequencies
            float lon = atan(normal.z, -normal.x); // approximate longitude
            float shimmer = 0.5 + 0.5 * sin(lon * 8.0 + uTime * 1.5);
            shimmer *= 0.6 + 0.4 * sin(lon * 13.0 - uTime * 2.3);
            shimmer = 0.3 + 0.7 * shimmer; // keep minimum brightness

            float aurora = auroraBase * shimmer;

            // Color: green dominant, with hints of purple at edges
            float edgeFactor = max(auroraN, auroraS);
            vec3 auroraColor = mix(
                vec3(0.1, 0.8, 0.3),   // green core
                vec3(0.4, 0.1, 0.6),   // purple edge
                smoothstep(0.90, 0.97, edgeFactor)
            );

            finalColor += auroraColor * aurora * 0.6;
        }
    }

    fragColor = vec4(finalColor, 1.0);
}
"""
    }
}
