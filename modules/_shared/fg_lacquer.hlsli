#ifndef FG_LACQUER_HLSLI
#define FG_LACQUER_HLSLI

// ---------------------------------------------------------------------------
// FG LACQUER - wet black bone.
//
// ONE material definition, shared by G25 Spine Scan and G26 Axial Series, so
// the two projections of the same column cannot drift apart in how they look
// any more than they can in where their vertebrae are.
//
// WHAT THE REFERENCE ACTUALLY SHOWS, and why the previous material was wrong.
//
// The bone in the reference is BLACK. Not grey, not off-white - black, on
// black, and the only reason you can see it at all is that it is wet. Every
// contour is drawn by a tight specular highlight running along it; between
// the highlights the surface returns to the background. The previous material
// here was the opposite of that in every term: a pale albedo (0.92, 0.90,
// 0.85), a broad diffuse key carrying most of the value, and a soft rim. That
// makes a matte object lit in a room. This makes a lacquered one in a void.
//
// Three terms, in the order they matter:
//
//   1. SPECULAR, tight, near-white. This IS the drawing. A high exponent
//      keeps it to a thin line along each ridge, which is what makes the eye
//      read gloss rather than a bright surface.
//   2. FRESNEL. At grazing angles a dielectric goes fully reflective, which
//      puts a bright edge on every silhouette and every hole. It is why the
//      reference's foramina read as holes with lit rims rather than as dark
//      patches.
//   3. AMBIENT, almost nothing. Enough that a surface facing away is not
//      pure void, and no more. On a 26 m LED wall this is what keeps black
//      black.
//
// The relief noise the callers already perturb the normal with does more work
// here than it ever did under a diffuse key: a tight highlight on a slightly
// mottled normal breaks into the wet, pitted glitter the reference has, and
// that is the whole texture of the thing.
// ---------------------------------------------------------------------------

// Key from above and slightly behind the camera; fill from below and the far
// side, which is what opens up the undersides of the ribs. Two lights, not
// one: a single specular on a black object leaves half of every form missing.
static const float3 FG_LQ_KEY  = float3(-0.3363, 0.7610, -0.5549);
static const float3 FG_LQ_FILL = float3( 0.6139, -0.4157, -0.6708);

// `gloss`      0..1, tightness of the highlight.
// `spec_gain`  strength of the highlight; this is the look's exposure control.
// `fres_gain`  strength of the grazing edge.
// `ambient`    the floor. Keep it small.
float3 fgLacquer(float3 n, float3 v, float3 tint,
                 float gloss, float spec_gain, float fres_gain, float ambient)
{
    float ndv = saturate(dot(n, v));

    // 48 to 520. The top end is deliberately short of a mirror: past about
    // 600 the highlight is narrower than a pixel on a 5616-wide wall and it
    // stops being a highlight and starts being aliasing that crawls as the
    // column turns.
    float e = lerp(48.0, 520.0, saturate(gloss));

    float3 h1 = normalize(FG_LQ_KEY + v);
    float  s1 = pow(saturate(dot(n, h1)), e);

    // The fill is deliberately broader as well as dimmer. Two highlights of
    // the same tightness read as two lamps; one tight and one broad reads as
    // a lamp and a room.
    float3 h2 = normalize(FG_LQ_FILL + v);
    float  s2 = pow(saturate(dot(n, h2)), e * 0.22);

    // Schlick, with a dielectric's normal-incidence reflectance. Bone is not
    // metal, so the edge brightens and the face does not.
    float fres = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);

    float3 c = tint * ambient * (0.30 + 0.70 * saturate(dot(n, FG_LQ_KEY)));
    c += float3(1.0, 1.0, 1.0) * s1 * spec_gain;
    c += tint * s2 * spec_gain * 0.30;
    c += tint * fres * fres_gain;
    return c;
}

// ---------------------------------------------------------------------------
// RIDGED RELIEF. The surface texture, shared so both bone looks are made of
// the same stuff.
//
// Smooth value noise was the wrong generator. It gives rounded bumps, and a
// specular highlight crossing a rounded bump just widens - it stays one soft
// blob, which is why the first lacquer pass still read as a row of polished
// pills. The reference's intricacy is not bumps, it is CRESTS: hundreds of
// sharp ridges with a bright line running along each one.
//
// 1 - |2n - 1| turns a smooth noise into a ridged one, with a crease along
// every former mid-level. Under a tight specular each crease becomes a thin
// highlight, and three octaves of them is the filigree.
// ---------------------------------------------------------------------------

float fgLqHash31(float3 p)
{
    p = frac(p * 0.3183099 + float3(0.11, 0.17, 0.13));
    p *= 17.0;
    return frac(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float fgLqNoise(float3 p)
{
    float3 i = floor(p), f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(lerp(fgLqHash31(i + float3(0, 0, 0)), fgLqHash31(i + float3(1, 0, 0)), f.x),
                     lerp(fgLqHash31(i + float3(0, 1, 0)), fgLqHash31(i + float3(1, 1, 0)), f.x), f.y),
                lerp(lerp(fgLqHash31(i + float3(0, 0, 1)), fgLqHash31(i + float3(1, 0, 1)), f.x),
                     lerp(fgLqHash31(i + float3(0, 1, 1)), fgLqHash31(i + float3(1, 1, 1)), f.x), f.y), f.z);
}

float fgLqRidged(float3 p)
{
    float r = 0.0, a = 0.55, f = 1.0;
    [unroll] for (int i = 0; i < 3; ++i) {
        float n = fgLqNoise(p * f);
        r += a * (1.0 - abs(2.0 * n - 1.0));
        f *= 2.17;          // not 2.0: exact octaves line their crests up
        a *= 0.52;
    }
    return r;
}

// World-space, so the texture is fixed to the bone and does not swim as the
// column turns. `scale` is crests per world unit.
float3 fgLacquerNormal(float3 n, float3 p, float scale, float amp)
{
    const float h = 0.0016;
    float b0 = fgLqRidged(p * scale);
    float3 gr = float3(fgLqRidged((p + float3(h, 0, 0)) * scale) - b0,
                       fgLqRidged((p + float3(0, h, 0)) * scale) - b0,
                       fgLqRidged((p + float3(0, 0, h)) * scale) - b0) / h;
    gr -= dot(gr, n) * n;
    return normalize(n - gr * amp);
}

#endif // FG_LACQUER_HLSLI
