#ifndef FG_VENUE_HLSLI
#define FG_VENUE_HLSLI

// ---------------------------------------------------------------------------
// FG VENUE - facts about the room, in one place.
//
// THE DJ SIGHTLINE. The supplied pack gives the zone the DJ occupies as
// x 2592 to 3024 and "y above 260" - and since y runs DOWN on this wall, that
// is the BOTTOM 172 rows of those 432 columns. Content there is blocked from
// most of the floor and spills onto the DJ.
//
// Measured across all 26 looks before writing this, as mean brightness inside
// the zone against each look's own frame mean. Most of the show is already
// clear - G19 signal, L10 eclipse and L12 catenary sit at 0.18 to 0.31 - so
// this is NOT applied globally. Three looks put three to five times their own
// average brightness exactly where the DJ stands:
//
//     L07 slit      4.99
//     L01 frosted   3.82
//     G24 artifact  3.16
//
// Those are field looks whose light in that rectangle is the image itself and
// not a movable element, so the honest fix is to take the level down there
// rather than to restructure the composition.
//
// SOFT EDGES ARE NOT OPTIONAL. A hard rectangle reads as a black box taped to
// the wall, which is worse than the problem. The falloff below is half the
// zone's own width horizontally and a third of its height vertically, so the
// dip is a gradient the eye reads as shading rather than as a cut-out.
//
// `amount` 0 leaves the look exactly as it was.
// ---------------------------------------------------------------------------

#define FG_DJ_X0 2592.0
#define FG_DJ_X1 3024.0
#define FG_DJ_Y0 260.0          // top of the blocked band, y down

float fgVenueSightline(float2 uv, float2 res, float amount)
{
    if (amount <= 0.0001) return 1.0;

    float2 p = uv * res;

    // FALLOFF WIDTHS WERE SET BY LOOKING, NOT BY TASTE. The first version
    // fell off over 216 px horizontally but only 120 px vertically, and at
    // 0.85 on L07 that read at 1:1 as a rectangular shadow with a legible
    // top edge - the eye finds the straight horizontal boundary long before
    // it notices the curved sides. The vertical ramp has to be the LOOSER
    // of the two, not the tighter, because the zone is three times wider
    // than it is tall and a short vertical ramp is the only straight edge
    // in the mask.
    float cx = (FG_DJ_X0 + FG_DJ_X1) * 0.5;
    float hw = (FG_DJ_X1 - FG_DJ_X0) * 0.5;
    float fx = 1.0 - smoothstep(hw * 0.55, hw * 2.6, abs(p.x - cx));

    // Vertical: starts well above the band and arrives gradually.
    float fy = smoothstep(FG_DJ_Y0 - 185.0, FG_DJ_Y0 + 150.0, p.y);

    return 1.0 - amount * fx * fy;
}

#endif // FG_VENUE_HLSLI
