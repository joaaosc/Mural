#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>

using namespace metal;

/// Uma faixa de luz que cruza a capa do livro uma vez, da esquerda para a direita, quando o ponteiro pousa no cartão. `progress` vai de 0
/// a 1; fora disso o filtro fica desligado (`isEnabled`). A faixa é inclinada (mais adiantada no alto) e some nas pontas do tempo, no
/// máximo 16 % de branco. A cor é pré-multiplicada: o resultado nunca passa do alfa, e a sombra e os cantos arredondados do livro ficam
/// como estão.
[[ stitchable ]] half4 muralBookGlint(float2 position, half4 color, float2 size, float progress) {
    float2 unit = position / max(size, float2(1.0));
    float along = unit.x + 0.35 * unit.y;
    float center = -0.25 + progress * 1.85;
    float band = 1.0 - smoothstep(0.0, 0.14, abs(along - center));
    float amount = 0.16 * band * sin(progress * M_PI_F);
    color.rgb = mix(color.rgb, half3(color.a), half(amount));
    return color;
}
