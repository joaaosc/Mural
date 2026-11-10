#include <metal_stdlib>

using namespace metal;

static inline float paperLightHash(float2 cell) {
    return fract(sin(dot(cell, float2(127.1, 311.7))) * 43758.5453);
}

/// Ruído de valor suave (interpolação em S entre os quatro cantos da célula).
static inline float paperLightNoise(float2 p) {
    float2 cell = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = paperLightHash(cell);
    float b = paperLightHash(cell + float2(1.0, 0.0));
    float c = paperLightHash(cell + float2(0.0, 1.0));
    float d = paperLightHash(cell + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/// A luz de fundo do papel: manchas muito largas e muito lentas, como a luz de uma janela andando por uma mesa. É um véu
/// translúcido por cima do fundo do mural (e por baixo dos cartões): `tone` é opaca (mais escura que o papel no claro, quase
/// branca no escuro) e o alfa nunca passa de `strength`, que já leva o envelope de entrada e saída e o teto de ~3 % de variação de
/// luminância. `time` é o tempo, em segundos, desde que a luz começou a andar (não o relógio: o `float` perderia a precisão).
///
/// Duas camadas de ruído andam em sentidos diferentes (a luz "respira" sem repetir) e uma faixa diagonal larga dá a direção da
/// janela. Um pingo de ruído fixo no alfa (menos de 1/255) desfaz as faixas de quantização que um degradê tão fraco teria.
[[ stitchable ]] half4 muralPaperLight(float2 position, half4 color, float time, float strength, half4 tone) {
    float2 p = position / 900.0;
    float drift = time * 0.012;
    float broad = paperLightNoise(p + float2(drift, drift * 0.6));
    float fine = paperLightNoise(p * 2.3 + float2(-drift * 0.8, drift * 1.1) + 17.3);
    float band = 0.5 + 0.5 * sin((p.x * 0.8 + p.y * 1.2) * 3.0 + time * 0.05);
    float light = smoothstep(0.32, 0.78, (broad * 0.7 + fine * 0.3) * 0.75 + band * 0.25);
    float dither = (paperLightHash(position) - 0.5) / 255.0;
    half alpha = half(clamp(strength * light + dither * step(0.0001, strength), 0.0, 1.0));
    return half4(tone.rgb * alpha, alpha);
}
