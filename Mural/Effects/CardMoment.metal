#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>

using namespace metal;

/// Um momento curto num cartão, com `progress` de 0 a 1 uma vez só; fora dele o filtro fica desligado (`isEnabled`).
/// Modo 0: ondulação de chegada (a do exemplo "Ripple" da Apple, bem mais fraca: no máximo 2 pontos). Modo 1: pulso de lente da
/// pasta que recebeu um cartão (amplia até 3 % e volta). Modo 2: brilho fino que atravessa o cartão quando o tamanho encaixa.
/// O brilho mistura para `highlight` (branco no escuro, a cor de destaque no claro: clarear um papel branco não se vê). As cores são
/// pré-multiplicadas: o resultado nunca passa do alfa, e o cartão não fica transparente nem estoura.
/// `highlight` precisa ser opaca (alfa 1): ela é multiplicada só pelo alfa do cartão, e uma cor translúcida já chegaria
/// pré-multiplicada pelo próprio alfa, o que escureceria a mistura. `.white` e `.accentColor` são opacas.
[[ stitchable ]] half4 muralCardMoment(
    float2 position, SwiftUI::Layer layer, float2 size, float mode, float progress, float duration, half4 highlight
) {
    float2 center = size * 0.5;
    if (mode < 0.5) {
        float distance = length(position - center);
        // A onda sai do centro a 600 pt/s e se apaga em menos de meio segundo.
        float time = max(0.0, progress * duration - distance / 600.0);
        float amount = 2.0 * sin(14.0 * time) * exp(-7.0 * time);
        float2 direction = distance > 0.001 ? (position - center) / distance : float2(0.0);
        half4 color = layer.sample(position + amount * direction);
        // `highlight` opaca (ver acima): só o alfa do cartão entra na conta.
        color.rgb = mix(color.rgb, highlight.rgb * color.a, half(0.025 * abs(amount)));
        return color;
    }
    if (mode < 1.5) {
        float amount = 0.03 * sin(progress * M_PI_F);
        return layer.sample(center + (position - center) * (1.0 - amount));
    }
    half4 color = layer.sample(position);
    float diagonal = (position.x + position.y) / max(size.x + size.y, 1.0);
    float band = 1.0 - smoothstep(0.0, 0.07, abs(diagonal - (progress * 1.3 - 0.15)));
    // `highlight` opaca (ver acima): só o alfa do cartão entra na conta.
    color.rgb = mix(color.rgb, highlight.rgb * color.a, half(0.18 * band));
    return color;
}
