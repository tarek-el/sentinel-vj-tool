// 29 FOCAL - the screen finish.
//
// The halo here is LENS BLOOM, not phosphor: it comes from light scattering
// inside the glass, so it is weighted to the wide radius and it is strongest
// where the picture is brightest. The defocus itself is NOT done here - it is
// analytic, in the image pass - so this stage only adds the veil a real lens
// puts over a bright point.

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

    c += (0.18 * g1 + 0.50 * g2) * bloom;

    OutputUAV[pix] = float4(max(c * output_gain, 0.0), 1.0);
}
