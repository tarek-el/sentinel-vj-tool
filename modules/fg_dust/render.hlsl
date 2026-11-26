// 06 DUST STORM.
//
// The look book asks to redo the noise scale, so the scales are in METRES OF
// WALL. The wall is 26 m by 2 m and y spans one unit, so one unit is 2 m and a
// layer of S-metre cells runs at 2/S cycles per unit. Every frequency in this
// shader is derived from a dimension of the room.
//
// Dust is an extinction medium, so colour comes from OPTICAL DEPTH: thin dust is
// deep ochre, thick dust goes pale and desaturated because it is forward-
// scattering rather than absorbing. Running the density through a transmittance
// curve instead of straight into brightness is what separates this from brown
// noise.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

// One layer of wind-stretched dust. `cellM` is the cell size in metres.
float dustLayer(float2 p, float cellM, float travel, float seed, int oct)
{
    // 1 wall unit = 2 m, so cells of S metres means 2/S cycles per unit ALONG
    // THE WALL. The stretch divides the Y frequency instead of multiplying X:
    // scaling x would stretch the cells past the size this layer is documented
    // to have, and at 0.22 the 9 m layer came out 41 m wide - one gradient
    // across the whole wall with no structure in it at all.
    float f  = 2.0 / max(cellM, 0.05);
    float2 q = float2(p.x, p.y / max(aniso, 0.05)) * f;
    return fbm2D(q + float2(travel, seed), oct);
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res    = _Resolution.xy;
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;
    float2 p      = (uv - 0.5) * float2(aspect, 1.0);

    float t    = St[0].x;
    float gust = St[0].y;
    int   oct  = (int)clamp(floor(detail), 1.0, 6.0);

    // Parallax: the far mass crawls, the near streaks run. This is the only cue
    // that makes three noise fields read as depth rather than as one texture.
    float dFar  = dustLayer(p, scale_far,  t * 0.25,  0.0,  oct);
    float dMid  = dustLayer(p, scale_mid,  t * 1.00, 17.3,  oct);
    float dNear = dustLayer(p, scale_near, t * 2.00, 41.9,  max(oct - 1, 1));

    // Weighted toward the large scales, as an atmosphere is.
    float dens = dFar * 0.50 + dMid * 0.34 + dNear * 0.16;
    // fbm sits around 0.5, so used raw there is dust EVERYWHERE and the wall
    // goes uniformly opaque. Centring and sharpening is what gives the storm
    // genuinely thin patches to be dense against.
    dens = saturate((dens - 0.42) * 2.20);

    // ---- the gust front ----------------------------------------------------
    // A travelling density envelope, arriving at one end and leaving at the
    // other. Not a brightness pump: the wall gets THICKER as it passes.
    float front = frac(uv.x - gust + 1.0);
    float env   = exp(-pow((front - 0.5) / 0.26, 2.0));
    float gustA = env * gust_depth * (1.0 + kick_gust * kick);

    // ---- optical depth -----------------------------------------------------
    float tau = max(dens, 0.0) * density * (1.0 + bass_density * bass) * (1.0 + gustA);

    // Forward scatter: the end nearer the sun is brighter and paler. Dust is
    // strongly forward-scattering, which is why a storm is blinding when you
    // look into the light and merely brown when you look away from it.
    float toward = saturate(0.5 + 0.5 * light_side * (p.x / max(aspect * 0.5, 1e-4)));
    tau *= 0.70 + 0.85 * toward;

    // A FLOOR under the density. The reference panel has no black anywhere - a
    // storm fills the air, and a wall with holes punched through to black reads
    // as smoke rather than as dust. This is the air that is always there.
    tau = max(tau, dens_floor);

    // Transmittance of the dark room behind the dust.
    float opacity = 1.0 - exp(-tau);

    // Thin to thick, with the forward-scatter side reaching the pale end sooner.
    float mixT = saturate(pow(opacity, 0.85) * (0.75 + 0.5 * toward));
    float3 col = lerp(dust_thin, dust_thick, mixT) * opacity;

    // ---- wind filaments ----------------------------------------------------
    // Hundreds of thin bright streaks, 1-3 px tall and metres long. This is the
    // reference's whole texture and a smooth density field cannot produce it:
    // the streaks are grains CAUGHT IN THE LIGHT, far finer than the masses they
    // travel through, so they are their own term at their own scale.
    if (filaments > 0.001) {
        float2 fq = float2(p.x * 2.2 + t * 2.4, p.y * 115.0);
        float  fs = fbm2D(fq, 2);
        // High power: only the very top of the noise survives, which turns a
        // field into discrete streaks rather than a wash.
        float  streak = pow(saturate(fs * 1.35), 9.0);
        col += dust_thick * streak * filaments * (0.35 + opacity);
    }

    // ---- the sun behind it -------------------------------------------------
    // The reference has a hot white-amber core burning through at about 0.70.
    // Without it the panel has no focus and the eye has nowhere to land.
    if (core_gain > 0.001) {
        float2 cp = p - float2((core_x - 0.5) * aspect, core_y);
        float  cr = length(cp / float2(1.5, 1.0)) / max(core_size, 0.02);
        float  hot = exp(-cr * cr);
        // Seen THROUGH the dust, so the same haze that lights the wall dims it.
        col += lerp(dust_thick, float3(1.0, 0.92, 0.72), 0.55) * hot * core_gain
             * saturate(1.2 - opacity * 0.5);
    }

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
