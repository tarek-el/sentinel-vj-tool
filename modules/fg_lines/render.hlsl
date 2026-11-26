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
float lineField(float xx, float ph, int n, float th, float glowW)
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

        float core = 1.0 - smoothstep(th * 0.5, th * 0.5 + th * 0.9, dx);
        float glow = exp(-dx / max(th * 9.0, 1e-5)) * glowW;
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
    float hard = smoothstep(0.35, 0.65, inPatch);
    float zx   = lerp(uv.x, pcx + (uv.x - pcx) * patch_zoom, hard);

    // Channel split is the same displacement, scaled per channel.
    float3 chan = float3(1.0 + split, 1.0, 1.0 - split);
    float3 col;
    col.r = lineField(zx + sh * chan.r, ph, n, thick, line_glow);
    col.g = lineField(zx + sh * chan.g, ph, n, thick, line_glow);
    col.b = lineField(zx + sh * chan.b, ph, n, thick, line_glow);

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
