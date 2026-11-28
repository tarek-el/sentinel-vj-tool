// 26 AXIAL SERIES - the screen finish.
//
// NOTE: this look's `ghost` means X-RAY TRANSLUCENCY of a plate and is
// consumed in the marcher. It is deliberately NOT reused here as the
// cover-glass ghost the other looks' compose passes use under the same name,
// and this look declares no `flicker`: the register is clinical and steady,
// and a wobbling brightness would read as a failing monitor rather than as an
// instrument.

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

    // CHAOS lives here, not in the draw pass: separating the colour channels
    // needs the finished picture sampled three times, and that chromatic break
    // is what stops a tear reading as a rectangle sliding sideways.
    float ch = fgChaosAmount(chaos, chaos_audio, kick * audio_depth);
    float3 c = fgChaosPost(uv, res, ch);

    float3 g1 = _Tex1.SampleLevel(LinearSampler, uv, 0).rgb;     // tight
    float3 g2 = _Tex2.SampleLevel(LinearSampler, uv, 0).rgb;     // wide

    // Two radii of phosphor response. The wide term lifts the black between
    // strokes slightly, which is what makes a panel read as glowing rather
    // than as white ink on black paper.
    c += (0.45 * g1 + 0.22 * g2) * glow;

    // The tube, after the phosphor and before the camera. Same stage and
    // same include as G25, so the two projections of one column are shown on
    // the same monitor as well as made of the same bone.
    float tubeA = saturate(tube);
    if (tubeA > 0.0001) {
        // Uneven drawing, at element scale rather than wall scale.
        c *= fgTubeUneven(uv, res, _Time, tubeA);
        c += tubeA * chroma_trail
             * fgTubeChromaTrail(_Tex0, LinearSampler, uv, res, chroma_px);
        c = fgTubeSpot(c, g1, tubeA * spot, spot_power);
    }

    OutputUAV[pix] = float4(max(c * output_gain, 0.0), 1.0);
}
