#ifndef FG_ARC_HLSLI
#define FG_ARC_HLSLI

// ---------------------------------------------------------------------------
// FG 28 ARC - the discharge bench.
//
// ONE definition of where the terminals are and what shape a channel takes,
// included by the state machine that arms discharges and by the pass that
// draws them. The state machine picks terminals by INDEX and the renderer
// looks the index up here, so a channel can never be drawn starting somewhere
// a terminal is not.
//
// Coordinates are bench units: x runs 0..ASPECT across the 26 m, y runs
// -0.5..+0.5. Never pixels.
//
// A channel is drawn as a FUNCTION GRAPH y(x), not as a polyline the pixel has
// to search. That is a real choice the aspect ratio makes available: the strip
// is thirteen to one and the discharge runs lengthwise, so every channel is
// single valued in x, and the distance from a pixel to it is one evaluation
// instead of a loop over segments. It is what makes branching affordable at
// 5616 wide; a bolt crossing a square frame could not be drawn this way.
// ---------------------------------------------------------------------------

#define FG_ARC_ASPECT  13.0
#define FG_ARC_EVENTS  10
#define FG_ARC_TERMS   15

float fgaHash11(float n) { return frac(sin(n * 127.1 + 311.7) * 43758.5453123); }

float fgaHash21(float2 p)
{
    p = frac(p * float2(0.1031, 0.1030));
    p += dot(p, p.yx + 33.33);
    return frac((p.x + p.y) * p.x);
}

// Smooth 1D value noise. The channel's wander is built from this rather than
// from a hash per pixel, because a channel has to be a CURVE - the same
// wander wherever it is sampled - and not a scatter.
float fgaNoise1(float x, float seed)
{
    float i = floor(x), f = frac(x);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(fgaHash21(float2(i, seed)), fgaHash21(float2(i + 1.0, seed)), f);
}

// Terminal k: a post the discharge can strike from or to.
// Stratified along the wall, jittered inside its stride, so the row is
// irregular without any two ever landing on top of one another.
float2 fgaTerminal(int k)
{
    float fk = (float)k;
    float stride = FG_ARC_ASPECT / (float)FG_ARC_TERMS;
    float jx = fgaHash21(float2(fk, 5.3));
    float jy = fgaHash21(float2(fk, 12.9));
    return float2((fk + 0.5) * stride + (jx - 0.5) * stride * 0.55,
                  (jy - 0.5) * 0.62);
}

// The channel's path. `t` is 0..1 along the span.
//
// Anchored at BOTH ends by a window that goes to zero there, because a
// discharge is attached to its terminals: a bolt whose wander is free at the
// ends floats off the posts and reads as a loose ribbon rather than as
// something carrying current between two points.
float fgaChannelY(float t, float y0, float y1, float seed, float amp, float wander)
{
    float y = lerp(y0, y1, t);
    float win = sin(saturate(t) * 3.14159265);          // 0 at both terminals
    win = win * win;

    // Four octaves, amplitude halving and frequency not quite doubling. The
    // irrational-ish ratio matters: exact doubling makes every octave's
    // extrema land on the same t and the channel develops a visible regular
    // kink pattern instead of looking like a path of least resistance.
    float w = 0.0;
    w += (fgaNoise1(t *  3.1 + seed * 7.0, seed) - 0.5) * 1.00;
    w += (fgaNoise1(t *  7.3 + seed * 3.0, seed + 1.0) - 0.5) * 0.52;
    w += (fgaNoise1(t * 16.1 + seed * 5.0, seed + 2.0) - 0.5) * 0.26;
    w += (fgaNoise1(t * 35.7 + seed * 2.0, seed + 3.0) - 0.5) * 0.13;

    return y + w * amp * win * wander;
}

#endif // FG_ARC_HLSLI
