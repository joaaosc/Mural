#include <metal_stdlib>

using namespace metal;

/// A roda de cor do tema próprio: o matiz é o ângulo (0 graus no alto, crescendo no sentido horário) e a saturação é a
/// distância ao centro, de 0 (cinza, no centro) a `maximumSaturation` (na borda). A luminosidade HSL é fixa em `lightness`.
/// Fora do círculo o pixel fica transparente, e a borda leva um ponto de suavização. `size` é o tamanho da view, em pontos.
/// A cor sai pela mesma conta HSL de `PaletteRGB.hsl`, então a roda mostra o tom que o mural teria naquele ponto.
[[ stitchable ]] half4 muralThemeWheel(
    float2 position, half4 color, float2 size, float lightness, float maximumSaturation
) {
    float radius = max(0.5 * min(size.x, size.y), 1.0);
    float2 offset = position - 0.5 * size;
    float distanceFromCenter = length(offset);
    // Cobertura do pixel na borda do círculo: 1 por dentro, 0 por fora, com ponto de transição.
    float coverage = clamp(radius - distanceFromCenter + 0.5, 0.0, 1.0);
    if (coverage <= 0.0) {
        return half4(0.0);
    }

    float turns = atan2(offset.x, -offset.y) / (2.0 * M_PI_F);
    float hue = turns - floor(turns);
    float saturation = clamp(distanceFromCenter / radius, 0.0, 1.0) * maximumSaturation;

    // HSL para RGB: três rampas deslocadas de 120 graus, escaladas pela croma.
    float3 ramp = clamp(abs(fmod(hue * 6.0 + float3(0.0, 4.0, 2.0), float3(6.0)) - 3.0) - 1.0, 0.0, 1.0);
    float chroma = (1.0 - abs(2.0 * lightness - 1.0)) * saturation;
    float3 rgb = lightness + chroma * (ramp - 0.5);

    // Cor pré-multiplicada, como o `colorEffect` espera.
    return half4(half3(rgb) * half(coverage), half(coverage));
}
