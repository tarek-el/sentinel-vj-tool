// How much new audio arrived, where it goes, and where the hits landed.
// One thread: this is serial ring bookkeeping, not a pixel job.
//
// Slot layout:
//   St[0] = (write column, previous PCM cursor, leftover samples, marker write)
//   St[1] = (drift phase, columns to emit, first column, first ring index)
//   St[2] = (samples per column, sample rate, hit envelope, previous kick count)
//   St[3] = (rms left, rms right, peak, spare)
//   St[8 + i] = marker: (column, dB, gap ms, age in sweeps)

#define SIG_COLS 1408u
#define PCM_RING 16384u

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);

    uint cur = _Data0[0].write_cursor % PCM_RING;
    uint sr  = max(_Data0[0].sample_rate, 1u);

    float4 a = St[0];
    float4 b = St[1];
    float4 c = St[2];

    // Samples each column of the wall represents.
    float spc = max((float)sr * time_span * 0.001 / (float)SIG_COLS, 1.0);

    uint prev = (uint)clamp(a.y, 0.0, (float)(PCM_RING - 1u));
    uint newS = (cur + PCM_RING - prev) % PCM_RING;

    // A stall, a reload or the very first cook can leave `prev` meaningless.
    // Reading most of a ring as "new" would smear one frame of audio across
    // the whole wall, so treat an implausible jump as no new audio at all.
    if (newS > 12000u) newS = 0u;

    float acc  = a.z + (float)newS;
    uint  emit = (uint)floor(acc / spc);
    emit = min(emit, 64u);
    acc -= (float)emit * spc;

    uint startCol  = (uint)clamp(a.x, 0.0, (float)(SIG_COLS - 1u));
    uint startRing = prev;

    // ---- levels, from the most recent samples ----------------------------
    float sl = 0.0, sr2 = 0.0, pk = 0.0;
    const uint NL = 1024u;
    [loop] for (uint k = 0u; k < NL; ++k) {
        uint r = (cur + PCM_RING - 1u - k) % PCM_RING;
        float L = _Data0[1u + r].left;
        float R = _Data0[1u + r].right;
        sl  += L * L;
        sr2 += R * R;
        pk   = max(pk, max(abs(L), abs(R)));
    }
    sl  = sqrt(sl / (float)NL);
    sr2 = sqrt(sr2 / (float)NL);

    // ---- the hit marker --------------------------------------------------
    // Driven by the band detector's MONOTONIC counter, so one drum is one
    // marker: an envelope threshold would fire again on the decay.
    float kc = kick_count;
    uint  mw = (uint)clamp(a.w, 0.0, 7.0);
    if (kc != c.w && kc > 0.0) {
        uint prevIdx = (mw + 7u) % 8u;
        float prevCol = St[8u + prevIdx].x;

        float msPerCol = time_span / (float)SIG_COLS;
        float dcol = (float)startCol - prevCol;
        if (dcol < 0.0) dcol += (float)SIG_COLS;          // the sweep wrapped
        float gapMs = dcol * msPerCol;

        float db = 20.0 * log10(max(pk, 1e-5));

        St[8u + mw] = float4((float)startCol, db, gapMs, 0.0);
        mw = (mw + 1u) % 8u;
    }

    // Age every marker by the sweep fraction covered this cook, so they fade
    // out over roughly one lap instead of sitting there for ever.
    float lap = (float)emit / (float)SIG_COLS;
    [unroll] for (uint mi = 0u; mi < 8u; ++mi) {
        float4 m = St[8u + mi];
        m.w += lap;
        St[8u + mi] = m;
    }

    float hitE = max(saturate(hit), c.z * pow(0.22, dt));

    St[0] = float4((float)((startCol + emit) % SIG_COLS), (float)cur, acc, (float)mw);
    St[1] = float4(frac(b.x + dt * 0.041 * speed_mul), (float)emit,
                   (float)startCol, (float)startRing);
    St[2] = float4(spc, (float)sr, hitE, kc);
    St[3] = float4(sl, sr2, pk, 0.0);
}
