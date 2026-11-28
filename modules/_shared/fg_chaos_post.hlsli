// CHAOS, as a signal failure rather than a wobble.
//
// The first version displaced the drawing coordinate and stopped there. That
// gives one effect - blocks of picture sliding sideways - and one effect is
// what makes a glitch look cheap: real broken video fails in several ways at
// once, and the ways interact.
//
// This runs in the COMPOSE pass, on the finished image, which is the only
// place the colour channels can be pulled apart, because separating them
// means sampling the picture three times. That one capability is most of the
// difference: a tear with no chromatic break reads as a computer effect,
// while a tear whose red arrives a few pixels before its blue reads as a
// cable fault.
//
// Six failures, each with its own trigger, layered:
//
//   1. SYNC TEAR      bands lose horizontal lock and slide
//   2. BLOCK DISPLACE a coarse macroblock grid jumps inside those bands
//   3. CHANNEL SPLIT  R, G and B sampled at different offsets
//   4. CHROMA LAG     colour smeared to the right of its luma, as on tape
//   5. DROPOUT        rare rows crushed to black or blown to white
//   6. GRAIN + SCAN   fine static and a scanline ripple, inside bands only
//
// All six scale from ONE number, and all six are sparse at low values: at
// chaos 0.15 the picture is intact with the occasional twitch, which is what
// makes the fader playable rather than a switch.
//
// Requires: _Tex0 (the rendered image) and LinearSampler.

#ifndef FG_CHAOS_POST_HLSLI
#define FG_CHAOS_POST_HLSLI

float fcpHash(float2 p)
{
    uint2 q = asuint(int2(p * 1024.0));
    uint  h = q.x * 1597334677u ^ q.y * 3812015801u;
    h ^= h >> 15; h *= 2246822519u;
    h ^= h >> 13; h *= 3266489917u;
    h ^= h >> 16;
    return (float)(h & 0x00ffffffu) / 16777216.0;
}

// Same combination the draw passes use, repeated here so compose does not
// have to pull in the whole HUD kit and its type atlas for one line.
float fgChaosAmount(float slider, float audioDepth, float kickEnv)
{
    return saturate(slider + audioDepth * kickEnv);
}

float3 fgChaosPost(float2 uv, float2 res, float amt)
{
    if (amt <= 0.002)
        return _Tex0.SampleLevel(LinearSampler, uv, 0).rgb;

    float a = saturate(amt);

    // THE CLOCK, derived here rather than passed in.
    //
    // The first version took a per-look seed from the state buffer, which is
    // a different quantity in every module: the static routing seed in the
    // circuit (chaos frozen), the reticle position in the star chart (frozen
    // between slews), the core spin phase in the artifact (re-rolled every
    // single frame). None of those is a clock, and chaos needs one, because
    // the whole effect is WHEN a band breaks and how long it stays broken.
    //
    // Stepped at 11 Hz: a tear holds for about five frames at 58, which is
    // long enough to read as a dropped lock rather than as noise. Continuous
    // time would re-roll every band every frame and look like television
    // static; that is the single difference between a glitch that reads as
    // damage and one that reads as a grain filter.
    // WRAPPED. floor(_Time * 11) grows without bound, and fcpHash casts
    // through int2(p * 1024.0): with the grain term's seed * 97 that leaves
    // signed-int range after roughly half an hour of running time, and this
    // app stays open for a show. Wrapping at 4096 costs nothing - the hash
    // only needs the value to CHANGE, not to be unique for ever.
    float seed = fmod(floor(_Time * 11.0), 4096.0);

    // ---- 1. sync tear ----------------------------------------------------
    // Bands are tall and few, so the picture breaks into slabs rather than
    // dissolving into hash. Which bands are live is a hash against the seed,
    // so they move frame to frame.
    float band  = floor(uv.y * 16.0 + seed * 5.0);
    float bh    = fcpHash(float2(band, seed));
    float live  = step(bh, 0.06 + 0.46 * a);
    float dir   = fcpHash(float2(band + 31.0, seed * 1.7)) - 0.5;
    float tear  = dir * a * 0.075 * live;

    // ---- 2. macroblock displacement --------------------------------------
    float2 blk = floor(float2(uv.x * 34.0, uv.y * 11.0) + seed * 2.0);
    float  bj  = fcpHash(blk + 7.0) - 0.5;
    tear += bj * a * 0.022 * live;

    // ---- 3. channel split -------------------------------------------------
    // Grows with the tear: a band that is badly out of lock is also the band
    // whose colour has come apart.
    float sep = a * (0.0011 + 0.019 * abs(dir) * live);

    float2 uvG = uv + float2(tear, 0.0);
    float2 uvR = uvG + float2( sep, 0.0);
    float2 uvB = uvG + float2(-sep * 0.72, 0.0);

    float3 c;
    c.r = _Tex0.SampleLevel(LinearSampler, uvR, 0).r;
    c.g = _Tex0.SampleLevel(LinearSampler, uvG, 0).g;
    c.b = _Tex0.SampleLevel(LinearSampler, uvB, 0).b;

    // ---- 4. chroma lag ----------------------------------------------------
    // Tape and composite carry colour at a lower bandwidth than luma, so the
    // colour arrives late and smears right. Mixing toward a sample taken
    // further left reproduces that without touching the luminance.
    {
        float3 l = _Tex0.SampleLevel(LinearSampler, uvG + float2(0.004 * a, 0.0), 0).rgb;
        float lum  = dot(c, float3(0.2126, 0.7152, 0.0722));
        float lumL = dot(l, float3(0.2126, 0.7152, 0.0722));
        c = lerp(c, l - lumL + lum, 0.45 * a);
    }

    // ---- 5. dropout -------------------------------------------------------
    // Whole scan rows lost or saturated. Rare even at full travel - it is
    // punctuation, and it stops reading as damage if it happens constantly.
    {
        float row = floor(uv.y * res.y);
        float dh  = fcpHash(float2(row, seed * 3.1));
        if (dh < 0.010 * a)              c *= 0.10;
        else if (dh > 1.0 - 0.005 * a)   c += (1.0 - c) * 0.55;
    }

    // ---- 6. grain and scanline, inside live bands only ---------------------
    {
        float n = fcpHash(uv * res + seed * 97.0) - 0.5;
        c += n * 0.085 * a * live;
        float sc = 0.5 + 0.5 * sin(uv.y * res.y * 0.85 + seed * 11.0);
        c *= 1.0 - 0.14 * a * live * sc;
    }

    return c;
}

#endif
