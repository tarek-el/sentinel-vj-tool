// 08 DRIFTING LINES.
//
// REBUILT against the look book. The first version was horizontal white rules
// with glitch spread over the whole wall. The book's panel is the other way up
// and the other way round: thin GOLD VERTICAL lines with a strong bloom on a
// dark warm ground, and the digital noise confined to ONE PATCH rather than
// sprayed everywhere.
//
// Vertical is the right reading for this wall. A 13:1 panel is only 2 m tall, so
// a horizontal rule is a 26 m line with nowhere to travel and no way to show
// motion; a vertical one is a 2 m line that can cross the whole 26 m, and a
// drifting set of them reads as movement from anywhere in the room.
//
// The patch is what makes the glitch read as a FAULT. Noise everywhere is a
// texture, and the eye accepts it as the material. Noise in one rectangle on an
// image that is otherwise clean is something going wrong - which is what the
// look book's note "make the digital noise stronger" is really asking for: not
// more noise, but noise that reads as damage.
//
// Quantised twice, as before: onto a block grid in space and onto a hold
// interval in time. A pattern that re-rolls every frame is television static;
// one that holds for five frames and then jumps is a dropped packet.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

float lnHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

// The vertical rules, evaluated at one x. Called per channel so the glitch can
// displace each channel differently without a second pass.
// thCore and thGlow are separate because the fault patch compresses the
// coordinate: the CORE has to be widened to survive that compression and stay
// a legal stroke on the wall, but the GLOW must not be, because the glow's
// e-fold is nine times the core and the lines inside the patch are only about
// fifty pixels apart. Widening both turned the fault into a solid amber slab -
// correct stroke widths, no visible fragments, the look destroyed. The glow
// stays in the compressed space, which is also what a squashed copy of the
// wall should look like.
float lineField(float xx, float ph, int n, float thCore, float thGlow, float glowW)
{
    // WRAP FIRST. The wrap-distance below (min(dx, 1-dx)) is only valid for an
    // xx inside 0..1, and the fault patch multiplies the coordinate by up to 14,
    // so it routinely arrives at -3 or +9. Outside the range dx exceeds 1, 1-dx
    // goes NEGATIVE, smoothstep clamps to zero and every line reports a direct
    // hit at once - which painted the patch as a solid white rectangle flying
    // along the wall. frac() is exact here because HLSL frac is x - floor(x), so
    // it lands in 0..1 for negatives too.
    xx = frac(xx);
    float v = 0.0;
    [loop] for (int i = 0; i < n; ++i) {
        float fi   = (float)i;
        float rate = 0.35 + 0.90 * lnHash(fi + 1.7);
        float off  = lnHash(fi * 3.31 + 11.0);
        float w    = 0.45 + 0.55 * lnHash(fi * 7.13 + 5.0);

        float lx = frac(off + ph * rate);
        // Shortest distance across the wrap, so a line leaving the right edge is
        // already arriving at the left instead of sliding back across.
        float dx = abs(xx - lx);
        dx = min(dx, 1.0 - dx);

        float core = 1.0 - smoothstep(thCore * 0.5, thCore * 0.5 + thCore * 0.9, dx);
        float glow = exp(-dx / max(thGlow * 9.0, 1e-5)) * glowW;
        v += w * (core + glow);
    }
    return v;
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;

    float ph = St[0].x;
    int   n  = (int)clamp(floor(line_count), 1.0, 32.0);

    // Thickness in PIXELS of the 5616, converted here and nowhere else.
    float th    = max(line_thickness, 0.3) / res.x;
    float thick = th * (1.0 + bass_weight * bass);

    // ---- the fault patch ---------------------------------------------------
    // One rectangle, drifting slowly, re-cut on the snare.
    float pcx = frac(patch_x + ph * 0.05 + snare * 0.05);
    float dxp = abs(uv.x - pcx);
    dxp = min(dxp, 1.0 - dxp);
    float inPatch = (1.0 - smoothstep(patch_w * 0.5, patch_w * 0.5 + 0.012, dxp))
                  * (1.0 - smoothstep(patch_h * 0.5, patch_h * 0.5 + 0.04, abs(uv.y - 0.5)));

    float burst = 1.0 + snare_burst * snare;
    float2 cell = floor(float2(uv.x * max(block_x, 1.0), uv.y * max(block_y, 1.0)));
    float  step_ = floor(St[0].y * max(hold_hz, 0.1));
    float  seed  = dot(cell, float2(1.0, 57.0)) + step_ * 1.731;
    float  g1 = lnHash(seed);
    float  g2 = lnHash(seed + 91.7);
    float  g3 = lnHash(seed + 313.1);

    // Only a fraction of blocks tear, and only inside the patch.
    float torn = (g3 < saturate(tear * burst)) ? inPatch : 0.0;
    float sh   = (g1 - 0.5) * 2.0 * shift * burst * torn;
    float gate = (torn > 0.5 && g2 < saturate(dropout * burst)) ? 0.0 : 1.0;

    // The patch RESAMPLES a compressed span of the wall about its own centre.
    // Without this the fault is usually empty: the rules are 1.9 m apart, so a
    // 3.4 m patch often lands between two of them and all the glitch has to work
    // with is black. Pulling in several metres of wall per metre of patch is also
    // what a real corrupted block looks like - a squashed copy of somewhere else,
    // not static.
    // A HARD EDGE, not a ramp. The thickness compensation below assumes the
    // local magnification is lerp(1, patch_zoom, hard), which is only true
    // where `hard` is constant: across a soft edge the zoom also picks up a
    // d(hard)/dx term, the real magnification spikes well above patch_zoom,
    // and the cores there come out under a pixel. Measured - every stroke in
    // this look that was still under the 2.5 px minimum sat inside the ~800 px
    // band at the patch edges, and nowhere else. A step removes the term
    // entirely, and a corrupted block has a hard edge in any case.
    float hard = step(0.5, inPatch);
    float zx   = lerp(uv.x, pcx + (uv.x - pcx) * patch_zoom, hard);

    // THICKNESS FOLLOWS THE ZOOM. The patch compresses the coordinate by up to
    // 14x, and a line drawn to a fixed width in that compressed space lands on
    // the wall at a FOURTEENTH of its intended width. At the default zoom of 7
    // the fault's lines measured 1.4 px against a 4 px setting, which is under
    // the house minimum and is the one place this look crawls on a 4.63 mm
    // pitch. Scaling the width by the same factor keeps the fault's identity -
    // a squashed copy of somewhere else, dense with fragments - while every
    // fragment stays a legal stroke.
    float thick_z = thick * lerp(1.0, patch_zoom, hard);

    // Channel split is the same displacement, scaled per channel.
    float3 chan = float3(1.0 + split, 1.0, 1.0 - split);
    float3 col;
    col.r = lineField(zx + sh * chan.r, ph, n, thick_z, thick, line_glow);
    col.g = lineField(zx + sh * chan.g, ph, n, thick_z, thick, line_glow);
    col.b = lineField(zx + sh * chan.b, ph, n, thick_z, thick, line_glow);

    // DESATURATE THE TEAR. The three lookups above land on DIFFERENT rules
    // when the shift is large, so each channel draws a different line and
    // the patch comes out as pure red, green and blue bars side by side.
    // That is datamosh - a compression artifact - and this show is trying
    // to look like a tube. A CRT misregisters colour by a fraction of a
    // stroke; it does not separate a white line into three saturated
    // primaries several strokes apart.
    //
    // Pulling the result toward its own luminance keeps everything the
    // tear actually contributes - the displacement, the squashed resample,
    // the dropout, the hard block edges - and throws away only the part
    // that reads as digital. `split_colour` 1.0 restores the old look
    // exactly for anyone who wants it.
    float tearLum = dot(col, float3(0.299, 0.587, 0.114));
    col = lerp(float3(tearLum, tearLum, tearLum), col, saturate(split_colour));

    col *= gate;

    // Level crush inside the patch only. A clean image beside a crushed one is
    // what makes the fault legible as a fault.
    if (crush > 0.001 && inPatch > 0.01) {
        float levels = lerp(64.0, 5.0, saturate(crush * inPatch));
        col = floor(col * levels + 0.5) / levels;
    }

    col *= line_color * line_gain;

    // ---- ground ------------------------------------------------------------
    // A faint warm haze band across the middle of the wall, so the lines stand
    // in something. The look book's panel is dark but it is not black.
    float band = exp(-pow((uv.y - 0.5) / 0.42, 2.0));
    col += ground_color * band * ground_gain;

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
