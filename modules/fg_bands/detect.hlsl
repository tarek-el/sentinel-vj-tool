// Detection. One thread per lane; the fourth thread computes the broadband
// readings (bass / mid / treble / level) the softer looks ride on.

#include "fg_bands.hlsli"

RWStructuredBuffer<float4> Det : register(u0);

// Parameters cannot be indexed, so getters rather than a local array: a local
// array initialised from cbuffer values can silently come out wrong depending on
// how the HLSL optimizer folds it.
float fgLo(uint lane)  { return (lane == 0u) ? kick_lo_hz : (lane == 1u) ? snare_lo_hz : hat_lo_hz; }
float fgHi(uint lane)  { return (lane == 0u) ? kick_hi_hz : (lane == 1u) ? snare_hi_hz : hat_hi_hz; }
float fgThr(uint lane) { return (lane == 0u) ? kick_thresh_db : (lane == 1u) ? snare_thresh_db : hat_thresh_db; }
float fgRef(uint lane) { return (lane == 0u) ? kick_min_gap_ms : (lane == 1u) ? snare_min_gap_ms : hat_min_gap_ms; }

// Weighted mean magnitude of one hop between two frequencies.
float fgBandEnergy(uint sbase, uint vcount, float binHz, float lo, float hi) {
    int b0 = max((int)floor(lo / binHz) - 1, 0);
    int b1 = min((int)ceil(hi / binHz) + 1, (int)vcount - 1);
    float esum = 0.0, wsum = 0.0;
    [loop] for (int b = b0; b <= b1; ++b) {
        float hz = ((float)b + 0.5) * binHz;
        float w = fgWeight(hz, lo, hi);
        if (w <= 0.0) continue;
        esum += w * _Data0[sbase + (uint)b].magnitude;
        wsum += w;
    }
    return (wsum > 0.0) ? (esum / wsum) : 0.0;
}

[numthreads(4, 1, 1)]
void main(uint3 tid : SV_DispatchThreadID) {
    uint lane = tid.x;
    if (lane > FG_LANES) return;

    uint capacity = max(_Data0_HopCapacity, 1u);
    uint latest   = _Data0_Generation;
    uint vcount   = max(_Data0_ValueCount, 1u);
    uint total    = (uint)_Data0_Count;

    // ---- thread 3: broadband readings -------------------------------------
    if (lane == FG_LANES) {
        uint slot  = latest % capacity;
        uint sbase = slot * vcount;
        float4 g = Det[FG_GLOBALS];
        if (sbase + vcount <= total && _Data0[sbase].generation_counter == latest) {
            uint sr = _Data0[sbase].sample_rate;
            uint ff = _Data0[sbase].fft_size;
            if (sr > 0u && ff > 0u) {
                float binHz = (float)sr / (float)ff;
                // Normalised against the display floor so these read 0..1 and can
                // drive a parameter directly without a per-look rescale.
                float lo = fgDb(fgBandEnergy(sbase, vcount, binHz, 24.0, 160.0))   + input_gain_db;
                float md = fgDb(fgBandEnergy(sbase, vcount, binHz, 160.0, 2000.0)) + input_gain_db;
                float hi = fgDb(fgBandEnergy(sbase, vcount, binHz, 2000.0, 12000.0)) + input_gain_db;
                // Normalised across the whole display range, floor to 0 dB, so a
                // reading of 1.0 means a genuinely hot band rather than merely
                // "above the signal gate".
                float span = max(-db_floor, 1.0);
                float3 tgt = saturate((float3(lo, md, hi) - db_floor) / span);
                float lvl  = saturate(max(tgt.x, max(tgt.y, tgt.z)));
                // Asymmetric smoothing: these are continuous modulators, so they
                // rise quickly and fall at the shared output decay.
                float aUp = 1.0 - exp(-_DeltaTime / 0.030);
                float aDn = 1.0 - exp(-_DeltaTime / max(envelope_ms * 0.001, 0.005));
                g.x += (tgt.x - g.x) * ((tgt.x > g.x) ? aUp : aDn);
                g.y += (tgt.y - g.y) * ((tgt.y > g.y) ? aUp : aDn);
                g.z += (tgt.z - g.z) * ((tgt.z > g.z) ? aUp : aDn);
                g.w += (lvl   - g.w) * ((lvl   > g.w) ? aUp : aDn);
            }
        }
        Det[FG_GLOBALS] = saturate(g);
        return;
    }

    // ---- lanes 0..2: onset detection --------------------------------------
    float4 A = Det[fgA(lane)];
    float4 B = Det[fgB(lane)];
    float4 C = Det[fgC(lane)];

    float base      = A.x;
    float lastFire  = A.y;
    float hopCount  = A.z;
    float env       = A.w;
    float count     = B.x;
    uint  cursor    = (uint)max(B.y, 0.0);
    uint  writeIdx  = (uint)max(B.z, 0.0);
    float peakFlux  = B.w;
    float levelPeak = C.x;

    float loHz = fgLo(lane);
    float hiHz = fgHi(lane);
    float thr  = clamp(fgThr(lane), 0.0, FG_THRESH_MAX);
    float refMs = fgRef(lane);

    if (hiHz <= loHz) {
        env *= exp(-max(_DeltaTime, 0.0) / max(envelope_ms * 0.001, 0.005));
        Det[fgA(lane)] = float4(base, lastFire, hopCount, env);
        Det[fgC(lane)] = float4(-120.0, 1.0, 0.0, 0.0);
        return;
    }

    uint start = fgCatchupStart(cursor, latest, capacity);
    float curFlux = 0.0;

    [loop] for (uint g = start; g <= latest; ++g) {
        if (g > start + 64u) break;              // defensive; capacity is 64

        uint slot  = g % capacity;
        uint sbase = slot * vcount;
        if (sbase + vcount > total) continue;
        // Spectrum carries no header record, so this is the only way to know the
        // slot still holds the generation we think it does.
        if (_Data0[sbase].generation_counter != g) continue;

        uint sr = _Data0[sbase].sample_rate;
        uint ff = _Data0[sbase].fft_size;
        uint hs = _Data0[sbase].hop_size;
        if (sr == 0u || ff == 0u || hs == 0u) continue;

        float binHz = (float)sr / (float)ff;
        float hopDt = (float)hs / (float)sr;

        float E   = fgBandEnergy(sbase, vcount, binHz, loHz, hiHz);
        float Edb = fgDb(E) + input_gain_db;

        // Seed on the first hop, or the opening frame is one enormous flux
        // against a baseline of zero and all three lanes fire at once.
        if (hopCount < 0.5) { base = Edb; levelPeak = Edb; }

        // Meter ballistics: instant attack, 25 dB/s release. The raw
        // instantaneous level swings ~40 dB between hits, so a held peak is the
        // only readout that answers "is there anything in this band at all".
        levelPeak = max(Edb, levelPeak - 25.0 * hopDt);

        float reference = (adapt_mode == 1) ? fixed_ref_db : base;
        float flux = max(0.0, Edb - reference);

        // The rolling baseline keeps tracking in both modes, so switching back to
        // Adaptive resumes from the band's real level rather than a frozen one.
        float a = 1.0 - exp(-hopDt / max(baseline_ms * 0.001, 0.005));
        base += (Edb - base) * a;

        // Decide about the PREVIOUS hop now that this one supplies its right-hand
        // neighbour: one hop of latency, 5.3 ms at hop 256.
        float f1 = (writeIdx >= 1u) ? Det[fgTrace(lane, writeIdx - 1u)].x : -1.0;
        float f2 = (writeIdx >= 2u) ? Det[fgTrace(lane, writeIdx - 2u)].x : -1.0;

        float refHops = max(refMs * 0.001 / max(hopDt, 1e-5), 1.0);
        // Strictly rising into the peak, so a flat top fires once at its start.
        bool peak = (f1 > thr) && (f1 > f2) && (f1 >= flux)
                 && (Edb > FG_SILENCE_DB)
                 && ((hopCount - 1.0 - lastFire) > refHops);

        if (peak) {
            // Patch the accepted flag onto the hop that actually peaked, so the
            // tick the trace draws sits on the peak and not one hop past it.
            float4 t = Det[fgTrace(lane, writeIdx - 1u)];
            t.z = 1.0;
            Det[fgTrace(lane, writeIdx - 1u)] = t;

            lastFire = hopCount - 1.0;
            count   += 1.0;
            env      = 1.0;
        } else {
            env *= exp(-hopDt / max(envelope_ms * 0.001, 0.005));
        }

        // Half-life about four seconds: the trace strip scales to this, so it
        // follows a change of material without twitching on individual hits.
        peakFlux = max(peakFlux * exp(-hopDt / 5.77), flux);

        Det[fgTrace(lane, writeIdx)] = float4(flux, thr, 0.0, Edb);
        writeIdx += 1u;
        hopCount += 1.0;
        curFlux = flux;
    }

    cursor = latest + 1u;

    Det[fgA(lane)] = float4(base, lastFire, hopCount, saturate(env));
    Det[fgB(lane)] = float4(count, (float)cursor, (float)writeIdx, peakFlux);
    // Flagging the gate off the HELD level makes the greyed readout exactly
    // predictive rather than flickering with every gap between hits.
    Det[fgC(lane)] = float4(levelPeak, (levelPeak <= FG_SILENCE_DB) ? 1.0 : 0.0, 0.0, 0.0);
    Det[fgD(lane)] = float4(curFlux, thr, 0.0, 0.0);
}
