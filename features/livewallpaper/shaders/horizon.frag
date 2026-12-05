#version 440
#extension GL_GOOGLE_include_directive : require
// Elo hatter: horizont. Esti egbolt a tema hattereibol az akcentus fele, a
// horizonton egy nap, ami a basszusra lelegzik, folotte ritka, nyugodt
// csillagok. Elol harom hegyvonulat: a gerincuk a zaj, a
// magassaguk a hangkep (mely hangok kozepen). A hatso, parasabb vonulat a
// lassan simitott spektrumot koveti, az elulso, sotet vonulat a gyorsat, igy
// a hang "visszhangkent" fut hatrafele. Csendben is all a taj, csak nyugodt.

#include "common.glsl"

const float HORIZON = 0.34;

float spectrumAt(float m, float layer) {
    float p = pow(max(m, 0.0), 0.8) * float(BANDS - 1);
    float slow = slowSpectrum(p) * 0.5 + (slowSpectrum(p - 2.5) + slowSpectrum(p + 2.5)) * 0.25;
    float fast = fastSpectrum(p) * 0.5 + (fastSpectrum(p - 1.5) + fastSpectrum(p + 1.5)) * 0.25;
    return mix(slow, fast, layer / 2.0);
}

float ridgeHeight(float x, float m, float layer) {
    float drift = time * 0.004 * (layer + 1.0);
    float ridge = fbm(vec2(x * aspect * (1.1 + layer * 0.7) + layer * 13.7 + drift, layer * 3.3));
    float base = HORIZON - 0.035 - layer * 0.085;
    float music = spectrumAt(m, layer) * presence;
    return base + (ridge - 0.35) * (0.1 + layer * 0.035) + music * (0.11 + layer * 0.04);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float y = 1.0 - uv.y;
    float x = uv.x;
    float m = mirrored(x);

    // Egbolt: felul a hatter szine, a horizont fele az akcentusba hajlik.
    float sky = smoothstep(1.0, HORIZON, y);
    vec3 color = mix(bgColor.rgb * 0.75, mix(bgColor.rgb, accentColor.rgb, 0.42), pow(sky, 2.2));
    float horizonGlow = exp(-max(y - HORIZON, 0.0) * 7.0);
    color += accentColor.rgb * horizonGlow * (0.12 + 0.12 * bass + 0.1 * kick);

    // Csillagok a felso egen: ritkak, kulonbozo fenyesek, es nagyreszt
    // nyugodtan egnek. Csak nehany lelegzik nagyon lassan; a zene nem
    // villogtatja oket, csak az osszhangerovel egyutt kicsit felfenyesednek.
    vec2 starCell = floor(vec2(x * aspect, y) * 90.0);
    float starSeed = hash(starCell);
    if (starSeed > 0.992 && y > HORIZON + 0.12) {
        float variant = fract(starSeed * 137.0);
        vec2 local = fract(vec2(x * aspect, y) * 90.0) - 0.5;
        local -= (vec2(fract(starSeed * 53.0), fract(starSeed * 91.0)) - 0.5) * 0.5;
        float breathe = variant > 0.8
            ? 0.75 + 0.25 * sin(time * (0.25 + variant * 0.2) + starSeed * 60.0)
            : 1.0;
        float brightness = mix(0.18, 0.6, variant) * breathe * (1.0 + 0.3 * presence);
        float star = exp(-dot(local, local) * mix(90.0, 50.0, variant)) * brightness;
        color += fgColor.rgb * star * smoothstep(HORIZON + 0.12, 0.7, y);
    }

    // Nap a horizonton: a basszusra lelegzik, az utesre felvillan.
    vec2 sunCentre = vec2(0.5, HORIZON + 0.07);
    float sunRadius = 0.12 * (1.0 + 0.07 * bass + 0.04 * kick);
    float sunDistance = length(vec2((x - sunCentre.x) * aspect, y - sunCentre.y));
    vec3 sunColor = mix(accentColor.rgb, fgColor.rgb, 0.45);
    color += sunColor * exp(-max(sunDistance - sunRadius, 0.0) * 9.0) * (0.18 + 0.14 * bass);
    float disc = 1.0 - smoothstep(sunRadius - 1.5 / pixelHeight, sunRadius + 1.5 / pixelHeight, sunDistance);
    float discShade = mix(1.0, 0.82, smoothstep(sunCentre.y + sunRadius, sunCentre.y - sunRadius, y));
    color = mix(color, sunColor * discShade * (1.0 + 0.15 * kick), disc);

    // Hegyvonulatok hatulrol elore; a hatsok parasabbak, vilagosabbak.
    for (int i = 0; i < 3; i++) {
        float layer = float(i);
        float h = ridgeHeight(x, m, layer);
        float aa = 1.2 / pixelHeight;
        float inside = 1.0 - smoothstep(h - aa, h + aa, y);
        float haze = 1.0 - layer / 2.0;
        vec3 rock = mix(bgColor.rgb * 0.45, mix(bgColor.rgb, accentColor.rgb, 0.38), haze * 0.85);
        // A vonulat lefele sotetedik, a teteje kap egy kis fenyt az egbol.
        float depth = clamp((h - y) / 0.18, 0.0, 1.0);
        rock *= mix(1.08, 0.78, depth);
        color = mix(color, rock, inside);

        // Az elulso gerincen vekony, vilagos perem.
        if (i == 2) {
            float px = (y - h) * pixelHeight;
            float rim = exp(-(px * px) / 2.5) * (0.25 + 0.45 * presence + 0.3 * kick);
            color += mix(accentColor.rgb, fgColor.rgb, 0.3) * rim;
        }
    }

    fragColor = vec4(color + dither(uv), 1.0) * qt_Opacity;
}
