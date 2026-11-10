#include <metal_stdlib>

using namespace metal;

/// Cor pré-multiplicada `top` por cima de `bottom` (a composição "over" que o `colorEffect` espera na saída).
static inline half4 muralOver(half4 top, half4 bottom) {
    return top + bottom * (1.0h - top.a);
}

/// A frente de luz que acompanha a borda de uma lista (a de murais, à esquerda, ou o painel de leitura, à direita) enquanto ela entra
/// ou sai. É uma camada própria por cima do mural e do vidro: o vidro do sistema não passa por filtro, então a luz é desenhada ao lado
/// dele, na mesma posição da borda.
///
/// `edge` é o x da borda em pontos da camada e `direction` diz para que lado fica o mural em relação a ela (+1: à direita da borda,
/// como na lista de murais; -1: à esquerda, como no painel). `top` é o y onde a lista começa (o painel nasce abaixo da barra da
/// janela). `amount` (0 a 1) é o envelope no tempo e `sweep` (0 a 1) leva um ponto mais brilhante de cima a baixo ao longo da borda,
/// para a luz não parecer uma linha parada. `canvas` é a cor do mural no tema (opaca): a luz é um
/// branco tingido por ela e a sombra de contato é um tom fundo dela, nunca branco puro nem preto.
///
/// Do lado do mural: uma sombra de contato larga e fraca (dá profundidade ao vinco), o vinco fino de luz e um halo que se apaga em
/// ~20 pt, e dois fios de cor logo depois do vinco (um quente, um frio) que lembram a dispersão na borda de um vidro. Do lado da lista,
/// só um halo curto: o vidro já tem o brilho dele.
[[ stitchable ]] half4 muralEdgeLight(
    float2 position, half4 color, float2 size, float edge, float direction, float top, float amount, float sweep, half4 canvas
) {
    float side = (position.x - edge) * direction;
    float y = (position.y - top) / max(size.y - top, 1.0);
    // A luz some perto do alto e do pé da lista, sem corte seco.
    float vertical = smoothstep(0.0, 0.08, y) * (1.0 - smoothstep(0.92, 1.0, y));
    float glintOffset = (y - sweep) / 0.24;
    float glint = exp(-glintOffset * glintOffset);
    float k = amount * vertical * (0.5 + 0.5 * glint);

    // Sombra de contato do lado do mural: um tom fundo do próprio mural.
    float contact = side > 0.0 ? exp(-side / 14.0) * smoothstep(0.5, 3.0, side) : 0.0;
    half shadeAlpha = half(k * contact * 0.24);
    half4 shade = half4(canvas.rgb * 0.45h * shadeAlpha, shadeAlpha);

    // Branco tingido pelo mural.
    half3 lightColor = mix(canvas.rgb, half3(1.0h), 0.82h);
    float core = exp(-(side * side) / 1.6);
    float halo = side > 0.0 ? exp(-side / 20.0) : exp(side / 7.0);
    half lightAlpha = half(k * (0.45 * core + 0.20 * halo));
    half4 light = half4(lightColor * lightAlpha, lightAlpha);

    // Dispersão: só do lado do mural, logo depois do vinco.
    float warmOffset = (side - 3.0) / 1.6;
    float coolOffset = (side - 5.5) / 1.8;
    half warmAlpha = half(k * exp(-warmOffset * warmOffset) * 0.16);
    half coolAlpha = half(k * exp(-coolOffset * coolOffset) * 0.14);
    half4 warm = half4(half3(1.0h, 0.66h, 0.42h) * warmAlpha, warmAlpha);
    half4 cool = half4(half3(0.45h, 0.72h, 1.0h) * coolAlpha, coolAlpha);

    return muralOver(light, muralOver(cool, muralOver(warm, shade)));
}
