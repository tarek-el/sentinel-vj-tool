// 01 FROSTED BLOOM — the colour fields seen through frosted glass.
//
// Kick drives the displace weight, as the look book specifies: the frost
// "crawls" a little harder on every hit, which is a far better read at 26 m
// than flashing the brightness.

#include "../_shared/fg_glass.hlsli"
#include "../_shared/fg_venue.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t1);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 uv = ((float2)pix + 0.5) / _Resolution.xy;
    float  t  = St[0].x;

    // The kick lifts the displacement rather than the level.
    float amt = frost_amount * (1.0 + kick_weight * kick);

    float2 off = fgFrostOffset(uv, frost_scale, amt, frost_aniso, t);

    float3 col = fgSampleDispersed(_Tex0, LinearSampler, uv, off, dispersion);

    // A second, much finer frost pass adds the microscopic texture of the
    // etched surface without moving the image enough to soften it further.
    float2 off2 = fgFrostOffset(uv * 3.1 + 5.5, frost_scale * 4.0, amt * 0.22, frost_aniso, t * 1.7);
    col = lerp(col, fgSampleDispersed(_Tex0, LinearSampler, uv, off + off2, dispersion * 1.6), 0.45);

    col *= output_gain;
    float2 res = _Resolution.xy;

    // The DJ stands in front of part of this wall. This look measured 3x to
    // 5x its own average brightness inside that rectangle, so the level is
    // taken down there with a soft falloff. See _shared/fg_venue.hlsli for
    // the zone, the measurement and why the edges must be soft.
    col *= fgVenueSightline(uv, res, dj_dim);

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
