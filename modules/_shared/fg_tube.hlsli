#ifndef FG_TUBE_HLSLI
#define FG_TUBE_HLSLI

// ---------------------------------------------------------------------------
// FG TUBE - analogue display behaviour for the HUD looks.
//
// Research and sources: docs/ANALOG.md. Mechanisms there, numbers here, and
// every number here was measured on this wall.
//
// A SEPARATE INCLUDE ON PURPOSE. `fg_hud.hlsli` is used by ten looks and the
// set is tomorrow; nothing in this file touches it, so a look that has not
// adopted the tube renders bit-identically to its last commit.
//
// THE CLAUSE THIS SERVES: "subtle glitches and flickers that only affect
// individual elements, not the whole scene". That is an architectural
// requirement, not a tuning one. A post pass sees pixels and cannot know what
// an element is, so everything here is called from the DRAW pass, per
// element, before the usual fold into one distance.
//
// Two things follow from the way our draw passes are written:
//
//   1. Element identity dies at min(). `dInk = min(dInk, hudSeg(...))` keeps
//      only the nearest edge, so by the time ink is computed there are no
//      elements left to fault. Anything per-element has to act BEFORE that
//      fold - by moving `ppx` for one element, or by skipping it - or carry
//      its own intensity accumulator alongside the distance.
//   2. Brightness faults therefore need that second accumulator. The pattern
//      is `inkE = max(inkE, hudInk(d, w) * ev.gain)` next to the usual
//      `dInk = min(dInk, d)`.
//
// EXCLUDED BY THE CLAUSE, and deliberately absent from this file: roll,
// frame-wide tearing, global flicker, global RGB split, full-field static.
// Those are whole-raster faults (docs/ANALOG.md sorts the vocabulary), and
// the full-field ones would also flatten the lag curve the time goal is
// measured by. `chaos` already owns the whole-frame wreck and keeps it.
// ---------------------------------------------------------------------------

struct FgTubeEv
{
    float2 slip;    // per-element displacement, in pixels
    float  gain;    // per-element brightness multiplier
    float  drop;    // 1 drawn, 0 dropped out entirely
};

float fgTubeHash(uint id, float slot)
{
    float n = (float)id * 37.13 + slot * 71.7 + 11.3;
    return frac(sin(n * 12.9898) * 43758.5453);
}

// The scheduler.
//
// SPARSE AND APERIODIC BY CONSTRUCTION. An event fires when a hash of
// (element, time slot) falls under a probability, and every element has its
// OWN slot rate, so no two elements are ever on the same clock and the set of
// faulting elements never recurs. A `frac(t * rate)` gate would do the
// opposite: it would put every element on one period and the whole panel
// would pulse together, which is the thing the clause rules out.
//
// `frac` does appear below, but only to place a short fault INSIDE a slot
// the hash already chose. It schedules nothing.
FgTubeEv fgTube(uint id, float t, float amount)
{
    FgTubeEv e;
    e.slip = float2(0.0, 0.0);
    e.gain = 1.0;
    e.drop = 1.0;

    // AMOUNT 0 RETURNS THE IDENTITY. The operator has to be able to take this
    // to zero on the night and get exactly the look that was signed off, so
    // this early-out is a contract and not an optimisation.
    if (amount <= 0.0001) return e;

    float rate = 0.35 + 1.75 * fgTubeHash(id, 3.0);   // this element's own clock
    float tick = t * rate;
    float slot = floor(tick);
    float f    = frac(tick);

    if (fgTubeHash(id, slot) >= (0.04 + 0.26 * amount)) return e;   // quiet slot

    // A fault occupies a short, hash-placed window inside its slot, so even a
    // faulting element is behaving for most of the time it is on screen.
    float start = fgTubeHash(id, slot + 5.0) * 0.72;
    float len   = 0.04 + 0.20 * fgTubeHash(id, slot + 9.0);
    if (f < start || f >= start + len) return e;

    float k = fgTubeHash(id, slot + 17.0);

    if (k < 0.42) {
        // SAG. The element dims. Shaped across the window rather than
        // switched, because a failing drive sags and recovers.
        float env = sin(saturate((f - start) / len) * 3.14159265);
        e.gain = 1.0 - amount * 0.55 * env;
    } else if (k < 0.72) {
        // SLIP. One element steps sideways by a pixel or two and comes back:
        // the local form of a timing error. Horizontal only - a raster errs
        // along the line it is scanning, not across lines.
        e.slip = float2((fgTubeHash(id, slot + 31.0) - 0.5) * 5.0 * amount, 0.0);
    } else if (k < 0.90) {
        // OVER-STRIKE. The beam lingers and the element burns brighter.
        float env = sin(saturate((f - start) / len) * 3.14159265);
        e.gain = 1.0 + amount * 0.85 * env;
    } else {
        // DROPOUT. Hard, and brief. Dropout on tape is a flake of missing
        // oxide breaking head contact for a few lines - the head reads
        // nothing - so it is abrupt at both ends and must not be eased.
        e.drop = 0.0;
    }
    return e;
}

// BEAM DWELL.
//
// A vector trace is brighter where the beam moves SLOWLY, because what the
// phosphor integrates is time, not distance: woscope draws a segment as a
// rectangle lit by a Gaussian beam and integrates intensity over the time the
// beam spends on each part of it. At the ends of a stroke the beam
// decelerates, stops and reverses, so it dwells there and the ends burn
// brighter than the middle. That asymmetry is most of why vector displays
// look the way they do, and no amount of uniform glow reproduces it.
//
// Returns a 0..1 weight, peaking at both ends of the segment.
float fgTubeDwell(float2 p, float2 a, float2 b, float px)
{
    float2 pa = p - a, ba = b - a;
    float L2 = max(dot(ba, ba), 1e-6);
    float h  = saturate(dot(pa, ba) / L2);
    float L  = sqrt(L2);
    float dEnd = min(h, 1.0 - h) * L;          // distance to the nearer end, px
    return exp(-dEnd / max(px, 1.0));
}

// ---------------------------------------------------------------------------
// COMPOSE-SIDE, and local by construction.
// ---------------------------------------------------------------------------

// CHROMA BLEED. Composite video carries colour at somewhere between a quarter
// and a seventh of the horizontal bandwidth of luminance - sources differ on
// the figure, they agree on the ratio (docs/ANALOG.md). So colour runs
// HORIZONTALLY past the edges of the shape it belongs to, and not vertically.
//
// Implemented as it is caused: split into luma and chroma, blur the chroma
// along x only, recombine. Blurring the colour of a finished picture is not
// the same thing and does not produce the one-sided smear.
float3 fgTubeChromaBleed(Texture2D tex, SamplerState samp, float2 uv,
                         float2 res, float px)
{
    float3 c0 = tex.SampleLevel(samp, uv, 0).rgb;
    if (px <= 0.01) return c0;

    float y0 = dot(c0, float3(0.299, 0.587, 0.114));

    float3 acc = 0.0;
    float  wsum = 0.0;
    [unroll] for (int i = -4; i <= 4; ++i) {
        float w = exp(-(float)(i * i) * 0.18);
        float2 o = float2((float)i * px / res.x, 0.0);
        float3 s = tex.SampleLevel(samp, uv + o, 0).rgb;
        acc  += (s - dot(s, float3(0.299, 0.587, 0.114))) * w;   // chroma only
        wsum += w;
    }
    // Luma stays sharp, chroma is the smeared part. That is the whole point:
    // the edge of the shape is where the luma says, and the colour is late.
    return y0 + acc / max(wsum, 1e-5);
}

// SPOT GROWTH. On a tube a brighter signal does not only raise the value, it
// widens the spot - crt-royale models this with a beam sigma running between
// a min and a max, shaped by a spot power. Taking the widening from an
// already-blurred copy of the image makes it follow the light, which is what
// makes it local: dim areas do not grow.
float3 fgTubeSpot(float3 sharp, float3 blurred, float amount, float power)
{
    if (amount <= 0.001) return sharp;
    float b = saturate(dot(blurred, float3(0.299, 0.587, 0.114)));
    float w = pow(b, max(power, 0.05)) * amount;
    return sharp + blurred * w;
}

#endif // FG_TUBE_HLSLI
