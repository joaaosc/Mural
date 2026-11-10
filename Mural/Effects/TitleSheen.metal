#include <metal_stdlib>

using namespace metal;

/// Uma passada de luz pelo título: uma faixa vertical e suave que anda da esquerda para a direita uma vez, de `progress` 0 a 1, e
/// puxa a cor das letras para `highlight` por onde passa (no máximo `strength` da mistura, no centro da faixa). `size` é o tamanho
/// do título, em pontos. Só as letras mudam: o filtro mistura a cor que já está no pixel e preserva o alfa, então nada brilha fora
/// das letras. `highlight` precisa ser opaca (alfa 1), porque é multiplicada só pelo alfa do pixel (a cor de entrada já vem
/// pré-multiplicada).
[[ stitchable ]] half4 muralTitleSheen(
    float2 position, half4 color, float2 size, float progress, float strength, half4 highlight
) {
    float x = position.x / max(size.x, 1.0);
    // A faixa entra antes da primeira letra e sai depois da última.
    float center = progress * 1.4 - 0.2;
    float band = 1.0 - smoothstep(0.0, 0.18, abs(x - center));
    color.rgb = mix(color.rgb, highlight.rgb * color.a, half(strength * band));
    return color;
}
