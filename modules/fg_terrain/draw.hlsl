// 18 TERRAIN SCAN - the ridgelines, the scan, the peaks.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"
#include "terrain.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> Env : register(t0);
StructuredBuffer<float4> St  : register(t2);

static const float3 COOL = float3(0.62, 0.80, 1.00);
static const float3 AMB  = float3(1.00, 0.62, 0.16);
static const float3 PALE = float3(0.88, 0.94, 1.00);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    // --- the tube's per-element scheduler ----------------------------------
    //
    // The goal's clause asks for glitches and flickers that affect INDIVIDUAL
    // ELEMENTS and not the whole scene. This look used to satisfy the
    // "analogue" half with a single whole-frame brightness drift in compose,
    // which is the opposite of what is being asked for. That has been removed
    // and its `flicker` value now feeds the fault RATE here instead, so the
    // operator's live setting still means "how alive this panel looks" - it
    // just acts on one element at a time now.
    //
    // Every element below is scheduled on its own clock, so no two ever fault
    // together and the panel never pulses as a unit. Research, sources and
    // the per-element proof: docs/ANALOG.md.
    float tubeT = _Time;                                  // the DISPLAY's clock
    // MULTIPLICATIVE, so the root fader still reaches zero.
    //
    // This was `tube + flicker * 2.0`, which is broken in a way that matters
    // on the night: G18 runs Flicker at 0.5, so the sum saturated to 1.0 and
    // the look sat at MAXIMUM fault rate permanently - and taking
    // root.tube_amount to zero left it there, because the flicker term does
    // not depend on it. The one control the operator has for backing this
    // out did nothing on the look that was on air.
    //
    // As a product, `flicker` still scales how alive a panel looks relative
    // to the others, and zero still means zero everywhere.
    float tubeA = saturate(tube * (1.0 + 1.5 * flicker));


    float  Hf  = (float)H;
    float2 ppx = (float2)pix + 0.5;
    float2 p   = ppx / Hf;
    float  aspect = (float)W / Hf;

    float4 s0 = St[0];          // flight, scan phase, profile row, hit
    float  hitE = s0.w;

    // The hit tears the frame.
    {
        float ch = fgChaos(chaos, chaos_audio, kick * audio_depth);
        p.x += hudTear(p.y, 11.3, saturate(hitE) * 0.45 + ch * 0.32)
             + fgChaosJitter(p.y, ch * 0.35, 11.3);
        ppx = p * Hf;
    }

    uint col = min((uint)(saturate(p.x / aspect) * (float)TR_COLS), TR_COLS - 1u);
    float lw = line_width;
    uint profRow = (uint)clamp(s0.z, 0.0, 49.0);

    float3 c = 0.0;

    // ------------------------------------------------------------- ridges
    {
        float best = 1e9, bestB = 0.0;
        float3 bestC = COOL;

        [loop] for (uint k = 0u; k < TR_ROWS; ++k) {
            float4 e = Env[col * TR_ROWS + k];
            if (e.y < 0.5) continue;                     // hidden behind a nearer ridge

            float dy = abs(p.y - e.x) * Hf;
            if (dy > 14.0) continue;                     // nothing to draw here

            float z = trZ(k);

            // FOG BY DEPTH, times LOCAL RELIEF. The relief term is what makes
            // the plains go black: a flat stretch has nothing to draw, so it
            // is not drawn, and the fifty parallel lines never appear.
            float fogT = exp(-(z - 1.0) * 0.21 * fog);
            // THE RELIEF GATE, hard. The guide's warning is exact: without
            // it the plains draw fifty evenly spaced parallel lines across a
            // 26 m wall, which is the repeating pattern the show rules
            // forbid. Measured on a flat stretch at the first setting they
            // were still clearly visible, so the gate is steeper now and its
            // floor is close to nothing.
            float rl   = saturate(e.z * 9.0);
            // HARD SKIP, not just a dim one. Even at 2.5%% a flat stretch
            // still DRAWS all fifty rows, and because they all sit near the
            // same baseline they overlap into the pale grey slab visible
            // across the middle of the relief sweep. A plain has to draw
            // nothing at all, or it stacks into exactly the repeating band
            // the gate exists to prevent.
            if (rl < 0.03) continue;
            // FLOOR NEARLY TO ZERO. At 0.12 every gated-out plain still drew at
            // 12%%, which fills the gaps between ridges with a grey wash: the
            // measured black floor came out 0.35 against the reference's 0.59
            // and the median was five times too high. The reference is not
            // brighter than this build overall - it is HIGHER CONTRAST, with
            // real black between the crests and the ink spent on the crests
            // themselves.
            float b    = fogT * (0.025 + 0.975 * rl);

            float3 cc = COOL;
            if (k == profRow) { cc = AMB; b = max(b, fogT * 0.85) * profile_gain; }

            if (dy < best) { best = dy; bestB = b; bestC = cc; }
            else if (dy < best + 3.0) { bestB = max(bestB, b * 0.6); }
        }

        if (best < 1e8)
            c += bestC * ridge_gain * bestB * hudLine(best, lw);
    }

    // --------------------------------------------------------- scan line
    {
        float sx = s0.y * aspect;
        float d  = abs(p.x - sx) * Hf;
        c += AMB * 0.55 * hudLine(d, lw * 0.9);

        // Bright ticks where the scan crosses a visible ridge.
        if (d < 26.0) {
            uint scol = min((uint)(saturate(sx / aspect) * (float)TR_COLS), TR_COLS - 1u);
            [loop] for (uint k = 0u; k < TR_ROWS; k += 2u) {
                float4 e = Env[scol * TR_ROWS + k];
                if (e.y < 0.5) continue;
                float dy = abs(p.y - e.x) * Hf;
                if (dy < 4.0) c += PALE * 0.85 * hudLine(max(d - 4.0, dy), lw);
            }
        }
    }

    // ------------------------------------------------------- peak markers
    // Five summits taken from one mid row, labelled with the elevation that
    // was actually sampled there. Found by a short scan rather than a sort:
    // the summits are hundreds of columns apart and a stride of 64 finds them
    // all, so the cost is bounded and the labels still move with the terrain.
    {
        float TSZ = label_size * 1.4328;
        uint  prow = 18u;
        float dMark = 1e4, dLab = 1e4;
        float labE = 0.0;      // per-label intensity, so each faults alone
        float shown = 0.0;

        [loop] for (uint sI = 0u; sI < 5u; ++sI) {
            // Each slot owns a fifth of the wall, so the five markers cannot
            // all pile onto the same mountain.
            uint c0 = (uint)((float)sI * (float)TR_COLS / 5.0);
            uint c1 = (uint)((float)(sI + 1u) * (float)TR_COLS / 5.0);

            float bh = -1.0; uint bc = c0;
            [loop] for (uint cc2 = c0; cc2 < c1; cc2 += 64u) {
                float4 e = Env[cc2 * TR_ROWS + prow];
                if (e.y < 0.5) continue;
                if (e.w > bh) { bh = e.w; bc = cc2; }
            }
            if (bh < 0.34) continue;                     // not a summit worth naming

            float4 em = Env[bc * TR_ROWS + prow];
            float2 mp = float2((float)bc / (float)TR_COLS * aspect, em.x) * Hf;
            if (abs(ppx.x - mp.x) > 240.0) continue;

            dMark = min(dMark, hudCross(ppx, mp, 7.0));
            // Elevation in metres from the real sampled height.
            //
            // THE SLOT INDEX IS IN THE ELEMENT ID. Five summit labels are
            // scattered right across the 26 m, and folding them into one
            // `dLab` before applying one event made all five dim together -
            // which is a group flicker across the whole wall, the exact
            // thing the clause rules out. Each label carries its own id and
            // its own already-inked intensity instead.
            // Base 50, not 33: `33u + sI` spans 33..37 and would have
            // collided with the literal 34u and 35u elements in this
            // same pass, making them fault in lockstep with two of the
            // peak labels. Indexed ids get a range of their own.
            FgTubeEv eP = fgTube(50u + sI, tubeT, tubeA);
            float dL1 = hudNumSDF(ppx, mp + float2(11.0, -9.0), TSZ * 0.8, 2u,
                                  em.w * 4200.0, 0);
            labE = max(labE, hudInk(dL1, 0.12) * eP.gain * eP.drop);
            dLab = min(dLab, dL1);
            shown = 1.0;
        }
        c += AMB * peak_gain * 0.95 * hudLine(dMark, lw * 0.8);
        c += AMB * peak_gain * 0.80 * labE;
    }

    // ---------------------------------------------------------- data block
    {
        float TSZ = label_size * 1.4328;
        float2 o  = float2(aspect - 2.1, 0.74) * Hf;
        float  lh = label_size * 1.45;
        float  vx = o.x + label_size * 3.1;

        uint4 sSP = uint4(FG_C4(83u, 80u, 68u, 32u), 0u, 0u, 0u);   // "SPD"
        uint4 sRL = uint4(FG_C4(82u, 76u, 70u, 32u), 0u, 0u, 0u);   // "RLF"
        uint4 sRW = uint4(FG_C4(82u, 79u, 87u, 32u), 0u, 0u, 0u);   // "ROW"

        float dL = 1e4, dV = 1e4;
        dL = min(dL, hudTextSDF(ppx, o,                      TSZ, 1u, sSP, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, lh),    TSZ, 1u, sRL, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 2.0*lh),TSZ, 1u, sRW, 3u));

        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y),           TSZ, 2u, s0.x, 1));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + lh),      TSZ, 2u, relief, 2));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 2.0*lh),  TSZ, 2u, (float)profRow, 0));

        FgTubeEv e34 = fgTube(34u, tubeT, tubeA);
        c += AMB * 0.70 * hudInk(dL, 0.13) * e34.gain * e34.drop;
        FgTubeEv e35 = fgTube(35u, tubeT, tubeA);
        c += AMB * 1.00 * hudInk(dV, 0.13) * e35.gain * e35.drop;

        // Two lamps blinking on the transport, so the panel is never static.
        [unroll] for (int li = 0; li < 2; ++li) {
            float2 lp = o + float2(label_size * (7.6 + (float)li * 1.3), lh * 0.1);
            float on = hudBlink(_Beat * (0.5 + 0.5 * (float)li), 0.3);
            c += AMB * (0.16 + 0.84 * on) * hudLine(hudRect(ppx, lp, float2(7.0, 5.5)), lw * 0.7);
        }
    }

    // ---------------------------------------------------------- top ruler
    // A tick tape across the upper third, which is what the reference uses to
    // fill the sky without drawing anything that pretends to be terrain.
    {
        float ty = 0.085;
        if (abs(p.y - ty) < 0.055) {
            float per = 0.17;
            float ph  = p.x / per;
            float td  = abs(frac(ph + 0.5) - 0.5) * per * Hf;
            float lng = (fmod(floor(ph + 0.5), 5.0) < 0.5) ? 0.030 : 0.016;
            if (abs(p.y - ty) < lng)
                c += AMB * 0.30 * hudLine(td, lw * 0.7);
        }
        c += AMB * 0.18 * hudLine(abs(p.y - (ty + 0.055)) * Hf, lw * 0.7) *
             ((p.x > 1.6 && p.x < aspect - 1.6) ? 1.0 : 0.0);
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        float2 cOrg = float2(aspect - 2.30, 0.075) * Hf;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 17u,
                                float4(s0.x * 100.0, relief, (float)profRow, s0.y * 100.0),
                                float3(saturate(chaos + chaos_audio * 0.5), saturate(hit), step(0.001, audio_depth)),
                                alienD, alarmD, faultUp);
        // THREE INDEPENDENT ELEMENTS from one hudChatter call. The registers,
        // the alien run and the fault line share their geometry but fault on
        // separate clocks, so one can sag, over-strike or drop out while the
        // other two hold. That separation is the whole point of the clause.
        FgTubeEv eReg = fgTube(30u, tubeT, tubeA);
        FgTubeEv eAli = fgTube(31u, tubeT, tubeA);
        FgTubeEv eAlm = fgTube(32u, tubeT, tubeA);
        c += FG_BONE * 0.60 * hudInk(dReg, 0.11) * eReg.gain * eReg.drop;
        c += FG_IRON * 1.05 * hudLine(alienD, line_width * 0.85) * eAli.gain * eAli.drop;
        // The fault line's BRIGHTNESS faults like the others. Its APPEARANCES are
        // not touched, and do not need to be: hudChatter's own header records
        // that the 5.9 s metronome SIGNOFF complains about was already replaced
        // - which fault shows is now chosen from real conditions (chaos, the
        // hit envelope, whether audio is present) and not from a timer. The
        // only clock left in it is a 6 Hz blink while an alarm is up, which is
        // what an alarm lamp does.
        c += FG_BLOOD * 0.85 * faultUp * hudInk(alarmD, 0.12) * eAlm.gain * eAlm.drop;
    }
    // ------------------------------------------------- gothic furniture
    // Armoured frame with riveted corner blocks, hazard chevrons at the ends
    // and grime over the panel. Heavy, worn and warning-marked rather than
    // thin and clean - the house style for these instruments.
    {
        float rivets = 0.0;
        float fr = hudGothicFrame(ppx, float2((float)W, Hf), lw, rivets);
        c += FG_IRON * 0.15 * fr;
        c += FG_OXIDE * 0.34 * rivets;
    }

    c *= hud_gain;
    // A worn screen loses light unevenly.
    c *= hudGrime(p / float2(aspect, 1.0), 2.3, 0.50);

    OutputUAV[pix] = float4(max(c, 0.0), 1.0);
}
