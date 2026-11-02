#include <metal_stdlib>

using namespace metal;

/// Revela a camada a partir de uma das bordas, com uma borda suave que anda no sentido de `direction`.
/// `direction` é um vetor unitário num dos eixos: (1, 0) revela da esquerda para a direita, (-1, 0) da direita para a
/// esquerda, (0, 1) de cima para baixo e (0, -1) de baixo para cima. `size` é o tamanho da camada e `feather`, a largura
/// da borda suave, ambos em pontos. `progress` vai de 0 (nada visível) a 1 (tudo visível).
[[ stitchable ]] half4 muralPeekReveal(float2 position, half4 color, float2 size, float2 direction, float feather, float progress) {
    // A borda de onde a revelação parte: a esquerda (ou o topo) quando o vetor é positivo; a direita (ou a base) quando é negativo.
    float2 start = float2(direction.x < 0 ? size.x : 0, direction.y < 0 ? size.y : 0);
    float travelled = dot(position - start, direction);
    float extent = abs(dot(size, direction));
    float edge = mix(-feather, extent, progress);
    float visibility = 1.0 - smoothstep(edge, edge + feather, travelled);
    return color * half(visibility);
}
