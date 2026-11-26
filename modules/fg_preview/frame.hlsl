// FG PREVIEW WALL — the look book's own framing, live.
//
// REBUILT against the client's stage mockups. Two things made the first version
// read as cheap, and both were my construction rather than my settings:
//
// 1. THE SPILL WAS A 1-D BLUR OF THE CONTENT. A narrow blur leaves the content's
//    own structure legible in the room, so a caustic net turned the whole
//    auditorium into rippled wallpaper. In the mockups the spill is a smooth
//    COLOUR gradient - the room takes the wall's colour, not its picture. So the
//    spill is now an average over a wide span, widening to the whole wall's
//    average with distance, and it carries no structure at all.
//
// 2. THE CROWD WAS A ROW OF FIGURES. Discrete people with gaps between them read
//    as clip-art at any quality. The mockups show a dense irregular MASS: heads
//    of many sizes overlapping into a ragged skyline with solid black beneath.
//    So the crowd is now built as a skyline - the upper envelope of many
//    overlapping domes - and everything below it is filled.
//
// Everything is still laid out from the real dimensions (26 x 2 m, DJ 1.8 m), so
// changing wall_m moves the crowd, the booth and the spill together.

RWTexture2D<float4> OutputUAV : register(u0);

float pvHash(float2 p) { return frac(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }
float pvHash1(float n) { return frac(sin(n * 91.3458) * 47453.5453); }

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;
    float  asp = res.x / res.y;

    // ---- wall geometry, from the real dimensions --------------------------
    float wallW  = wall_fill;
    float wallX0 = 0.5 - wallW * 0.5;
    float wallX1 = 0.5 + wallW * 0.5;
    float wallH  = wallW * (wall_h_m / max(wall_m, 0.1)) * asp;
    float wallY0 = wall_y;
    float wallY1 = wall_y + wallH;

    bool onWall = (uv.x > wallX0 && uv.x < wallX1 && uv.y > wallY0 && uv.y < wallY1);
    float wx = saturate((uv.x - wallX0) / max(wallW, 1e-4));
    float wy = saturate((uv.y - wallY0) / max(wallH, 1e-4));

    float3 col = float3(0.0, 0.0, 0.0);

    // ---- the panel --------------------------------------------------------
    if (onWall) {
        float3 c = _Tex0.SampleLevel(LinearSampler, float2(wx, wy), 0).rgb;

        // Real pixel pitch, drawn only while it is resolvable - below about 2 px
        // per LED it would alias into moire, which is a worse lie than no grid.
        if (pitch_mm > 0.01) {
            float leds   = (wall_m * 1000.0) / max(pitch_mm, 0.1);
            float px_per = (wallW * res.x) / leds;
            if (px_per > 2.0) {
                float ledsY = leds * (wall_h_m / wall_m);
                float gx = abs(frac(wx * leds)  - 0.5) * 2.0;
                float gy = abs(frac(wy * ledsY) - 0.5) * 2.0;
                c *= lerp(1.0, 1.0 - pitch_depth, smoothstep(0.55, 1.0, max(gx, gy)));
            }
        }

        // Cabinet seams every 500 mm.
        if (panel_gap > 0.001) {
            float s = abs(frac(wx * (wall_m / 0.5)) - 0.5) * 2.0;
            c *= lerp(1.0, 1.0 - 0.35 * panel_gap, smoothstep(0.90, 1.0, s));
        }

        col += c;
    }

    // The thin frame the mockups draw around the panel.
    {
        float bx = min(abs(uv.x - wallX0), abs(uv.x - wallX1));
        float by = min(abs(uv.y - wallY0), abs(uv.y - wallY1));
        bool inX = (uv.x > wallX0 - 0.002 && uv.x < wallX1 + 0.002);
        bool inY = (uv.y > wallY0 - 0.002 && uv.y < wallY1 + 0.002);
        float edge = 0.0;
        if (inX && inY) edge = (1.0 - smoothstep(0.0, 1.6 / res.y, min(bx * asp, by)));
        col += float3(0.26, 0.26, 0.28) * edge * 0.5;
    }

    // ---- spill: the room takes the wall's COLOUR, not its picture ----------
    // Sampled at FIXED positions, independent of this pixel. That is the whole
    // trick: any kernel centred on the pixel re-samples the content once per
    // tap, and against vertical lines each tap becomes its own ray - which is
    // what fanned the room into basketwork however wide the kernel got. Nine
    // fixed taps are collapsed into three zone averages and blended smoothly
    // across the width, so the room gets a gentle left-to-right colour change
    // and no structure at all.
    if (spill > 0.001 && !onWall) {
        float dy = (uv.y < wallY0) ? (wallY0 - uv.y) : (uv.y - wallY1);
        float reach = max(spill_reach, 0.02);
        float fall  = exp(-dy / reach);
        if (fall > 0.002) {
            float3 z[3];
            z[0] = float3(0.0, 0.0, 0.0);
            z[1] = float3(0.0, 0.0, 0.0);
            z[2] = float3(0.0, 0.0, 0.0);
            [unroll] for (int i = 0; i < 9; ++i) {
                float sx = ((float)i + 0.5) / 9.0;
                float3 c = (_Tex0.SampleLevel(LinearSampler, float2(sx, 0.30), 0).rgb
                          + _Tex0.SampleLevel(LinearSampler, float2(sx, 0.70), 0).rgb) * 0.5;
                int zi = (i < 3) ? 0 : ((i < 6) ? 1 : 2);
                z[zi] += c / 3.0;
            }

            // Smooth three-zone blend. Gaussian weights about each zone centre,
            // normalised, so there is no seam and no ray.
            float w0 = exp(-pow((wx - 1.0 / 6.0) / 0.30, 2.0));
            float w1 = exp(-pow((wx - 0.5)       / 0.30, 2.0));
            float w2 = exp(-pow((wx - 5.0 / 6.0) / 0.30, 2.0));
            float wsum = w0 + w1 + w2;
            float3 acc = (z[0] * w0 + z[1] * w1 + z[2] * w2) / max(wsum, 1e-4);

            float air    = haze * fall;
            float bounce = (uv.y > wallY1) ? floor_bounce * fall * 0.7 : 0.0;
            col += acc * spill * (air + bounce);
        }
    }

    // ---- crowd: a skyline, not a row of figures ---------------------------
    // The upper envelope of many overlapping domes of varying size, with solid
    // black beneath. A dome is a head-and-shoulders seen from behind; taking the
    // MAX over neighbours is what fuses them into one ragged mass instead of
    // leaving the gaps that made the first version read as clip-art.
    float silhouette = 0.0;
    float skyline    = 1.0;                       // uv.y of the crowd's top edge
    if (crowd > 0.001) {
        float headY = (0.23 / wall_h_m) * wallH * near_scale;   // uv.y per head
        float headX = headY * (res.y / res.x);
        float pitchX = headX * 1.25;                            // they overlap

        int depth = (int)clamp(floor(crowd_rows), 1.0, 5.0);
        for (int r = 0; r < depth; ++r) {
            float fr    = (float)r;
            float scale = 1.0 - 0.13 * fr;
            float baseY = crowd_y - 0.030 * fr;

            float idx = floor(uv.x / max(pitchX * scale, 1e-5));
            [unroll] for (int k = -2; k <= 2; ++k) {
                float id = idx + (float)k;
                float h1 = pvHash(float2(id, fr * 13.7));
                float h2 = pvHash(float2(id, fr * 13.7 + 41.0));
                // Size varies a lot: a crowd is not uniform, and uniform heads
                // are the second giveaway after the gaps.
                float sz = (0.72 + 0.56 * h1) * scale;
                float cx = (id + 0.5 + (h2 - 0.5) * 0.55) * pitchX * scale;
                float d  = abs(uv.x - cx) / max(headX * sz, 1e-5);
                if (d < 1.0) {
                    float dome = sqrt(saturate(1.0 - d * d));
                    skyline = min(skyline, baseY - headY * sz * dome * 1.35);
                }
            }
        }
        silhouette = (uv.y > skyline) ? crowd : 0.0;

        // Arms: thin, nearly vertical, with a hand at the top. Sparse.
        if (crowd_arms > 0.001) {
            float apitch = headX * 3.0;
            float aidx = floor(uv.x / max(apitch, 1e-5));
            [unroll] for (int k2 = -1; k2 <= 1; ++k2) {
                float id = aidx + (float)k2;
                float ha = pvHash1(id * 2.17);
                if (ha < crowd_arms * 2.2) {
                    float ax = (id + 0.5 + (pvHash1(id * 5.3) - 0.5) * 0.6) * apitch;
                    // SHORT and THIN. An arm is a forearm above the heads, about
                    // one head-height of it - at two or three head-heights and a
                    // quarter of a head wide they read as lollipops on sticks.
                    float alen = headY * (0.85 + 0.85 * pvHash1(id * 7.7));
                    float atop = skyline - alen;
                    float lean = (pvHash1(id * 11.1) - 0.5) * headX * 0.5;
                    float t    = saturate((uv.y - atop) / max(alen, 1e-5));
                    float axx  = ax + lean * (1.0 - t);
                    float aw   = headX * lerp(0.065, 0.10, t);
                    if (uv.y > atop && uv.y < skyline && abs(uv.x - axx) < aw)
                        silhouette = crowd;
                    float dh = length(float2((uv.x - axx) / (headX * 0.15),
                                             (uv.y - atop) / (headY * 0.15)));
                    if (dh < 1.0) silhouette = crowd;
                }
            }
        }
    }

    // ---- DJ and booth ------------------------------------------------------
    float djCover = 0.0;
    if (dj > 0.001) {
        float djH    = (dj_height_m / wall_h_m) * wallH * near_scale;
        float boothW = (booth_m / wall_m) * wallW * near_scale;
        float cx = wallX0 + dj_x * wallW;
        float boothTop = wallY1 - wallH * 0.06;
        float boothBot = boothTop + djH * 0.38;
        if (abs(uv.x - cx) < boothW * 0.5 && uv.y > boothTop && uv.y < boothBot)
            djCover = 1.0;

        float headY = (0.23 / wall_h_m) * wallH * near_scale;
        float headX = headY * (res.y / res.x);
        // Head and shoulders clearing the booth.
        float2 q = float2((uv.x - cx) / max(headX, 1e-5),
                          (boothTop - uv.y) / max(headY, 1e-5));
        float sh = 1.0 - smoothstep(0.80, 1.00, length(q * float2(0.42, 2.10)));
        float hd = 1.0 - smoothstep(0.46, 0.54, length(q - float2(0.0, 0.95)));
        djCover = max(djCover, max(sh, hd) * dj);
        // One arm up.
        float2 a0 = float2(0.26, 0.55), a1 = float2(0.34, 2.45);
        float2 pa = q - a0, ba = a1 - a0;
        float  hh = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-5));
        float  dd = length(pa - ba * hh);
        float  rr = lerp(0.17, 0.10, hh);
        djCover = max(djCover, (1.0 - smoothstep(rr, rr + 0.035, dd)) * dj);
    }

    col *= (1.0 - saturate(max(silhouette, djCover)));

    // Phones: a few lit screens along the skyline. The one place a handful of
    // bright pixels belongs in this frame.
    if (crowd > 0.001 && phones > 0.001) {
        float cellX = 0.016;
        float cid = floor(uv.x / cellX);
        float hp  = pvHash1(cid * 3.71);
        if (hp < phones) {
            float px0 = (cid + 0.5 + (pvHash1(cid * 9.1) - 0.5) * 0.7) * cellX;
            float py0 = skyline + 0.004 + pvHash1(cid * 4.3) * 0.010;
            float d = length((uv - float2(px0, py0)) / float2(0.0020, 0.0042));
            col += float3(0.80, 0.86, 1.00) * exp(-d * d) * 0.50;
        }
    }

    // ---- frame -------------------------------------------------------------
    float2 vc = (uv - 0.5) * float2(1.0, 1.0 / asp);
    col *= (1.0 - vignette * saturate(pow(length(vc) * 1.5, 2.0))) * exposure;

    if (grain > 0.001) {
        float g = pvHash(floor(uv * res / 2.0) + frac(_Time) * 37.0) - 0.5;
        col += g * grain;
    }

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
