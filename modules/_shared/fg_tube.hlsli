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

// INTEGER HASH, not sin(). `sin(n) * 43758` is fine for small n and loses
// its distribution once n is large, and `_Time` on a show that has been up
// for hours puts the slot index in the tens of thousands. An integer bit-mix
// has the same quality at every magnitude, which is the property that
// matters for something that must stay equally sparse all night.
float fgTubeHash(uint id, float slot)
{
    uint s = (uint)(slot + 32768.0);
    uint n = id * 1973u + s * 9277u + 26699u;
    n = (n ^ (n >> 15)) * 2246822519u;
    n = (n ^ (n >> 13)) * 3266489917u;
    n =  n ^ (n >> 16);
    return (float)(n & 0x00FFFFFFu) / 16777216.0;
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

    // Probability of this element faulting in this slot. Proportional to the
    // amount with no constant floor, so the fader runs continuously to zero
    // instead of stepping from "nothing at all" at 0 to a 4% baseline just
    // above it.
    //
    // 0.55 was chosen by simulating the scheduler over 300 s rather than by
    // rendering guesses: at the show default of 0.35 it puts a small event
    // somewhere on the panel in about one frame in five, which is alive
    // without being broken. At the top of the fader it is about four in ten.
    if (fgTubeHash(id, slot) >= 0.55 * amount) return e;            // quiet slot

    // A fault occupies a short, hash-placed window inside its slot, so even a
    // faulting element is behaving for most of the time it is on screen.
    float start = fgTubeHash(id, slot + 5.0) * 0.72;
    float len   = 0.04 + 0.20 * fgTubeHash(id, slot + 9.0);
    if (f < start || f >= start + len) return e;

    float k = fgTubeHash(id, slot + 17.0);

    // AMOUNT SETS HOW OFTEN, NOT HOW MUCH.
    //
    // Scaling the magnitudes by `amount` as well as the probability was a
    // mistake: at the show default of 0.35 it put slip at most 0.9 px, sag at
    // 19% and over-strike at 30%, none of which is visible on 15 px text - so
    // the only fault anyone could actually see was the dropout, roughly one
    // event in ten. A fault that cannot be seen is not subtle, it is absent.
    //
    // A real fault is full-sized when it happens; what makes it subtle is
    // that it happens rarely. So the magnitudes below have a floor and the
    // fader controls the rate.
    float env = sin(saturate((f - start) / len) * 3.14159265);

    if (k < 0.42) {
        // SAG. The element dims and recovers, because a failing drive sags
        // rather than switching.
        e.gain = 1.0 - 0.50 * env;
    } else if (k < 0.72) {
        // SLIP. WHOLE PIXELS. A sub-pixel slip is just a resample and reads
        // as a slight blur; a raster timing error lands the line somewhere
        // else, so the displacement has to be an integer number of pixels or
        // it does not read as a displacement at all. Horizontal only - a
        // raster errs along the line it is scanning, not across lines.
        float dir = (fgTubeHash(id, slot + 31.0) < 0.5) ? -1.0 : 1.0;
        float mag = 2.0 + floor(fgTubeHash(id, slot + 43.0) * 3.0);   // 2..4 px
        e.slip = float2(dir * mag, 0.0);
    } else if (k < 0.90) {
        // OVER-STRIKE. The beam lingers and the element burns brighter.
        e.gain = 1.0 + 0.70 * env;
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

// CHROMA TRAIL. Composite video carries colour at somewhere between a
// quarter and a seventh of the horizontal bandwidth of luminance - sources
// differ on the figure and agree on the ratio (docs/ANALOG.md). So colour
// runs HORIZONTALLY past the edge of the shape it belongs to, and not
// vertically.
//
// ONE-SIDED AND ADDITIVE, for two reasons.
//
// Physically, the colour LAGS: a band-limited chroma channel cannot keep up
// with the luma edge, so the smear trails the scan rather than straddling
// the edge symmetrically.
//
// Practically, a symmetric low-pass that REPLACES the colour would dilute it
// - our amber strokes are about 2.6 px wide, so spreading their chroma over
// eight would leave the accent pale, and the accent is the only hue this
// show spends. Adding a trail taken from pixels EARLIER in the scan leaves
// the source at full saturation and extends colour to the right of it.
//
// Returns the trail to be added, not the finished colour, so the caller
// keeps whatever the chaos stage did to the image.
float3 fgTubeChromaTrail(Texture2D tex, SamplerState samp, float2 uv,
                         float2 res, float px)
{
    if (px <= 0.01) return float3(0.0, 0.0, 0.0);

    float3 acc = float3(0.0, 0.0, 0.0);
    float  wsum = 0.0;
    [unroll] for (int i = 1; i <= 8; ++i) {
        float w = exp(-(float)i * 0.42);
        float2 o = float2((float)i * px / res.x, 0.0);
        float3 s = tex.SampleLevel(samp, uv - o, 0).rgb;   // earlier in the scan
        acc  += (s - dot(s, float3(0.299, 0.587, 0.114))) * w;
        wsum += w;
    }
    return acc / max(wsum, 1e-5);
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

// UNEVEN DRAWING. The supplied analog pack's step 1, and the replacement for
// the whole-frame brightness drift that was deleted from eight looks.
//
// Why this is allowed where the old drift was not. The old one modulated the
// WHOLE picture with a pattern the size of the wall, so every element dimmed
// and brightened together - a scene-wide flicker. This has features about
// 90 x 40 px on a 5616 px wall, which is sixty-odd across the width and far
// smaller than the spacing between HUD elements, so one readout can be dim
// while its neighbour is bright. Same mechanism, opposite scale, and the
// scale is the entire difference the goal's clause turns on.
//
// Measured need, not taste: deleting the old drift cost G21 its large-scale
// motion outright (novelty 0.025 -> 0.000, churn 0.39 -> 0.12) and halved
// G23's churn. Those looks were leaning on it.
//
// Drifts at 30 px/s, so a given stroke's brightness wanders rather than
// sitting at one value.
float fgTubeN2(float2 p)
{
    float2 i = floor(p), f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = frac(sin(dot(i + float2(0.0, 0.0), float2(127.1, 311.7))) * 43758.5453);
    float b = frac(sin(dot(i + float2(1.0, 0.0), float2(127.1, 311.7))) * 43758.5453);
    float c = frac(sin(dot(i + float2(0.0, 1.0), float2(127.1, 311.7))) * 43758.5453);
    float d = frac(sin(dot(i + float2(1.0, 1.0), float2(127.1, 311.7))) * 43758.5453);
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
}

float fgTubeUneven(float2 uv, float2 res, float t, float amount)
{
    if (amount <= 0.0001) return 1.0;
    float2 p = uv * res - float2(t * 30.0, 0.0);
    float n = fgTubeN2(p / float2(90.0, 40.0));
    float n2 = fgTubeN2(p / float2(37.0, 19.0) + 11.3);
    n = saturate(n * 0.72 + n2 * 0.28);
    return lerp(1.0, lerp(0.78, 1.0, n), saturate(amount));
}

#endif // FG_TUBE_HLSLI
