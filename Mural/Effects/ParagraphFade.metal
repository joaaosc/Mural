#include <metal_stdlib>
using namespace metal;

// A última linha acompanha a primeira com até 22 ms de atraso.
[[ stitchable ]] half4 muralParagraphFade(float2 position, half4 color, float4 bounds, float progress) {
    float line = saturate((position.y - bounds.y) / max(bounds.w, 1.0f));
    return color * half(saturate((progress - 0.12f * line) / 0.88f));
}
