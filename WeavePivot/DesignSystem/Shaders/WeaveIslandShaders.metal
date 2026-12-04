#include <metal_stdlib>
using namespace metal;

/// SIG-04 Multi-Jade Refractive Ripple colorEffect shader (`ADR-018`, `ADR-024`).
/// Renders a luminous primary jade wave + crisp inner optical caustic ring tinted to the user's
/// active `JadeMaterial` (`accentRGB`), while strictly protecting `#000000` hardware collar pixels
/// (`position.y < safeTop`) and transparent background margins.
[[ stitchable ]] half4 weaveJadeRipple(
    float2 position,
    half4 color,
    float2 origin,
    float progress,
    float safeTop,
    float maxRadius,
    float3 accentRGB
) {
    if (position.y < safeTop || progress <= 0.001 || progress >= 0.999 || color.a < 0.01h) {
        return color;
    }

    // Ease-out radial propagation so the ripple bursts crisply from impact and glides softly to the rim.
    float eased = 1.0 - pow(1.0 - clamp(progress, 0.0, 1.0), 2.4);
    float radius = eased * max(maxRadius, 1.0);
    float dist = distance(position, origin);
    float delta = dist - radius;

    // Soft outer jade body wave + delicate high-energy specular crest just inside the leading edge.
    float primaryWave = exp(-(delta * delta) / 420.0);
    float crestDelta = dist - (radius - 4.0);
    float causticCrest = exp(-(crestDelta * crestDelta) / 48.0);

    // Gentle collar feather across 6 pt below safeTop to prevent a hard horizontal cut.
    float collarFeather = clamp((position.y - safeTop) / 6.0, 0.0, 1.0);
    float fade = pow(1.0 - clamp(progress, 0.0, 1.0), 1.35) * collarFeather;

    half3 tint = half3(accentRGB);
    half3 specularWhite = mix(tint, half3(0.95h, 0.99h, 0.98h), 0.58h);
    half primaryIntensity = half(clamp(primaryWave * fade * 0.46, 0.0, 0.50));
    half crestIntensity = half(clamp(causticCrest * fade * 0.28, 0.0, 0.34));

    half3 added = (tint * primaryIntensity + specularWhite * crestIntensity) * color.a;
    half3 rgb = clamp(color.rgb + added, half3(0.0h), half3(color.a));
    return half4(rgb, color.a);
}
