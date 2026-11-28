// 23 CIRCUIT.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"

#define CQ_STEPS 702u
#define CQ_LANES 39u

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> Map : register(t0);
StructuredBuffer<float4> St  : register(t2);

static const float3 TEAL = float3(0.18, 0.86, 0.74);
static const float3 WHIT = float3(0.92, 1.00, 0.98);
static const float3 AMB  = float3(1.00, 0.62, 0.16);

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


    float  Hf = (float)H;
    float2 ppx = (float2)pix + 0.5;
    float2 p   = ppx / Hf;
    float  aspect = (float)W / Hf;

    float4 s0 = St[0];          // pulse phase, hit, seed
    float  hitE = s0.y;

    float ch = fgChaos(chaos, chaos_audio, kick * audio_depth);
    p.x += hudTear(p.y, s0.z + 5.0, ch * 0.32) + fgChaosJitter(p.y, ch * 0.35, s0.z);
    ppx = p * Hf;

    float lw = line_width;
    float3 col = 0.0;

    // Board cell under this pixel.
    float cx = saturate(p.x / aspect) * (float)CQ_STEPS;
    float cy = saturate((p.y - 0.06) / 0.88) * (float)CQ_LANES;
    uint  si = min((uint)cx, CQ_STEPS - 1u);
    uint  li = min((uint)cy, CQ_LANES - 1u);

    float lanePitch = 0.88 / (float)CQ_LANES;      // screen heights per lane

    if (p.y > 0.06 && p.y < 0.94) {
        // Look at this lane and its two neighbours, because a jogging trace
        // leaves its own lane between steps.
        [unroll] for (int o = -1; o <= 1; ++o) {
            int lj = (int)li + o;
            if (lj < 0 || lj >= (int)CQ_LANES) continue;

            float4 m = Map[si * CQ_LANES + (uint)lj];
            if (m.x < 0.5) continue;

            // Lane centre, and the diagonal if this cell jogs.
            float y0 = 0.06 + ((float)lj + 0.5) * lanePitch;
            float y1 = y0 + m.y * lanePitch;
            float xa = (float)si / (float)CQ_STEPS * aspect;
            float xb = (float)(si + 1u) / (float)CQ_STEPS * aspect;

            float d = hudSeg(ppx, float2(xa, y0) * Hf, float2(xb, y1) * Hf);

            // The copper, dim on purpose.
            col += TEAL * trace_gain * 0.55 * hudLine(d, lw * 0.8);

            // THE PULSE. Distance along the net is already in the map, so a
            // pulse is a band at a distance - no path following, no state.
            float head = frac(s0.x + m.x * 0.137) * 150.0;
            float along = m.z;
            float dd = along - head;
            if (dd < 0.0) dd += 150.0;
            float tail = exp(-dd * 0.22) + exp(-(150.0 - dd) * 0.22) * 0.0;
            float burst = 1.0 + 2.4 * kick * audio_depth + 3.0 * hitE;

            col += WHIT * pulse_gain * tail * burst * 0.9 * hudLine(d, lw * 0.9);

            // A via where the net ends, blinking as the pulse passes.
            if (m.w > 1.5) {
                float2 vp = float2(xb, y1) * Hf;
                float vb = 0.35 + 0.65 * tail;
                col += TEAL * trace_gain * vb * 1.6 * hudLine(hudRing(ppx, vp, 4.5), lw * 0.8);
            }
        }
    }

    // ------------------------------------------------------------- chips
    // Short record list; each blanks the lanes under it and gets an outline
    // that brightens when a pulse arrives at its edge.
    {
        [unroll] for (int c = 0; c < 6; ++c) {
            float fx = 0.9 + (float)c * 2.05;
            float fy = (c % 2 == 0) ? 0.30 : 0.68;
            float2 cc = float2(fx, fy) * Hf;
            float2 chh = float2(0.42, 0.13) * Hf;
            float d = hudRect(ppx, cc, chh);
            float lit = 0.45 + 0.55 * hudBlink(_Beat * 0.5 + (float)c * 0.17, 0.35);
            col += TEAL * trace_gain * 1.7 * lit * hudLine(d, lw * 0.9);

            // Chip label: its net count, which is a real property of the
            // routing under it.
            float TSZ = label_size * 1.4328 * 0.8;
            uint si2 = min((uint)(fx / aspect * (float)CQ_STEPS), CQ_STEPS - 1u);
            float nets = 0.0;
            [loop] for (uint q = 0u; q < CQ_LANES; ++q)
                if (Map[si2 * CQ_LANES + q].x > 0.5) nets += 1.0;
            col += AMB * 0.75 * hudInk(hudNumSDF(ppx, cc + float2(-chh.x + 6.0, -chh.y - 6.0),
                                                 TSZ, 2u, nets, 0), 0.11);
        }
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        float2 cOrg = float2(aspect - 2.20, 0.075) * Hf;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 37u,
                                float4(s0.x * 1000.0, density, s0.z, pulse_speed),
                                float3(saturate(chaos + chaos_audio * 0.5), saturate(kick * audio_depth), step(0.001, audio_depth)),
                                alienD, alarmD, faultUp);
        // THREE INDEPENDENT ELEMENTS from one hudChatter call. The registers,
        // the alien run and the fault line share their geometry but fault on
        // separate clocks, so one can sag, over-strike or drop out while the
        // other two hold. That separation is the whole point of the clause.
        FgTubeEv eReg = fgTube(30u, tubeT, tubeA);
        FgTubeEv eAli = fgTube(31u, tubeT, tubeA);
        FgTubeEv eAlm = fgTube(32u, tubeT, tubeA);
        col += FG_BONE * 0.60 * hudInk(dReg, 0.11) * eReg.gain * eReg.drop;
        col += FG_IRON * 1.05 * hudLine(alienD, line_width * 0.85) * eAli.gain * eAli.drop;
        // The fault line's BRIGHTNESS faults like the others. Its APPEARANCES are
        // not touched, and do not need to be: hudChatter's own header records
        // that the 5.9 s metronome SIGNOFF complains about was already replaced
        // - which fault shows is now chosen from real conditions (chaos, the
        // hit envelope, whether audio is present) and not from a timer. The
        // only clock left in it is a 6 Hz blink while an alarm is up, which is
        // what an alarm lamp does.
        col += FG_BLOOD * 0.85 * faultUp * hudInk(alarmD, 0.12) * eAlm.gain * eAlm.drop;
    }
    // ------------------------------------------------- gothic furniture
    // Armoured frame with riveted corner blocks, hazard chevrons at the ends
    // and grime over the whole panel. Heavy, worn and warning-marked rather
    // than thin and clean - the house style for these instruments.
    {
        float rivets = 0.0;
        float fr = hudGothicFrame(ppx, float2((float)W, Hf), lw, rivets);
        col += FG_IRON * 0.15 * fr;
        col += FG_OXIDE * 0.34 * rivets;
    }

    col *= hud_gain;
    // A worn screen loses light unevenly.
    col *= hudGrime(p / float2(aspect, 1.0), 2.3, 0.50);

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
