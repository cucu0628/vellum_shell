#version 440
#extension GL_GOOGLE_include_directive : require
// Allo hatter: selyem. Negy, egymason atfedo szalag fut atlosan a kepen; a
// hatsok halvanyabbak, az elulso a legtelitettebb. Minden szalag a hossza
// menten csavarodik (a fenyes hajlat vandorol a ket szele kozott), es puha
// arnyekot vet az alatta levore. A szinek a temabol jonnek: a szalagok a
// hatter es az akcentus kozott, egy kis eloter-szinnel. Kivalasztaskor a
// szalagok egyszer lehullamzanak (a `time` -6-rol lassulva 0-ra fut), es a
// nyugalmi helyzetukben megallnak; utana, es alap hatterkent mindig, allnak,
// csak temavaltaskor rajzolodik ujra. A zenere nem reagal.

#include "common.glsl"

// Egy szalag szine es fedese. A `shade` a szalag alatt levo reszre eso arnyek.
vec4 ribbon(vec2 q, float i, vec3 base, vec3 lit, vec3 under, out float shade) {
    float x = q.x;
    float c = -0.32 + i * 0.16 + 0.11 * sin(x * (1.1 + 0.25 * i) + i * 1.7 - time * (0.16 + 0.03 * i))
        + 0.05 * sin(x * 2.3 - i + time * 0.22);
    float w = 0.075 + 0.045 * sin(x * (0.9 + 0.2 * i) + i * 2.4 - time * 0.12);
    float d = q.y - c;
    float across = d / w;
    float aa = 1.5 / pixelHeight / w;
    float inside = smoothstep(1.0 + aa, 1.0 - aa, abs(across));
    // Csavarodas: a fenyes hajlat a hossz menten vandorol a ket szel kozott.
    float twist = sin(x * (1.6 + 0.3 * i) + i * 0.9 - time * (0.25 + 0.04 * i));
    float fold = 0.5 + 0.5 * cos((across - twist * 0.8) * 1.4);
    float edgeLight = pow(clamp(1.0 - abs(across), 0.0, 1.0), 0.35);
    vec3 col = mix(under, lit, fold * edgeLight);
    col = mix(col, base, 0.15 * (1.0 - fold));
    shade = smoothstep(2.2, 0.8, abs((d + 0.035) / w)) * (1.0 - inside);
    return vec4(col, inside);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, 0.5 - uv.y);
    vec3 bg = bgColor.rgb;
    vec3 color = mix(bg * 0.7, bg * 0.95, smoothstep(-0.6, 0.6, p.y - p.x * 0.3));
    color += accentColor.rgb * 0.06 * exp(-length(p - vec2(0.55, -0.35)) * 2.0);

    float ang = -0.38;
    mat2 rot = mat2(cos(ang), sin(ang), -sin(ang), cos(ang));
    vec2 q = rot * p;
    for (int k = 0; k < 4; k++) {
        float i = float(k);
        float depth = i / 3.0;
        vec3 lit = mix(mix(bg, accentColor.rgb, 0.35 + 0.35 * depth), fgColor.rgb, 0.12 + 0.1 * depth);
        vec3 under = mix(bg * 0.55, accentColor.rgb * 0.45, 0.3 + 0.3 * depth);
        float shade;
        vec4 r = ribbon(q, i, bg, lit, under, shade);
        color *= 1.0 - 0.35 * shade;
        color = mix(color, r.rgb, r.a * mix(0.55, 0.95, depth));
    }
    float vignette = smoothstep(1.3, 0.25, length(p * vec2(0.72, 1.0)));
    color *= mix(0.6, 1.0, vignette);
    fragColor = vec4(color + dither(uv), 1.0) * qt_Opacity;
}
