// Reduce the newest 1024-bin hop to one value per display column, ONCE per frame.
// Doing it per-pixel would repeat the bin scan for every row of the strip.

#include "fg_bands.hlsli"

RWStructuredBuffer<float4> Cols : register(u0);

[numthreads(64, 1, 1)]
void main(uint3 tid : SV_DispatchThreadID) {
    uint col = tid.x;
    uint colCount = (uint)max(_Resolution.x, 1.0);
    if (col >= 1536u) return;
    if (col >= colCount) { Cols[col] = float4(-200.0, -200.0, 0.0, 0.0); return; }

    uint capacity = max(_Data0_HopCapacity, 1u);
    uint latest   = _Data0_Generation;
    uint vcount   = max(_Data0_ValueCount, 1u);
    uint total    = (uint)_Data0_Count;

    float4 prev = Cols[col];
    float held = prev.y;

    uint slot  = latest % capacity;
    uint sbase = slot * vcount;
    if (sbase + vcount > total || _Data0[sbase].generation_counter != latest) {
        Cols[col] = float4(prev.x, held - 0.6, 0.0, 0.0);
        return;
    }

    uint sr = _Data0[sbase].sample_rate;
    uint ff = _Data0[sbase].fft_size;
    if (sr == 0u || ff == 0u) { Cols[col] = prev; return; }
    float binHz = (float)sr / (float)ff;

    // Each column owns the frequency span between its own left and right edges,
    // so a log axis gathers many bins per column high up and interpolates low down.
    float x0 = (float)col / (float)colCount;
    float x1 = (float)(col + 1u) / (float)colCount;
    float hz0 = fgXToHz(x0), hz1 = fgXToHz(x1);

    int b0 = (int)floor(hz0 / binHz);
    int b1 = (int)ceil(hz1 / binHz);
    b0 = clamp(b0, 0, (int)vcount - 1);
    b1 = clamp(b1, b0, (int)vcount - 1);

    float m = 0.0;
    [loop] for (int b = b0; b <= b1; ++b) m = max(m, _Data0[sbase + (uint)b].magnitude);

    float db = fgDb(m) + input_gain_db;
    // Peak hold with a slow fall, so a transient stays legible for a few frames.
    held = max(db, held - 55.0 * max(_DeltaTime, 0.0));
    Cols[col] = float4(db, held, 0.0, 0.0);
}
