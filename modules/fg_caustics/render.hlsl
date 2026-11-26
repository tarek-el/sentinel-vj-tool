// 05 CAUSTICS — the real refraction map.
//
// A wave surface h(x) bends a vertical ray sideways in proportion to its SLOPE,
// so light lands at R(x) = x + k grad(h). The floor is bright where that map
// compresses area and dark where it spreads it, which is 1 / |det J|, and where
// the map folds det passes through zero and leaves the thin bright line that IS
// a caustic. Nothing here is thresholded noise.
//
// The wave field is a sum of analytic sinusoids precisely so that grad(h) and
// the Hessian come out exactly: a noise height field would need nine finite
// differences per pixel to approximate what nine lines of algebra give here.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

float caHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res    = _Resolution.xy;
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    // One unit is the wall height, so Wave Scale reads as cells per 2 m.
    float2 p = (uv - 0.5) * float2(aspect, 1.0);

    float t = St[0].x;
    int   n = (int)clamp(floor(wave_count), 2.0, 7.0);

    float amp = chop * (1.0 + bass_chop * bass);

    // Accumulate the field's second derivatives. The height itself is never
    // needed - only how the slope CHANGES, because that is what focuses light.
    float hxx = 0.0, hyy = 0.0, hxy = 0.0;

    for (int i = 0; i < n; ++i) {
        float fi = (float)i;

        // Directions on the GOLDEN ANGLE, not on a hash. Five hashed angles
        // cluster badly - most of a 5-wave set can land within 60 degrees - and
        // every lobe then shares one diagonal, which is exactly what made this
        // read as two-wave interference instead of water. The golden angle is the
        // most irrational rotation there is, so N directions are as evenly spread
        // as N directions can be, with a small jitter so it is not a rosette.
        float  ang = fi * 2.39996323 + caHash(fi * 1.37 + 0.5) * 0.55;
        float2 dir = normalize(float2(cos(ang), sin(ang) * aniso));

        // INCOMMENSURATE frequencies. A ladder of 1, 1.9, 2.8 ... shares common
        // multiples, so the whole field repeats on a lattice; powers of an
        // irrational never line up and the pattern does not close.
        float  f = wave_scale * pow(1.414213562, fi) * (0.82 + 0.36 * caHash(fi * 7.7 + 3.1));
        float2 k = dir * f;
        float  a = amp / (1.0 + 1.30 * fi);               // shorter waves, smaller

        // Short waves travel slower, as deep-water waves do. This is what keeps
        // the pattern churning rather than sliding across the wall as one sheet.
        float w  = (0.60 + 0.50 * caHash(fi + 5.0)) * f * 0.22;
        float ph = dot(k, p) + t * w + caHash(fi + 13.0) * 6.2831853;

        float s = sin(ph);
        hxx += -a * k.x * k.x * s;
        hyy += -a * k.y * k.y * s;
        hxy += -a * k.x * k.y * s;
    }

    // ---- brightness is 1 / |det J| ----------------------------------------
    float kf = focus * (1.0 + kick_focus * kick);
    float3 chan = float3(1.0 + dispersion, 1.0, 1.0 - dispersion);

    float3 caus;
    [unroll] for (int c = 0; c < 3; ++c) {
        float kc  = kf * chan[c];
        float det = (1.0 + kc * hxx) * (1.0 + kc * hyy) - (kc * hxy) * (kc * hxy);
        // The epsilon is what gives the fold a finite width. Without it the line
        // is a division by zero one pixel wide, which on a 4.63 mm pitch is a
        // flickering dotted line rather than a caustic.
        // NUMERATOR vs EPSILON sets the PLATEAU WIDTH, and the plateau is what
        // you actually see as the line. At 0.42/0.090 everything inside
        // |det| < 0.33 saturates to full white, so each fold was a broad flat
        // band and the net covered the wall. Dropping the numerator shrinks the
        // saturated core without touching its brightness - the fold still peaks
        // at white, it is just a line again instead of a stripe.
        caus[c] = saturate(0.15 / (abs(det) + 0.090));
    }
    caus = pow(caus, sharpness);

    // The SCATTERED halo. A fold is a line of concentrated light sitting in
    // water, and water scatters: the sharp fold is surrounded by a soft glow
    // that fills the cells. Without it the net is a wire diagram on black, which
    // is the single thing that separated this from the look book's panel - the
    // book's caustics are soft and cellular, not thin and hard.
    //
    // Same determinant, far larger epsilon: the halo is the same geometry seen
    // with a much wider tolerance for being near a fold.
    float detM = (1.0 + kf * hxx) * (1.0 + kf * hyy) - (kf * hxy) * (kf * hxy);
    // The bloom has to HUG the fold. 0.80/(|detM|+0.75) squared still returns
    // 0.21 at |detM| = 3, so the glow reached right across the flat water and
    // the look covered 41% of the wall at a mean of 0.22 - the brightest in the
    // set. A tighter kernel on a higher power keeps the same peak brightness ON
    // the fold and lets the flat water go dark, which is also closer to the
    // truth: scattering falls off fast, it does not wash the whole pool.
    float soft = saturate(0.30 / (abs(detM) + 0.30));
    soft = soft * soft; soft = soft * soft;

    // The floor between the folds is lit too - at 0 the net reads as a gobo
    // projected onto black rather than as light through water.
    float3 col = water_color * floor_gain
               + caustic_color * soft * bloom * 0.55
               + lerp(water_color, caustic_color, saturate(caus)) * caus * caustic_gain;

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
