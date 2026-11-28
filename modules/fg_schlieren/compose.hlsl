// 27 SCHLIEREN - the screen finish.
//
// `halation` here is film halation, not the phosphor glow the instrument
// looks use: a bright line on film spreads into the emulsion behind it, which
// is a different curve from a CRT's. It is weighted toward the WIDE radius
// for that reason - a tight glow reads as phosphor, a wide one as emulsion.
//
// This look declares no `flicker` and no `ghost`: it is a photograph of a
// physical bench and there is no cover glass and no failing monitor in it.

#include "../_shared/fg_chaos_post.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t3);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;

    float ch = fgChaosAmount(chaos, chaos_audio, kick * audio_depth);
    float3 c = fgChaosPost(uv, res, ch);

    float3 g1 = _Tex1.SampleLevel(LinearSampler, uv, 0).rgb;
    float3 g2 = _Tex2.SampleLevel(LinearSampler, uv, 0).rgb;

    c += (0.22 * g1 + 0.46 * g2) * halation;

    OutputUAV[pix] = float4(max(c * output_gain, 0.0), 1.0);
}
