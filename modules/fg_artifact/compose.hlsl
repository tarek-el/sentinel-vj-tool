// The screen finish: phosphor halo, cover-glass ghost, uneven brightness.
//
// This is the part that decides whether the look reads as a photograph of an
// instrument or as a drawing of one. The geometry was already correct before
// any of it; none of it adds information, and all of it adds evidence that the
// image passed through a physical screen and a lens.

#include "../_shared/fg_chaos_post.hlsli"
#include "../_shared/fg_venue.hlsli"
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

    // CHAOS LIVES HERE, not in the draw pass. Separating the colour
    // channels means sampling the finished picture three times, which only
    // this pass can do - and that chromatic break is what stops a tear
    // reading as a rectangle sliding sideways.
    float ch = fgChaosAmount(chaos, chaos_audio, kick * audio_depth);
    float3 c  = fgChaosPost(uv, res, ch);
    float3 g1 = _Tex1.SampleLevel(LinearSampler, uv, 0).rgb;     // tight
    float3 g2 = _Tex2.SampleLevel(LinearSampler, uv, 0).rgb;     // wide

    // The two radii of a phosphor's response. The wide term is the one that
    // lifts the black between the lines slightly, which is why the panel reads
    // as glowing rather than as white ink on black paper.
    c += (0.45 * g1 + 0.22 * g2) * glow;

    // A second, much fainter image from the inner face of the cover glass,
    // offset down and to the right. Real instrument glass does this and the
    // eye reads it instantly as thickness.
    float2 off = float2(0.016, 0.008) * float2(res.y / res.x, 1.0) * 1.0;
    c += _Tex1.SampleLevel(LinearSampler, uv + off, 0).rgb * ghost;

    // THE WHOLE-FRAME BRIGHTNESS DRIFT WAS REMOVED HERE.
    //
    // It read:
    //   c *= lerp(1.0, 0.82 + 0.18 * (0.5 + 0.5 * n), flicker / 0.13 * 0.6);
    // a slow uneven brightness across the entire picture. It is closer to a
    // CRT uniformity error than to a glitch, but it is still whole-frame, and
    // the goal asks for flicker that affects individual elements and not the
    // whole scene. Eight looks shared this identical line.
    //
    // `flicker` is not orphaned: it now feeds the per-element fault RATE in
    // this look's draw pass, so the operator's live value still means how
    // alive the panel looks.


    // --- the tube, after the phosphor and before the camera ----------------
    //
    // Both terms are LOCAL BY CONSTRUCTION - one follows edges, the other
    // follows light - so neither can breach the goal's "individual elements,
    // not the whole scene" clause however hard it is driven. Research and
    // sources: docs/ANALOG.md.
    //
    // This is a display stage, so it lives here and not in fg_post, which is
    // a camera and serves all 26 looks including three that must not get it.
    float tubeA = saturate(tube);
    if (tubeA > 0.0001) {
        // Uneven drawing, at element scale rather than wall scale.
        c *= fgTubeUneven(uv, res, _Time, tubeA);
        c += tubeA * chroma_trail
             * fgTubeChromaTrail(_Tex0, LinearSampler, uv, res, chroma_px);
        c = fgTubeSpot(c, _Tex1.SampleLevel(LinearSampler, uv, 0).rgb,
                       tubeA * spot, spot_power);
    }

    // The DJ stands in front of part of this wall. This look measured 3x to
    // 5x its own average brightness inside that rectangle, so the level is
    // taken down there with a soft falloff. See _shared/fg_venue.hlsli for
    // the zone, the measurement and why the edges must be soft.
    c *= fgVenueSightline(uv, res, dj_dim);

    OutputUAV[pix] = float4(max(c * output_gain, 0.0), 1.0);
}
