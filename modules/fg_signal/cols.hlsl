// Append the newest audio into the column ring, as min/max per column.
//
// MIN AND MAX, NOT A SAMPLE. A column of this wall is about 1.7 ms wide,
// which at 48 kHz is eighty-odd samples. Picking one of them and joining the
// dots is how an oscilloscope lies: a transient that peaked between the picks
// simply vanishes, and the trace looks quieter than the music. Drawing the
// span the signal actually covered inside the column cannot miss a peak, and
// it is what gives the reference's trace its solid body.

#define SIG_COLS 1408u
#define PCM_RING 16384u

RWStructuredBuffer<float4> Hist : register(u0);
StructuredBuffer<float4>   St   : register(t1);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    uint emit      = (uint)clamp(St[1].y, 0.0, 64.0);
    uint startCol  = (uint)clamp(St[1].z, 0.0, (float)(SIG_COLS - 1u));
    uint startRing = (uint)clamp(St[1].w, 0.0, (float)(PCM_RING - 1u));
    float spc      = max(St[2].x, 1.0);

    [loop] for (uint i = 0u; i < emit; ++i) {
        uint col  = (startCol + i) % SIG_COLS;
        uint base = startRing + (uint)((float)i * spc);
        uint n    = (uint)spc;

        float mn = 1e9, mx = -1e9, acc = 0.0;
        [loop] for (uint k = 0u; k < n; ++k) {
            uint r = (base + k) % PCM_RING;
            float v = 0.5 * (_Data0[1u + r].left + _Data0[1u + r].right);
            mn = min(mn, v);
            mx = max(mx, v);
            acc += v * v;
        }
        if (mn > mx) { mn = 0.0; mx = 0.0; }

        Hist[col] = float4(mn, mx, sqrt(acc / max((float)n, 1.0)), 1.0);
    }
}
