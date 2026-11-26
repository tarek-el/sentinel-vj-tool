// 09 LIGHT BEHIND GLASS, part 1 — the lamps.
//
// REBUILT against the client's raw panel, which is a specific COMPOSITION and
// not a row of anything:
//
//   - the left third of the wall is essentially black;
//   - a warm dusty smear climbs from low on the left toward the right;
//   - ONE hot pool sits at about 0.72 across, just above centre;
//   - a cooler blue pool sits immediately to its right, dimmer.
//
// So this pass places those elements explicitly. A symmetric spread of N lamps
// cannot produce it at any setting, which is why the previous two attempts -
// six pools, then three - both read as a lamp rack however they were tuned.
//
// The diffuser transfer function still governs each pool: a ballistic core that
// goes straight through plus a scattered halo whose radius is the GAP, stretched
// horizontally because a diffuser lit at a grazing angle spreads along the pane.
//
// HALF SCALE: extents from GetDimensions, not from _Resolution.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

// Distance from p to segment ab.
float segDist(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    float h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-6));
    return length(pa - ba * h);
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 res    = float2(W, H);
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    p.y = -p.y;

    float t  = St[0].x;
    float t2 = St[0].y;

    float halfW = aspect * 0.5;
    float g = max(gap, 0.01) * (1.0 + bass_gap * bass);
    float str = max(pool_stretch, 0.1);

    // Pool positions, as fractions of the wall, drifting slightly.
    float wx  = (pool_x - 0.5) * aspect + wander * sin(t * 0.7) * 0.6;
    float wy  = pool_y + wander * cos(t2 * 0.9) * 0.5;
    float2 hot  = float2(wx, wy);
    float2 cool = float2(wx + cool_offset * aspect, wy + 0.04);

    float3 col = float3(0.0, 0.0, 0.0);

    // ---- the hot pool ------------------------------------------------------
    {
        float2 d = (p - hot) / float2(str, 1.0);
        float r = length(d);
        float halo = exp(-pow(r / g, 2.0));
        float core = exp(-pow(r / (g * 0.22), 2.0)) * core_pass * (1.0 + kick_core * kick);
        col += light_color * (halo + core);
    }

    // ---- the cool pool, dimmer --------------------------------------------
    {
        float2 d = (p - cool) / float2(str * 0.75, 1.0);
        float r = length(d);
        float halo = exp(-pow(r / (g * 0.85), 2.0));
        col += light_alt * halo * cool_gain;
    }

    // ---- the dusty smear ---------------------------------------------------
    // A shaft of lit dust running up to the hot pool from low and to the left.
    // Its width grows and its brightness falls toward the far end, so it reads as
    // depth rather than as a drawn wedge.
    if (smear_gain > 0.001) {
        float2 far_ = hot - float2(smear_len * aspect, smear_drop);
        float  ds   = segDist(p, far_, hot);
        // How far along the smear this pixel is, 0 at the pool, 1 at the far end.
        float  along = saturate(length(p - hot) / max(smear_len * aspect, 1e-4));
        float  wsm   = g * (0.45 + 1.15 * along);
        float  fade  = exp(-along * 2.1);
        float  hz    = 0.72 + 0.56 * fbm2D(float2(p.x * 1.1 + t * 0.15, p.y * 2.4), 3);
        col += light_color * exp(-pow(ds / wsm, 2.0)) * fade * hz * smear_gain;
    }

    // ---- the dark end ------------------------------------------------------
    // The reference's left third is black. Nothing in the geometry above would
    // produce that on its own, and without it the pane lights edge to edge and
    // the composition loses the long run-up that makes the pool read as distant.
    float ramp = smoothstep(dark_end, dark_end + 0.35, uv.x);
    col *= lerp(1.0, ramp, dark_amount);

    OutputUAV[pix] = float4(max(col * light_gain, 0.0), 1.0);
}
