// The lane march. One thread, 702 steps, 39 lanes.
//
// At each step a lane either carries a net onward, jogs it one lane
// diagonally if the neighbour is free, ends it in a via, or starts a new one.
// Whether a net may exist at all is decided by a stretched noise mask, which
// is what produces thin bundles separated by dark channels instead of an
// even field of stripes - the single thing standing between this look and
// the repeating pattern the show rules forbid.
//
// Each cell records the DISTANCE ALONG ITS NET. That is what lets the draw
// pass light a pulse without following any path: a pulse is a bright band at
// a particular distance, and every cell already knows its own.

#define CQ_STEPS 702u
#define CQ_LANES 39u

RWStructuredBuffer<float4> Map : register(u0);
StructuredBuffer<float4>   St  : register(t1);

float cHash(float2 p)
{
    uint2 q = asuint(int2(p));
    uint  h = q.x * 1597334677u ^ q.y * 3812015801u;
    h ^= h >> 15; h *= 2246822519u;
    h ^= h >> 13; h *= 3266489917u;
    h ^= h >> 16;
    return (float)(h & 0x00ffffffu) / 16777216.0;
}

float cValue(float2 p)
{
    float2 i = floor(p), f = p - i;
    float2 u = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(cHash(i), cHash(i + float2(1, 0)), u.x),
                lerp(cHash(i + float2(0, 1)), cHash(i + float2(1, 1)), u.x), u.y);
}

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float seed = St[0].z;

    // Per-lane running state, held in registers across the march.
    float netId[CQ_LANES];
    float dist[CQ_LANES];
    [unroll] for (uint L0 = 0u; L0 < CQ_LANES; ++L0) { netId[L0] = 0.0; dist[L0] = 0.0; }

    float nextNet = 1.0;

    [loop] for (uint s = 0u; s < CQ_STEPS; ++s) {
        float fx = (float)s;

        [loop] for (uint L = 0u; L < CQ_LANES; ++L) {
            // Stretched noise: wide along the board, narrow across it, so
            // the allowed region forms long channels rather than blobs.
            float mask = cValue(float2(fx * 0.013 + seed * 3.1,
                                       (float)L * 0.21 + seed * 1.7));
            bool allowed = mask < density;

            float n = netId[L];
            float d = dist[L];
            float dir = 0.0;          // -1 jog up, 0 straight, +1 jog down
            float flag = 0.0;         // 1 start, 2 via end

            if (!allowed) {
                if (n > 0.5) { flag = 2.0; }     // the net ends here, in a via
                n = 0.0; d = 0.0;
            } else if (n < 0.5) {
                // Start a new net, sometimes.
                float r = cHash(float2(fx * 1.7 + seed * 11.0, (float)L * 5.3));
                if (r < 0.055) { n = nextNet; nextNet += 1.0; d = 0.0; flag = 1.0; }
            } else {
                d += 1.0;
                // Occasionally jog a lane, which is what gives the 45 degree
                // doglegs a real board has where a trace steps around a pad.
                float r = cHash(float2(fx * 3.1 + seed * 7.0, (float)L * 2.9 + 13.0));
                if (r < 0.030 && L > 0u)              dir = -1.0;
                else if (r > 0.970 && L < CQ_LANES - 1u) dir = 1.0;

                // End long runs in a via.
                if (d > 90.0 && cHash(float2(fx, (float)L * 1.3)) < 0.06) {
                    flag = 2.0; n = 0.0; d = 0.0;
                }
            }

            netId[L] = n;
            dist[L]  = d;
            Map[s * CQ_LANES + L] = float4(n, dir, d, flag);
        }
    }
}
