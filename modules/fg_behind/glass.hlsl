// 09 LIGHT BEHIND GLASS, part 2 — the pane.
//
// A THIN frost: a quarter of look 01's displacement on a much finer cell, with
// MORE dispersion rather than less. That is not a contradiction - a thin pane
// bends little, but the image behind it is still sharp enough to show the
// fringe on what it does bend. Look 01's thick frost has already smeared its
// own fringes away.
//
// The surface catch is scaled by the light actually behind it, like the seam
// catch in look 02: the etch appears over the lamps and the dark pane stays
// plain glass, instead of the whole wall being sprayed with noise.

#include "../_shared/fg_glass.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t1);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 uv = ((float2)pix + 0.5) / _Resolution.xy;
    float  t  = St[0].x;

    float2 off = fgFrostOffset(uv, frost_scale, frost_amount, frost_aniso, t);
    float3 col = fgSampleDispersed(_Tex0, LinearSampler, uv, off, dispersion);

    // SPECKLE, not brush. The reference's pane is covered in fine isotropic
    // grain - individual lit dots - and stretching the noise the way the
    // displacement is stretched turned it into horizontal streaks, which read as
    // brushed metal rather than as etched glass. So this is sampled square, at
    // a pitch close to the panel's own, and scaled by the light behind it: the
    // grain appears over the pools and the dark end stays plain.
    if (surface > 0.001) {
        float2 q  = uv * _Resolution.xy / max(grain_px, 1.0);
        float  sp = frac(sin(dot(floor(q), float2(12.9898, 78.233))) * 43758.5453);
        float  lit = saturate(dot(col, float3(0.30, 0.59, 0.11)) * 1.6);
        col *= 1.0 + (sp - 0.5) * surface * lit;
    }

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
