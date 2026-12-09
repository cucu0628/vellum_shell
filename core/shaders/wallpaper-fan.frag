#version 440
// Hatterkep-atmenet: az uj kep festekminta-legyezokent nyilik ki a regi folott,
// ugyanabbol a csapbol, mint a valaszto legyezoje (lent kozepen).
//
// A lapok balrol, egymasra csukva indulnak, es egyutt nyilnak jobbra; kozben
// a csaptol kifele is novekszenek. Minden lap a sajat, elforgatott szeletet
// viszi az uj kepbol, igy nyitas kozben a szeletek nem illeszkednek -- csak a
// helyukre erve allnak ossze egy keppe. A lapok kozti varratok es a legyezo
// arnyeka a regi kepen a vegere eltunik, igy 1-nel pontosan az uj kep latszik.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float aspect;
    float seed;
    // A csap helye uv-ben.
    vec2 origin;
    // A ket kep sajat aranya: az Image textura a teljes kep, a
    // PreserveAspectCrop vagast itt kell elvegezni.
    float fromAspect;
    float toAspect;
    // Egy kepernyopixel a magassaghoz merten: az elek simitasahoz.
    float texel;
};

layout(binding = 1) uniform sampler2D fromTexture;
layout(binding = 2) uniform sampler2D toTexture;

const int BLADES = 12;
// A legyezo fel-nyilasszoge: a vizszintesnel kicsit tobb, hogy a csap alatti
// also sav is a lapok ala keruljon.
const float SPAN = 1.92;
const float SEAM_SHADOW = 0.018;
const float FAN_SHADOW = 0.06;

// PreserveAspectCrop kozepre igazitva, plusz egy kozeppontos nagyitas.
vec2 cover(vec2 uv, float imageAspect, float scale) {
    vec2 centered = (uv - 0.5) / scale;
    if (imageAspect > aspect) centered.x *= aspect / imageAspect;
    else centered.y *= imageAspect / aspect;
    return centered + 0.5;
}

// Tukrozo ismetles: az elforgatott szelet a kepen kivulre is eshet.
vec2 mirror(vec2 uv) {
    return 1.0 - abs(1.0 - mod(uv, 2.0));
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 scaleVec = vec2(aspect, 1.0);
    vec2 delta = (uv - origin) * scaleVec;
    float r = length(delta);
    // 0 = felfele, pozitiv = jobbra.
    float theta = atan(delta.x, -delta.y);
    float clamped = clamp(theta, -SPAN, SPAN);

    float maxR = 0.0;
    maxR = max(maxR, length((vec2(0.0, 0.0) - origin) * scaleVec));
    maxR = max(maxR, length((vec2(1.0, 0.0) - origin) * scaleVec));
    maxR = max(maxR, length((vec2(0.0, 1.0) - origin) * scaleVec));
    maxR = max(maxR, length((vec2(1.0, 1.0) - origin) * scaleVec));

    // Nyilas: a lapok bal elei az egymasra csukott allapotbol a vegleges
    // helyukre. Noves: a lapok hossza a csaptol, ket harmadnal mar teljes.
    float open = progress;
    float growT = clamp(progress * 1.5, 0.0, 1.0);
    float grow = 1.0 - pow(1.0 - growT, 3.0);
    float bladeLength = grow * maxR * 1.02;
    float width = 2.0 * SPAN / float(BLADES);
    float step = width * open;
    float feather = texel * 1.5;

    // A legfelso lap, amely a pixelt szogben fedi: a bal elek novekvoek, ezert
    // ez a legnagyobb `i`, amelynek bal ele meg a pixel elott van.
    int top = BLADES - 1;
    if (step > 1e-5) top = min(BLADES - 1, int(floor((clamped + SPAN) / step)));

    int blade = -1;
    float coverage = 0.0;
    float bladeLeft = 0.0;
    for (int k = 0; k < 4; k++) {
        int i = top - k;
        if (i < 0) break;
        float left = -SPAN + float(i) * step;
        float right = left + width;
        float axis = left + width * 0.5;
        float along = r * cos(theta - axis);
        // Csak a vezeto lap oldala szabad; a tobbiet a felettuk levo takarja,
        // ott nem a regi kep fele kell simitani, csak kemenyen vagni.
        if (i < BLADES - 1 && clamped > right) continue;
        float sideRoom = i == BLADES - 1 ? r * (right - clamped) : 1.0;
        float endRoom = bladeLength - along;
        float alpha = smoothstep(-feather, feather, min(sideRoom, endRoom));
        if (alpha > 0.0) {
            blade = i;
            coverage = alpha;
            bladeLeft = left;
            break;
        }
    }

    vec4 fromColor = texture(fromTexture, cover(uv, fromAspect, 1.0 + 0.02 * progress));
    float settle = 1.0 - smoothstep(0.72, 1.0, progress);
    float appear = smoothstep(0.0, 0.06, progress);

    // A legyezo arnyeka a regi kepen: a vezeto el es a lapvegek mogott.
    float lead = -SPAN + float(BLADES - 1) * step + width;
    float outside = clamped > lead
        ? r * (clamped - lead)
        : max(0.0, r * cos(theta - (-SPAN + float(top) * step + width * 0.5)) - bladeLength);
    float fanShade = (1.0 - smoothstep(0.0, FAN_SHADOW, outside)) * 0.38 * settle * appear;
    fromColor.rgb *= 1.0 - fanShade - 0.08 * settle * appear * progress;

    if (blade < 0) {
        fragColor = fromColor * qt_Opacity;
        return;
    }

    // A lap a vegleges helyehez kepest meg ennyivel van balra: a szeletet is
    // ennyivel forgatjuk, hogy a lappal egyutt forduljon a helyere.
    float lag = float(blade) * width * (1.0 - open);
    float sourceAngle = theta + lag;
    vec2 source = origin + vec2(sin(sourceAngle), -cos(sourceAngle)) * r / scaleVec;
    vec4 toColor = texture(toTexture, mirror(cover(source, toAspect, 1.0)));

    // Varrat: a felette levo lap arnyeka, es egy kis melyseg az also lapokon.
    float shade = 0.0;
    if (blade < BLADES - 1) {
        float nextLeft = bladeLeft + step;
        float gap = r * (nextLeft - clamped);
        shade += (1.0 - smoothstep(0.0, SEAM_SHADOW, gap)) * 0.42;
    }
    shade += 0.16 * float(BLADES - 1 - blade) / float(BLADES - 1);
    toColor.rgb *= 1.0 - shade * settle;

    fragColor = mix(fromColor, toColor, coverage) * qt_Opacity;
}
