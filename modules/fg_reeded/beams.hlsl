// 02 REEDED GLASS, part 1 — the light behind the glass.
//
// REBUILT against the look book. The first version was a fan of raking shafts
// from emitters above the wall, which gave a comb of hard diagonals. The book's
// panel is softer and far more even: a deep blue field with broad VERTICAL
// pools of light standing behind the glass - cold white across most of the wall
// and warm at one end - sliced by a fine, uniform rib field.
//
// Vertical is also the only orientation the ribs can show properly. A flute is a
// vertical cylinder, so it compresses horizontally and not at all vertically: a
// pool with a vertical axis keeps its shape through the glass and gets chopped
// into bands, while a diagonal shaft gets smeared into a staircase that reads as
// the glass's doing rather than the light's.
//
// Full resolution on purpose - the pools are soft, but the ribs downstream are
// 47 px apart and they sample this buffer at a point. Softness here is in the
// CONTENT, not in the resolution.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

float rdHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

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

    float t    = St[0].x;
    float trav = St[0].y;                       // pools travelling, in wall widths
    float sweep = St[1].y * streak_sweep;       // streaks sweeping across
    float halfW = aspect * 0.5;
    int   n     = (int)clamp(floor(beam_count), 1.0, 9.0);

    // The ground: a deep blue field, brighter toward the top where the light
    // comes from. The look book's panel is never black - it is a lit blue wall
    // with brighter pools on it, and starting from black is what made the first
    // version read as beams in a void.
    float3 col = ground_color * ground_gain * (0.45 + 0.55 * saturate(p.y + 0.5));

    for (int i = 0; i < n; ++i) {
        float fi = (float)i;
        float fx = (n > 1) ? ((fi + 0.5) / (float)n - 0.5) : 0.0;

        // TWO motions, deliberately separate. Wander keeps each pool near its
        // home so the wall stays balanced at any moment. Travel moves the whole
        // set ALONG the wall and wraps, which is the pass-by reading - light
        // going past behind a fluted window - and is the one motion that makes a
        // 26 m strip feel like it continues past both ends.
        float rate = 0.45 + 0.70 * rdHash(fi + 3.1);
        // Wrapped in normalised position, so a pool leaving the right-hand end
        // arrives at the left rather than the set emptying out.
        float u  = frac((fi + 0.5) / (float)n + trav);
        float cx = (u - 0.5) * 2.0 * halfW * beam_spread
                 + swing * sin(t * rate + fi * 2.3) * 0.9;

        float dx = (p.x - cx);
        // A slight lean, so the pools are not perfectly plumb. Small: past about
        // 0.2 they stop reading as light standing behind glass.
        dx += beam_tilt * p.y * 0.55;

        float w    = max(beam_width, 1e-3) * (1.0 + 0.25 * rdHash(fi + 17.0));
        float core = exp(-pow(dx / (w * beam_core), 2.0));
        float halo = exp(-pow(dx / w, 2.0));

        // Light enters from above, so each pool fades down the wall. This is the
        // gradient that tells the eye the source is up there and not behind.
        float vert = exp(-max(0.5 - p.y, 0.0) * beam_atten * 2.2);

        // Haze grain belongs to the air, so it travels with the pool.
        float hz = 1.0 - beam_haze * 0.5
                 + beam_haze * fbm2D(float2(dx * 2.2, p.y * 1.6 + t * 0.2 + fi * 9.1), 3);

        float3 c = lerp(beam_color, beam_warm, (float)(i & 1));
        col += c * (core * (1.0 + kick_flare * kick) + halo * 0.45) * vert * hz;
    }

    // ---- diagonal refraction streaks ---------------------------------------
    // The reference has two bright white diagonals smearing across many flutes.
    // They are not light sources - they are a reflection sliding across the glass
    // at an angle to the ribs, which is why they cross the flute structure
    // instead of lying along it, and they are the only thing in the panel that
    // does.
    if (streak_gain > 0.001) {
        [unroll] for (int k = 0; k < 2; ++k) {
            float fk = (float)k;
            // Sweep carries them across and wraps; the sine is kept as a slow
            // unrest on top, so at sweep 0 they still drift rather than freeze.
            float su = frac(streak_x + fk * 0.19 + sweep);
            float sx = (su - 0.5) * aspect
                     + sin(t * (0.23 + 0.11 * fk) + fk * 2.0) * 0.8;
            // Leaning hard, so it cuts across the ribs.
            float d = (p.x - sx - p.y * streak_lean) / max(streak_width, 1e-3);
            col += float3(1.0, 0.98, 0.94) * exp(-d * d) * streak_gain;
        }
    }

    // ---- bokeh ---------------------------------------------------------------
    // Small round out-of-focus highlights - something bright well behind the
    // glass. Round, not flute-shaped, because they sit far enough back that the
    // ribs no longer resolve them.
    if (dot_gain > 0.001) {
        [unroll] for (int d2 = 0; d2 < 8; ++d2) {
            float fd = (float)d2;
            float hx = frac(sin(fd * 12.9898) * 43758.5453);
            float hy = frac(sin(fd * 78.2330) * 24634.6345);
            float2 dp = p - float2((hx - 0.5) * aspect, (hy - 0.5) * 0.75);
            float dd = length(dp) / max(dot_size, 1e-3);
            col += float3(1.0, 0.95, 0.88) * exp(-dd * dd * 3.0) * dot_gain;
        }
    }

    OutputUAV[pix] = float4(max(col * beam_gain, 0.0), 1.0);
}
