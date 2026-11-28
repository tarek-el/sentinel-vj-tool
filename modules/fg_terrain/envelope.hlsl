// One thread per column: fifty depths, with hidden-line removal.
//
// The visibility test is a RUNNING MINIMUM of screen height from the nearest
// row outward. A row further away is visible only where it climbs above
// everything already drawn in front of it, which is exactly how a ridgeline
// drawing works and why this cannot be done per cell in parallel - each row's
// answer depends on every nearer row in the same column.

#include "terrain.hlsli"

RWStructuredBuffer<float4> Env : register(u0);
StructuredBuffer<float4>   St  : register(t1);

[numthreads(64, 1, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint col = DTid.x;
    if (col >= TR_COLS) return;

    float4 s0 = St[0];
    float flight = s0.x;
    float hitE   = s0.w;
    float2 wdrift = St[2].xy;   // surface motion, independent of flight

    float aspect = 13.0;
    float x_h = ((float)col + 0.5) / (float)TR_COLS * aspect;

    float rel = relief * (1.0 + 0.18 * kick * audio_depth + 0.5 * hitE);

    // Near to far. `minY` is the lowest screen height drawn so far, and a
    // smaller y is higher up the frame.
    float minY = 1e9;

    [loop] for (uint k = 0u; k < TR_ROWS; ++k) {
        float z = trZ(k);

        // World position this column looks at, at this depth. Same
        // perspective as the rest of the show: lateral spread grows with z.
        float X = (x_h - aspect * 0.5) * z * 0.14;
        float Z = z + flight;

        // RUGGEDNESS VARIES ACROSS THE MAP, not just height.
        //
        // Measured black floor was 0.31 against the reference's 0.59: the
        // reference has long flat stretches that fall under the relief gate
        // and go genuinely black, and the dark is half of why it reads as a
        // landscape. This build was rugged EVERYWHERE, so the gate never
        // fired and the whole 26 m filled with wave.
        //
        // A low-frequency mask on the AMPLITUDE gives plains and mountains:
        // where it is low the ground is nearly flat, the gate kills it, and
        // the frame gets its black back.
        // MASK FREQUENCY MATCHED TO WHAT THE FRAME ACTUALLY SPANS.
        //
        // The first attempt sampled the mask at X * 0.085. X is the WORLD
        // lateral coordinate, which at the near rows spans only about +/-0.9,
        // so the whole 26 m wall sampled a sixth of one noise cell: the mask
        // was effectively a single constant, and when that constant came out
        // low it flattened the entire landscape into the fifty parallel
        // lines this module exists to avoid. Same class of error as the
        // terrain noise cell before it.
        //
        // Driving it from the SCREEN coordinate instead gives a fixed number
        // of ranges across the wall whatever the depth - about seven - and
        // scrolling it in Z keeps them moving toward the viewer on the
        // flight. Ranges hold their place laterally, which on a 26 m wall is
        // what you want anyway: the composition stays put while the ground
        // flows through it.
        float rug = smoothstep(0.26, 0.70,
                        trValue(float2(x_h * 0.46, Z * 0.30) + 17.3));
        // The SURFACE is sampled with its own drift added; the ruggedness
        // mask is NOT, so the mountain ranges hold their place on the wall
        // while the detail crosses them.
        float2 sco = float2(X + wdrift.x, Z + wdrift.y);
        float h = trHeight(sco, terrain_scale) * (0.06 + 0.94 * rug);

        float y = trBase(z) - h * rel * 0.59 / pow(z, 0.85);

        // Local relief: how much the ground changes across one column here.
        // This is what decides whether a stretch is drawn at all.
        // SAME FACTOR ON THE NEIGHBOURS. Scaling h alone made slope a
        // measure of the mask rather than of the ground.
        float rugA = 0.06 + 0.94 * rug;
        float hx = trHeight(sco + float2(0.06 * z, 0.0), terrain_scale) * rugA;
        float hz = trHeight(sco + float2(0.0, 0.06), terrain_scale) * rugA;
        float slope = abs(hx - h) + abs(hz - h);

        float vis = (y < minY - 1e-5) ? 1.0 : 0.0;
        minY = min(minY, y);

        Env[col * TR_ROWS + k] = float4(y, vis, slope, h);
    }
}
