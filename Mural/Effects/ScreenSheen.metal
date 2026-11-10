#include <metal_stdlib>

using namespace metal;

/// A passada de luz de uma tela que acabou de assentar (folha, painel, popover): uma faixa larga e suave, com um fio mais nítido na
/// frente, que cruza a tela uma vez na diagonal (de cima à esquerda para baixo à direita), com `progress` de 0 a 1. A faixa entra
/// antes de aparecer e sai depois de passar, então não há corte. O resultado é multiplicado pelo alfa do que já está na camada (a
/// forma da tela, preenchida): a luz nunca passa dos cantos.
///
/// `isDark` é 1 no escuro e 0 no claro. `tint` é a cor de destaque (opaca): no escuro a luz é um branco levemente tingido por ela; no
/// claro, onde branco sobre uma folha clara não se vê, é a própria cor de destaque, bem fraca.
[[ stitchable ]] half4 muralScreenSheen(
    float2 position, half4 color, float2 size, float progress, float isDark, half4 tint
) {
    float2 direction = normalize(float2(0.82, 0.57));
    float along = dot(position, direction) / max(dot(size, direction), 1.0);
    float t = clamp(progress, 0.0, 1.0);
    float offset = along - mix(-0.25, 1.25, t);
    float finOffset = offset - 0.045;
    float broad = exp(-(offset * offset) / (2.0 * 0.09 * 0.09));
    float fin = exp(-(finOffset * finOffset) / (2.0 * 0.012 * 0.012));
    float envelope = smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.88, 1.0, t));
    float alpha = (0.08 * broad + 0.10 * fin) * envelope * mix(0.6, 1.0, isDark);

    half3 light = mix(half3(1.0h), tint.rgb, half(mix(0.55, 0.2, isDark)));
    half a = half(alpha) * color.a;
    return half4(light * a, a);
}
