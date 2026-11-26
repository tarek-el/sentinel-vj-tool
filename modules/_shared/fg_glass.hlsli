// fg_glass.hlsli — the look book's shared glass filters, as an include.
//
// The look book specifies these as shared TouchDesigner TOPs every look is fed
// through. In Sentinel the same reuse is better served by a shared include than
// by a shared node: each look stays ONE node, which is what makes the Scene
// Switcher tractable, and each look still gets its own glass settings (they are
// not the same glass — 01 is a thick frost, 09 a thin one, 02 is fluted).
//
// DISPERSION is the whole point of both filters. Displacing all three channels
// by the same offset looks like a smear; displacing them by slightly different
// amounts is what reads as GLASS, because that is what real glass does.

#ifndef FG_GLASS_HLSLI
#define FG_GLASS_HLSLI

// --- frost -------------------------------------------------------------------
// A fine two-octave noise field, drifting slowly. Returns a displacement in UV.
// `aniso` stretches the noise horizontally, which matters on a 13:1 wall: round
// noise cells read as a dense sparkle, stretched ones read as a surface.
float2 fgFrostOffset(float2 uv, float scale, float amount, float aniso, float t)
{
    float2 q = float2(uv.x * aniso, uv.y) * scale;
    float nx = fbm2D(q + float2(0.0, t * 0.03), 3) - 0.5;
    float ny = fbm2D(q + float2(37.2, 11.7 - t * 0.021), 3) - 0.5;
    return float2(nx, ny) * amount;
}

// --- reeded / fluted ---------------------------------------------------------
// Fluted glass is a row of vertical half-cylinders. Each rib refracts the light
// behind it sideways by an amount that depends on where across the rib you are,
// so the displacement is a SAWTOOTH in x and nothing in y.
//
// `ribs` is the rib count across the full width. Returns UV displacement.
float2 fgReedOffset(float2 uv, float ribs, float amount)
{
    float f = frac(uv.x * ribs);          // 0..1 across one rib
    float s = (f - 0.5) * 2.0;            // -1..1, the lens coordinate
    // A cylinder's deflection is roughly sin of the surface angle; sin() here
    // instead of the raw ramp keeps the rib centres stationary and bends hardest
    // at the rib edges, which is what makes the seams read.
    return float2(sin(s * 1.5707963) * amount, 0.0);
}

// Bright line where two ribs meet: the specular catch along each flute edge.
float fgReedEdge(float2 uv, float ribs, float sharpness)
{
    float f = frac(uv.x * ribs);
    float e = min(f, 1.0 - f);            // distance to the nearest rib seam
    return pow(saturate(1.0 - e * 2.0), max(sharpness, 1.0));
}

// --- dispersed sampling ------------------------------------------------------
// Samples a texture three times, scaling the displacement per channel. This is
// the function that turns a displacement into glass.
//
// `disp` of 0 gives a plain displace; 0.15 is a clear glass edge; past ~0.4 it
// reads as a prism rather than a window.
float3 fgSampleDispersed(Texture2D<float4> tex, SamplerState samp,
                         float2 uv, float2 offset, float disp)
{
    float3 chan = float3(1.0 + disp, 1.0, 1.0 - disp);
    float r = tex.SampleLevel(samp, uv + offset * chan.x, 0).r;
    float g = tex.SampleLevel(samp, uv + offset * chan.y, 0).g;
    float b = tex.SampleLevel(samp, uv + offset * chan.z, 0).b;
    return float3(r, g, b);
}

#endif
