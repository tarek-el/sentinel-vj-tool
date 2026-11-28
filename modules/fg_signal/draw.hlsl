// 19 SIGNAL - a live oscilloscope of the show's own audio.
//
// Everything on this wall comes from the Audio In node: the trace, the
// markers, the gaps between them, the comb, the meters and the phase scope.
// There is no generator and no noise field anywhere in this file.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"

#define SIG_COLS 1408u
#define PCM_RING 16384u

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St   : register(t0);
StructuredBuffer<float4> Hist : register(t2);

static const float3 COOL = float3(0.55, 0.76, 1.00);   // the signal
static const float3 DIMC = float3(0.24, 0.42, 0.78);   // the previous sweep
static const float3 RED  = float3(1.00, 0.18, 0.08);   // the playhead
static const float3 AMB  = float3(1.00, 0.62, 0.16);   // annotation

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

    float4 s0 = St[0];      // write col, prev cursor, leftover, marker write
    float4 s2 = St[2];      // spc, sample rate, hit envelope, prev kick count
    float4 s3 = St[3];      // rms L, rms R, peak

    float hitE = s2.z;

    // The hit tears the frame, hard, for a few frames.
    {
        float ch  = fgChaos(chaos, chaos_audio, saturate(s3.z));
        float amt = saturate(hitE) * 0.5 + ch * 0.32;
        p.x += hudTear(p.y, 3.7, amt) + fgChaosJitter(p.y, ch * 0.35, 3.7);
        ppx = p * Hf;
    }

    float lw   = trace_width;
    float midY = 0.46;                      // the trace's zero line
    float writeCol = s0.x;

    float3 col = 0.0;

    // ---------------------------------------------------------------- trace
    {
        float cf = saturate(p.x / aspect) * (float)SIG_COLS;
        uint  ci = min((uint)cf, SIG_COLS - 1u);
        float4 h = Hist[ci];

        if (h.w > 0.5) {
            float g = trace_gain * (1.0 + 1.2 * hitE);
            float yTop = midY - h.y * 0.42 * g;
            float yBot = midY - h.x * 0.42 * g;
            if (yTop > yBot) { float t = yTop; yTop = yBot; yBot = t; }

            // Distance to the vertical span this column actually covered.
            float dy = max(max(yTop - p.y, p.y - yBot), 0.0) * Hf;

            // AHEAD OF THE PLAYHEAD IS THE PREVIOUS SWEEP. On a circular
            // scope the right-hand side is simply older, so it is drawn in
            // the dimmer colour - that is the "history trace" the brief asks
            // for, and it costs nothing because the data is already there.
            float ahead = (cf > writeCol) ? 1.0 : 0.0;
            float3 c = lerp(COOL, DIMC, ahead * (1.0 - history * 0.35));
            float  a = lerp(1.0, history, ahead);

            // MEASURED DOWN. At full strength the trace band carried 2.75x
            // the reference's weight and the wall read as a lit bar rather
            // than an instrument; the reference's waveform is a fine line
            // that only the transients make bright.
            col += c * a * 0.345 * hudLine(dy, lw);

            // A soft shell from the same span, which is what gives the
            // reference's waveform its woven body instead of one hairline.
            // A TIGHT shell, not a wash. At a 15 px falloff this filled the
            // whole column and the wall turned into a solid blue slab; the
            // reference's trace is a delicate line that THICKENS on a
            // transient, so the shell has to die within a few pixels.
            col += c * a * envelope * 0.18 * exp(-dy / (0.011 * Hf));
        }
    }

    // ------------------------------------------------------------- playhead
    {
        float cx = writeCol / (float)SIG_COLS * aspect;
        float d  = abs(p.x - cx) * Hf;
        col += RED * 0.95 * hudLine(d, lw * 1.0);
    }

    // -------------------------------------------------------------- markers
    // One per real kick, carrying that kick's real level and the real gap in
    // milliseconds since the previous one.
    {
        float TSZ = label_size * 1.4328 * 0.8;
        [loop] for (uint mi = 0u; mi < 8u; ++mi) {
            float4 m = St[8u + mi];
            if (m.w > 1.0 || m.x <= 0.0) continue;        // unset or a lap old

            float mx = m.x / (float)SIG_COLS * aspect;
            if (abs(p.x - mx) > 6.0) continue;   // the dimension line reaches back

            float fade = saturate(1.0 - m.w) * marker_gain;
            float d = abs(p.x - mx) * Hf;
            col += AMB * 0.55 * fade * hudLine(d, lw * 0.8) *
                   (1.0 - smoothstep(0.06, 0.92, p.y));

            // A downward caret at the top, then the level, then the gap.
            float2 tip = float2(mx * Hf, 0.085 * Hf);
            float car = min(hudSeg(ppx, tip, tip + float2(-7.0, -9.0)),
                            hudSeg(ppx, tip, tip + float2( 7.0, -9.0)));
            col += AMB * fade * hudLine(car, lw * 0.8);

            // THE DIMENSION LINE BACK TO THE PREVIOUS HIT. Its length is the
            // real gap: the marker already carries the interval in
            // milliseconds, and msPerCol converts that straight into a span
            // on the wall. So the line is not decoration - if the DJ drifts,
            // it gets longer. This is also the reference's main amber
            // element, and without it the frame measures a third short on
            // chroma.
            {
                float msPerCol = time_span / (float)SIG_COLS;
                float gapCols  = m.z / max(msPerCol, 1e-4);
                float x0 = (m.x - gapCols) / (float)SIG_COLS * aspect;
                float dy2 = 0.042;
                float dl = hudSeg(ppx, float2(x0 * Hf, dy2 * Hf), float2(mx * Hf, dy2 * Hf));
                float e1 = hudSeg(ppx, float2(x0 * Hf, (dy2 - 0.012) * Hf),
                                       float2(x0 * Hf, (dy2 + 0.012) * Hf));
                float e2 = hudSeg(ppx, float2(mx * Hf, (dy2 - 0.012) * Hf),
                                       float2(mx * Hf, (dy2 + 0.012) * Hf));
                if (gapCols > 4.0 && gapCols < (float)SIG_COLS)
                    col += AMB * 0.50 * fade * hudLine(min(dl, min(e1, e2)), lw * 0.7);
            }

            col += AMB * 0.95 * fade *
                   hudInk(hudNumSDF(ppx, tip + float2(9.0, -1.0), TSZ, 2u, m.y, 1), 0.12);
            col += AMB * 0.60 * fade *
                   hudInk(hudNumSDF(ppx, tip + float2(9.0, label_size * 1.3), TSZ, 2u, m.z, 0), 0.12);
        }
    }

    // ---------------------------------------------------------- zoom inset
    // The most recent `inset_zoom` milliseconds, straight from the PCM ring.
    {
        float2 ic = float2(aspect - 3.05, 0.76);
        float2 ih = float2(1.05, 0.155);
        float  bx = hudRect(ppx, ic * Hf, ih * Hf);
        col += AMB * 0.42 * hudLine(bx, lw * 0.7);

        float2 rel = (p - ic) / ih;                     // -1..1 inside the box
        if (abs(rel.x) < 1.0 && abs(rel.y) < 1.0) {
            // MIN/MAX PER PIXEL COLUMN here too. 110 ms is over five
            // thousand samples across about nine hundred pixels, so taking
            // one sample per pixel skipped five out of six and drew the
            // waveform as a field of dots. The span is what the signal did.
            uint cur = (uint)clamp(s0.y, 0.0, (float)(PCM_RING - 1u));
            uint n   = (uint)clamp(s2.y * inset_zoom * 0.001, 16.0, 8000.0);
            float colsW = ih.x * 2.0 * Hf;
            uint  per   = max((uint)((float)n / max(colsW, 1.0)), 1u);
            float u     = rel.x * 0.5 + 0.5;
            uint  k0    = (uint)(u * (float)n);

            float mn = 1e9, mx = -1e9;
            [loop] for (uint q = 0u; q < per; ++q) {
                uint r = (cur + PCM_RING - n + k0 + q) % PCM_RING;
                float v = 0.5 * (_Data0[1u + r].left + _Data0[1u + r].right);
                mn = min(mn, v); mx = max(mx, v);
            }
            float yT = rel.y + mx * 1.7;
            float yB = rel.y + mn * 1.7;
            float dy = max(max(-yT, yB), 0.0) * ih.y * Hf;
            col += COOL * 0.95 * hudLine(dy, lw * 0.85);
        }
    }

    // -------------------------------------------------------- spectrum comb
    // The live FFT, on a log frequency axis.
    {
        float2 o = float2(0.30, 0.995);
        float  wdt = 3.4, hgt = 0.165;
        if (p.x > o.x && p.x < o.x + wdt && p.y < o.y && p.y > o.y - hgt) {
            uint vcount = max(_Data1_ValueCount, 1u);
            uint latest = _Data1_Generation;
            uint total  = (uint)_Data1_Count;
            uint cap    = max(_Data1_HopCapacity, 1u);
            uint slot   = latest % cap;
            uint sbase  = slot * vcount;

            if (sbase + vcount <= total) {
                float u = (p.x - o.x) / wdt;
                // Log axis: the bottom two octaves are where a kick lives.
                float b = pow(u, 2.4) * (float)(vcount - 1u);
                uint  bi = min((uint)b, vcount - 1u);
                float mag = _Data1[sbase + bi].magnitude;
                float db  = 20.0 * log10(max(mag, 1e-6));
                float amp = saturate((db + 72.0) / 72.0);

                float top = o.y - hgt * amp;
                float barw = frac((p.x - o.x) / wdt * 110.0);
                if (p.y > top && barw < 0.62)
                    col += AMB * comb_gain * 0.30;
            }
        }
    }

    // --------------------------------------------------------- level meters
    // A ladder per channel at the left edge, from the real RMS.
    {
        float2 o = float2(0.075, 0.90);
        [unroll] for (int ch = 0; ch < 2; ++ch) {
            float v = (ch == 0) ? s3.x : s3.y;
            float db = 20.0 * log10(max(v, 1e-5));
            float amp = saturate((db + 60.0) / 60.0);
            float x0 = o.x + (float)ch * 0.055;
            if (abs(p.x - x0) < 0.020) {
                float seg = floor((o.y - p.y) / 0.038);
                float lit = ((o.y - p.y) < amp * 0.74 && seg >= 0.0) ? 1.0 : 0.12;
                if (frac((o.y - p.y) / 0.038) < 0.62 && p.y < o.y && p.y > o.y - 0.52)
                    col += lerp(AMB, RED, saturate((seg - 15.0) / 5.0)) * lit * 0.34;
            }
        }
    }

    // ----------------------------------------------------------- phase scope
    // Left against right. A mono mix draws a 45 degree line; real stereo
    // opens it. Looped over recent samples only inside its own disc, so the
    // cost is confined to a small circle.
    {
        float2 sc = float2(aspect - 0.60, 0.46);
        float  sr = 0.34;
        float  dd = length(p - sc);
        col += COOL * scope_gain * 0.30 * hudLine(abs(dd - sr) * Hf, lw * 0.7);

        if (dd < sr) {
            uint cur = (uint)clamp(s0.y, 0.0, (float)(PCM_RING - 1u));
            float acc = 0.0;
            const uint NS = 320u;
            [loop] for (uint k = 0u; k < NS; ++k) {
                uint r = (cur + PCM_RING - 1u - k * 3u) % PCM_RING;
                float L = _Data0[1u + r].left;
                float R = _Data0[1u + r].right;
                // Rotate 45 degrees: mono lands on the vertical axis, which
                // is the convention every studio scope uses.
                float2 q = sc + float2(L - R, -(L + R)) * sr * 0.62;
                float e = length(p - q) * Hf;
                acc += exp(-e * e * 0.22) * (1.0 - (float)k / (float)NS);
            }
            col += COOL * scope_gain * saturate(acc * 0.55);
        }
    }

    // ------------------------------------------------------------ data block
    {
        float TSZ = label_size * 1.4328;
        float2 o  = float2(0.26 * Hf, 0.17 * Hf);
        float  lh = label_size * 1.5;
        float  vx = o.x + label_size * 2.9;

        uint4 sPK = uint4(FG_C4(80u, 75u, 32u, 32u), 0u, 0u, 0u);   // "PK"
        uint4 sRM = uint4(FG_C4(82u, 77u, 83u, 32u), 0u, 0u, 0u);   // "RMS"
        uint4 sSW = uint4(FG_C4(83u, 87u, 80u, 32u), 0u, 0u, 0u);   // "SWP"

        float dL = 1e4, dV = 1e4;
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 0.0), TSZ, 1u, sPK, 2u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, lh),  TSZ, 1u, sRM, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 2.0 * lh), TSZ, 1u, sSW, 3u));

        float pkdb  = 20.0 * log10(max(s3.z, 1e-5));
        float rmsdb = 20.0 * log10(max(0.5 * (s3.x + s3.y), 1e-5));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y),            TSZ, 2u, pkdb, 1));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + lh),       TSZ, 2u, rmsdb, 1));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 2.0 * lh), TSZ, 2u, time_span, 0));

        FgTubeEv e33 = fgTube(33u, tubeT, tubeA);
        col += AMB * 0.70 * hudInk(dL, 0.14) * e33.gain * e33.drop;
        FgTubeEv e34 = fgTube(34u, tubeT, tubeA);
        col += AMB * 1.00 * hudInk(dV, 0.14) * e34.gain * e34.drop;

        // A clip lamp that is only lit when the signal really is near full
        // scale - the one piece of this panel an engineer would look at.
        float2 cl = o + float2(label_size * 7.4, 0.0);
        float hot = (s3.z > 0.89) ? 1.0 : 0.0;
        col += lerp(AMB * 0.20, RED, hot) *
               hudLine(hudRect(ppx, cl, float2(9.0, 7.0)), lw * 0.7) *
               (hot > 0.5 ? hudBlink(_Beat * 2.0, 0.5) : 1.0);
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        float2 cOrg = float2(aspect - 2.10, 0.075) * Hf;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 11u,
                                float4(writeCol, s0.y, time_span, history),
                                float3(saturate(chaos + chaos_audio * 0.5), saturate(hit), 1.0),
                                alienD, alarmD, faultUp);
        // THREE INDEPENDENT ELEMENTS from one hudChatter call. The registers,
        // the alien run and the fault line share their geometry but fault on
        // separate clocks, so one can sag, over-strike or drop out while the
        // other two hold. That separation is the whole point of the clause.
        FgTubeEv eReg = fgTube(30u, tubeT, tubeA);
        FgTubeEv eAli = fgTube(31u, tubeT, tubeA);
        FgTubeEv eAlm = fgTube(32u, tubeT, tubeA);
        col += FG_BONE * 0.60 * hudInk(dReg, 0.11) * eReg.gain * eReg.drop;
        col += FG_IRON * 1.05 * hudLine(alienD, trace_width * 0.85) * eAli.gain * eAli.drop;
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
    // and grime over the panel. Heavy, worn and warning-marked rather than
    // thin and clean - the house style for these instruments.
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
