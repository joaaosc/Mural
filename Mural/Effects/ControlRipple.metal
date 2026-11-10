#include <metal_stdlib>

using namespace metal;

/// A onda de luz de um clique numa barra flutuante: um anel que nasce em `origin` (o ponto do clique, em pontos da barra), cresce até o
/// canto mais distante e se apaga no caminho, com um brilho curto no próprio ponto do clique. `progress` vai de 0 a 1 uma vez só.
/// A camada é desenhada por cima da barra e o resultado é multiplicado pelo alfa do que já está nela (a forma da barra, preenchida):
/// a onda nunca passa da borda da forma, nem nos cantos arredondados.
///
/// `tint` é a cor de destaque (opaca). No escuro a luz é quase branca; no claro, onde branco sobre vidro claro não aparece, ela puxa
/// mais para a cor de destaque. As cores saem pré-multiplicadas, como o `colorEffect` espera.
[[ stitchable ]] half4 muralControlRipple(
    float2 position, half4 color, float2 size, float2 origin, float progress, float isDark, half4 tint
) {
    float reach = max(
        max(distance(origin, float2(0.0)), distance(origin, float2(size.x, 0.0))),
        max(distance(origin, float2(0.0, size.y)), distance(origin, size)));
    float t = clamp(progress, 0.0, 1.0);
    float radius = (1.0 - pow(1.0 - t, 2.4)) * reach;
    float width = mix(8.0, 22.0, t);
    float distanceToOrigin = distance(position, origin);
    float offset = (distanceToOrigin - radius) / width;

    float fade = (1.0 - t) * (1.0 - t);
    float ring = exp(-offset * offset);
    // Um rastro suave por dentro da onda e o brilho do toque, que some no primeiro terço.
    float trail = 1.0 - smoothstep(radius - width * 2.5, radius, distanceToOrigin);
    float seed = exp(-distanceToOrigin / 16.0) * (1.0 - smoothstep(0.0, 0.35, t));
    float alpha = (0.55 * ring + 0.08 * trail) * fade + 0.30 * seed;
    alpha *= mix(0.75, 0.95, isDark);

    half3 light = mix(half3(1.0h), tint.rgb, half(mix(0.65, 0.25, isDark)));
    half a = half(clamp(alpha, 0.0, 1.0)) * color.a;
    return half4(light * a, a);
}
