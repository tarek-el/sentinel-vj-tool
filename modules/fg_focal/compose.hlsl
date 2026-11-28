// 29 FOCAL - the screen finish.
//
// The halo here is LENS BLOOM, not phosphor: it comes from light scattering
// inside the glass, so it is weighted to the wide radius and it is strongest
// where the picture is brightest. The defocus itself is NOT done here - it is
// analytic, in the image pass - so this stage only adds the veil a real lens
// puts over a bright point.

#include "../_shared/fg_chaos_post.hlsli"
#include "../_shared/fg_tube.hlsli"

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

    // --- the tube, after the phosphor and before the camera ----------------
    //
    // The DISPLAY stage only - uneven drawing, chroma lag, spot growth. This
    // look was built after the analogue pass went in and never received it,
    // so it sat beside seven looks that had it and read as a different
    // house. Caught by checking whether the master TUBE fader reached every
    // look: this one had no `tube` parameter at all.
    //
    // Per-element faults are deliberately NOT added here. Those need element
    // ids wired through the draw pass, and inventing them an hour before
    // doors is how a look breaks on stage. The display terms are pure post
    // and carry no such risk.
    //
    // Every term is local by construction - one follows edges, one follows
    // light - so none can breach the "individual elements, not the whole
    // scene" clause however hard it is driven.
    float tubeA = saturate(tube);
    if (tubeA > 0.0001) {
        c *= fgTubeUneven(uv, res, _Time, tubeA);
        c += tubeA * chroma_trail
             * fgTubeChromaTrail(_Tex0, LinearSampler, uv, res, chroma_px);
        c = fgTubeSpot(c, g1, tubeA * spot, spot_power);
    }

    OutputUAV[pix] = float4(max(c * output_gain, 0.0), 1.0);
}
