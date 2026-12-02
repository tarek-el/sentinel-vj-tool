// 20 FLOW FIELD - streamlines, cylinder, vortex street and the instrument layer.
//
// Work is in SCREEN HEIGHTS (x from 0 to 13, y from 0 to 1) because every
// dimension in the brief is stated that way, and converted to pixels only
// where a stroke width is needed. One screen height is 432 px, or 2 m of wall.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

static const float3 FLOW_COL = float3(0.58, 0.76, 1.00);   // cool white-blue, the flow
static const float3 ACC_COL  = float3(1.00, 0.60, 0.16);   // amber, measurement only

// ---------------------------------------------------------------- the field

// Stream function and its exact gradient at p (screen heights).
// ---------------------------------------------------------------------------
// ASPECT-AGNOSTIC FRAMING
//
// This shader measures the world in SCREEN HEIGHTS (`p = ppx / Hf`), so the
// visible horizontal extent IS the aspect ratio: 0..13.0 on the 13:1 wall this
// look was composed for, but only 0..1.78 at 16:9. Every X POSITION authored
// against that 13-unit-wide frame therefore falls off the edge on a narrower
// one - the cylinder at 3.35 and the rake at 5.25 both did, which is why the
// look appeared "sparse" at 1920x1080 when in fact its subject was gone.
//
// FIX: X POSITIONS SCALE WITH THE FRAME, SIZES DO NOT.
//
//   fxX(x) = x * (aspect / FG_REF_ASPECT)
//
// so a position authored at 3.35 of 13.0 stays at the same FRACTION of the
// width at any aspect. Radii, distances, offsets and all Y coordinates are
// left in screen heights, so the cylinder stays a circle, the wake keeps its
// thickness, and the flow geometry is undistorted - only WHERE the subject
// sits changes.
//
// EXACT AT THE REFERENCE FRAME. At 5616x432 the aspect is exactly 13.0, so
// the multiplier is exactly 1.0 and every parameter, saved value and desk row
// keeps its meaning. That is the regression gate: this look must still render
// as signed off at its reference size.
// ---------------------------------------------------------------------------
#define FG_REF_ASPECT 13.0

// FG_MIN_WORLD_W: the least WORLD WIDTH this composition needs to read, in the
// same units the look was authored in. It is NOT the reference width (13) -
// it is how much of the tunnel must be visible for "flow past a cylinder with
// a vortex street" to be the subject.
#define FG_MIN_WORLD_W 2.0

// ONE PIXEL<->WORLD PAIR. Everything spatial goes through these two.
//
// u = pixels per world unit = min(H, W / Xmin)
//
//   * On a WIDE frame, W / Xmin is large, so u = H and the unit is the screen
//     height - exactly the original convention, bit-for-bit.
//   * On a NARROW or TALL frame, W / Xmin becomes the binding constraint, so
//     the unit shrinks and the frame shows at least Xmin world units across.
//     That is what stops the subject filling a portrait frame: "screen
//     heights" is the LONG axis in portrait, which is why position scaling
//     alone still failed at 9:16.
//
// The reference frame is untouched: at 5616x432, W / Xmin = 2808 > H = 432,
// so u = H exactly and every value means what it always meant.
float fxUnit(float W, float H) { return min(H, W / FG_MIN_WORLD_W); }

// World extent of the frame, in those units.
float fxWorldW(float W, float H) { return W / fxUnit(W, H); }
float fxWorldH(float W, float H) { return H / fxUnit(W, H); }

// X positions keep their FRACTION of the authored width.
float fxX(float x, float worldW) { return x * (worldW / FG_REF_ASPECT); }

void flowPsi(float2 p, float cx, float yc, float U, float wakeMul, out float psi, out float2 grad)
{
    float  a  = cyl_radius;
    float2 c  = float2(cx, yc);
    float2 d  = p - c;
    float  r2 = max(dot(d, d), 1e-5);

    float k = 1.0 - a * a / r2;
    psi = U * d.y * k;

    // d/dx and d/dy of U y (1 - a^2/r^2), written out rather than differenced.
    float t = 2.0 * a * a / (r2 * r2);
    grad = float2(U * d.y * t * d.x,
                  U * (k + d.y * t * d.y));

    // A slow, very shallow disturbance across the whole tunnel. Without it the
    // upstream half is mathematically perfect and reads as ruled lines on
    // paper; every real tunnel has a little unsteadiness in the free stream,
    // and it is what makes the far field look like fluid rather than a grid.
    // Two sines, so its gradient is exact like everything else here.
    {
        // Read from the drift accumulator at WHOLE turns (1 and 2), so the
        // wrap in frac() lands exactly on a period of both sines and nothing
        // moves when it happens.
        // The two sines deliberately SHARE one accumulator, read at 1x and
        // 2x. The wrap in frac() then lands on a period of both, so nothing
        // jumps when it happens.
        //
        // I split them to independent rates to kill the 27 s period this
        // buffer implies, and measured the result rather than assuming it:
        // the 28 s dip barely moved (0.72 to 0.78, and it was 0.77 before
        // any of this) while the 1 s shedding dip fell from 0.74 to 0.64.
        // The long period was never deep enough to be worth that, so the
        // split is reverted and the sign perturbation in state.hlsl - which
        // is what actually fixed the 1 s loop - stands on its own.
        float ph = St[17].x * 6.2831853;
        float a1 = 1.0 * ph, a2 = -2.0 * ph + 2.1;
        float k1 = 1.63, l1 = 0.90, k2 = 0.71, l2 = 1.90;
        float A1 = 0.016 * U, A2 = 0.011 * U;
        float c1 = cos(k1 * p.x + l1 * p.y + a1);
        float c2 = cos(k2 * p.x - l2 * p.y + a2);
        psi  += A1 * sin(k1 * p.x + l1 * p.y + a1) + A2 * sin(k2 * p.x - l2 * p.y + a2);
        grad += float2(A1 * k1 * c1 + A2 * k2 * c2,
                       A1 * l1 * c1 - A2 * l2 * c2);
    }

    // Each live vortex is one Gaussian bump in psi. Its gradient is the same
    // Gaussian times -(p - centre)/sigma^2, so a vortex costs one exp for both.
    [loop] for (int i = 0; i < 16; ++i) {
        float4 v = St[1 + i];
        if (v.w <= 0.0) continue;

        float  sg = 0.125 + 0.030 * v.w;          // the eddy spreads as it ages
        float  s2 = sg * sg;
        float2 dv = p - v.xy;
        // THE WAKE RISES WITH THE HIT TOO. Scaling only the free stream
        // tripled the cylinder term while leaving the eddies where they were,
        // so the gesture FLATTENED the wake - the opposite of what the look
        // promises, and the one frame nobody had looked at. The vortices are
        // what the audience is watching, so they double.
        float  e  = v.z * wakeMul * exp(-dot(dv, dv) / (2.0 * s2));

        psi  += e;
        grad += -e * dv / s2;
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


    float  Hf  = (float)H;
    float2 ppx = (float2)pix + 0.5;             // pixel coordinates
    float  aspect = (float)W / Hf;
    // The pixel<->world pair. `uu` replaces Hf for every spatial quantity, and
    // must be declared BEFORE the first world coordinate is formed.
    float  uu  = fxUnit((float)W, Hf);
    float  wW  = fxWorldW((float)W, Hf);
    float  wH  = fxWorldH((float)W, Hf);
    float  ycL = wH * 0.5;                 // the tunnel centreline, in world
    float2 p   = ppx / uu;                      // WORLD units (see fxUnit)

    // CHAOS applied to the coordinate before anything is drawn, so whole
    // strips of the image shift together.
    {
        float ch = fgChaos(chaos, chaos_audio, kick * audio_depth);
        p.x += hudTear(p.y, 29.0, ch * 0.32) + fgChaosJitter(p.y, ch * 0.35, 29.0);
        ppx = p * uu;
    }

    float4 g  = St[0];
    float  hitE = g.w;
    float  U  = flow_speed * (1.0 + 2.0 * hitE);
    float  a  = cyl_radius;
    // Scaled X positions. Sizes (a) deliberately NOT scaled.
    float  cxS = fxX(cylinder_x, wW);
    float  rxS = fxX(rake_x,     wW);
    float2 cc = float2(cxS, ycL);

    float psi; float2 grad;
    float wakeMul = 1.0 + hitE;
    flowPsi(p, cxS, ycL, U, wakeMul, psi, grad);

    float speed = length(grad);
    float inCyl = length(p - cc) < a ? 1.0 : 0.0;

    float3 col = 0.0;

    // ---------------------------------------------------------------- lines
    {
        float spacing = U / max(line_density, 1.0);

        // Warp the contour VALUE before quantising it. Two incommensurate
        // sines, so the spacing never settles into a period: evenly spaced
        // streamlines across a 26 m wall are the repeating pattern the show
        // rules forbid, and real tracer is never evenly seeded either.
        float w1 = 6.2831853 / (spacing * 3.3);
        float w2 = 6.2831853 / (spacing * 7.1);
        float phi  = psi + line_warp * spacing * (0.60 * sin(w1 * psi) + 0.40 * sin(w2 * psi));
        float dphi = 1.0 + line_warp * (0.60 * w1 * spacing * cos(w1 * psi)
                                      + 0.40 * w2 * spacing * cos(w2 * psi));

        // Distance to the nearest contour, in value units, then in pixels via
        // the analytic gradient. This is the anti-aliasing that a pixel shader
        // would get from fwidth and a compute shader has to earn.
        float u  = phi / spacing;
        float du = abs(frac(u + 0.5) - 0.5) * spacing;
        float gm = max(abs(dphi) * speed, 1e-5);
        float dpx = du / gm * uu;

        // Brightness from flow SPEED, so the lines crowd and brighten together
        // where the fluid accelerates. Measured against U, so the look keeps
        // its contrast when the flow speed is changed.
        float fast = saturate((speed - 0.72 * U) / (0.80 * U));
        float bright = line_dim + (1.0 - line_dim) * fast;

        // EACH STREAMLINE IS ONE FILAMENT OF TRACER, and a seeding rake never
        // lays them down evenly. Giving every contour its own intensity from
        // its own index - and leaving some out entirely - is what produces the
        // reference's bands of close lines separated by dark gaps. Warping the
        // contour positions alone cannot do this: it moves lines around but
        // keeps them all, so the field stays a comb however hard it is bent.
        float kIdx = floor(u + 0.5);
        float hs = frac(sin(kIdx * 78.233 + 12.9898) * 43758.5453);
        float seed = (hs < 0.12) ? 0.0 : (0.42 + 0.58 * frac(hs * 7.31));
        bright *= seed;

        // Pulses travelling downstream. The coordinate is the velocity
        // potential of the cylinder flow, so the pulses correctly speed up
        // around the obstacle instead of marching in screen x.
        float2 dc = p - cc;
        float  r2 = max(dot(dc, dc), 1e-5);
        float phiPot = p.x * (1.0 + a * a / r2);
        // TWO TRAINS, incommensurate in both rate and wavelength. One pure
        // sine here was the look's 1 s loop: the whole pulse pattern repeated
        // every 1/pulse_rate. Summing a second train at 0.6137 of the rate
        // and 0.613 of the spatial frequency means the pair only returns to
        // the same relative phase after about ten minutes.
        float s = sin(6.2831853 * (phiPot * 0.55  - g.x))      * 0.62
                + sin(6.2831853 * (phiPot * 0.337 - St[17].y)) * 0.38;
        bright *= lerp(1.0, 0.35 + 1.30 * (0.5 + 0.5 * s), pulse);

        // The kick surge: a band of light leaving the cylinder and reaching the
        // right-hand end of the wall in one beat. Its position is the real beat
        // phase and its size is the real kick envelope.
        float surgeX = cxS + (wW - cxS) * frac(_Beat);
        float surge  = kick * audio_depth * exp(-pow((p.x - surgeX) / 0.9, 2.0));
        bright *= 1.0 + 1.6 * surge;

        col += FLOW_COL * bright * hudLine(dpx, line_width) * (1.0 - inCyl);
    }

    // ------------------------------------------------------------ instrument
    float3 acc = 0.0;
    float  TSZ = label_size * 1.4328;            // cap height -> em size

    // The dividing streamline, psi = 0. Amber because it is a measurement of
    // the flow, not part of it. Faded out downstream, where the shed vortices
    // make psi = 0 meaningless as a stagnation line.
    {
        float dpx = abs(psi) / max(speed, 1e-5) * uu;
        // Edges in increasing order. Passed the other way round, smoothstep
        // does not fade at all, and the stagnation line followed psi = 0 right
        // through the vortex street - a measurement annotation drawn across
        // the whole wall, wandering through eddies it has no meaning inside.
        float up  = 1.0 - smoothstep(cxS + 0.1, cxS + 2.2, p.x);
        acc += ACC_COL * hudLine(dpx, line_width * 0.9) * up * (1.0 - inCyl);
    }

    // The cylinder: outline, 45 degree hatch, centre cross.
    {
        float2 cpx = cc * uu;
        float  apx = a * uu;

        acc += ACC_COL * hudLine(hudRing(ppx, cpx, apx), line_width * 1.15);
        acc += ACC_COL * 0.55 * hudLine(hudCross(ppx, cpx, apx * 0.17), line_width * 0.9);

        if (inCyl > 0.5) {
            // Hatching is a drawing convention for a solid body in section.
            float hv = (ppx.x + ppx.y) / (apx * 0.26);
            float hd = abs(frac(hv) - 0.5) * (apx * 0.26) * 0.7071;
            acc += ACC_COL * 0.42 * hudLine(hd, line_width * 0.8);
        }

        // Diameter dimension under the cylinder, with its end ticks.
        float dy = (ycL + a + 0.085) * uu;
        float dl = hudSeg(ppx, float2((cxS - a) * uu, dy), float2((cxS + a) * uu, dy));
        float t1 = hudSeg(ppx, float2((cxS - a) * uu, dy - 5.0), float2((cxS - a) * uu, dy + 5.0));
        float t2 = hudSeg(ppx, float2((cxS + a) * uu, dy - 5.0), float2((cxS + a) * uu, dy + 5.0));
        acc += ACC_COL * 0.7 * hudLine(min(dl, min(t1, t2)), line_width * 0.75);

        // "D" and the live diameter, in screen heights.
        uint4 sD = uint4(68u, 0u, 0u, 0u);                       // "D"
        acc += ACC_COL * 0.9 * hudInk(hudTextSDF(ppx, float2((cxS - a) * uu, dy + label_size * 1.5), TSZ, 2u, sD, 1u), 0.15);
        acc += ACC_COL * 0.9 * hudInk(hudNumSDF(ppx, float2((cxS - a) * uu + label_size * 1.5, dy + label_size * 1.5), TSZ, 2u, 2.0 * a, 3), 0.15);

        // Stagnation callout: a leader from the upstream stagnation point up
        // and to the left, with the label on its shoulder.
        float2 sp  = float2((cxS - a) * uu, ycL * uu);
        float2 kn  = sp + float2(-0.55 * uu, -0.30 * uu);
        float2 end = kn + float2(-0.75 * uu, 0.0);
        acc += ACC_COL * 0.75 * hudLine(min(hudSeg(ppx, sp, kn), hudSeg(ppx, kn, end)), line_width * 0.7);
        acc += ACC_COL * 0.8 * hudLine(hudRing(ppx, sp, 5.0), 2.0);

        // "STAGNATION"
        uint4 sS = uint4(FG_C4(83u, 84u, 65u, 71u), FG_C4(78u, 65u, 84u, 73u), FG_C4(79u, 78u, 0u, 0u), 0u);
        acc += ACC_COL * hudInk(hudTextSDF(ppx, end + float2(4.0, -label_size * 0.55), TSZ, 1u, sS, 10u), 0.15);
        // ... and the real x of that point, in screen heights.
        acc += ACC_COL * 0.85 * hudInk(hudNumSDF(ppx, end + float2(4.0, label_size * 1.1), TSZ, 2u, cylinder_x - a, 2), 0.15);
    }

    // The probe rake, and the velocity profile across it. The profile is the
    // real dpsi/dy sampled down the rake, so a vortex passing through it
    // genuinely bulges the curve.
    {
        // DRAWN AT THE SCALED POSITION. This was left unscaled while the
        // rake's flow probe and its X/D readout were scaled, so at 16:9 the
        // rake was drawn off-frame while the readout described where it would
        // have been - a HUD that reports a thing the picture does not contain.
        float rpx = rxS * uu;

        if (abs(ppx.x - rpx) < 0.9 * uu) {
            float psiR; float2 gradR;
            // The rake probes the flow at its own SCALED x, so the readout
            // describes where the rake actually stands.
            flowPsi(float2(rxS, p.y), cxS, ycL, U, wakeMul, psiR, gradR);

            // CLAMPED. A probe rake has a physical span, and an unclamped
            // deflection sends the trace off across the wall whenever a vortex
            // core crosses the station - which looks like a fault, not a
            // measurement. Clamping it is what a real instrument does when a
            // reading goes off scale.
            float uRel = clamp(gradR.y / max(U, 1e-3) - 1.0, -1.6, 1.6);
            float xp = rxS + rake_gain * uRel;
            float dpx = abs(p.x - xp) * uu;

            float inside = (p.y > 0.055 && p.y < 0.945) ? 1.0 : 0.0;
            acc += ACC_COL * hudLine(dpx, line_width) * inside;

            // Ticks along the rake, every 0.08 H, with the hats sparkling them.
            float tph = frac(p.y / 0.08);
            float td  = min(tph, 1.0 - tph) * 0.08 * uu;
            float onT = (abs(p.x - xp) * uu < 9.0) ? 1.0 : 0.0;
            acc += ACC_COL * (0.55 + 0.45 * hat * audio_depth) * hudLine(max(td, 0.0), 2.0) * onT * inside;
        }

        // "RAKE" and the station in diameters downstream of the cylinder.
        uint4 sR = uint4(FG_C4(82u, 65u, 75u, 69u), 0u, 0u, 0u);
        acc += ACC_COL * hudInk(hudTextSDF(ppx, float2(rpx + 8.0, 0.052 * Hf), TSZ, 1u, sR, 4u), 0.15);
        // Second line, so the station never collides with the name however
        // many digits it grows.
        uint4 sXD = uint4(FG_C4(88u, 47u, 68u, 32u), 0u, 0u, 0u);     // "X/D "
        float xd = (rxS - cxS) / max(2.0 * a, 1e-3);
        float ly = 0.052 * Hf + label_size * 1.55;
        acc += ACC_COL * 0.8 * hudInk(hudTextSDF(ppx, float2(rpx + 8.0, ly), TSZ, 2u, sXD, 3u), 0.15);
        acc += ACC_COL * 0.8 * hudInk(hudNumSDF(ppx, float2(rpx + 8.0 + label_size * 3.0, ly), TSZ, 2u, xd, 1), 0.15);
    }

    // Vortex markers. Each carries its own current circulation, which decays,
    // so the number beside a marker falls as the eddy ages.
    {
        [loop] for (int i = 0; i < 16; ++i) {
            float4 v = St[1 + i];
            if (v.w <= 0.0) continue;
            float2 vpx = v.xy * uu;
            if (abs(ppx.x - vpx.x) > 0.9 * uu) continue;

            float fade = saturate(abs(v.z) / max(wake_strength, 1e-3));
            col += FLOW_COL * 0.9 * fade * hudLine(hudCross(ppx, vpx, 6.0), 2.2);

            col += FLOW_COL * 0.55 * fade *
                   hudInk(hudNumSDF(ppx, vpx + float2(10.0, -8.0), TSZ * 0.8, 2u, abs(v.z), 2), 0.10);
        }
    }

    // The data block, bottom left, well clear of the DJ. Four live rows.
    {
        float2 o = float2(0.085 * Hf, 0.70 * Hf);
        float  lh = label_size * 1.55;

        // U = the free-stream speed actually in use, hit included.
        uint4 s0 = uint4(FG_C4(85u, 32u, 32u, 32u), 0u, 0u, 0u);          // "U"

        // ST = Strouhal number. One vortex is shed per beat, so the shedding
        // frequency is the transport's own tempo in Hz, and St = f D / U.
        float f  = max(_Tempo, 1.0) / 60.0;
        float St_ = f * (2.0 * a) / max(U, 1e-3);
        uint4 s1 = uint4(FG_C4(83u, 84u, 32u, 32u), 0u, 0u, 0u);          // "ST"

        // F = that shedding frequency, in Hz.
        uint4 s2 = uint4(FG_C4(70u, 32u, 32u, 32u), 0u, 0u, 0u);          // "F"

        // N = how many vortices are alive on the wall right now.
        float live = 0.0;
        [loop] for (int j = 0; j < 16; ++j) { if (St[1 + j].w > 0.0) live += 1.0; }
        uint4 s3 = uint4(FG_C4(78u, 32u, 32u, 32u), 0u, 0u, 0u);          // "N"


        float dL = 1e4, dV = 1e4;
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 0.0 * lh), TSZ, 1u, s0, 1u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 1.0 * lh), TSZ, 1u, s1, 2u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 2.0 * lh), TSZ, 1u, s2, 1u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 3.0 * lh), TSZ, 1u, s3, 1u));

        float vx = o.x + label_size * 2.3;
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 0.0 * lh), TSZ, 2u, U,    2));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 1.0 * lh), TSZ, 2u, St_,  3));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 2.0 * lh), TSZ, 2u, f,    2));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 3.0 * lh), TSZ, 2u, live, 0));

        acc += ACC_COL * 0.70 * hudInk(dL, 0.15);
        acc += ACC_COL * 1.00 * hudInk(dV, 0.15);
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        // RIGHT-ANCHORED, BUT CLAMPED ON SCREEN. This block is about 2.10 screen
        // heights wide, and at 16:9 the whole frame is only 1.78 heights across,
        // so `aspect - 2.10` went NEGATIVE and the readout anchored off the left
        // edge. Clamping keeps it visible; on a frame this narrow it simply sits
        // at the margin instead of right-aligned.
        float2 cOrg = float2(max(wW - 2.10, 0.04), 0.075 * wH) * uu;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 3u,
                                float4(line_density, cylinder_x, _Tempo, wake_strength),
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
    // and grime over the panel. Heavy, worn and warning-marked rather than
    // thin and clean - the house style for these instruments.
    {
        float rivets = 0.0;
        float fr = hudGothicFrame(ppx, float2((float)W, Hf), line_width, rivets);
        acc += FG_IRON * 0.15 * fr;
        acc += FG_OXIDE * 0.34 * rivets;
    }

    col += acc * hud_gain;

    // A worn screen loses light unevenly.
    col *= hudGrime(p / float2(wW, wH), 2.3, 0.50);

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
