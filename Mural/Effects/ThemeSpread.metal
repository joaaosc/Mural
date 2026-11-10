#include <metal_stdlib>

using namespace metal;

/// O véu da troca de tema: o tema novo já vale na janela inteira, e este véu desenha por cima o tom do mural ANTERIOR (`previous`, opaco),
/// que recua em círculo a partir de `origin` (o ponto clicado, em pontos da janela) até sair da tela. Por dentro do círculo se vê o tema
/// novo; por fora, o velho esmaecendo, com uma borda suave entre os dois e um fio de luz fino na frente da onda. `progress` vai de 0 a 1
/// uma vez só, e o véu todo se apaga no fim (o círculo cresce além do canto mais distante).
///
/// O véu é translúcido (no máximo `strength`): os cartões continuam à vista por baixo dele, só que mais "no tom velho". As cores saem
/// pré-multiplicadas, como o `colorEffect` espera.
[[ stitchable ]] half4 muralThemeSpread(
    float2 position, half4 color, float2 size, float2 origin, float progress, float strength, float isDark, half4 previous
) {
    float reach = max(
        max(distance(origin, float2(0.0)), distance(origin, float2(size.x, 0.0))),
        max(distance(origin, float2(0.0, size.y)), distance(origin, size)));
    float t = clamp(progress, 0.0, 1.0);
    float radius = (1.0 - pow(1.0 - t, 2.2)) * (reach + 80.0);
    float distanceToOrigin = distance(position, origin);

    // 0 por dentro do círculo (tema novo à vista), 1 por fora (véu do tema velho), com uma borda de ~60 pt.
    float outside = smoothstep(radius - 30.0, radius + 30.0, distanceToOrigin);
    float veil = outside * strength * (1.0 - smoothstep(0.6, 1.0, t));
    half4 base = half4(previous.rgb * half(veil), half(veil));

    // Um fio de luz na frente da onda.
    float rimOffset = (distanceToOrigin - radius) / 5.0;
    float rimAlpha = exp(-rimOffset * rimOffset) * (1.0 - t) * mix(0.10, 0.14, isDark);
    half4 rim = half4(half3(1.0h) * half(rimAlpha), half(rimAlpha));
    return rim + base * (1.0h - rim.a);
}
