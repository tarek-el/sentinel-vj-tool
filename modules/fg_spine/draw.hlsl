// 25 SPINE SCAN - the annotation layer.
//
// Second pass in the SAME module, reading the SAME injected camera matrices as
// the marcher, so a label is pinned to its vertebra at any distance and any
// speed. Every number here is read off the shared record buffer or the state
// machine; nothing is invented to look plausible.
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

// Anatomical code for vertebra i -> up to 4 chars, plus its ordinal.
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
    float  Hf  = (float)H;

    float3 col = _Tex0.Load(int3(pix, 0)).rgb;
    float  sceneDepth = _Tex0.Load(int3(pix, 0)).a;

    float LW = max(line_width, 2.5);
    float TSZ = label_size;

    float scanIdx = St[0].x;
    float elapsed = St[2].z;
    float visits  = St[1].x;
    float kickE   = St[2].y;

    int si = clamp((int)round(scanIdx), 0, FG_SPINE_N - 1);

    // --- measurement grid, behind everything -------------------------------
    if (grid_gain > 0.001) {
        float gx = abs(frac(ppx.x / 96.0) - 0.5) * 96.0;
        float gy = abs(frac(ppx.y / 96.0) - 0.5) * 96.0;
        float g = min(gx, gy);
        float gl = hudLine(g, LW * 0.42);
        col += PALE * gl * 0.028 * grid_gain;

        // heavier rule every eighth
        float gx8 = abs(frac(ppx.x / 768.0) - 0.5) * 768.0;
        col += PALE * hudLine(gx8, LW * 0.5) * 0.045 * grid_gain;
    }

    // Inverse of the roll the marcher applied to the ray, so a record's world
    // position projects to the pixel its bone actually occupies.
    // Same total roll the marcher used - static plus accumulated. If this
    // used only `roll` the labels would slide off their vertebrae as the
    // column turned.
    float rollT = roll + St[2].w * 6.2831853;
    float cr = cos(rollT), sr = sin(rollT);
    float2x2 Rinv = float2x2(cr, sr, -sr, cr);

    // The marcher transforms a ray by N . R (roll in yz, then nod in xy), so a
    // record goes back the other way: N-inverse first, then R-inverse. Get the
    // order wrong and the labels drift off their vertebrae whenever the nod is
    // away from zero, which is most of the time.
    float nodA = radians(nod) * sin(St[3].x * 6.2831853);
    float cn = cos(nodA), sn = sin(nodA);
    float2x2 Ninv = float2x2(cn, sn, -sn, cn);

    float dInk = 1e4;      // pale annotation, STEADY elements only
    float dHot = 1e4;      // the accent, STEADY parts

    // PER-ELEMENT INTENSITY, alongside the distances.
    //
    // A faulting element cannot live in dInk/dHot. Those fold every element
    // into one nearest-edge distance, and a sag has to make ONE readout
    // dimmer than its neighbours - which a min() of distances cannot express,
    // because by then there are no elements left to be dim. So readouts
    // accumulate their own already-inked intensity here and are kept out of
    // the distance fold entirely.
    //
    // The grid and the tick ruler deliberately stay in dInk and never fault.
    // A fault only reads AS a fault against something that is holding still;
    // if the ruler flickered too the panel would just look broken.
    float inkE = 0.0;
    float hotE = 0.0;
    float tubeA = saturate(tube);

    // THE TUBE RUNS ON THE DISPLAY'S CLOCK, NOT THE SCENE'S.
    //
    // `_Time`, not the look's `elapsed`. `elapsed` is multiplied by
    // `speed_mul`, so clocking the tube off it would mean the operator
    // pulling master_speed down also slowed the monitor's faults - and a
    // monitor does not slow down because the thing it is displaying does.
    // It also makes the behaviour testable: freeze the scene with speed_mul
    // and the display clock still advances, so an A/B of tube on against
    // tube off isolates the HUD with the geometry held still.
    float tubeT = _Time;

    // --- per-vertebra ticks along the column -------------------------------
    [loop] for (int i = 0; i < FG_SPINE_N; ++i) {
        float4 A = Rec[i * 2 + 0];
        float3 wp = A.xyz;
        wp.xy = mul(Ninv, wp.xy);
        wp.yz = mul(Rinv, wp.yz);

        float4 cp = mul(_ViewProjMatrix, float4(wp, 1.0));
        if (cp.w <= 0.0) continue;
        float2 sp = cp.xy / cp.w;
        float2 q  = float2((sp.x * 0.5 + 0.5) * res.x, (0.5 - sp.y * 0.5) * res.y);
        if (q.x < -200.0 || q.x > res.x + 200.0) continue;

        bool active = (i == si);

        // A tick under each vertebra, on a common baseline: a ruler, not a
        // scatter of marks, so the eye can count the column.
        float baseY = res.y * 0.86;
        float tickH = active ? 20.0 : 9.0;
        float2 tA = float2(q.x, baseY), tB = float2(q.x, baseY - tickH);
        float d = hudSeg(ppx, tA, tB);
        // BEAM DWELL. Not a fault - this is what a tube does all the time.
        // The beam decelerates and reverses at the end of a stroke, so it
        // spends longer there and the ends burn brighter than the middle.
        // Scaled by the tube amount as well as by its own knob. `dwell` is
        // tube CHARACTER rather than a fault, so it is tempting to leave it
        // always on - but then taking the root fader to zero would not give
        // back the look that was signed off, and "amount 0 is safe" has to
        // be a contract the operator can rely on at the desk, not an
        // approximation.
        // Radius near the STROKE WIDTH, not 7 px. A tick is 9 px tall, so a
        // 7 px dwell radius gives its middle 53% of the end boost and the
        // whole tick simply brightens - which is not dwell, it is gain. The
        // boost has to fall off within a stroke width of the end to read as
        // the beam having stopped there.
        float dw = 1.0 + tubeA * dwell * fgTubeDwell(ppx, tA, tB, LW);
        if (active) { dHot = min(dHot, d); hotE = max(hotE, hudInk(d, LW * 1.12) * dw); }
        else        { dInk = min(dInk, d); inkE = max(inkE, hudInk(d, LW) * dw); }

        // A leader from the tick to the bone itself, only for the active one.
        if (active) {
            dHot = min(dHot, hudSeg(ppx, float2(q.x, baseY - tickH),
                                    float2(q.x, q.y + 14.0)));
            dHot = min(dHot, hudRing(ppx, q, 15.0 + 5.0 * kickE));
        }
    }

    // --- the active vertebra's card ----------------------------------------
    {
        float4 A = Rec[si * 2 + 0];
        float4 B = Rec[si * 2 + 1];
        float3 wp = A.xyz;
        wp.xy = mul(Ninv, wp.xy);
        wp.yz = mul(Rinv, wp.yz);
        float4 cp = mul(_ViewProjMatrix, float4(wp, 1.0));
        if (cp.w > 0.0) {
            float2 sp = cp.xy / cp.w;
            float2 q  = float2((sp.x * 0.5 + 0.5) * res.x, (0.5 - sp.y * 0.5) * res.y);

            float2 pen = float2(q.x + 26.0, q.y - 26.0);

            // [ CODE ] - the bracket notation the reference is built on.
            uint4 s; uint n;
            vertCode(si, s, n);
            float w = hudTextW(s, n, TSZ, 1u);
            // Element 11: the vertebra code. Its own clock, its own faults.
            FgTubeEv e11 = fgTube(11u, tubeT, tubeA);
            float2 p11 = ppx + e11.slip;
            uint4 lb = uint4(FG_C4(91u, 32u, 32u, 32u), 0u, 0u, 0u);  // "["
            uint4 rb = uint4(FG_C4(93u, 32u, 32u, 32u), 0u, 0u, 0u);  // "]"
            float dCode = min(hudTextSDF(p11, pen + float2(16.0, 0.0), TSZ, 1u, s, n),
                          min(hudTextSDF(p11, pen, TSZ, 1u, lb, 1u),
                              hudTextSDF(p11, pen + float2(24.0 + w, 0.0), TSZ, 1u, rb, 1u)));
            hotE = max(hotE, hudInk(dCode, LW * 1.12) * e11.gain * e11.drop);

            // Serial range, the reference's [ 000 -> 150 ] device, reading the
            // real index out of the real record count.
            float2 pen2 = pen + float2(0.0, TSZ * 1.35);
            // Element 12: the serial range.
            FgTubeEv e12 = fgTube(12u, tubeT, tubeA);
            float2 p12 = ppx + e12.slip;
            uint4 sl = uint4(FG_C4(47u, 32u, 32u, 32u), 0u, 0u, 0u);  // "/"
            float dSer = min(hudNumSDF(p12, pen2, TSZ * 0.78, 2u, (float)(si + 1), 0),
                         min(hudTextSDF(p12, pen2 + float2(26.0, 0.0), TSZ * 0.78, 2u, sl, 1u),
                             hudNumSDF(p12, pen2 + float2(40.0, 0.0), TSZ * 0.78, 2u,
                                       (float)FG_SPINE_N, 0)));
            inkE = max(inkE, hudInk(dSer, LW) * e12.gain * e12.drop);

            // Radius in millimetres, derived from the record, not typed.
            float2 pen3 = pen + float2(0.0, TSZ * 2.55);
            // Element 13: the radius readout in millimetres.
            FgTubeEv e13 = fgTube(13u, tubeT, tubeA);
            float dRad = hudNumSDF(ppx + e13.slip, pen3, TSZ * 0.78, 2u, A.w * 1000.0, 0);
            inkE = max(inkE, hudInk(dRad, LW) * e13.gain * e13.drop);
        }
    }

    // --- left register block ------------------------------------------------
    {
        float2 o = float2(res.x * 0.012, res.y * 0.16);
        float lh = TSZ * 1.42;
        uint4 sC = uint4(FG_C4(67u, 79u, 76u, 85u), FG_C4(77u, 78u, 32u, 32u), 0u, 0u); // "COLUMN"
        uint4 sS = uint4(FG_C4(83u, 67u, 78u, 32u), 0u, 0u, 0u);                        // "SCN"
        uint4 sE = uint4(FG_C4(69u, 76u, 80u, 32u), 0u, 0u, 0u);                        // "ELP"
        // Elements 20..24: each line of the register block is its own element,
        // so one label can drop out while the line under it holds. That is
        // the difference the clause is asking for, and it only exists because
        // they are scheduled separately rather than drawn as a block.
        float vx = o.x + 78.0;
        FgTubeEv e20 = fgTube(20u, tubeT, tubeA);
        FgTubeEv e21 = fgTube(21u, tubeT, tubeA);
        FgTubeEv e22 = fgTube(22u, tubeT, tubeA);
        FgTubeEv e23 = fgTube(23u, tubeT, tubeA);
        FgTubeEv e24 = fgTube(24u, tubeT, tubeA);
        inkE = max(inkE, hudInk(hudTextSDF(ppx + e20.slip, o, TSZ, 1u, sC, 6u), LW)
                         * e20.gain * e20.drop);
        inkE = max(inkE, hudInk(hudTextSDF(ppx + e21.slip, o + float2(0.0, lh), TSZ, 1u, sS, 3u), LW)
                         * e21.gain * e21.drop);
        inkE = max(inkE, hudInk(hudTextSDF(ppx + e22.slip, o + float2(0.0, 2*lh), TSZ, 1u, sE, 3u), LW)
                         * e22.gain * e22.drop);
        inkE = max(inkE, hudInk(hudNumSDF(ppx + e23.slip, float2(vx, o.y + lh), TSZ, 2u, visits, 0), LW)
                         * e23.gain * e23.drop);
        inkE = max(inkE, hudInk(hudNumSDF(ppx + e24.slip, float2(vx, o.y + 2*lh), TSZ, 2u, elapsed, 1), LW)
                         * e24.gain * e24.drop);
    }

    // The steady distances and the per-element intensities combine with max,
    // not with a sum: an element that is both near a steady stroke and
    // faulting should read at whichever is brighter, never at both added.
    float ink = max(hudInk(dInk, LW), inkE) * hud_gain;
    float hot = max(hudInk(dHot, LW * 1.12), hotE) * hud_gain;

    col += PALE * ink * 0.42;
    col += AMB  * hot * (0.85 + 0.6 * kickE);

    OutputUAV[pix] = float4(max(col, 0.0), sceneDepth);
}
