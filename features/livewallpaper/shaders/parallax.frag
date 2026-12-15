#version 440
#extension GL_GOOGLE_include_directive : require
#define PARALLAX
#include "common.glsl"

// Kodbe veszo hegyvonulatok. A kozelebbi retegek nagyobbat mozdulnak.
// A koordinatak egysege a kepernyo magassaga, igy a hold mindig kor.
float ridge(float x, float seed) {
    return 0.13 * valueNoise(vec2(x * 3.0, seed))
         + 0.04 * valueNoise(vec2(x * 11.0, seed))
         + 0.009 * valueNoise(vec2(x * 47.0, seed));
}

// Egy sor fenyo: cellankent mas magassag es agallas.
float pines(vec2 p, float scale, float seed, float aa) {
    float cell = p.x / scale;
    float r = hash(vec2(floor(cell), seed));
    float h = scale * (1.1 + 1.65 * r);
    float t = (p.y + h) / (h + scale * 0.35);
    float branch = fract(t * 7.0 + r);
    float span = scale * t * (0.25 + 0.23 * branch);
    float d = abs(fract(cell) - 0.5) * scale - span;
    return 1.0 - smoothstep(-aa, aa, max(d, -t * h));
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, uv.y);
    vec2 drift = pan * vec2(0.026 * min(aspect, 1.6), 0.021);
    float aa = 1.0 / pixelHeight;
    vec3 ink = bgColor.rgb;
    vec3 mist = mix(accentColor.rgb, fgColor.rgb, 0.48);
    vec3 sky = mix(ink, mist, 0.16 + 0.73 * smoothstep(0.0, 0.62, p.y));
    float moon = length(p + drift * 0.05 - vec2(0.15 * aspect, 0.32));
    sky = mix(sky, accentColor.rgb, 0.33 * exp(-5.0 * moon));
    sky = mix(sky, fgColor.rgb, 1.0 - smoothstep(0.084 - aa, 0.084 + aa, moon));

    vec3 col = sky;
    for (int i = 0; i < 5; i++) {
        float layer = float(i);
        float depth = (layer + 1.0) / 5.0;
        vec2 q = p + drift * depth * depth;
        float seed = 12.3 + layer * 7.7;
        float slope = 0.065 * sin(q.x * 4.0 + seed);
        float y = q.y - (0.49 + layer * 0.112 + slope - ridge(q.x, seed));
        float cover = smoothstep(-aa, aa, y);
        if (i >= 2 && y < aa && y > -0.22) {
            float scale = 0.012 * exp2(layer - 2.0);
            cover = max(cover, pines(vec2(q.x, y), scale, seed, aa));
            cover = max(cover, pines(vec2(q.x + 0.31, y), scale * 0.67, seed + 1.0, aa));
        }
        float fog = smoothstep(0.0, 0.20, y) * (1.0 - depth);
        vec3 rock = mix(ink, accentColor.rgb, 0.65 * (1.0 - depth));
        col = mix(col, mix(rock, mist, 0.42 * fog), cover);
    }
    fragColor = vec4(col + dither(uv) * 3.0, 1.0) * qt_Opacity;
}
