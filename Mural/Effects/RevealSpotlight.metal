#include <metal_stdlib>

using namespace metal;

/// O véu do foco de luz ao chegar a um cartão pela busca: escurece de leve a janela inteira e abre um recorte suave em volta do
/// cartão alvo. `target` é o quadro do cartão (x, y, largura, altura) em pontos da view; a distância vem de um retângulo de cantos
/// arredondados, e o escurecimento sobe de 0 (na borda do recorte) a `dim` (a `feather` pontos dela), com a curva suave de
/// `smoothstep`. `dim` já leva o envelope de entrada e saída da animação (0 em repouso).
/// `shade` é a cor do mural no tema (opaca): o véu é um quarto dela, uma sombra do próprio tema e não um preto seco. Sai
/// pré-multiplicado, como o `colorEffect` espera, e a cor de entrada é ignorada.
[[ stitchable ]] half4 muralRevealSpotlight(
    float2 position, half4 color, float4 target, float radius, float feather, float dim, half4 shade
) {
    float2 halfSize = target.zw * 0.5;
    float2 center = target.xy + halfSize;
    float r = min(radius, min(halfSize.x, halfSize.y));
    float2 q = abs(position - center) - halfSize + r;
    float distance = length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
    float t = clamp(distance / max(feather, 1.0), 0.0, 1.0);
    half alpha = half(dim * t * t * (3.0 - 2.0 * t));
    return half4(shade.rgb * 0.25h * alpha, alpha);
}
