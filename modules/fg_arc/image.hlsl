// 28 ARC - the discharge, drawn. Full resolution.
//
// Each live channel is a function graph y(x), so the distance from a pixel to
// it is one evaluation rather than a search over segments - see the note in
// fg_arc.hlsli on why the aspect ratio makes that legitimate here.
//
// Reads the PREVIOUS cook's afterglow (this pass is declared above the only
// writer of buffer:glow, which is the pipeline's feedback contract) and adds
// it underneath, so a channel leaves a decaying trail of ionised air the way
// a real discharge does instead of vanishing the instant it dies.

#include "fg_arc.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t2);

static const float3 CORE = float3(1.00, 0.98, 0.94);
static const float3 PLAS = float3(0.52, 0.68, 1.00);
static const float3 WARM = float3(1.00, 0.70, 0.32);

// Distance from p to the graph y = f(x), corrected for the curve's slope.
// Without the slope term a steep stretch of channel draws several times
// thicker than a flat one, because |p.y - f(p.x)| measures along y and not
// perpendicular to the curve.
float graphDist(float2 p, float t, float y0, float y1, float seed, float amp,
                float wander, float span)
{
    float yc = fgaChannelY(t, y0, y1, seed, amp, wander);
    float h  = 0.004;
    float yn = fgaChannelY(t + h, y0, y1, seed, amp, wander);
    float dydx = (yn - yc) / max(h * span, 1e-5);
    return abs(p.y - yc) * rsqrt(1.0 + dydx * dydx);
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;
    float2 p   = float2(uv.x * FG_ARC_ASPECT, uv.y - 0.5);

    float elapsed = St[0].x;
    float kickE   = St[0].y;
    float hitE    = St[0].z;
    float coronaP = St[1].y;
    float coronaQ = St[1].z;        // the second sine's own wrapped phase

    float3 col = 0.0;

    // --- terminals ----------------------------------------------------------
    // Drawn first and always, so the bench is a bench between discharges and
    // not an empty black wall. Each post carries a corona that breathes on
    // its own phase - the look's continuous action, independent of whether
    // anything is striking.
    [loop] for (int k = 0; k < FG_ARC_TERMS; ++k) {
        float2 c = fgaTerminal(k);
        float2 q = p - c;

        // A ROD, not a dot. A terminal drawn as a disc is a full stop; drawn
        // as a short vertical electrode with a rounded tip it reads as
        // hardware, and it gives the discharge something to be attached to.
        float2 rb = abs(q) - float2(0.0065, 0.030);
        float dr = length(max(rb, 0.0)) + min(max(rb.x, rb.y), 0.0) - 0.0075;
        float post = 1.0 - smoothstep(0.0, 0.004, dr);

        float d = length(q);
        float ph  = coronaP * 6.2831853 + (float)k * 2.11;
        float ph2 = coronaQ * 6.2831853 + (float)k * 1.29 + 1.3;
        float breath = 0.55 + 0.45 * sin(ph) * sin(ph2);

        // BANK SWITCHING. Posts energise and fall dark in a slow, irregular
        // sequence, each on its own phase. A real bench switches banks; this
        // one does it because the measured novelty was 0.0174 - the arcs
        // never repeat, but fifteen electrodes drawn identically in every
        // frame dominate the pixel energy and hold the whole look's
        // self-similarity high. Making the subject itself change is the fix;
        // brightening the arcs would only have moved the mean.
        float ener = 0.18 + 0.82 * smoothstep(0.34, 0.66,
                        fgaNoise1(elapsed * bank_rate + (float)k * 2.7,
                                  (float)k * 2.0 + 1.0));
        breath *= ener;
        // 14, not 46. At 46 the corona was about 20 px across on a 5616 px
        // wall - invisible at any viewing distance, which defeats the point
        // of it being the look's continuous action.
        float cor = exp(-d * 14.0) * (0.22 + 0.5 * breath) * corona;
        col += CORE * post * (0.18 + 0.82 * ener) * 0.85;
        col += PLAS * cor * 0.55;
        col += WARM * exp(-d * 60.0) * (0.25 + 0.4 * breath) * corona * electrode_heat;

        // --- creeping streamers ---------------------------------------------
        // Short tendrils that reach out from the electrode and fail. These
        // are what a real bench does continuously between discharges: corona
        // streamers probing for a path that does not yet exist.
        //
        // They are here for a measured reason. With discharges alone the wall
        // was 88% true black at mean 0.0138, because a bench that strikes
        // three times a second with half-second channels has one channel
        // alive at a time and nothing else. The honest fix is not more bolts
        // - a bench that arcs constantly is a different and less interesting
        // object - it is to draw the activity that is really there in the
        // gaps.
        if (d < 0.32 && streamers > 0.001) {
            float r = max(d, 1e-4);
            float ang = atan2(q.y, q.x);
            // Regenerated several times a second, so they flicker and probe
            // rather than sitting still.
            float gen = floor(elapsed * 3.7 + (float)k * 3.0);
            // 6 tendrils, three each way.
            [loop] for (int j = 0; j < 6; ++j) {
                float2 hk = float2((float)(k * 6 + j), gen);
                // BIASED ALONG THE BENCH, not radiating evenly. Four evenly
                // scattered tendrils per post drew a symmetric four-point
                // star, which reads as lens sparkle and not as corona. The
                // field around an electrode is strongest toward the nearest
                // conductor, and the nearest conductors are its neighbours
                // left and right, so a streamer leaning along the row is both
                // the correct physics and the thing that makes the bench read
                // as a row of posts under tension.
                float side = (j < 3) ? 0.0 : 3.14159265;
                float aj  = side + (fgaHash21(hk) * 2.0 - 1.0) * 0.85;
                float len = 0.075 + 0.215 * fgaHash21(hk + 71.0);
                if (r > len) continue;
                // A wobble that grows with distance from the tip, so a
                // streamer leaves straight and frays as it weakens.
                float wob = (fgaNoise1(r * 26.0 + gen, (float)(k * 4 + j)) - 0.5)
                          * 2.6 * r;
                float da = ang - aj - wob;
                da = atan2(sin(da), cos(da));
                float dl = abs(da) * r;                  // perpendicular, near enough
                float fade = saturate(1.0 - r / len);
                // Three native pixels, not one. A one-pixel tendril on a
                // 4.63 mm pitch crawls and, measured, contributed nothing:
                // adding the streamers at that width moved the frame mean
                // from 0.0138 to 0.0142.
                float sw = max(core_width, 1.6) / res.y * 3.0;
                col += PLAS * exp(-pow(dl / sw, 2.0))
                            * fade * fade * 0.95 * streamers * (0.5 + 0.5 * breath);
            }
        }
    }

    // --- live discharges -----------------------------------------------------
    [loop] for (int e = 0; e < FG_ARC_EVENTS; ++e) {
        float4 e0 = St[2 + 2 * e];
        float4 e1 = St[3 + 2 * e];
        if (e0.w >= e1.x) continue;                       // dead slot

        float2 A = fgaTerminal((int)e0.x);
        float2 B = fgaTerminal((int)e0.y);
        float xa = min(A.x, B.x), xb = max(A.x, B.x);
        float span = max(xb - xa, 1e-4);

        // Cheap reject: most pixels are nowhere near most channels, and this
        // turns six channels per pixel into about one.
        if (p.x < xa - 0.05 || p.x > xb + 0.05) continue;

        float t = saturate((p.x - xa) / span);
        float y0 = (A.x <= B.x) ? A.y : B.y;
        float y1 = (A.x <= B.x) ? B.y : A.y;

        // Envelope. A fast ionisation front, then decay, then the re-strike
        // flicker on top: a real arc is several discharges in a few tens of
        // milliseconds, which is why it reads as a flicker and not a line.
        float age = e0.w / max(e1.x, 1e-4);
                // 1.6, not 3.1. At 3.1 a channel is down to a fifth of its peak by
        // the time it is half way through its life, so although three
        // channels are alive at any moment only one of them is visible.
        float env = exp(-age * 1.6) * (1.0 - smoothstep(0.80, 1.0, age));
        float lead = smoothstep(0.0, 0.10, age);          // the leader arrives
        float flick = 0.55 + 0.45 * sin(e1.w * 6.2831853);
        float I = e1.y * env * lead * (0.45 + 0.55 * flick);

        // The channel. Its wander grows with the gap it is bridging, because
        // a longer gap gives the streamer more room to deviate.
        float amp = 0.055 + 0.30 * span / FG_ARC_ASPECT;
        float d = graphDist(p, t, y0, y1, e0.z, amp, wander, span);

        // Core, sheath, glow. Three widths, not one: the thing that makes a
        // discharge read as plasma rather than as a drawn line is that the
        // core clips to white while the sheath around it is still coloured.
        float wpx = max(core_width, 1.6) / res.y;
        col += CORE * I * exp(-pow(d / (wpx * 1.0), 2.0)) * 3.2;
        col += PLAS * I * exp(-pow(d / (wpx * 3.4), 2.0)) * 1.30;
        col += PLAS * I * exp(-d / (wpx * 14.0)) * 0.34 * glow_tight;

        // --- branches --------------------------------------------------------
        // Forks that leave the channel and die. Each starts where its parent
        // is at that instant and ends short of anywhere, because a branch
        // that does not reach a terminal is exactly what distinguishes a
        // discharge from a drawn connection.
        [loop] for (int bI = 0; bI < 3; ++bI) {
            if ((float)bI >= branches) break;
            float bs = e1.z + (float)bI * 13.7;
            float t0 = 0.12 + 0.70 * fgaHash11(bs * 1.3);
            float len = (0.10 + 0.26 * fgaHash11(bs * 2.7)) * (0.4 + 0.6 * I);
            if (t < t0 || t > t0 + len) continue;

            float bt = (t - t0) / max(len, 1e-4);
            // The fork leaves the parent at the parent's own position, so it
            // is attached; it ends wherever it has got to.
            float yPar = fgaChannelY(t0, y0, y1, e0.z, amp, wander);
            float yEnd = yPar + (fgaHash11(bs * 4.1) - 0.5) * 0.46;
            float bAmp = amp * 0.75;
            float bd = graphDist(p, bt, yPar, yEnd, bs, bAmp, wander, span * len);

            // Branches are dimmer and die sooner than the trunk they left.
            float bI2 = I * (0.30 + 0.30 * fgaHash11(bs * 6.1)) * (1.0 - bt * 0.75);
            col += CORE * bI2 * exp(-pow(bd / (wpx * 0.8), 2.0)) * 1.2;
            col += PLAS * bI2 * exp(-pow(bd / (wpx * 2.6), 2.0)) * 0.45;
        }
    }

    // --- afterglow ------------------------------------------------------------
    // The previous cook's ionisation trail, decayed. Half scale and sampled
    // bilinearly, which also spreads it slightly - which is right: the trail
    // is hot gas and it diffuses.
    float3 after = _Tex1.SampleLevel(LinearSampler, uv, 0).rgb;
    col += after * afterglow;

    // A warm cast on the brightest parts only. A discharge in air is blue-
    // white in the sheath and the electrode spots run hot and orange, and
    // having both is the whole reason this look is allowed any hue at all.
    float lum = dot(col, float3(0.299, 0.587, 0.114));
    col = lerp(col, col * WARM, saturate(lum - 0.75) * 0.5 * electrode_heat);

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
