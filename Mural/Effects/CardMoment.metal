#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>

using namespace metal;

static inline float momentHash(float2 cell) {
    return fract(sin(dot(cell, float2(127.1, 311.7))) * 43758.5453);
}

/// Um momento curto num cartão, com `progress` de 0 a 1 uma vez só; fora dele o filtro fica desligado (`isEnabled`).
/// Modo 0: ondulação de chegada (a do exemplo "Ripple" da Apple, bem mais fraca: no máximo 2 pontos). Modo 1: pulso de lente da
/// pasta que recebeu um cartão (amplia até 3 % e volta). Modo 2: brilho fino que atravessa o cartão quando o tamanho encaixa.
/// Modo 3: o cartão apagado se desfaz em grão (limiar de ruído) e fica transparente no fim; é o único que não volta ao cartão inteiro.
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
    if (mode > 2.5) {
        // Cada grão de 2,5 pt tem um ruído fixo; o limiar sobe de baixo à esquerda para cima à direita (30 % de viés), e os grãos
        // que ele alcança somem. Na borda do limiar o grão clareia (brasa) antes de sumir, e o que resta sobe até 6 pt (poeira).
        // Com `progress` 0 o resultado é igual ao cartão sem filtro; com 1, nada sobra.
        float n = momentHash(floor(position / 2.5));
        float bias = (position.x / max(size.x, 1.0) + 1.0 - position.y / max(size.y, 1.0)) * 0.5;
        float field = mix(n, bias, 0.3);
        float visible = smoothstep(0.0, 0.1, field - (progress * 1.3 - 0.1));
        half4 grain = layer.sample(position + float2(0.0, 6.0 * progress * (0.3 + 0.7 * n)));
        grain.rgb = mix(grain.rgb, highlight.rgb * grain.a, half(0.55 * 4.0 * visible * (1.0 - visible)));
        return grain * half(visible);
    }
    half4 color = layer.sample(position);
    float diagonal = (position.x + position.y) / max(size.x + size.y, 1.0);
    float band = 1.0 - smoothstep(0.0, 0.07, abs(diagonal - (progress * 1.3 - 0.15)));
    // `highlight` opaca (ver acima): só o alfa do cartão entra na conta.
    color.rgb = mix(color.rgb, highlight.rgb * color.a, half(0.18 * band));
    return color;
}
