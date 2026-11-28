// 25 SPINE SCAN - clocks and the scanner's state machine. One thread.
//
// The scanner does NOT sweep. A constant sweep is a bar crossing the wall on a
// fixed period, which is precisely the 1.6 s repeat the time audit caught on
// L04, and it is the single easiest way to fail "no apparent looping".
//
// Instead it is a target-and-hold machine: pick a vertebra, travel to it over
// `scan_travel`, then sit on it for `scan_dwell` while it resolves. The next
// target is drawn from a hash of the visit counter, so the ORDER never repeats
// - the period of the sequence is the period of the hash, not of a sine.
//
// St[0] = (scan position in vertebra index, breathe phase, hit envelope, -)
// St[1] = (visit counter, target index, previous index, travel progress)
// St[2] = (dwell timer, kick envelope, total elapsed, -)

#include "../_shared/fg_spine.hlsli"

RWStructuredBuffer<float4> St : register(u0);

float spHash(float n) { return frac(sin(n * 127.1 + 311.7) * 43758.5453123); }

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1) * speed_mul;

    float4 a = St[0];
    float4 b = St[1];
    float4 c = St[2];

    float kickE = saturate(kick) * audio_depth;
    c.y = max(kickE, c.y * pow(0.12, dt));          // kick envelope, fast decay
    a.z = max(saturate(hit), a.z * pow(0.25, dt));  // hit envelope

    c.z += dt;                                       // elapsed, for the readouts

    // Breathe: its own accumulator at its own rate, deliberately incommensurate
    // with the scanner so the two never come back into phase.
    a.y = frac(a.y + dt * breathe_rate);

    // CONTINUOUS ROLL. The first build of this look failed the project's own
    // time audit - adjacent-frame step 0.00014, novelty 0.0017, motion in 23%
    // of the width - because the only thing that moved was the scan marker,
    // and it moves in bursts with a dwell between them. Between retargets the
    // frame was a still photograph. A column that turns slowly about its own
    // long axis puts every rib and every process through a changing silhouette
    // continuously, so the picture is never twice the same without anything
    // having to race.
    //
    // Wrapped at a whole turn, so the wrap is exactly continuous rather than
    // the arbitrary 1000-unit jump the older looks in this show use.
    b.w = b.w;                                   // (travel, untouched here)
    c.w = frac(c.w + dt * roll_rate / 6.2831853);

    // NOD, on its own accumulator in the previously unused St[3]. Kept in
    // turns and wrapped at a whole turn, so the wrap is exactly continuous.
    float4 e = St[3];
    e.x = frac(e.x + dt * nod_rate);
    e.y = frac(e.y + dt * sweep_rate);     // the column's own extension clock
    St[3] = e;

    float last = (float)(FG_SPINE_N - 1);

    // First frame: seed the machine rather than starting at a wall of zeros.
    if (b.x < 0.5) {
        b.x = 1.0;
        b.z = 3.0;
        b.y = 14.0;
        b.w = 0.0;
        a.x = 3.0;
        c.x = 0.0;
    }

    bool retarget = false;

    if (b.w < 1.0) {
        // travelling
        b.w = saturate(b.w + dt / max(scan_travel, 0.05));
        float t = b.w;
        t = t * t * (3.0 - 2.0 * t);                 // ease, so it settles
        a.x = lerp(b.z, b.y, t);
    } else {
        // dwelling
        c.x += dt;
        a.x = b.y;
        if (c.x >= scan_dwell) retarget = true;
    }

    // HIT re-targets immediately, which is what makes the pad feel connected.
    if (a.z > 0.85 && b.w > 0.25) retarget = true;

    if (retarget) {
        b.x += 1.0;
        c.x = 0.0;
        b.z = a.x;
        float h = spHash(b.x * 1.7);
        float h2 = spHash(b.x * 3.1 + 5.0);
        // Near neighbour most of the time, an occasional long jump. The mix is
        // what stops it reading either as a march or as random noise.
        float nearT = b.z + (h < 0.5 ? -1.0 : 1.0) * (1.0 + floor(h2 * 2.0));
        float farT  = h2 * last;
        float tgt   = lerp(nearT, farT, step(1.0 - scan_jump * 0.55, h));
        // Reflect off the ends instead of clamping: clamping parks the scanner
        // on the end vertebra and it visibly sticks there.
        //
        // The ends here are the ends of what is ON THE WALL, not of the
        // column. The column deliberately runs out past both edges of the
        // frame, so a scanner free to pick any vertebra regularly parks on one
        // nobody can see - and the accent is the only hue in the picture.
        // Scaled by the SWEEP. `scan_span` is calibrated against the column
        // at its nominal length; the sweep makes it up to 1.26 times longer,
        // and at the long end only 0.62 of it is on the wall while the span
        // still said 0.78. The fix the sweep broke is restored by dividing
        // the span by the same factor the records were laid out with.
        float sweepF = 1.0 + sweep * sin(St[3].y * 6.2831853);
        float spanEff = saturate(scan_span / max(sweepF, 1e-3));
        float lo = (1.0 - spanEff) * 0.5 * last;
        float hi = last - lo;
        if (tgt < lo) tgt = 2.0 * lo - tgt;
        if (tgt > hi) tgt = 2.0 * hi - tgt;
        b.y = clamp(tgt, lo, hi);
        b.w = 0.0;
    }

    St[0] = a;
    St[1] = b;
    St[2] = c;
}
