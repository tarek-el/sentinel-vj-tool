// 02 REEDED GLASS, part 2 — the glass.
//
// Fluted glass does TWO things. The shared include covers the first (a sawtooth
// bend across each rib, dispersed per channel). The second is what makes it
// unmistakable: a cylinder images a swath WIDER than itself into its own width,
// so every rib carries a squeezed slice of what is behind it and neighbouring
// ribs disagree. Bend alone is a wobble.
//
// Seams are DARK. The seam is where two cylinders meet, so it is the steepest
// part of the surface and refracts light away from the viewer; drawing it bright
// turns a pane of glass into a row of lit tubes.
//
// ---- THE FOUR MOTIONS THAT LIVE IN THIS PASS -------------------------------
//
// The glass can move in ways the light behind it cannot, and they are worth
// keeping separate because they say different things:
//
//   PANE SLIDE   the pane itself travels. Each flute re-images as it goes, so
//                the picture behind stays put while the structure slides over
//                it - the shimmer of a sliding shower screen. It is the one
//                motion that reads unmistakably as GLASS.
//   BREATHE      the lens magnification oscillates, so the swath each flute
//                images widens and narrows and the scene behind seems to
//                advance and recede. Nothing else in this show has depth that
//                moves.
//   CHASE        flutes brighten in sequence along the wall. Not a physical
//                property of glass at all, but it is 26 m of ready-made
//                vertical slats and a chase down them is the most obvious good
//                idea on the whole wall.
//   RIPPLE       a wave travels through the rib phase, so the flute boundaries
//                themselves bend. Cast glass is not perfectly straight, and at
//                a low amount this reads as the pane being handmade.
//
// All four default to ZERO or near it, so the look opens exactly as approved.

#include "../_shared/fg_glass.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t1);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;

    float slide   = St[0].z;      // pane slide, in wall widths
    float chasePh = St[0].w;      // chase position, 0..1
    float breathe = St[1].x;      // breathe phase
    float ripplePh = St[1].y;     // ripple phase

    float r   = max(ribs, 4.0);
    float amt = reed_amount * (1.0 + bass_flex * bass);

    // ---- where this pixel sits ON THE PANE --------------------------------
    // The pane can be somewhere other than where the wall is. Everything about
    // the rib structure - centres, seams, bend - is computed in PANE space, so
    // sliding it moves the structure without moving what is behind it.
    float px = uv.x + slide;

    // Ripple: a wave travelling through the rib phase, bending the flute
    // boundaries. Scaled by 1/r so the amount reads as a fraction of one flute
    // rather than of the whole wall - at 79 flutes those differ by eighty times.
    if (ripple_amount > 0.0001) {
        px += (ripple_amount / r) * sin(uv.x * ripple_freq * 6.2831853 - ripplePh * 6.2831853);
    }

    // Breathe: the magnification oscillates about its setting.
    float mag = rib_mag * (1.0 + breathe_amount * sin(breathe * 6.2831853));
    mag = max(mag, 1.0);

    // ---- the rib lens ------------------------------------------------------
    // Magnifying about the rib CENTRE keeps the flutes registered with their
    // seams; magnifying about the pixel would slide the pattern sideways as
    // rib_mag changed.
    float  centre = (floor(px * r) + 0.5) / r;
    // The SAMPLE returns to WALL space. The flute centre and the pixel's offset
    // within it are both pane-space quantities; subtracting the slide at the end
    // is what makes the pane travel while the scene behind it stays put. Without
    // that one term the whole picture slides with the glass and the re-imaging
    // shimmer - the entire point of the motion - disappears.
    float2 suv = float2(centre + (px - centre) * mag - slide, uv.y);

    float2 off = fgReedOffset(px, r, amt);
    float3 col = fgSampleDispersed(_Tex0, LinearSampler, suv, off, dispersion);

    // ---- dark seams --------------------------------------------------------
    float edge = fgReedEdge(px, r, seam_sharp);
    col *= 1.0 - saturate(edge * seam_gain);

    // ---- chase -------------------------------------------------------------
    // Brightens flutes in sequence. Measured in FLUTES, and wrapped, so the
    // chase runs off one end of the wall and arrives at the other without a
    // seam - a chase that restarts at the left edge is the giveaway.
    if (chase_amount > 0.0001) {
        float fluteIdx = floor(px * r);
        float head     = frac(chasePh) * r;
        float d        = abs(fluteIdx - head);
        d = min(d, r - d);                                  // wrap the distance
        float w = max(chase_width, 0.5);
        float hit = exp(-(d / w) * (d / w));
        // Trailing tail behind the head, so it reads as travelling rather than
        // as a blinking band.
        float behind = frac((head - fluteIdx) / r);
        float tail = exp(-behind * r / max(chase_tail * r, 1e-3)) * 0.55;
        // ADDITIVE, not a gain. A multiplicative chase cannot light a flute that
        // is already black, and after the per-flute contrast fix most of them
        // are - so the chase was invisible exactly where it mattered. Additive
        // is also the honest reading: the chase is not a property of the glass,
        // it is each flute being edge-lit in turn, and an edge-lit flute glows
        // whether or not anything is behind it. Still cut by the seams, because
        // those are physical.
        float3 chaseCol = lerp(beam_color, beam_warm, 0.25);
        col += chaseCol * chase_amount * max(hit, tail) * 0.40
             * (1.0 - saturate(edge * seam_gain)) * (1.0 + kick_flare * kick);
    }

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
