#version 440
// Hatterkep-atmenet: az uj kep festekminta-legyezokent nyilik ki a regi folott,
// ugyanabbol a csapbol, mint a valaszto legyezoje (lent kozepen).
//
// Indulaskor egyetlen, fuggolegesen allo lap latszik -- a valasztoban ez a
// kijelolt lap. Alatta a tobbi lap egymasra csukva fekszik, es a kozepsobol
// ket iranyba, szimmetrikusan nyilnak szet, kozben a csaptol kifele novekszenek.
// Minden lap a sajat szeletet viszi az uj kepbol, a vegleges helyehez kepest
// elforgatva, igy a szeletek csak a helyukre erve allnak ossze egy keppe. A
// varratok es a legyezo arnyeka a vegere eltunik: 1-nel pontosan az uj kep
// latszik (`toShade`-del sotetitve).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float aspect;
    // A csap helye uv-ben.
    vec2 origin;
    // A ket kep sajat aranya: az Image textura a teljes kep, a
    // PreserveAspectCrop vagast itt kell elvegezni. Mar kepernyo-aranyu
    // texturanal (ShaderEffectSource) ez maga az `aspect`.
    float fromAspect;
    float toAspect;
    // Egy kepernyopixel a magassaghoz merten: az elek simitasahoz.
    float texel;
    // A kozepso lap hossza indulaskor, a magassaghoz merten. A valaszto a
    // kijelolt lap hosszat adja, hogy a ket legyezo egymasba erjen.
    float startLength;
    // Az uj kep vegso sotetitese (0 = valtozatlan).
    float toShade;
};

layout(binding = 1) uniform sampler2D fromTexture;
layout(binding = 2) uniform sampler2D toTexture;

// Paratlan: a kozepso lap all fuggolegesen. A lapszelesseg (2 * SPAN / BLADES)
// nagyjabol a valaszto lapjaival egyezik.
const int BLADES = 27;
const int CENTER = 13;
// A legyezo fel-nyilasszoge: egeszen lefele, hogy a csap alatti also savot is
// lapok fedjek, ne csak az utolso kepkocka.
const float SPAN = 3.14159265;
const float SEAM_SHADOW = 0.018;
const float FAN_SHADOW = 0.06;
const float END_SHADOW = 0.025;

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
    // 0 = felfele, pozitiv = jobbra. A legyezo szimmetrikus, ezert a lapokat
    // az elojel nelkuli szoggel keressuk.
    float theta = atan(delta.x, -delta.y);
    float side = theta < 0.0 ? -1.0 : 1.0;
    float at = min(abs(theta), SPAN);

    float maxR = 0.0;
    maxR = max(maxR, length((vec2(0.0, 0.0) - origin) * scaleVec));
    maxR = max(maxR, length((vec2(1.0, 0.0) - origin) * scaleVec));
    maxR = max(maxR, length((vec2(0.0, 1.0) - origin) * scaleVec));
    maxR = max(maxR, length((vec2(1.0, 1.0) - origin) * scaleVec));

    // Nyilas: a lapok tengelye a kozeprol a vegleges helyere. Noves: a hossz
    // a kezdo hosszrol a legtavolabbi sarokig, ket harmadnal mar teljes.
    // A nyilas valamivel a vege elott kesz, igy a csap alatti sav is a lapok
    // alatt jelenik meg; utana mar csak a varratok simulnak el.
    float openT = clamp(progress / 0.88, 0.0, 1.0);
    float open = 1.0 - (1.0 - openT) * (1.0 - openT);
    float growT = clamp(progress * 1.5, 0.0, 1.0);
    float grow = 1.0 - pow(1.0 - growT, 3.0);
    float bladeLength = mix(startLength, maxR * 1.02, grow);
    float width = 2.0 * SPAN / float(BLADES);
    float halfWidth = width * 0.5;
    float step = width * open;
    float feather = texel * 1.5;
    // A legyezo kulso ele ezen az oldalon.
    float lead = float(CENTER) * step + halfWidth;

    // A kozephez legkozelebbi (tehat legfelso) lap, amelynek kulso ele mar
    // eleri a pixelt. A kozepso lap van felul, kifele egyre lejjebb.
    int nearest = 0;
    if (at > halfWidth) nearest = step > 1e-5 ? int(ceil((at - halfWidth) / step)) : CENTER + 1;

    int blade = -1;
    float coverage = 0.0;
    for (int k = 0; k < 3; k++) {
        int m = nearest + k;
        if (m > CENTER) break;
        float axis = float(m) * step;
        if (at < axis - halfWidth) break;
        float along = r * cos(abs(theta) - axis);
        float room = min(r * (lead - at), bladeLength - along);
        float alpha = smoothstep(-feather, feather, room);
        if (alpha > 0.0) {
            blade = m;
            coverage = alpha;
            break;
        }
    }

    vec4 fromColor = texture(fromTexture, cover(uv, fromAspect, 1.0 + 0.02 * progress));
    float settle = 1.0 - smoothstep(0.72, 1.0, progress);
    float appear = smoothstep(0.0, 0.06, progress);

    // A legyezo arnyeka a regi kepen: a kulso el es a lapvegek mogott.
    int endBlade = min(nearest, CENTER);
    // A lapvegek mogotti arnyek keskenyebb es halvanyabb, hogy a kepernyo
    // szelen ne rajzoljon sotet savot.
    float sideGap = r * (at - lead);
    float endGap = r * cos(abs(theta) - float(endBlade) * step) - bladeLength;
    float fanShade = at > lead
        ? (1.0 - smoothstep(0.0, FAN_SHADOW, sideGap)) * 0.38
        : (1.0 - smoothstep(0.0, END_SHADOW, max(0.0, endGap))) * 0.22;
    fanShade *= settle * appear;
    fromColor.rgb *= 1.0 - fanShade - 0.08 * settle * appear * progress;

    if (blade < 0) {
        fragColor = fromColor * qt_Opacity;
        return;
    }

    // A lap meg ennyivel van a kozep fele a vegleges helyehez kepest: a
    // szeletet is ennyivel forgatjuk, hogy a lappal egyutt forduljon a helyere.
    float lag = side * float(blade) * (width - step);
    float sourceAngle = theta + lag;
    vec2 source = origin + vec2(sin(sourceAngle), -cos(sourceAngle)) * r / scaleVec;
    vec4 toColor = texture(toTexture, mirror(cover(source, toAspect, 1.0)));

    // Varrat: a felette (beljebb) fekvo lap arnyeka, es egy kis melyseg a
    // kifele egyre lejjebb fekvo lapokon.
    float shade = 0.0;
    if (blade > 0) {
        float innerEdge = float(blade - 1) * step + halfWidth;
        float gap = r * (at - innerEdge);
        shade += (1.0 - smoothstep(0.0, SEAM_SHADOW, gap)) * 0.42;
    }
    shade += 0.16 * float(blade) / float(CENTER);
    toColor.rgb *= (1.0 - shade * settle) * (1.0 - toShade);

    fragColor = mix(fromColor, toColor, coverage) * qt_Opacity;
}
