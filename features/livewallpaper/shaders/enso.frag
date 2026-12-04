#version 440
#extension GL_GOOGLE_include_directive : require
// Elo hatter: enso. Kozepen a Vellum jel, korulotte egy ecsetvonasos, nyitott
// kor -- ugyanaz a mozdulat, mint az inditokepernyon. A kor vastagsaga a
// hangkep: alul a mely, felul a magas hangok, a ket oldalon tukrozve. A jel es
// a mogotte levo feny a basszusra lelegzik, az utes felfenyesiti a vonast.
// Csendben az egesz all, csak a kor fordul lassan.

#include "common.glsl"

layout(binding = 1) uniform sampler2D logoMask;

const float PI = 3.14159265;
const float TAU = 6.28318531;
const float RADIUS = 0.27;
// A splash enso-ja: -70 fokrol indul, 318 fokot fut (kepernyon orajarasra).
const float SWEEP = 318.0 / 360.0;

// A hangkep a kor menten: 0 alul, 1 felul, a ket oldal tukrozott. Szeles
// atlag, foleg a lassu spektrumbol: a kor egeszeben lelegzik, nem dudorodik.
float ringSpectrum(float angle) {
    float fromBottom = abs(atan(cos(angle), -sin(angle))) / PI;
    float p = pow(fromBottom, 0.85) * float(BANDS - 1);
    float slow = slowSpectrum(p) * 0.4 + (slowSpectrum(p - 3.0) + slowSpectrum(p + 3.0)) * 0.2
        + (slowSpectrum(p - 6.0) + slowSpectrum(p + 6.0)) * 0.1;
    float fast = fastSpectrum(p) * 0.4 + (fastSpectrum(p - 3.0) + fastSpectrum(p + 3.0)) * 0.3;
    return mix(slow, fast, 0.3);
}

// Egy ecsetvonas fedese: `start` fokrol orajarasra `sweep` hosszan. Az eleje
// kerek fej, a vonas vegig vekonyodik, a vege kiszarad: a sorte szalai a vonas
// iranyaban futnak, es a vegen egyre tobb koztuk a res.
float brush(vec2 p, float radius, float width, float start, float sweep, float seed, float music) {
    float angle = atan(p.y, p.x);
    float t = fract((start - angle) / TAU);
    float r = length(p);

    float head = sqrt(smoothstep(0.0, 0.03, t));
    float tail = smoothstep(sweep, sweep - 0.18, t);
    float shape = head * tail * mix(1.15, 0.55, t / sweep);
    // A zene a vonassal aranyosan vastagit, igy a fej es a vege is kerek marad;
    // kifele no, a belso el nyugodt.
    float w = (width + music) * shape;
    float rough = (valueNoise(vec2(t * 120.0, seed)) - 0.5) * 0.0025;
    float inner = radius - width * shape * 0.5 + rough;
    float outer = inner + w - rough * 0.5;
    float aa = 1.2 / pixelHeight;
    float body = smoothstep(inner - aa, inner + aa, r) * (1.0 - smoothstep(outer - aa, outer + aa, r));

    float across = clamp((r - inner) / max(outer - inner, 1e-4), 0.0, 1.0);
    float bristles = valueNoise(vec2(t * 34.0, across * 30.0 + seed)) * 0.6
        + valueNoise(vec2(t * 90.0, across * 64.0 + seed + 3.0)) * 0.4;
    // Kiszaradas: a vonas vege fele, es a szelein elobb, mint a kozepen.
    float edge = abs(across - 0.5) * 2.0;
    float dry = smoothstep(0.55 * sweep, sweep, t) * (0.5 + 0.25 * edge);
    float soft = 0.06 + 0.04 * (1.0 - dry);
    return body * smoothstep(dry - soft, dry + soft, bristles) * step(t, sweep);
}

float logoAt(vec2 p, float size) {
    vec2 lu = vec2(p.x, -p.y) / size + 0.5;
    if (any(lessThan(lu, vec2(0.0))) || any(greaterThan(lu, vec2(1.0))))
        return 0.0;
    return texture(logoMask, lu).a;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, 0.5 - uv.y);
    float r = length(p);

    // Papir: a hatter szine, nagyon finom, allo rostokkal.
    vec3 color = bgColor.rgb * 0.8;
    color *= 0.97 + 0.06 * fbm(p * vec2(3.0, 14.0) + 4.0);

    // Fenyudvar a jel mogott.
    color += accentColor.rgb * exp(-r * 4.2) * (0.07 + 0.08 * presence + 0.12 * bass);

    // Az enso egyetlen vonasa; lassan fordul, a zene szerint lelegzik.
    float spin = time * 0.015;
    float start = radians(70.0) + spin;
    float music = ringSpectrum(atan(p.y, p.x) - spin) * presence * 0.05;
    float width = 0.024 * (1.0 + 0.12 * bass);
    float stroke = brush(p, RADIUS, width, start, SWEEP, 0.0, music);
    vec3 inkColor = mix(accentColor.rgb, fgColor.rgb, 0.3) * (1.0 + 0.2 * kick);
    color = mix(color, inkColor, stroke);

    // A jel: a basszusra kicsit megemelkedik, alatta puha arnyek.
    float size = RADIUS / 0.95 * (1.0 + 0.03 * bass + 0.02 * kick);
    vec2 lifted = p - vec2(0.0, 0.004 * bass);
    float shadow = 0.0;
    for (int i = 0; i < 5; i++) {
        vec2 o = vec2(0.006, -0.012) + vec2(float(i - 2) * 0.003, float((i * 3) % 5 - 2) * 0.003);
        shadow += logoAt(lifted - o, size);
    }
    color *= 1.0 - 0.35 * shadow / 5.0;

    float mark = logoAt(lifted, size);
    float lightUp = mark - logoAt(lifted + vec2(0.003, -0.004), size);
    // Lassan athalado fenycsik a jelen.
    float sweepPos = fract(time * 0.035) * 3.0 - 1.0;
    float sheen = exp(-pow((p.x + p.y) / size - sweepPos, 2.0) * 18.0) * 0.18;
    vec3 markColor = mix(fgColor.rgb, accentColor.rgb, 0.12 + 0.2 * smoothstep(0.3, -0.3, p.y / size));
    markColor *= 1.0 + 0.2 * clamp(lightUp, 0.0, 1.0) + sheen + 0.15 * kick;
    color = mix(color, markColor, mark);

    // Lagy sotetedes a szeleken.
    float vignette = smoothstep(1.25, 0.3, length(p * vec2(0.75, 1.0)));
    color *= mix(0.62, 1.0, vignette);

    fragColor = vec4(color + dither(uv), 1.0) * qt_Opacity;
}
