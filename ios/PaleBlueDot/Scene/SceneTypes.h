// Shared by the shaders and Swift, so the layouts cannot drift apart.
#ifndef SceneTypes_h
#define SceneTypes_h
#include <simd/simd.h>

struct FrameUniforms {
    simd_float4x4 viewProjection;
    simd_float4x4 moonModel;
    simd_float3 eye;
    simd_float3 cameraRight;
    simd_float3 cameraUp;
    simd_float2 viewport;            // pixels
    float pixelsPerDp;               // multiplies Android's pixel sizes, see GlobeRenderer
    float time;                      // seconds, for twinkling stars and auroras

    simd_float3 sunDirection;
    simd_float3 trueSun;             // true positions, Earth radii
    simd_float3 trueMoon;
    float solarEclipse;              // 1 while the Moon's penumbra reaches Earth
    float lunarEclipse;              // 1 while the Moon is in or near Earth's penumbra

    float lunarVisibility;           // 1 while exploring a lunar eclipse
    simd_float3 lunarMoonStart;      // true Moon positions during that eclipse
    simd_float3 lunarMoonMid;
    simd_float3 lunarMoonEnd;

    float cloudRotation;
    float cloudOpacity;
    float liveClouds;                // 1 while the clouds are NASA's picture, a map like the others
    float showTerminator;
    float showAurora;

    simd_float3 station;             // the space station
    float orbitTurn;                 // radians

    float moonOutline;               // strength of the outline near new Moon
    float sunRadius;                 // Earth radii
    float moonRadius;
    float earthShadowRadius;
    float sunSceneDistance;
    float sunSceneSize;
};

struct LineStyle {
    simd_float4 color;
    float width;                     // pixels
};

#endif
