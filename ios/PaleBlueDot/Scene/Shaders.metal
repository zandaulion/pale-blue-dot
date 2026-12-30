// Metal versions of the Android app's GLSL. Colours are blended without gamma conversion, as there.
#include <metal_stdlib>
#include "SceneTypes.h"
using namespace metal;

constexpr sampler mapSampler(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);

// ---- Eclipse maths, the twin of EclipseGeometry.discOverlap and separation ----

// Angles are rescaled by the first radius so single-precision maths stays exact.
static float discOverlap(float r1, float r2, float d) {
    float q = r2 / r1;
    float e = d / r1;
    if (e >= 1.0 + q) return 0.0;
    if (e <= abs(1.0 - q)) return q >= 1.0 ? 1.0 : q * q;
    float a1 = acos(clamp((e * e + 1.0 - q * q) / (2.0 * e), -1.0, 1.0));
    float a2 = q * q * acos(clamp((e * e + q * q - 1.0) / (2.0 * e * q), -1.0, 1.0));
    float k = sqrt(max(0.0, (-e + 1.0 + q) * (e + 1.0 - q) * (e - 1.0 + q) * (e + 1.0 + q)));
    return clamp((a1 + a2 - 0.5 * k) / M_PI_F, 0.0, 1.0);
}

static float angleBetween(float3 a, float3 b) {
    return 2.0 * asin(min(0.5 * length(normalize(a) - normalize(b)), 1.0));
}

// ---- Spheres ----

struct SphereVertex {
    packed_float3 position;          // also the normal
    packed_float2 texCoord;
};

struct SphereOut {
    float4 position [[position]];
    float3 normal;
    float2 texCoord;
};

vertex SphereOut earthVertex(uint id [[vertex_id]], const device SphereVertex *vertices [[buffer(0)]],
                             constant FrameUniforms &frame [[buffer(1)]]) {
    float3 p = vertices[id].position;
    return { frame.viewProjection * float4(p, 1.0), p, float2(vertices[id].texCoord) };
}

fragment float4 earthFragment(SphereOut in [[stage_in]], constant FrameUniforms &frame [[buffer(1)]],
                              texture2d<float> dayMap [[texture(0)]], texture2d<float> nightMap [[texture(1)]],
                              texture2d<float> cloudMap [[texture(2)]]) {
    float3 normal = normalize(in.normal);
    float NdotL = dot(normal, frame.sunDirection);

    // Solar eclipse: how much of the Sun the Moon hides from here.
    float hidden = 0.0;
    float umbraEdge = 0.0;
    float penumbraEdge = 0.0;
    if (frame.solarEclipse > 0.5) {
        float3 toSun = frame.trueSun - normal;
        float3 toMoon = frame.trueMoon - normal;
        float rs = asin(frame.sunRadius / length(toSun));
        float rm = asin(frame.moonRadius / length(toMoon));
        float sep = angleBetween(toSun, toMoon);
        hidden = discOverlap(rs, rm, sep);
        float w = 1.5 * fwidth(sep);
        umbraEdge = 1.0 - smoothstep(0.0, w, abs(sep - abs(rm - rs)));
        penumbraEdge = 1.0 - smoothstep(0.0, w, abs(sep - (rs + rm)));
    }
    float sunlight = 1.0 - hidden;

    // A gentle day/night transition; city lights show through only in the deepest shadow.
    float dayFactor = smoothstep(-0.15, 0.15, NdotL) * smoothstep(0.0, 0.08, sunlight);

    // The mesh starts at Greenwich and runs west; the maps have Greenwich in the middle.
    float2 geo = float2(0.5 - in.texCoord.x, in.texCoord.y);
    float3 dayColor = dayMap.sample(mapSampler, geo).rgb;
    float3 nightColor = nightMap.sample(mapSampler, geo).rgb;

    float diffuse = max(NdotL, 0.0);
    float eclipseDim = mix(0.12, 1.0, sunlight);
    float3 litDay = dayColor * (0.1 + 0.9 * diffuse) * eclipseDim;
    float3 surface = mix(nightColor, litDay, dayFactor);
    // Keeps coastlines legible under the lunar eclipse overlay.
    if (frame.lunarVisibility > 0.5) surface += dayColor * 0.16 * (1.0 - dayFactor);

    // Clouds, lit by the Sun and faintly visible at night.
    float2 cloudCoord = frame.liveClouds > 0.5 ? geo : float2(in.texCoord.x + frame.cloudRotation, in.texCoord.y);
    float cloudAlpha = cloudMap.sample(mapSampler, cloudCoord).r * frame.cloudOpacity;
    float cloudBrightness = mix(0.06, (0.1 + 0.9 * diffuse) * eclipseDim, dayFactor);
    surface = mix(surface, float3(cloudBrightness), cloudAlpha);

    // Atmosphere: a blue rim, stronger by day.
    float3 viewDir = normalize(frame.eye - in.normal);
    float fresnel = pow(1.0 - max(dot(normal, viewDir), 0.0), 3.0);
    float3 color = surface + float3(0.3, 0.6, 1.0) * 0.45 * fresnel * (0.4 + 0.6 * dayFactor);

    if (frame.showTerminator > 0.5) {
        float terminator = 1.0 - smoothstep(0.0, 0.018, abs(NdotL));
        color = mix(color, float3(1.0, 0.6, 0.15), terminator * 0.8);
    }

    if (frame.solarEclipse > 0.5 && NdotL > 0.0) {
        color = mix(color, float3(0.55, 0.7, 0.9), penumbraEdge * 0.35);
        color = mix(color, float3(1.0, 0.75, 0.3), umbraEdge * 0.85);
    }

    // Where on Earth a lunar eclipse is visible.
    if (frame.lunarVisibility > 0.5) {
        const float horizon = -0.008727; // -0.5 degrees, as in EclipseGeometry
        float altNow = dot(normal, normalize(frame.trueMoon - normal)) - horizon;
        float altStart = dot(normal, normalize(frame.lunarMoonStart - normal)) - horizon;
        float altMid = dot(normal, normalize(frame.lunarMoonMid - normal)) - horizon;
        float altEnd = dot(normal, normalize(frame.lunarMoonEnd - normal)) - horizon;
        float minAlt = min(altStart, min(altMid, altEnd));
        float maxAlt = max(altStart, max(altMid, altEnd));
        float wMin = max(1.5 * fwidth(minAlt), 0.002);
        float wMax = max(1.5 * fwidth(maxAlt), 0.002);
        float wNow = max(1.5 * fwidth(altNow), 0.002);
        float fullVis = smoothstep(-wMin, wMin, minAlt);
        float anyVis = smoothstep(-wMax, wMax, maxAlt);
        float partVis = clamp(anyVis - fullVis, 0.0, 1.0);
        float nowVis = smoothstep(-wNow, wNow, altNow);

        color *= mix(0.62, 1.0, anyVis);                                       // never visible: muted
        color = mix(color, float3(0.86, 0.45, 0.25), fullVis * 0.28);           // all of it: copper
        color = mix(color, float3(0.38, 0.62, 0.92), partVis * 0.20);           // part of it: slate blue
        color += float3(0.05, 0.04, 0.03) * nowVis * anyVis;                    // Moon up right now
        color = mix(color, float3(0.55, 0.78, 1.0), (1.0 - smoothstep(0.0, wMax * 1.4, abs(maxAlt))) * 0.75);
        color = mix(color, float3(1.0, 0.70, 0.36), (1.0 - smoothstep(0.0, wMin * 1.6, abs(minAlt))) * 0.90);
        color = mix(color, float3(1.0, 0.96, 0.85), (1.0 - smoothstep(0.0, wNow * 1.5, abs(altNow))) * 0.85);
    }

    // Auroras: ovals around the geomagnetic poles, on the night side.
    if (frame.showAurora > 0.5) {
        float magnetic = abs(dot(normal, normalize(float3(-0.057, 0.986, -0.155))));
        float oval = smoothstep(0.86, 0.92, magnetic) * (1.0 - smoothstep(0.95, 0.98, magnetic));
        float base = oval * (1.0 - smoothstep(-0.1, 0.1, NdotL));
        if (base > 0.001) {
            float lon = atan2(normal.z, -normal.x);
            float shimmer = 0.5 + 0.5 * sin(lon * 8.0 + frame.time * 1.5);
            shimmer *= 0.6 + 0.4 * sin(lon * 13.0 - frame.time * 2.3);
            shimmer = 0.3 + 0.7 * shimmer;
            float3 aurora = mix(float3(0.1, 0.8, 0.3), float3(0.4, 0.1, 0.6), smoothstep(0.90, 0.97, oval));
            color += aurora * base * shimmer * 0.6;
        }
    }
    return float4(color, 1.0);
}

// ---- Moon ----

static SphereOut moonPoint(SphereVertex v, constant FrameUniforms &frame) {
    float3 p = v.position;
    float3 normal = normalize((frame.moonModel * float4(p, 0.0)).xyz);
    return { frame.viewProjection * (frame.moonModel * float4(p, 1.0)), normal, float2(v.texCoord) };
}

vertex SphereOut moonVertex(uint id [[vertex_id]], const device SphereVertex *vertices [[buffer(0)]],
                            constant FrameUniforms &frame [[buffer(1)]]) {
    return moonPoint(vertices[id], frame);
}

// The silhouette, widened by a constant screen width at any zoom.
vertex SphereOut moonOutlineVertex(uint id [[vertex_id]], const device SphereVertex *vertices [[buffer(0)]],
                                   constant FrameUniforms &frame [[buffer(1)]]) {
    SphereOut out = moonPoint(vertices[id], frame);
    float4 clip = out.position;
    if (clip.w > 0.0) {
        float4 direction = frame.viewProjection * (frame.moonModel * float4(float3(vertices[id].position), 0.0));
        float2 pixelNormal = (direction.xy * clip.w - clip.xy * direction.w) * frame.viewport;
        float len = length(pixelNormal);
        if (len > 0.00001) {
            float width = 2.6 * frame.pixelsPerDp; // 1 dp
            out.position.xy += pixelNormal / len * (2.0 * width / frame.viewport) * clip.w;
        }
    }
    return out;
}

// A neutral stroke: no glow, texture or simulated sunlight.
fragment float4 moonOutlineFragment(SphereOut in [[stage_in]], constant FrameUniforms &frame [[buffer(1)]]) {
    return float4(0.55, 0.63, 0.72, 0.9 * frame.moonOutline);
}

fragment float4 moonFragment(SphereOut in [[stage_in]], constant FrameUniforms &frame [[buffer(1)]],
                             texture2d<float> moonMap [[texture(0)]]) {
    float3 normal = normalize(in.normal);
    float NdotL = dot(normal, frame.sunDirection);
    float diffuse = max(NdotL, 0.0);

    // Lunar eclipse: how much of the Sun Earth hides from this point.
    float sunlight = 1.0;
    float3 umbraGlow = float3(0.0);
    float umbraEdge = 0.0;
    if (frame.lunarEclipse > 0.5) {
        float3 point = frame.trueMoon + normal * frame.moonRadius;
        float3 toSun = frame.trueSun - point;
        float rs = asin(frame.sunRadius / length(toSun));
        float re = asin(frame.earthShadowRadius / length(point));
        float sep = angleBetween(toSun, -point);
        sunlight = 1.0 - discOverlap(rs, re, sep);
        // Sunlight bent through Earth's atmosphere turns the umbra copper red, darker toward the
        // shadow's centre.
        float depth = clamp((re - rs - sep) / (re - rs), 0.0, 1.0);
        umbraGlow = float3(0.62, 0.24, 0.10) * (0.75 - 0.35 * depth) * (1.0 - smoothstep(0.0, 0.06, sunlight));
        umbraEdge = 1.0 - smoothstep(0.0, 1.5 * fwidth(sep), abs(sep - (re - rs)));
    }

    // The mesh runs westward like Earth's, so flip u to keep the Moon unmirrored.
    float3 base = moonMap.sample(mapSampler, float2(0.5 - in.texCoord.x, in.texCoord.y)).rgb;
    float3 color = base * (0.03 + 0.97 * diffuse * sunlight + umbraGlow * diffuse);
    color = mix(color, float3(1.0, 0.75, 0.3), umbraEdge * 0.5 * step(0.0, NdotL));
    return float4(color, 1.0);
}

// ---- Sun ----

struct SunOut {
    float4 position [[position]];
    float2 offset;                   // -1...1 across the glow
};

vertex SunOut sunVertex(uint id [[vertex_id]], constant FrameUniforms &frame [[buffer(1)]]) {
    float2 offset = float2(id & 1, id >> 1) * 2.0 - 1.0;
    float3 center = frame.sunDirection * frame.sunSceneDistance;
    float3 p = center + (frame.cameraRight * offset.x + frame.cameraUp * offset.y) * frame.sunSceneSize;
    return { frame.viewProjection * float4(p, 1.0), offset };
}

fragment float4 sunFragment(SunOut in [[stage_in]]) {
    float d2 = dot(in.offset, in.offset);
    float core = exp(-d2 * 18.0);
    float glow = 0.4 * exp(-d2 * 3.0);
    float halo = 0.08 * exp(-d2 * 0.8);
    float3 color = float3(1.0, 1.0, 0.95) * core + float3(1.0, 0.85, 0.4) * glow + float3(1.0, 0.7, 0.3) * halo;
    return float4(color, core + glow + halo);
}

// ---- Stars ----

struct StarVertex {
    packed_float3 position;
    float size;
    packed_float4 color;
};

struct PointOut {
    float4 position [[position]];
    float size [[point_size]];
    float4 color;
};

static float starSeed(float3 p) {
    p = fract(p * float3(443.897, 441.423, 437.195));
    p += dot(p, p.yzx + 19.19);
    return fract((p.x + p.y) * p.z);
}

vertex PointOut starVertex(uint id [[vertex_id]], const device StarVertex *stars [[buffer(0)]],
                           constant FrameUniforms &frame [[buffer(1)]]) {
    float3 p = stars[id].position;
    float seed = starSeed(p);
    float twinkle = 0.80 + 0.20 * sin(frame.time * (0.5 + seed * 1.5) + seed * 2.0 * M_PI_F);
    float size = max(stars[id].size * (0.9 + 0.1 * twinkle) * frame.pixelsPerDp, 1.0);
    return { frame.viewProjection * float4(p, 1.0), size, float4(stars[id].color) * twinkle };
}

fragment float4 starFragment(PointOut in [[stage_in]], float2 coord [[point_coord]]) {
    float dist = length(coord - 0.5) * 2.0;
    if (dist > 1.0) discard_fragment();
    float brightness = exp(-dist * dist * 4.0) + exp(-dist * dist * 2.0) * 0.6;
    return in.color * brightness;
}

vertex PointOut constellationVertex(uint id [[vertex_id]], const device packed_float3 *points [[buffer(0)]],
                                    constant FrameUniforms &frame [[buffer(1)]]) {
    return { frame.viewProjection * float4(float3(points[id]), 1.0), 7.0f * frame.pixelsPerDp, float4(1.0) };
}

fragment float4 constellationFragment(PointOut in [[stage_in]], float2 coord [[point_coord]]) {
    float dist = length(coord - 0.5) * 2.0;
    if (dist > 1.0) discard_fragment();
    return float4(in.color.rgb, 1.0 - dist * dist);
}

// ---- Events and the space station ----

struct EventVertex {
    packed_float3 position;
    float size;
    float kind;                      // the order of EarthEvent.Kind
};

struct MarkerOut {
    float4 position [[position]];
    float size [[point_size]];
    float4 center;
    float4 edge;
};

vertex MarkerOut eventVertex(uint id [[vertex_id]], const device EventVertex *events [[buffer(0)]],
                             constant FrameUniforms &frame [[buffer(1)]]) {
    const float3 centers[] = { {1.0, 0.6, 0.0}, {1.0, 0.1, 0.5}, {1.0, 0.18, 0.05}, {0.25, 0.65, 1.0} };
    const float3 edges[] = { {1.0, 0.85, 0.2}, {0.9, 0.3, 0.65}, {1.0, 0.4, 0.15}, {0.55, 0.8, 1.0} };
    float3 p = events[id].position;
    int kind = int(events[id].kind);
    float pulse = 1.0 + 0.2 * sin(frame.time * 3.0 + p.x * 10.0);
    return { frame.viewProjection * float4(p, 1.0), events[id].size * pulse * frame.pixelsPerDp,
             float4(centers[kind], 0.85), float4(edges[kind], 0.85) };
}

// Saved places are rings, so they differ from events in more than colour.
vertex PointOut pinVertex(uint id [[vertex_id]], const device packed_float3 *points [[buffer(0)]],
                          constant FrameUniforms &frame [[buffer(1)]]) {
    return { frame.viewProjection * float4(float3(points[id]), 1.0), 19.0f * frame.pixelsPerDp, float4(1.0) };
}

fragment float4 pinFragment(PointOut in [[stage_in]], float2 coord [[point_coord]]) {
    float r = length(coord - 0.5);
    if (r > 0.48) discard_fragment();
    return r > 0.30 ? float4(0.1, 0.92, 1.0, 1.0) : float4(0.03, 0.14, 0.22, 0.95);
}

// A ring around the event that is being read about.
vertex PointOut markVertex(uint id [[vertex_id]], const device packed_float3 *points [[buffer(0)]],
                           constant FrameUniforms &frame [[buffer(1)]]) {
    return { frame.viewProjection * float4(float3(points[id]), 1.0), 62.0f * frame.pixelsPerDp, float4(1.0) };
}

fragment float4 markFragment(PointOut in [[stage_in]], float2 coord [[point_coord]]) {
    float r = length(coord - 0.5) * 2.0;
    float ring = smoothstep(0.80, 0.86, r) * (1.0 - smoothstep(0.92, 0.98, r));
    return float4(1.0, 1.0, 1.0, ring * 0.9);
}

// Where someone watches an eclipse from: a red dot with a white rim and a soft shadow.
fragment float4 viewpointFragment(PointOut in [[stage_in]], float2 coord [[point_coord]]) {
    float r = length(coord - 0.5) * 2.0;
    if (r > 1.0) discard_fragment();
    if (r > 0.62) return float4(0.0, 0.0, 0.0, 0.35);
    return r > 0.46 ? float4(1.0) : float4(1.0, 0.36, 0.36, 1.0);
}

vertex MarkerOut stationVertex(constant FrameUniforms &frame [[buffer(1)]]) {
    return { frame.viewProjection * float4(frame.station, 1.0), 28.0f * frame.pixelsPerDp, float4(1.0), float4(1.0) };
}

fragment float4 markerFragment(MarkerOut in [[stage_in]], float2 coord [[point_coord]]) {
    float dist = length(coord - 0.5) * 2.0;
    if (dist > 1.0) discard_fragment();
    float4 color = mix(in.center, in.edge, dist);
    return float4(color.rgb, color.a * (1.0 - smoothstep(0.2, 1.0, dist)));
}

struct OrbitOut {
    float4 position [[position]];
};

vertex OrbitOut orbitVertex(uint id [[vertex_id]], const device packed_float3 *points [[buffer(0)]],
                            constant FrameUniforms &frame [[buffer(1)]]) {
    float3 p = points[id];
    float c = cos(frame.orbitTurn), s = sin(frame.orbitTurn);
    return { frame.viewProjection * float4(p.x * c + p.z * s, p.y, -p.x * s + p.z * c, 1.0) };
}

fragment float4 orbitFragment(OrbitOut in [[stage_in]]) {
    return float4(1.0, 0.85, 0.2, 0.7);
}

// ---- Lines ----

struct LineOut {
    float4 position [[position]];
};

// Metal's own lines are one pixel wide, so each segment is a four-corner strip.
vertex LineOut lineVertex(uint id [[vertex_id]], uint segment [[instance_id]],
                          const device packed_float3 *points [[buffer(0)]],
                          constant FrameUniforms &frame [[buffer(1)]], constant LineStyle &style [[buffer(2)]]) {
    float4 a = frame.viewProjection * float4(float3(points[segment * 2]), 1.0);
    float4 b = frame.viewProjection * float4(float3(points[segment * 2 + 1]), 1.0);
    const float near = 0.1;
    if (a.w < near && b.w < near) return { float4(2.0, 2.0, 2.0, 1.0) }; // behind the camera
    float4 start = a.w < near ? mix(a, b, (near - a.w) / (b.w - a.w)) : a;
    float4 end = b.w < near ? mix(b, a, (near - b.w) / (a.w - b.w)) : b;
    float2 along = (end.xy / end.w - start.xy / start.w) * frame.viewport;
    float len = length(along);
    float2 across = len > 0.00001 ? float2(-along.y, along.x) / len : float2(0.0);
    float4 p = (id & 1) ? end : start;
    p.xy += across * ((id & 2) ? 1.0 : -1.0) * style.width / frame.viewport * p.w;
    return { p };
}

fragment float4 lineFragment(LineOut in [[stage_in]], constant LineStyle &style [[buffer(2)]]) {
    return style.color;
}
