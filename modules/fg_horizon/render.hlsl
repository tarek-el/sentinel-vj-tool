// 11 HEAT HORIZON — my own look, offered alongside the look book's ten.
//
// A 26 x 2 m strip IS a horizon, and this is the only look in the set that
// treats the wall as a view with distance in it rather than as a surface with
// something on it.
//
// The optics are a real INFERIOR MIRAGE - the one that makes a road look wet.
// Air touching hot ground is less dense than the air above, so rays from the sky
// bend upward and arrive from BELOW the horizon: you see the sky, inverted, on
// the ground. Two consequences fall out of doing it properly rather than
// blurring something:
//
//   - the reflection is INVERTED, so a bright mass in the sky hangs upside down
//     beneath the horizon;
//   - its displacement GROWS toward the horizon, because grazing rays spend the
//     longest in the hot layer. That is why a real mirage dissolves INTO the
//     horizon line instead of stopping somewhere, and it is the cue that sells
//     the whole thing.
//
// The shimmer is the turbulent part of the same layer: cells of warm air rising.
// So the noise is stretched VERTICALLY and travels UPWARD. Stretched the other
// way it becomes a water ripple, which is a different phenomenon entirely.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

float hzHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

// The sky, as a function of height above the horizon and position along it.
// Called twice: once looking up, once for what the hot layer reflects.
float3 skyAt(float x, float hAbove, float t, int nm, float aspect)
{
    // Vertical gradient: hottest at the horizon, falling away with height.
    float grad = exp(-max(hAbove, 0.0) / 0.42);
    float3 col = sky_color * grad;

    // Soft bright masses sitting along the horizon. These are what the mirage
    // has to reflect - with a bare gradient there is nothing in the reflection
    // to be recognised AS a reflection.
    for (int i = 0; i < nm; ++i) {
        float fi = (float)i;
        float cx = ((fi + 0.5) / (float)nm - 0.5) * aspect
                 + sin(t * (0.5 + 0.4 * hzHash(fi)) + fi * 2.1) * 0.6;
        float w  = mass_width * (0.7 + 0.6 * hzHash(fi + 7.0));
        float d  = (x - cx) / max(w, 1e-3);
        // SUPER-GAUSSIAN and stronger. A plain gaussian at this width merged the
        // masses into one continuous band along the horizon, which is why the
        // look read as a bare orange gradient: with nothing DISTINCT in the sky,
        // the inverted reflection below has nothing recognisable to invert, and
        // the whole mirage - the one idea here - became invisible. Separate hot
        // patches with dark sky between them are what a hot horizon actually
        // looks like, and what makes the reflection legible as a reflection.
        float m  = exp(-pow(d * d, 1.4)) * exp(-max(hAbove, 0.0) / 0.22);
        col += sky_hot * m * 0.95;
    }
    return col;
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res    = _Resolution.xy;
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    // +y UP, one unit is the wall height.
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    p.y = -p.y;

    float t  = St[0].x;      // mass drift
    float t2 = St[0].y;      // shimmer rise
    int   nm = (int)clamp(floor(masses), 1.0, 6.0);

    float hy = (0.5 - horizon_pos);        // horizon in the same +y-up units
    float dh = p.y - hy;                 // signed height above the horizon

    // ---- the hot layer -----------------------------------------------------
    // Convection cells: stretched vertically, travelling upward.
    float2 sq = float2(p.x * shimmer_scale, p.y * shimmer_scale * 0.22 - t2);
    float  sh = fbm2D(sq, 3) - 0.5;
    float  amt = shimmer * (1.0 + bass_shimmer * bass);

    float3 col;

    if (dh >= 0.0) {
        // ---- sky -----------------------------------------------------------
        // The shimmer thins with height, because the hot layer does.
        float layer = exp(-dh / max(mirage_depth, 1e-3));
        col = skyAt(p.x + sh * amt * layer * 0.5, dh, t, nm, aspect);
    } else {
        // ---- ground, carrying the mirage ------------------------------------
        float below = -dh;
        // How much of the hot layer this ray grazed: 1 at the horizon, falling
        // away beneath it. THIS is the term that makes the reflection dissolve
        // into the line rather than stopping at an edge.
        float layer = exp(-below / max(mirage_depth, 1e-3));

        // INVERTED: looking down at the hot air, the sky arrives upside down, so
        // height below the horizon maps to height ABOVE it.
        float hRefl = below * 1.35;
        float3 refl = skyAt(p.x + sh * amt * layer, hRefl, t, nm, aspect);

        float3 dirt = ground_color * (0.55 + 0.45 * fbm2D(float2(p.x * 3.0, p.y * 9.0), 2));
        col = lerp(dirt, refl, saturate(layer * mirage));
    }

    // ---- the horizon line --------------------------------------------------
    // Where ground meets sky the hot layer is edge-on and effectively infinite,
    // so the line itself is the brightest thing in the frame.
    float lw = max(horizon_soft, 0.5) / res.y;
    float hline = exp(-pow(dh / lw, 2.0));
    col += sky_hot * hline * horizon_gain * (1.0 + kick_flare * kick);

    // ---- air grain ---------------------------------------------------------
    if (grain > 0.001) {
        float g = hzHash(dot(floor(uv * res / 2.0), float2(1.0, 311.7)) + floor(_Time * 24.0)) - 0.5;
        col += g * grain * 0.5;
    }

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
