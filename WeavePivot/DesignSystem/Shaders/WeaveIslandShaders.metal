#include <metal_stdlib>
using namespace metal;

/// SIG-04 Jade Ripple colorEffect shader (ADR-018).
/// Strictly protects the `#000000` hardware notch collar (`position.y < safeTop`) and silent background pixels.
[[ stitchable ]] half4 weaveJadeRipple(
    float2 position,
    half4 color,
    float2 origin,
    float progress,
    float safeTop,
    float maxRadius
) {
    if (position.y < safeTop || progress <= 0.0h || progress >= 1.0h || color.a < 0.01h) {
        return color;
    }

    float radius = progress * max(maxRadius, 1.0);
    float dist = distance(position, origin);
    float delta = abs(dist - radius);
    float ring = exp(-(delta * delta) / 360.0);
    float fade = (1.0 - progress);
    float intensity = clamp(ring * fade * 0.55, 0.0, 0.55);

    // Warm celadon highlight (#67D0B1) blended within existing alpha boundary.
    half3 celadon = half3(0.404h, 0.816h, 0.694h);
    half3 rgb = clamp(color.rgb + celadon * half(intensity) * color.a, half3(0.0h), half3(color.a));
    return half4(rgb, color.a);
}
