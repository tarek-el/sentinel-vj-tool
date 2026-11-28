// 28 ARC - clocks and the discharge pool. One thread.
//
// Six event slots. A slot holds one discharge: which terminals it bridges,
// its seed, and how old it is. When a slot's discharge has died and the bench
// has recharged, that slot is re-armed with a fresh pair and a fresh seed, so
// no two discharges are ever the same shape and the sequence has the period
// of the hash rather than of a clock.
//
// St[0] = (elapsed, kick envelope, hit envelope, strike counter)
// St[1] = (recharge timer, corona phase, -, -)
// St[2 + 2k] = (terminal a, terminal b, seed, age)        for slot k
// St[3 + 2k] = (life, peak brightness, branch seed, restrike phase)

#include "fg_arc.hlsli"

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1) * speed_mul;

    float4 a = St[0];
    float4 b = St[1];

    float kickE = saturate(kick) * audio_depth;
    a.y = max(kickE, a.y * pow(0.08, dt));
    a.z = max(saturate(hit), a.z * pow(0.20, dt));

    a.x += dt;
    // Corona shimmer. TWO accumulators, not one phase used at two rates.
    //
    // The breath was 0.55 + 0.45*sin(ph)*sin(ph*0.61 + 1.3) with a single
    // frac-wrapped phase. sin(ph) survives the wrap, but sin(ph*0.61) jumps by
    // 0.61 turns every time, and after ten wraps the accumulated offset is
    // 6.1 turns, which is 0.1 of a turn from where it started - so the whole
    // bench very nearly repeats every ten periods. At 0.37 per second that is
    // 27.0 s, which is exactly the repeat the time audit flagged and I logged
    // as unexplained. It is now explained and gone: each sine wraps on its
    // own whole turn.
    b.y = frac(b.y + dt * 0.37);
    b.z = frac(b.z + dt * 0.37 * 0.61);

    // The bench recharges between discharges. Faster when the track is
    // driving it, so the rate follows the music without the TIMING being
    // locked to a grid - the jitter below is what keeps it off the beat.
    b.x += dt * strike_rate * (1.0 + 2.2 * a.y + 5.0 * a.z);

    bool fire = false;
    if (b.x >= 1.0) { b.x -= 1.0; fire = true; }

    [loop] for (int k = 0; k < FG_ARC_EVENTS; ++k) {
        float4 e0 = St[2 + 2 * k];
        float4 e1 = St[3 + 2 * k];

        e0.w += dt;                      // age

        // Re-strike flicker. A real discharge is not one event: the channel
        // ionises, collapses and re-ionises several times in a few tens of
        // milliseconds, which is why an arc photographs as a flicker rather
        // than as a steady line.
        e1.w = frac(e1.w + dt * (14.0 + 11.0 * fgaHash11(e0.z * 3.3)));

        bool dead = (e0.w >= e1.x);

        if (dead && fire) {
            fire = false;
            a.w += 1.0;

            float n  = a.w;
            float h0 = fgaHash11(n * 1.7);
            float h1 = fgaHash11(n * 2.9 + 4.0);
            float h2 = fgaHash11(n * 5.1 + 9.0);

            // Strike between two terminals, usually neighbours and
            // occasionally a long jump across several posts. A bench that
            // always bridges the same gap is a metronome; one that always
            // jumps anywhere is noise. The mix is what reads as a machine
            // looking for the easiest path and sometimes finding a different
            // one.
            int ta = (int)floor(h0 * (float)FG_ARC_TERMS);
            int step = 1 + (int)floor(h1 * 2.0);
            if (h2 > 0.82) step += 2 + (int)floor(h1 * 3.0);
            int tb = ta + ((h1 < 0.5) ? -step : step);
            tb = clamp(tb, 0, FG_ARC_TERMS - 1);
            if (tb == ta) tb = (ta + 1) % FG_ARC_TERMS;

            e0.x = (float)ta;
            e0.y = (float)tb;
            e0.z = frac(n * 0.6180339887) * 64.0;     // seed, well spread
            e0.w = 0.0;
            // Short, with a long tail occasionally: most discharges are a
            // flash, a few hang on and those are the ones the eye follows.
            e1.x = lerp(0.20, 0.95, h2 * h2) + 0.35 * a.z;
            e1.y = lerp(0.55, 1.0, h1) * (1.0 + 0.8 * a.y + 1.4 * a.z);
            e1.z = frac(n * 0.7548776662) * 64.0;     // branch seed
            e1.w = 0.0;
        }

        St[2 + 2 * k] = e0;
        St[3 + 2 * k] = e1;
    }

    St[0] = a;
    St[1] = b;
}
