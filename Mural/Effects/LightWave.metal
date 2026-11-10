#include <metal_stdlib>

using namespace metal;

/// Uma onda de luz: um anel suave que nasce em `center` e cresce até `radius` (ou, com `inward` 1, nasce em `radius` e se fecha
/// em `center`), com um segundo anel mais fraco atrás e um clarão no centro (no começo, ao sair; no fim, ao fechar). `progress`
/// vai de 0 a 1 uma vez só. É um véu por cima da janela inteira: o alfa nunca passa de `strength`, `tone` é opaca e a saída é
/// pré-multiplicada, como o `colorEffect` espera (a cor de entrada é ignorada).
[[ stitchable ]] half4 muralLightWave(
    float2 position, half4 color, float2 center, float progress, float radius, float inward, float strength, half4 tone
) {
    float t = clamp(progress, 0.0, 1.0);
    bool closing = inward > 0.5;
    // Ao abrir o anel sai rápido e desacelera; ao fechar ele cai para o centro acelerando.
    float front = radius * (closing ? 1.0 - t * t : 1.0 - pow(1.0 - t, 2.5));
    float width = 14.0 + 22.0 * (front / max(radius, 1.0));
    float d = length(position - center);

    float ring = exp(-pow((d - front) / width, 2.0));
    // O segundo anel vem atrás do primeiro: por dentro ao abrir, por fora ao fechar.
    float trailing = front * (closing ? 1.22 : 0.78);
    float ring2 = 0.5 * exp(-pow((d - trailing) / (width * 1.25), 2.0));

    float fade = closing ? smoothstep(0.0, 0.2, t) * (1.0 - smoothstep(0.9, 1.0, t)) : pow(1.0 - t, 1.4);
    float flash = closing ? t * t * t * (1.0 - smoothstep(0.9, 1.0, t)) : (1.0 - t) * (1.0 - t);
    float glow = 0.8 * flash * exp(-pow(d / (0.22 * radius), 2.0));

    half alpha = half(clamp((ring + ring2) * fade + glow, 0.0, 1.0) * strength);
    return half4(tone.rgb * alpha, alpha);
}
