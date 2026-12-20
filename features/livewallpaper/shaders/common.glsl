// Az elo hatterek kozos resze: a uniform-blokk (minden jelenetnel azonos, igy
// a LiveWallpaper.qml egyetlen ShaderEffecttel tolti), a savok elerese es a
// zaj. A savok 0..1 kozottiek; a `b` a gyors, az `s` a lassan simitott spektrum.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
    vec4 b4;
    vec4 b5;
    vec4 b6;
    vec4 b7;
    vec4 s0;
    vec4 s1;
    vec4 s2;
    vec4 s3;
    vec4 s4;
    vec4 s5;
    vec4 s6;
    vec4 s7;
    float aspect;
    float pixelHeight;
    float time;
    float bass;
    float mid;
    float high;
    float kick;
    float presence;
    vec4 bgColor;
    vec4 fgColor;
    vec4 accentColor;
#ifdef PARALLAX
    vec2 pan;
#endif
};

const int BANDS = 32;

float pick(vec4 g0, vec4 g1, vec4 g2, vec4 g3, vec4 g4, vec4 g5, vec4 g6, vec4 g7, int index) {
    int i = clamp(index, 0, BANDS - 1);
    int v = i / 4;
    int c = i - v * 4;
    vec4 group = v == 0 ? g0 : v == 1 ? g1 : v == 2 ? g2 : v == 3 ? g3
        : v == 4 ? g4 : v == 5 ? g5 : v == 6 ? g6 : g7;
    return group[c];
}

float fastBand(int i) { return pick(b0, b1, b2, b3, b4, b5, b6, b7, i); }
float slowBand(int i) { return pick(s0, s1, s2, s3, s4, s5, s6, s7, i); }

// Folytonos spektrum egy 0..31 kozotti helyen, lagy atmenettel.
float fastSpectrum(float position) {
    float p = clamp(position, 0.0, float(BANDS - 1));
    int i = int(floor(p));
    return mix(fastBand(i), fastBand(i + 1), smoothstep(0.0, 1.0, p - float(i)));
}

float slowSpectrum(float position) {
    float p = clamp(position, 0.0, float(BANDS - 1));
    int i = int(floor(p));
    return mix(slowBand(i), slowBand(i + 1), smoothstep(0.0, 1.0, p - float(i)));
}

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
        mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
    float sum = 0.0;
    float amplitude = 0.5;
    for (int octave = 0; octave < 5; octave++) {
        sum += amplitude * valueNoise(p);
        p = p * 2.03 + vec2(17.1, 9.2);
        amplitude *= 0.5;
    }
    return sum;
}

// Finom, allo szemcse a savosodas (banding) ellen a sima szinatmeneteken.
float dither(vec2 uv) {
    return (hash(uv * vec2(pixelHeight * aspect, pixelHeight)) - 0.5) / 255.0;
}

// Tukrozott vizszintes hely: 0 a kozepen, 1 a szeleken. A kozepen lekerekitett,
// kulonben a tukrozes ott tus csucsot (tobb jelenetnel tuskes artefaktot) adna.
float mirrored(float x) {
    float d = (x - 0.5) * 2.0;
    return sqrt(d * d + 0.0025) - 0.05;
}
