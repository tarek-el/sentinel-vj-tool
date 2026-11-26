// The node's own preview: a log-frequency spectrum with the three detection
// bands marked on it, and a trace strip per lane showing the flux the detector
// actually compared against the threshold it actually used.
//
// Instrument palette: grey ground, grey chrome. Hue is spent on exactly two
// things — the three lanes are a closed unordered set the operator has to tell
// apart at a glance (identity), and a fire tick is the live reading (accent).

#include "fg_bands.hlsli"
#include "../_shared/plan_theme.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> Cols : register(t0);
StructuredBuffer<float4> Det  : register(t1);

float fgLoP(uint l) { return (l == 0u) ? kick_lo_hz : (l == 1u) ? snare_lo_hz : hat_lo_hz; }
float fgHiP(uint l) { return (l == 0u) ? kick_hi_hz : (l == 1u) ? snare_hi_hz : hat_hi_hz; }

// Anti-aliased band: 1 where |d| < w, fading over one pixel.
float fgLine(float d, float w, float px) { return 1.0 - smoothstep(w, w + px, abs(d)); }

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;
    float  pxY = 1.0 / res.y;
    float  pxX = 1.0 / res.x;

    float3 col = PT_FIELD;

    const float SPEC_BOT = 0.56;          // spectrum occupies the top 56%
    const float LANE_H   = (1.0 - SPEC_BOT) / 3.0;

    // ---------------------------------------------------------------- spectrum
    if (uv.y < SPEC_BOT) {
        float sy = uv.y / SPEC_BOT;       // 0 at top, 1 at the spectrum's floor
        col = PT_WELL;

        // Decade grid at 100 Hz / 1 kHz / 10 kHz, plus the band edges' own ticks.
        [unroll] for (int d = 0; d < 3; ++d) {
            float hz = 100.0 * pow(10.0, (float)d);
            col = lerp(col, PT_GRID, fgLine(uv.x - fgHzToX(hz), 0.0006, pxX));
        }
        // Horizontal dB rules every 20 dB.
        float dbAt = lerp(0.0, db_floor, sy);
        col = lerp(col, PT_GRID, fgLine(frac(dbAt / 20.0) - 0.5, 0.004, pxY) * 0.7);

        // Band windows. Shaded in the lane's identity colour at low strength so
        // the spectrum stays the brightest thing in the region.
        [unroll] for (uint l = 0u; l < FG_LANES; ++l) {
            float xa = fgHzToX(fgLoP(l)), xb = fgHzToX(fgHiP(l));
            if (uv.x >= xa && uv.x <= xb) col = lerp(col, ptId((int)l), 0.10);
            col = lerp(col, ptId((int)l) * 0.8, fgLine(uv.x - xa, 0.0008, pxX));
            col = lerp(col, ptId((int)l) * 0.8, fgLine(uv.x - xb, 0.0008, pxX));
        }

        // The spectrum itself: filled bar to the current level, plus a held peak.
        uint c = min((uint)(uv.x * res.x), 1535u);
        float4 cd = Cols[c];
        float span = max(-db_floor, 1.0);
        float lvl  = saturate((cd.x - db_floor) / span);
        float hold = saturate((cd.y - db_floor) / span);
        float fill = 1.0 - sy;                    // height of this pixel, 0..1
        if (fill < lvl)  col = lerp(col, PT_MID, 0.85);
        col = lerp(col, PT_INK, fgLine(fill - hold, 0.0015, pxY * 1.5 / SPEC_BOT));

        // Frame.
        col = lerp(col, PT_RULE, fgLine(uv.y - SPEC_BOT, 0.0008, pxY));
        OutputUAV[pix] = float4(col, 1.0);
        return;
    }

    // ------------------------------------------------------------ trace strips
    float ly = (uv.y - SPEC_BOT) / LANE_H;
    uint  lane = min((uint)ly, FG_LANES - 1u);
    float t = frac(ly);                            // 0 top of this strip, 1 bottom

    float3 idc = ptId((int)lane);
    col = PT_FIELD;

    float4 B = Det[fgB(lane)];
    float4 C = Det[fgC(lane)];
    uint writeIdx = (uint)max(B.z, 0.0);
    float peakFlux = max(B.w, 6.0);                // auto-scale, with a floor so a
                                                   // quiet lane is not amplified to noise
    float gated = C.y;

    // Newest hop at the right edge, FG_TRACE hops of history to the left.
    uint back = (uint)((1.0 - uv.x) * (float)(FG_TRACE - 1u));
    uint idx = (writeIdx >= back + 1u) ? (writeIdx - 1u - back) : 0u;
    float4 tr = Det[fgTrace(lane, idx)];

    float fluxN = saturate(tr.x / peakFlux);
    float thrN  = saturate(tr.y / peakFlux);
    float h = 1.0 - t;                             // pixel height within the strip

    // Filled flux trace in the lane's identity colour, dimmed while the lane is
    // under the signal gate and so cannot fire at all.
    float alive = gated > 0.5 ? 0.30 : 1.0;
    if (h < fluxN) col = lerp(col, idc * 0.55 * alive, 0.9);
    col = lerp(col, idc * alive, fgLine(h - fluxN, 0.004, pxY / LANE_H));

    // The threshold: the line the trace is compared against, drawn across it.
    col = lerp(col, PT_DIM, fgLine(h - thrN, 0.0035, pxY / LANE_H));

    // Fire ticks — the live reading, so accent.
    if (tr.z > 0.5) col = lerp(col, PT_ACCENT, 0.85 * (1.0 - smoothstep(0.0, 0.5, t)));

    // Envelope lamp at the left edge: the value the looks are actually driven by.
    float envv = Det[fgA(lane)].w;
    if (uv.x < 0.012) col = lerp(PT_RULE * 0.4, PT_ACCENT, envv);

    // Strip separator.
    col = lerp(col, PT_RULE * 0.8, fgLine(t, 0.004, pxY / LANE_H) * (lane > 0u ? 1.0 : 0.0));

    OutputUAV[pix] = float4(col, 1.0);
}
