// 26 AXIAL SERIES - the annotation layer.
//
// Second pass in the SAME module, reading the SAME injected camera matrices as
// the marcher, so a plate code is pinned to its plate at any distance and any
// scroll position. Every number is read off the shared record buffer or the
// state machine; nothing is invented to look plausible.
//
// The register is the reference's: all caps, bracket-delimited codes, serial
// ranges, nothing decorative that does not carry a reading.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_spine.hlsli"
#include "../_shared/fg_tube.hlsli"

RWTexture2D<float4>      OutputUAV : register(u0);
StructuredBuffer<float4> St  : register(t2);
StructuredBuffer<float4> Rec : register(t3);

static const float3 PALE = float3(0.88, 0.92, 1.00);
static const float3 AMB  = float3(1.00, 0.62, 0.16);

int wrapIdxH(int i) { int n = FG_SPINE_N; return ((i % n) + n) % n; }

// Anatomical code for vertebra i -> up to 4 chars, plus its length.
void vertCode(int i, out uint4 s, out uint n)
{
    int reg = fgSpineRegion(i);
    uint letter = 67u;              // 'C'
    int ord = i + 1;
    if (reg == 1) { letter = 84u; ord = i - 6; }    // 'T'
    if (reg == 2) { letter = 76u; ord = i - 18; }   // 'L'
    if (reg == 3) {                                  // "SAC"
        s = uint4(FG_C4(83u, 65u, 67u, 32u), 0u, 0u, 0u); n = 3u; return;
    }
    uint d0 = (uint)(ord / 10);
    uint d1 = (uint)(ord % 10);
    if (d0 > 0u) {
        s = uint4(FG_C4(letter, 48u + d0, 48u + d1, 32u), 0u, 0u, 0u); n = 3u;
    } else {
        s = uint4(FG_C4(letter, 48u + d1, 32u, 32u), 0u, 0u, 0u); n = 2u;
    }
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 ppx = (float2)pix + 0.5;
    float2 res = float2(W, H);

    float3 col        = _Tex0.Load(int3(pix, 0)).rgb;
    float  sceneDepth = _Tex0.Load(int3(pix, 0)).a;

    float LW  = max(line_width, 2.5);
    float TSZ = label_size;

    float scanIdx = St[0].x;
    float elapsed = St[2].z;
    float visits  = St[1].x;
    float kickE   = St[2].y;
    float scroll  = St[3].x;
    float pitchW  = max(pitch, 0.05);

    int si = clamp((int)round(scanIdx), 0, FG_SPINE_N - 1);

    // --- measurement grid, behind everything -------------------------------
    if (grid_gain > 0.001) {
        float gx = abs(frac(ppx.x / 96.0) - 0.5) * 96.0;
        float gy = abs(frac(ppx.y / 96.0) - 0.5) * 96.0;
        col += PALE * hudLine(min(gx, gy), LW * 0.42) * 0.028 * grid_gain;

        float gx8 = abs(frac(ppx.x / 768.0) - 0.5) * 768.0;
        col += PALE * hudLine(gx8, LW * 0.5) * 0.045 * grid_gain;
    }

    float dInk = 1e4;      // pale annotation, STEADY elements only
    float dHot = 1e4;      // the accent, STEADY parts

    // Per-element intensity, alongside the distances. Same reason as G25:
    // dInk/dHot fold every element into one nearest-edge distance, and a sag
    // has to make ONE readout dimmer, which that fold cannot express. The
    // grid and the tick ruler stay steady and never fault - a fault only
    // reads as a fault against something that is holding still.
    float inkE = 0.0;
    float hotE = 0.0;
    float tubeA = saturate(tube);
    float tubeT = _Time;      // the DISPLAY's clock, not the scene's

    // --- a tick under every plate on the wall -------------------------------
    // The window is centred on the scroll position, so it tracks the series
    // rather than assuming a fixed set of slots is visible. Slots outside the
    // frame are rejected by the projection, not by guesswork.
    int c0 = (int)round(scroll);
    float baseY = res.y * 0.88;

    [loop] for (int k = -15; k <= 15; ++k) {
        int slot = c0 + k;
        int vi   = wrapIdxH(slot);

        float cx = ((float)slot - scroll) * pitchW;
        float4 cp = mul(_ViewProjMatrix, float4(cx, 0.0, 0.0, 1.0));
        if (cp.w <= 0.0) continue;
        float2 sp = cp.xy / cp.w;
        float2 q  = float2((sp.x * 0.5 + 0.5) * res.x, (0.5 - sp.y * 0.5) * res.y);
        if (q.x < -240.0 || q.x > res.x + 240.0) continue;

        bool active = (vi == si);

        float tickH = active ? 22.0 : 9.0;
        float2 tA = float2(q.x, baseY), tB = float2(q.x, baseY - tickH);
        float d = hudSeg(ppx, tA, tB);
        // Beam dwell: brighter where the beam decelerates and reverses.
        float dw = 1.0 + tubeA * dwell * fgTubeDwell(ppx, tA, tB, LW);
        if (active) { dHot = min(dHot, d); hotE = max(hotE, hudInk(d, LW * 1.12) * dw); }
        else        { dInk = min(dInk, d); inkE = max(inkE, hudInk(d, LW) * dw); }

        if (active) {
            dHot = min(dHot, hudSeg(ppx, float2(q.x, baseY - tickH),
                                    float2(q.x, q.y + 22.0)));
            dHot = min(dHot, hudRing(ppx, q, 17.0 + 6.0 * kickE));

            // [ CODE ] - the bracket notation the reference is built on.
            float2 pen = float2(q.x + 30.0, q.y - 30.0);
            uint4 s; uint n;
            vertCode(vi, s, n);
            float w = hudTextW(s, n, TSZ, 1u);
            FgTubeEv e11 = fgTube(11u, tubeT, tubeA);
            float2 p11 = ppx + e11.slip;
            float dCode = hudTextSDF(p11, pen + float2(16.0, 0.0), TSZ, 1u, s, n);
            uint4 lb = uint4(FG_C4(91u, 32u, 32u, 32u), 0u, 0u, 0u);  // "["
            uint4 rb = uint4(FG_C4(93u, 32u, 32u, 32u), 0u, 0u, 0u);  // "]"
            dCode = min(dCode, min(hudTextSDF(p11, pen, TSZ, 1u, lb, 1u),
                                   hudTextSDF(p11, pen + float2(24.0 + w, 0.0), TSZ, 1u, rb, 1u)));
            hotE = max(hotE, hudInk(dCode, LW * 1.12) * e11.gain * e11.drop);

            // Serial range, the reference's [ 000 -> 150 ] device, reading the
            // real index out of the real record count.
            float2 pen2 = pen + float2(0.0, TSZ * 1.35);
            FgTubeEv e12 = fgTube(12u, tubeT, tubeA);
            float2 p12 = ppx + e12.slip;
            float dSer = hudNumSDF(p12, pen2, TSZ * 0.78, 2u, (float)(vi + 1), 0);
            uint4 sl = uint4(FG_C4(47u, 32u, 32u, 32u), 0u, 0u, 0u);  // "/"
            dSer = min(dSer, min(hudTextSDF(p12, pen2 + float2(26.0, 0.0), TSZ * 0.78, 2u, sl, 1u),
                                 hudNumSDF(p12, pen2 + float2(40.0, 0.0), TSZ * 0.78, 2u,
                                           (float)FG_SPINE_N, 0)));
            inkE = max(inkE, hudInk(dSer, LW) * e12.gain * e12.drop);

            // Section depth in millimetres, derived from the record's radius,
            // not typed. This is the number the projection exists to show.
            float2 pen3 = pen + float2(0.0, TSZ * 2.55);
            FgTubeEv e13 = fgTube(13u, tubeT, tubeA);
            inkE = max(inkE, hudInk(hudNumSDF(ppx + e13.slip, pen3, TSZ * 0.78, 2u,
                                              Rec[vi * 2 + 0].w * 2000.0, 0), LW)
                             * e13.gain * e13.drop);
        }
    }

    // --- left register block ------------------------------------------------
    {
        float2 o = float2(res.x * 0.012, res.y * 0.16);
        float lh = TSZ * 1.42;
        uint4 sA = uint4(FG_C4(65u, 88u, 73u, 65u), FG_C4(76u, 32u, 32u, 32u), 0u, 0u); // "AXIAL"
        uint4 sS = uint4(FG_C4(82u, 68u, 71u, 32u), 0u, 0u, 0u);                        // "RDG"
        uint4 sE = uint4(FG_C4(69u, 76u, 80u, 32u), 0u, 0u, 0u);                        // "ELP"
        // Each register line is its own element, so one label can drop out
        // while the line under it holds.
        FgTubeEv e20 = fgTube(20u, tubeT, tubeA);
        FgTubeEv e21 = fgTube(21u, tubeT, tubeA);
        FgTubeEv e22 = fgTube(22u, tubeT, tubeA);
        inkE = max(inkE, hudInk(hudTextSDF(ppx + e20.slip, o, TSZ, 1u, sA, 5u), LW) * e20.gain * e20.drop);
        inkE = max(inkE, hudInk(hudTextSDF(ppx + e21.slip, o + float2(0.0, lh), TSZ, 1u, sS, 3u), LW) * e21.gain * e21.drop);
        inkE = max(inkE, hudInk(hudTextSDF(ppx + e22.slip, o + float2(0.0, 2 * lh), TSZ, 1u, sE, 3u), LW) * e22.gain * e22.drop);
        float vx = o.x + 78.0;
        FgTubeEv e23 = fgTube(23u, tubeT, tubeA);
        FgTubeEv e24 = fgTube(24u, tubeT, tubeA);
        inkE = max(inkE, hudInk(hudNumSDF(ppx + e23.slip, float2(vx, o.y + lh), TSZ, 2u, visits, 0), LW) * e23.gain * e23.drop);
        inkE = max(inkE, hudInk(hudNumSDF(ppx + e24.slip, float2(vx, o.y + 2 * lh), TSZ, 2u, elapsed, 1), LW) * e24.gain * e24.drop);
    }

    float ink = max(hudInk(dInk, LW), inkE) * hud_gain;
    float hot = max(hudInk(dHot, LW * 1.12), hotE) * hud_gain;

    col += PALE * ink * 0.42;
    col += AMB  * hot * (0.85 + 0.6 * kickE);

    OutputUAV[pix] = float4(max(col, 0.0), sceneDepth);
}
