// fg_bands.hlsli — shared layout and helpers for the FairGround band detector.
//
// Detection model (reimplemented for this show from the Audio Bands architecture
// in projects/cloth_lab/modules/cloth_bands):
//
//   E     = weighted mean of the band's spectrum bins
//   flux  = max(0, dB(E) - reference)        reference = fixed_ref_db, or the band's own baseline
//   fire  = local PEAK of flux above threshold AND refractory elapsed
//
// Firing on a local peak rather than "above threshold" is the part that matters:
// above-threshold fires twice per drum because the decay stays over the line, and
// the upward crossing silently swallows hits once dense material stops returning
// below the line between them.

#ifndef FG_BANDS_HLSLI
#define FG_BANDS_HLSLI

#define FG_LANES        3u
#define FG_TRACE        256u    // hops of history drawn per lane
#define FG_TRACE_BASE   13u
#define FG_SILENCE_DB   -70.0   // signal gate: a lane under this cannot fire
#define FG_THRESH_MAX   48.0

// --- det buffer layout -------------------------------------------------------
// [lane*4 + 0] (base_db, last_fire_hop, hop_count, env)
// [lane*4 + 1] (count,   read_cursor,   write_idx, peak_flux)
// [lane*4 + 2] (level_peak_db, gated, spare, spare)
// [lane*4 + 3] (cur_flux, cur_thr, spare, spare)
// [12]         (bass, mid, treble, level)
// [13 + lane*FG_TRACE + k] (flux, thr, fired, level_db)
uint fgA(uint lane)     { return lane * 4u + 0u; }
uint fgB(uint lane)     { return lane * 4u + 1u; }
uint fgC(uint lane)     { return lane * 4u + 2u; }
uint fgD(uint lane)     { return lane * 4u + 3u; }
#define FG_GLOBALS 12u
uint fgTrace(uint lane, uint idx) { return FG_TRACE_BASE + lane * FG_TRACE + (idx % FG_TRACE); }

// Safe amplitude -> dB. Defined locally rather than taken from the audio feature
// so the floor is visible next to the gate that uses it.
float fgDb(float a) { return 20.0 * log10(max(a, 1e-7)); }

// Advance a lagging consumer to the oldest hop the ring still holds. Without it a
// fresh cursor of 0 against a generation counter in the millions spins the loop.
uint fgCatchupStart(uint cursor, uint latest, uint capacity) {
    uint oldest = (latest + 1u > capacity) ? (latest + 1u - capacity) : 0u;
    return max(cursor, oldest);
}

// Gaussian weight across a band: the centre counts most, so the exact edges matter
// less and a wide band still tracks its core. Level is divided by the weight sum,
// so widening a band never raises its level or forces a threshold re-tune.
float fgWeight(float hz, float lo, float hi) {
    if (hz < lo || hz > hi) return 0.0;
    float c = 0.5 * (lo + hi);
    float halfW = max(0.5 * (hi - lo), 1e-3);
    float t = (hz - c) / halfW;
    return exp(-2.0 * t * t);
}

// Log-frequency mapping used by both the column reducer and the renderer, so the
// band shading always lands exactly on the bins it measures.
#define FG_HZ_MIN 24.0
#define FG_HZ_MAX 16000.0
float fgHzToX(float hz) {
    return saturate(log2(max(hz, FG_HZ_MIN) / FG_HZ_MIN) / log2(FG_HZ_MAX / FG_HZ_MIN));
}
float fgXToHz(float x) {
    return FG_HZ_MIN * pow(FG_HZ_MAX / FG_HZ_MIN, saturate(x));
}

#endif
