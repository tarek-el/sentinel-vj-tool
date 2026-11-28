// 29 FOCAL - a deep curtain of filaments with the plane of focus travelling
// through it. Full resolution.
//
// WHY THIS LOOK EXISTS. The standing goal asks for scenes that read as
// realistic high-definition footage using the photographic toolkit, and names
// depth of field in that list. Nothing in this show had any. Every look was
// uniformly sharp, which is the single clearest tell that a picture was
// computed rather than taken: a real lens can only hold one plane.
//
// THE DEPTH OF FIELD IS ANALYTIC, NOT A POST FILTER. The usual way to fake
// this is to render sharp, then blur the picture by a depth buffer, which
// bleeds sharp foreground into soft background and cannot produce a correct
// bokeh. Here the content is analytic - lines and points - so each element is
// DRAWN at the size its circle of confusion says it should be, with its
// energy spread over that area. A defocused filament widens and dims by
// exactly the right amount, and a defocused mote becomes a real bokeh disc
// with a bright rim, for the cost of the sharp version.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t2);

#define ASPECT 13.0
#define LAYERS 9

static const float3 COOL = float3(0.70, 0.82, 1.00);
// Barely warm. A genuinely warm near plane against a cool far one is a
// convincing aerial-perspective cue and it also turns the whole wall sepia,
// which is not this show's palette. The separation only has to be enough for
// the eye to sort the layers.
static const float3 WARM = float3(1.00, 0.95, 0.86);

float fHash21(float2 p)
{
    p = frac(p * float2(0.1031, 0.1030));
    p += dot(p, p.yx + 33.33);
    return frac((p.x + p.y) * p.x);
}

float fNoise1(float x, float seed)
{
    float i = floor(x), f = frac(x);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(fHash21(float2(i, seed)), fHash21(float2(i + 1.0, seed)), f);
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;
    float2 p   = float2(uv.x * ASPECT, uv.y - 0.5);

    float elapsed = St[0].x;
    float kickE   = St[0].y;
    float hitE    = St[0].z;
    float focusP  = St[0].w;        // focus travel phase, turns

    // The plane of focus, in depth units 0 (nearest) to 1 (furthest). It
    // travels on its own clock and never rests at an end: a rack that stops
    // is a cut, and the whole subject of this look is the travel.
    float focus = focus_centre + focus_travel * sin(focusP * 6.2831853);
    focus = saturate(focus);

    float3 col = 0.0;

    [loop] for (int L = 0; L < LAYERS; ++L) {
        float fl = (float)L;
        float z  = (fl + 0.5) / (float)LAYERS;          // this layer's depth

        // CIRCLE OF CONFUSION. Proportional to how far the layer is from the
        // plane of focus, which is the thin-lens result to first order, and
        // floored at the sharp width so an in-focus filament is still a
        // filament and not a zero-width line that aliases.
        float coc = abs(z - focus) * aperture;
        float wpx = max(filament_width, 1.2) / res.y;    // sharp half width
        float w   = wpx + coc;

        // ENERGY CONSERVATION. Spreading a filament over a wider line without
        // dimming it makes the background brighter than the foreground, which
        // is the exact opposite of what a lens does and is the single thing
        // that makes most fake depth of field look wrong.
        float amp = wpx / w;

        // Parallax. Nearer layers travel faster, which is the only depth cue
        // that survives when everything is out of focus, and it is what makes
        // the volume read as a volume rather than as stacked wallpaper.
        float speed = lerp(1.0, 0.22, z);
        float scroll = elapsed * drift * speed;

        // Aerial perspective: depth costs contrast, and the far layers go
        // cool. Both are real atmospheric effects and both help the eye sort
        // the layers while they are soft.
        float3 tint = lerp(WARM, COOL, z);
        float dim = lerp(1.0, 0.22, z * haze);

        // LIT BY A SHEET THROUGH THE MIDDLE OF THE VOLUME, not flood lit.
        //
        // This is a lighting decision and it is doing real work. A heavily
        // defocused near filament is spread over a hundred and fifty pixels,
        // and nine equally lit layers of them overlap into a continuous veil:
        // measured, only 1.4% of the wall was at true black and the mean was
        // 0.133, about twice the house band. Dimming everything would have
        // flattened the in-focus layer too. A slit of light across the middle
        // of the volume keeps the plane the lens is reading fully lit, lets
        // the near and far planes fall away, and is the same slit illumination
        // the rest of this show's instrument looks imply.
        dim *= 0.22 + 0.78 * exp(-pow((z - 0.55) / 0.34, 2.0));

        // The lattice for this layer. Pitch grows with depth, so a far layer
        // is denser on screen - more filaments in the same width - which is
        // what perspective does to a regular row.
        float pitch = lerp(pitch_near, pitch_near * 0.42, z);

        float q = (p.x + scroll) / pitch;
        int c = (int)round(q);

        [loop] for (int k = -1; k <= 1; ++k) {
            int idx = c + k;
            float2 hk = float2((float)idx, fl * 7.0 + 1.0);
            float jx = (fHash21(hk) - 0.5) * 0.7;               // lattice jitter
            float fx = ((float)idx + jx) * pitch - scroll;

            float dx = abs(p.x - fx);
            if (dx > w * 3.2) continue;

            // Each filament spans part of the height, not all of it: a
            // curtain of full-height lines is a barcode.
            float h0 = (fHash21(hk + 11.0) - 0.5) * 0.62;
            float hh = 0.14 + 0.36 * fHash21(hk + 23.0);
            float dy = abs(p.y - h0) - hh;
            float endf = 1.0 - smoothstep(0.0, w * 2.4 + 0.012, dy);
            if (endf <= 0.001) continue;

            // Brightness varies per filament, and a slow flicker keeps the
            // curtain alive while the focus is elsewhere.
            float bI = 0.35 + 0.65 * fHash21(hk + 37.0);
            bI *= 0.72 + 0.28 * fNoise1(elapsed * 0.6 + (float)idx * 0.9, fl);
            bI *= 1.0 + (0.5 * kickE + 0.9 * hitE) * fHash21(hk + 51.0);

            float g = exp(-pow(dx / w, 2.0));
            col += tint * g * amp * bI * endf * dim * 0.92;
        }

        // --- motes ----------------------------------------------------------
        // Points rather than lines, so their defocus is a DISC and not a
        // widening. This is the part that reads unmistakably as a lens: a
        // bokeh disc has a flat centre and a bright rim, which no amount of
        // Gaussian blurring of a sharp render will produce.
        if (motes > 0.001) {
            float mpitch = pitch * 2.6;
            float mq = (p.x + scroll * 1.17) / mpitch;
            int mc = (int)round(mq);
            [loop] for (int m = -1; m <= 1; ++m) {
                int idx = mc + m;
                float2 hk = float2((float)idx, fl * 13.0 + 5.0);
                float mx = ((float)idx + (fHash21(hk) - 0.5) * 0.8) * mpitch - scroll * 1.17;
                float my = (fHash21(hk + 3.0) - 0.5) * 0.86;
                float r = length(float2(p.x - mx, p.y - my));

                float mr = max(coc, wpx * 1.4);           // the disc's radius
                if (r > mr * 1.5) continue;

                // Flat interior, bright rim, soft edge - the shape of an
                // aperture, not of a Gaussian.
                float disc = 1.0 - smoothstep(mr * 0.86, mr * 1.04, r);
                float rim  = exp(-pow((r - mr * 0.92) / max(mr * 0.16, 1e-4), 2.0));
                float mE = (wpx * wpx) / max(mr * mr, 1e-6);     // energy spread
                float mI = (0.4 + 0.6 * fHash21(hk + 9.0)) * motes;
                col += tint * (disc * 0.55 + rim * 0.85) * mE * mI * dim * 13.0;
            }
        }
    }

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
