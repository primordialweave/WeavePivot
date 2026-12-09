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

/// Origin-Anchored Circular Reveal colorEffect shader for static theme transition snapshots.
/// Applied strictly to a pure static `CGImage` overlay (never to live AppKit-backed view subtrees).
/// Expands a softly feathered circular aperture from `origin` out to `maxRadius + featherWidth`,
/// revealing the live updated theme underneath with a delicate celadon/jade optical rim glint.
[[ stitchable ]] half4 weaveThemeCircularReveal(
    float2 position,
    half4 color,
    float2 origin,
    float progress,
    float maxRadius,
    float featherWidth,
    float3 accentRGB
) {
    float p = clamp(progress, 0.0, 1.0);
    if (p <= 0.0005) {
        return color;
    }
    if (p >= 0.9995) {
        return half4(0.0h);
    }

    float feather = max(featherWidth, 8.0);
    float totalReach = max(maxRadius, 1.0) + feather;
    float outerRadius = p * totalReach;
    float innerRadius = outerRadius - feather;
    float dist = distance(position, origin);

    float oldMask = smoothstep(innerRadius, outerRadius, dist);
    if (oldMask <= 0.0005) {
        return half4(0.0h);
    }

    // Whisper-subtle luminous jade optical crest riding the soft feathered leading edge.
    float ringCenter = outerRadius - feather * 0.40;
    float delta = dist - ringCenter;
    float ringSigma = max(feather * 0.34, 6.0);
    float crest = exp(-(delta * delta) / (2.0 * ringSigma * ringSigma));
    float envelope = sin(p * 3.14159265) * 0.24;
    half3 tint = mix(half3(accentRGB), half3(0.92h, 0.98h, 0.96h), 0.36h);

    half mask = half(oldMask);
    half a = color.a * mask;
    half3 rgb = color.rgb * mask + tint * half(crest * envelope) * a;
    return half4(clamp(rgb, half3(0.0h), half3(a)), a);
}
