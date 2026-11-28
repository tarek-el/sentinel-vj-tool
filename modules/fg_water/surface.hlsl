// 12 BLACK WATER - the surface, sharp.
//
// Vertical rays are not traced. What is computed per pixel is the SLOPE of the
// water at the world point that pixel looks at, and then three consequences of
// that slope: where a reflection lands, whether this facet is pointing at the
// eye at all, and how much light a facet at this grazing angle returns.
//
// SLOPES COME FROM THE NOISE ITSELF. The height field is value noise with the
// quintic interpolant, whose derivative is a closed form, so each octave hands
// back (h, dh/dX, dh/dZ) for the price of the height. A fbm sampled nine times
// for finite differences would cost nine times this and still be approximate.
//
// THE PRE-FILTER IS THE INTERESTING PART. Perspective means the top row of this
// frame covers about four times the world distance per pixel that the bottom
// row does, so an octave that is comfortable near the viewer is far past
// Nyquist at the horizon. Damping it to nothing is wrong too: real unresolved
// ripples do not flatten the water, they turn one sharp reflection into a
// broad dim one. So the energy each octave loses to the filter is accumulated
// as LOST SLOPE VARIANCE and fed back as a widening of the facet gate. The far
// rows therefore go soft and wide rather than either boiling or going glassy,
// which is what the reference frame shows at its horizon.

#include "tubes.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

// Integer bit-mix rather than frac(sin(dot(...))). The sine hash is cheap and
// correlated, and on a lattice that correlation is VISIBLE: the first build of
// this look showed the noise cells as a regular field of dark scales, which on
// a 26 m wall is precisely the repeating pattern the show rules forbid.
float fgwHash(float2 p)
{
    uint2 q = asuint(int2(p));
    uint  h = q.x * 1597334677u ^ q.y * 3812015801u;
    h ^= h >> 15; h *= 2246822519u;
    h ^= h >> 13; h *= 3266489917u;
    h ^= h >> 16;
    return (float)(h & 0x00ffffffu) / 16777216.0;
}

// Value noise in -1..1 with its analytic gradient. Returns (v, dv/dx, dv/dy).
float3 fgwNoised(float2 x)
{
    float2 p = floor(x);
    float2 f = x - p;

    float2 u  = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float2 du = 30.0 * f * f * (f * (f - 2.0) + 1.0);

    float a = fgwHash(p + float2(0.0, 0.0));
    float b = fgwHash(p + float2(1.0, 0.0));
    float c = fgwHash(p + float2(0.0, 1.0));
    float d = fgwHash(p + float2(1.0, 1.0));

    float k1 = b - a;
    float k2 = c - a;
    float k3 = a - b - c + d;

    float v = a + k1 * u.x + k2 * u.y + k3 * u.x * u.y;
    float2 g = du * float2(k1 + k3 * u.y, k2 + k3 * u.x);

    return float3(v * 2.0 - 1.0, g * 2.0);
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 res    = float2(W, H);
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    float  x_h = uv.x * aspect;          // screen heights from the left edge
    float  yn  = uv.y;                   // 0 at the horizon, 1 at the viewer

    float4 g0  = St[0];
    float  t   = g0.x;
    float  gu  = g0.y;                   // hit envelope, 0..1
    float  t2  = g0.z;

    // ---- perspective ------------------------------------------------------
    // One over depth. Large at the top of the frame, which is the far rows.
    float z  = 1.0 / (yn + 0.35);
    float X  = (x_h - aspect * 0.5) * z * 0.14;
    float Zw = 0.86 * z;

    // World distance covered by one pixel, in each axis. The vertical term
    // carries the z^2 because depth falls off as 1/y.
    float px  = 1.0 / res.y;
    float fpx = z * 0.14 * px;
    float fpz = 0.86 * z * z * px;
    float fp  = max(fpx, fpz);

    // ---- the surface ------------------------------------------------------
    float amp0 = ripple * (1.0 + 2.0 * gu);

    float  sx = 0.0, sz = 0.0;           // slope along world X and world Z
    float  varLost = 0.0;                // slope variance the filter removed

    [unroll] for (int k = 0; k < 3; ++k) {
        float fk = ripple_scale * pow(2.317, (float)k);         // incommensurate ladder

        // AMPLITUDE IS SET BY THE SLOPE IT PRODUCES, not by a height. Each
        // octave's height amplitude is A_k / f_k, so the chain rule's factor of
        // f_k cancels and A_k IS the slope that octave contributes. Without
        // this the finest octave dominates the slope by its frequency ratio -
        // the first build had slopes of order 3.5, which slammed the facet gate
        // shut across the entire wall and rendered black water with no
        // reflections in it at all.
        float Ak = amp0 * pow(0.55, (float)k) * ((k == 0) ? 1.0 : chop) * 0.45;

        // Each octave rolls at its own rate and on its own bearing, so the
        // swell churns instead of sliding across the wall as one sheet, and the
        // three lattices never line up into a visible grid.
        float  ang = 0.9 + 1.7 * (float)k;
        float2 dir = float2(cos(ang), sin(ang));
        float2 w   = float2(X * dir.x - Zw * dir.y, X * dir.y + Zw * dir.x);

        float rate = 0.35 + 0.42 * (float)k;
        float2 q = (w + float2(t2 * 0.07 * (float)k, t * rate)) * fk;

        float3 n = fgwNoised(q);

        // Smooth roll-off against the local footprint, not a cliff.
        float r    = 1.6 * fk * fp;
        float damp = 1.0 / (1.0 + r * r);

        // Rotate the gradient back into world axes.
        float gx = n.y * dir.x + n.z * dir.y;
        float gz = -n.y * dir.y + n.z * dir.x;

        sx += Ak * gx * damp;
        sz += Ak * gz * damp;

        varLost += Ak * Ak * (1.0 - damp * damp) * 0.5;
    }

    // ---- what the slope does ---------------------------------------------
    // Spread from unresolved ripples. 1 at the near rows, climbing toward the
    // horizon where the fine octaves have been filtered away. Expressed in the
    // gate's own units - sharpness squared times the lost slope variance - so
    // it stays correct when the sharpness is changed.
    float spread = 1.0 + 2.0 * facet_sharp * facet_sharp * varLost;
    float invSp  = 1.0 / spread;

    // The mirror condition: a facet shows you the source only when it is level
    // along the view direction. This is a TIGHT function, which is what turns
    // a continuous colour field into the thin curved wavelet edges the
    // reference is made of; a broad gate gives a smear that reads as fog on
    // glass rather than as water. Widened and dimmed by the lost variance so an
    // unresolved surface gives a broad soft reflection rather than none.
    float gs   = facet_sharp * sz;
    float gate = 0.05 + 0.95 * exp(-gs * gs * invSp) * sqrt(invSp);

    // Fresnel. Almost everything is reflected at the horizon and very little
    // is reflected looking down into the water, so the near rows fall to black
    // on their own with no painted gradient.
    //
    // THE EXPONENT WAS MEASURED, not chosen. The reference frame's mean level
    // falls 0.064 to 0.026 from its top sixth to its bottom sixth, a ratio of
    // 2.46; the first build held 0.066 to 0.038, a ratio of 1.7, which read as
    // a surface lit from everywhere rather than one seen at a grazing angle.
    // Raising the power and dropping the floor puts the measured ratio on the
    // reference. The floor cannot go to zero: a real surface still returns some
    // light looking straight down, and at zero the bottom of the frame dies
    // into a flat black band with a visible edge.
    float F = 0.18 + 0.82 * pow(saturate(1.0 - yn), 1.9);

    // How far a facet throws its reflection sideways: short at the horizon,
    // long near the viewer. In screen heights, so a facet near the bottom of
    // the frame can move a reflection by more than a metre on the wall - which
    // is what shatters a column into a field of glints.
    float K = (0.1 + 1.3 * pow(yn, 1.3)) * throw_mul;

    // ---- the ten lights ---------------------------------------------------
    int n = (int)clamp(floor(tube_count), 1.0, 16.0);
    int pal = (int)round(palette);

    // Chase position, locked to the project transport's bar phase.
    float chasePos = frac(_BarPhase) * aspect;

    float3 refl = 0.0;
    float3 glow = 0.0;

    for (int i = 0; i < 16; ++i) {
        if (i >= n) break;

        float4 tu = St[1 + i];
        float3 col = fgTubeColour(i, pal);

        float inten = TUBE_I[i] * (1.0 + audio_flash * tu.y);

        if (chase > 0.0) {
            float d = abs(tu.x - chasePos);
            d = min(d, aspect - d);                     // the chase wraps
            inten *= 1.0 + chase * 2.5 * exp(-(d / 1.2) * (d / 1.2));
        }

        // The reflection column, displaced by the local slope and widened
        // toward the viewer.
        float w  = tube_width * tu.w * (1.0 + 2.4 * yn) * sqrt(spread);
        float dx = x_h - tu.x + K * sx;
        float e  = dx / w;
        refl += col * inten * exp(-e * e);

        // The source itself, out of frame above the waterline. Faint and
        // narrow: in the reference the top edge is nearly black with only a
        // hint of where each lamp is, and a continuous bright band along the
        // horizon is the single fastest way to lose the illusion of depth.
        float dxg = (x_h - tu.x) / (0.55 + 1.2 * tube_width);
        glow += col * inten * exp(-dxg * dxg) * exp(-yn / 0.022) * 0.07;
    }

    float3 c = refl * gate * F * tube_gain;

    // ---- sheen ------------------------------------------------------------
    // Sky light on every wavelet. A different colour from the lamps, because
    // it comes from a different place, and it is what stops the dark parts of
    // the frame being empty.
    float sh = pow(clamp(0.15 + 0.9 * sz, 0.0, 3.0), 1.6) * F * invSp;
    c += float3(0.06, 0.16, 0.40) * sh * sheen * 0.30;

    // ---- glitter ----------------------------------------------------------
    // Hard points where a facet lines up with one fixed direction. Sparse: the
    // 64th power lobe plus the magnitude gate leaves a handful of pixels lit
    // across the whole wall at any moment, which is what a real glint is.
    float2 sv = float2(sx, sz);
    float  sl = length(sv);
    if (sl > 1e-4) {
        float2 sdir = sv / sl;
        float  al   = pow(saturate(dot(sdir, normalize(float2(0.38, 1.0)))), 64.0);
        al *= smoothstep(0.25, 0.85, sl) * invSp;
        c += float3(0.85, 0.92, 1.00) * al * glitter * (1.0 + 2.0 * hat) * F * 1.6;
    }

    c += glow;

    // ---- defocus key ------------------------------------------------------
    // A lens at this angle holds one band of the surface sharp. Stored in
    // alpha for the compose pass; nothing here is blurred yet.
    float coc = saturate(abs(yn - focus_row) * 2.2 * dof);

    OutputUAV[pix] = float4(max(c * output_gain, 0.0), coc);
}
