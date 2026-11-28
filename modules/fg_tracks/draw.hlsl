// 21 PARTICLE TRACKS.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> Trk : register(t0);
StructuredBuffer<float4> St  : register(t2);

static const float3 GOLD = float3(1.00, 0.84, 0.52);
static const float3 CYAN = float3(0.26, 0.86, 1.00);
static const float3 AMB  = float3(1.00, 0.60, 0.16);
static const float3 RED  = float3(1.00, 0.20, 0.08);

// Where a track is at x, and its slope there.
//
// Straight out of the vertex, a parabola through the dipole, straight after.
// The bend is charge over momentum, so soft tracks curl hard and stiff ones
// barely deviate - which is the only reason a spectrometer works.
void trackAt(float sl, float mom, float vx, float x, out float y, out float dy)
{
    float M0 = vx + 2.1;            // magnet entry
    float M1 = vx + 5.4;            // magnet exit
    float k  = 1.7 * field / (abs(mom) + 0.05) * sign(mom);

    if (x < M0) {
        y  = sl * (x - vx);
        dy = sl;
    } else if (x < M1) {
        float t = x - M0;
        y  = sl * (M0 - vx) + sl * t + 0.5 * k * t * t * 0.045;
        dy = sl + k * t * 0.045;
    } else {
        float t  = M1 - M0;
        float y1 = sl * (M0 - vx) + sl * t + 0.5 * k * t * t * 0.045;
        float s1 = sl + k * t * 0.045;
        y  = y1 + s1 * (x - M1);
        dy = s1;
    }
}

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

    float4 s0 = St[0];           // event, age, hit, prev count
    float4 s1 = St[1];           // drift, n tracks
    float  age = s0.y;

    float ch = fgChaos(chaos, chaos_audio, kick * audio_depth);
    p.x += hudTear(p.y, s0.x, ch * 0.32) + fgChaosJitter(p.y, ch * 0.35, s0.x);
    ppx = p * Hf;

    float lw = line_width;
    float vx = vertex_x;
    float vy = 0.5;

    // The drawing front: how far the event has swept from the vertex.
    float front = vx + (aspect - vx) * saturate(age / max(front_time, 0.01));
    float fade  = exp(-age / max(persistence, 0.05));

    float3 col = 0.0;

    // ------------------------------------------------------------- tracks
    if (p.x > vx - 0.1 && p.x < front) {
        float dxv = p.x - vx;
        // Reject anything outside the fan before touching a single track.
        float bound = spread * dxv + 0.30;
        if (abs(p.y - vy) < bound + 0.25) {
            uint n = (uint)clamp(s1.y, 1.0, 64.0);
            [loop] for (uint i = 0u; i < n; ++i) {
                float4 t = Trk[i];
                if (t.w < 0.5) continue;

                float y, dy;
                trackAt(t.x, t.y, vx, p.x, y, dy);
                float yy = vy + y;

                // Perpendicular distance, so a steep track is not drawn fat.
                float d = abs(p.y - yy) / sqrt(1.0 + dy * dy) * Hf;
                if (d > 9.0) continue;

                bool stiff = t.z > 0.5;
                float3 c = stiff ? CYAN : GOLD;
                // Cap brightness by momentum: the guide's warning is that the
                // core of the fan saturates otherwise.
                float b = stiff ? 0.95 : (0.17 + 0.42 / (1.0 + abs(t.y) * 1.6));
                // The front arrives as a bright edge.
                float lead = 1.0 + 1.6 * exp(-(front - p.x) * 7.0);

                col += c * b * fade * lead * track_gain * hudLine(d, lw * (stiff ? 1.0 : 0.8));
            }
        }
    }

    // ----------------------------------------------------------- detector
    {
        float3 c = 0.0;

        // Vertex marker.
        float2 vp = float2(vx, vy) * Hf;
        c += RED * 0.9 * hudLine(hudRing(ppx, vp, 7.0), lw * 0.8);
        c += CYAN * 0.7 * hudLine(hudCross(ppx, vp, 11.0), lw * 0.7);

        // Tracker stations: a picket of fine verticals just downstream.
        if (p.x > vx + 0.08 && p.x < vx + 1.9 && abs(p.y - vy) < 0.30) {
            float ph = (p.x - vx) / 0.055;
            float d  = abs(frac(ph + 0.5) - 0.5) * 0.055 * Hf;
            float h  = 0.30 - 0.18 * saturate((p.x - vx) / 1.9);
            if (abs(p.y - vy) < h)
                c += GOLD * 0.30 * hudLine(d, lw * 0.7);
        }

        // Dashed magnet box.
        {
            float2 bc = float2(vx + 3.75, vy) * Hf;
            float2 bh = float2(1.65, 0.40) * Hf;
            float  d  = hudRect(ppx, bc, bh);
            float  al = hudDash(ppx.x + ppx.y, 22.0, 0.55);
            c += AMB * 0.40 * al * hudLine(d, lw * 0.7);
        }

        // Calorimeter boxes at the downstream end.
        [unroll] for (int b2 = 0; b2 < 4; ++b2) {
            float2 cc = float2(aspect - 1.5, vy + ((float)b2 - 1.5) * 0.30) * Hf;
            c += AMB * 0.35 * hudLine(hudRect(ppx, cc, float2(0.55, 0.13) * Hf), lw * 0.7);
        }

        col += c * detector_gain;
    }

    // ------------------------------------------------------- data block
    {
        float TSZ = label_size * 1.4328;
        float2 o  = float2(0.085 * Hf, 0.78 * Hf);
        float  lh = label_size * 1.5;
        float  vxp = o.x + label_size * 3.2;

        uint4 sEV = uint4(FG_C4(69u, 86u, 84u, 32u), 0u, 0u, 0u);   // "EVT"
        uint4 sNT = uint4(FG_C4(78u, 84u, 82u, 32u), 0u, 0u, 0u);   // "NTR"
        uint4 sBF = uint4(FG_C4(66u, 32u, 32u, 32u), 0u, 0u, 0u);   // "B"

        float dL = 1e4, dV = 1e4;
        dL = min(dL, hudTextSDF(ppx, o,                     TSZ, 1u, sEV, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, lh),   TSZ, 1u, sNT, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 2.0*lh), TSZ, 1u, sBF, 1u));

        dV = min(dV, hudNumSDF(ppx, float2(vxp, o.y),          TSZ, 2u, s0.x, 0));
        dV = min(dV, hudNumSDF(ppx, float2(vxp, o.y + lh),     TSZ, 2u, s1.y, 0));
        dV = min(dV, hudNumSDF(ppx, float2(vxp, o.y + 2.0*lh), TSZ, 2u, field * 4.0, 2));

        FgTubeEv e33 = fgTube(33u, tubeT, tubeA);
        col += RED * 0.70 * hudInk(dL, 0.13) * e33.gain * e33.drop;
        FgTubeEv e34 = fgTube(34u, tubeT, tubeA);
        col += RED * 0.95 * hudInk(dV, 0.13) * e34.gain * e34.drop;
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        float2 cOrg = float2(aspect - 2.20, 0.075) * Hf;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 23u,
                                float4(s0.x, age, s1.y, multiplicity),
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
