// The landscape, and the camera that looks at it. Shared so the envelope
// pass and anything else that needs an elevation agree on one definition.

#ifndef FG_TERRAIN_HLSLI
#define FG_TERRAIN_HLSLI

#define TR_ROWS   50u
#define TR_COLS   5616u

// Depth of row k. Quadratic in k, so the rows crowd toward the horizon the
// way real perspective does rather than stacking evenly.
float trZ(uint k)
{
    // MEASURED REDISTRIBUTION. The first progression reached z = 10 by the
    // last row, and because base falls as 1/z that put thirty of the fifty
    // rows above y = 0.46 - the frame's weight ended up one whole band higher
    // than the native reference, which carries its mass at y 0.5 to 0.83.
    // Reaching only z = 5 spreads the same fifty rows down the frame instead.
    float f = (float)k;
    return 1.0 + 0.055 * f * (1.0 + 0.010 * f);
}

// Screen height of the horizon-ward baseline at that depth.
float trBase(float z) { return 0.25 + 0.73 / z; }

float trHash(float2 p)
{
    uint2 q = asuint(int2(floor(p)));
    uint  h = q.x * 1597334677u ^ q.y * 3812015801u;
    h ^= h >> 15; h *= 2246822519u;
    h ^= h >> 13; h *= 3266489917u;
    h ^= h >> 16;
    return (float)(h & 0x00ffffffu) / 16777216.0;
}

float trValue(float2 p)
{
    float2 i = floor(p), f = p - i;
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = trHash(i), b = trHash(i + float2(1, 0));
    float c = trHash(i + float2(0, 1)), d = trHash(i + float2(1, 1));
    return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y);
}

// Ridged fBm. Ridged rather than plain: taking 1 - |2n - 1| turns rounded
// hills into sharp crests, and a crest is what a ridgeline drawing is of.
float trHeight(float2 w, float scale)
{
    float2 p = w * scale;
    float amp = 0.5, sum = 0.0, norm = 0.0;
    [unroll] for (int o = 0; o < 5; ++o) {
        float n = trValue(p);
        n = 1.0 - abs(2.0 * n - 1.0);
        n *= n;
        sum  += n * amp;
        norm += amp;
        p = p * 2.07 + float2(13.7, 7.3);
        amp *= 0.60;
    }
    float h = sum / max(norm, 1e-5);

    // BIAS THE PLAINS DOWN. Ridged fBm has a mean around 0.35, so every row
    // was lifted a third of its full travel off its own baseline and the
    // whole landscape floated in the upper half of the frame with nothing in
    // the lower bands at all - measured against the native reference, which
    // puts its weight in exactly those bands. A power curve leaves the peaks
    // where they are and presses the ordinary ground flat, which is also what
    // makes the relief-based brightness meaningful: flat is now really flat.
    return pow(h, 1.55);
}

#endif
