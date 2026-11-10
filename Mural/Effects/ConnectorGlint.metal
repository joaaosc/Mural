#include <metal_stdlib>

using namespace metal;

/// O brilho que percorre uma ligação nova, uma vez, de `start` a `end` (pontos da view, os da linha). `progress` vai de 0 a 1:
/// uma cabeça de luz anda pelo traço com a cauda de um cometa atrás (decai por `tail` pontos) e um halo fino em volta. Só desenha
/// sobre o trecho da linha: fora dele, e longe do traço, o alfa é zero. `tone` é opaca; o núcleo é um pouco mais claro que ela.
/// A saída é pré-multiplicada, como o `colorEffect` espera (a cor de entrada é ignorada).
[[ stitchable ]] half4 muralConnectorGlint(
    float2 position, half4 color, float2 start, float2 end, float progress, float tail, half4 tone
) {
    float2 axis = end - start;
    float span = max(length(axis), 1.0);
    float2 direction = axis / span;
    float2 relative = position - start;
    float along = dot(relative, direction);
    float across = abs(dot(relative, float2(-direction.y, direction.x)));

    float t = clamp(progress, 0.0, 1.0);
    float head = mix(-4.0, span + 4.0, t * t * (3.0 - 2.0 * t));
    float behind = head - along;
    // Cauda exponencial atrás da cabeça e uma frente curta e nítida à frente dela.
    float comet = behind >= 0.0 ? exp(-behind / max(tail, 1.0)) : exp(-pow(behind / 5.0, 2.0));
    float onLine = smoothstep(-2.0, 2.0, along) * (1.0 - smoothstep(span - 2.0, span + 2.0, along));

    float core = exp(-pow(across / 1.6, 2.0));
    float halo = 0.4 * exp(-pow(across / 7.0, 2.0));
    float fade = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.92, 1.0, t));
    float strength = clamp((core + halo) * comet * onLine * fade, 0.0, 1.0);

    half alpha = half(strength);
    half3 rgb = mix(tone.rgb, half3(1.0h), half(0.5 * core));
    return half4(rgb * alpha, alpha);
}
