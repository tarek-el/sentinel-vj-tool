// 17 ORBITAL - globe, rings, orbits, range arcs, trajectory, instrument layer.
//
// Work is in SCREEN HEIGHTS (x 0..13, y 0..1, y DOWN) and converted to pixels
// only where a stroke width is needed. The 3D side uses a right-handed frame
// with Y UP and Z toward the viewer, which is why every conversion flips y.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"
#include "traj.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

static const float3 AMBER = float3(1.00, 0.55, 0.09);
static const float3 RED   = float3(1.00, 0.17, 0.06);
static const float3 PALE  = float3(1.00, 0.68, 0.26);

float obHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

// ---------------------------------------------------------------- the frame

// The planet's axis, and two equatorial axes to measure longitude from.
void planetFrame(out float3 axis, out float3 e1, out float3 e2)
{
    // `tilt` is how far the ring plane is opened toward the viewer: 0 is
    // edge-on, 90 is face-on. A small fixed lean matches the reference, where
    // the whole system sits slightly anticlockwise of horizontal.
    float t = radians(clamp(tilt, -89.0, 89.0));
    float lean = radians(-8.0);

    float3 n = float3(0.0, cos(t), sin(t));
    axis = float3(n.x * cos(lean) - n.y * sin(lean),
                  n.x * sin(lean) + n.y * cos(lean),
                  n.z);
    axis = normalize(axis);

    // Any pair perpendicular to the axis will do; this one is stable because
    // the axis never approaches the Z direction in practice.
    e1 = normalize(cross(axis, float3(0.0, 0.0, 1.0)));
    e2 = cross(axis, e1);
}

// Latitude and longitude of the sphere point under this screen offset.
// `zs` picks the hemisphere: +1 the near side, -1 the far side.
float2 sphereLL(float2 d, float R, float3 axis, float3 e1, float3 e2,
                float spinT, float zs)
{
    float r2 = dot(d, d);
    float z2 = R * R - r2;
    if (z2 <= 0.0) return float2(1e9, 1e9);
    float3 P = float3(d.x, -d.y, zs * sqrt(z2)) / R;
    float lat = asin(clamp(dot(P, axis), -1.0, 1.0));
    float lon = atan2(dot(P, e2), dot(P, e1)) + spinT * 6.2831853;
    return float2(lat, lon);
}

// Signed distance, in PIXELS, to the nearest graticule line. ALREADY in
// pixels - the step below is one pixel wide, so the Jacobian is per pixel and
// the caller must NOT scale by the resolution again. Doing so once made every
// graticule distance 432x too large and the globe rendered as a bare dome.
//
// The step is in angle, and a degree of longitude is a wide band at the
// equator and a sliver at the limb, so the angular distance has to be divided
// by how fast the angle changes per pixel. There is no ddx in a compute
// shader, but lat/long is an analytic function of position, so evaluating it
// one pixel away costs a few instructions and gives the exact Jacobian.
float graticulePx(float2 d, float R, float3 axis, float3 e1, float3 e2,
                  float spinT, float zs, float px, float stepRad)
{
    float2 a = sphereLL(d, R, axis, e1, e2, spinT, zs);
    if (a.x > 1e8) return 1e4;
    float2 bx = sphereLL(d + float2(px, 0.0), R, axis, e1, e2, spinT, zs);
    float2 by = sphereLL(d + float2(0.0, px), R, axis, e1, e2, spinT, zs);
    if (bx.x > 1e8 || by.x > 1e8) return 1e4;        // the limb: leave it be

    // Longitude wraps; take the short way round before differencing.
    float2 gx = bx - a, gy = by - a;
    gx.y = atan2(sin(gx.y), cos(gx.y));
    gy.y = atan2(sin(gy.y), cos(gy.y));

    float dLat = abs(frac(a.x / stepRad + 0.5) - 0.5) * stepRad;
    float dLon = abs(frac(a.y / stepRad + 0.5) - 0.5) * stepRad;

    float gLat = max(length(float2(gx.x, gy.x)), 1e-7);
    float gLon = max(length(float2(gx.y, gy.y)), 1e-7);

    return min(dLat / gLat, dLon / gLon);
}

// Where this pixel's ray crosses a plane through the planet centre, as a
// radius in planet radii, with the crossing depth in `zout`.
bool planeRadius(float2 d, float3 n, float R, out float rr, out float zout)
{
    rr = 0.0; zout = 0.0;
    if (abs(n.z) < 1e-4) return false;
    float X = d.x, Y = -d.y;
    float z = -(n.x * X + n.y * Y) / n.z;
    zout = z;
    rr = length(float3(X, Y, z)) / R;
    return true;
}

// The ringlet pattern. Returns distance to the nearest ringlet edge in the
// warped phase, and the ringlet's own brightness.
float ringPhase(float u)
{
    // Warped so the ringlets are NOT evenly spaced. An evenly ruled annulus
    // beats against the LED grid and reads as moire from the floor.
    float w = u + 0.055 * sin(u * 17.0) + 0.028 * sin(u * 41.0 + 1.3);
    return w * max(ring_bands, 1.0);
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
    float2 ppx = (float2)pix + 0.5;
    float2 p   = ppx / Hf;   // both are rewritten by the tear below
    float  aspect = (float)W / Hf;
    float  px  = 1.0 / Hf;                 // one pixel, in screen heights

    // THE TEAR IS APPLIED TO THE COORDINATE, before a single thing is drawn,
    // so entire strips of the image shift together. Displacing the finished
    // picture would smear it; displacing the coordinate moves the geometry,
    // which is what a dropped frame on a video link actually looks like.
    {
        float4 tr = St[5];
        float ch  = fgChaos(chaos, chaos_audio, kick * audio_depth);
        // The kick tear is the look's own idle breakage; CHAOS is the fader
        // on top of it, and at full travel it dominates.
        float amt = saturate(tr.y) * glitch + ch * 0.32;
        p.x += hudTear(p.y, tr.x, amt) + fgChaosJitter(p.y, ch * 0.35, tr.x);
        ppx = p * Hf;
    }

    float4 s0 = St[0];                     // spin, moon1, moon2, hit
    float4 s1 = St[1];                     // drift, probe, ring age, ring amp
    float4 s2 = St[2];                     // closestX, closestD, range, vel
    float4 s3 = St[3];                     // probe x, y, slope

    float hitE = s0.w;
    float R    = planet_r * (1.0 + 0.15 * hitE);
    float2 cen = float2(planet_x, 0.5);
    float2 d   = p - cen;

    float3 axis, e1, e2;
    planetFrame(axis, e1, e2);

    float3 L = normalize(float3(-0.55, 0.62, 0.56));   // light, upper left
    float  lw = line_width;

    float3 col = 0.0;

    // ---------------------------------------------------------------- globe
    float rr2 = dot(d, d);
    bool onDisc = rr2 < R * R;
    float zFront = onDisc ? sqrt(max(R * R - rr2, 0.0)) : -1.0;

    if (onDisc) {
        float stepRad = radians(max(grat_step, 1.0));

        // Far side first, so the near side draws over it.
        float dpxB = graticulePx(d, R, axis, e1, e2, s0.x, -1.0, px, stepRad);
        // THE FAR SIDE HAS TO READ. At 0.07 the back hemisphere was
        // invisible and the globe looked like a shaded ball with a grid
        // painted on it. The lookbook's planet is a WIRE CAGE: you can
        // follow the far meridians straight through it, and that
        // transparency is most of why it reads as an instrument's
        // construction rather than as a rendered sphere. Still clearly
        // behind - about a third of the near side - so the depth reads.
        col += AMBER * 0.30 * globe_gain * hudLine(dpxB, lw * 0.85);

        float dpxF = graticulePx(d, R, axis, e1, e2, s0.x, +1.0, px, stepRad);

        // A FINER SECOND GRATICULE at a third of the step, much dimmer. The
        // lookbook's globe is dense - a 15 degree net alone reads as a bare
        // cage from the floor, and this is most of what was missing.
        float dpxF2 = graticulePx(d, R, axis, e1, e2, s0.x, +1.0, px, stepRad / 3.0);

        float3 nrm = float3(d.x, -d.y, zFront) / R;
        float  nl  = saturate(dot(nrm, L));
        // A soft terminator rather than a hard one: this is a wireframe, and
        // the unlit side still shows its lines faintly, as the reference does.
        float lit = lerp(0.16, 1.0, pow(nl, lerp(0.35, 2.2, terminator)));

        col += AMBER * lit * globe_gain * hudLine(dpxF, lw);
        col += AMBER * lit * globe_gain * 0.22 * hudLine(dpxF2, lw * 0.8);

        // BELTS. A banded giant, not a billiard ball: brightness modulated by
        // latitude with two incommensurate terms so the banding never repeats
        // top to bottom, and a darker polar cap at each end.
        {
            float2 ll = sphereLL(d, R, axis, e1, e2, s0.x, +1.0);
            if (ll.x < 1e8) {
                float la = ll.x;
                float band = 0.5 + 0.5 * (0.62 * sin(la * 11.0) + 0.38 * sin(la * 26.3 + 1.7));
                float cap  = 1.0 - 0.55 * smoothstep(0.75, 1.35, abs(la));
                col += AMBER * lit * globe_gain * 0.05 * band * cap;   // was 0.13: it filled the cage in
            }
        }

        // THE RINGS CAST A SHADOW. The light and the ring plane are both
        // already known, so this is one ray: walk from the surface point
        // toward the light and ask whether it crosses the ring annulus. It is
        // the single detail that makes a ringed planet look photographed
        // rather than assembled from two primitives.
        {
            float3 Pw = float3(d.x, -d.y, zFront);
            float nd = dot(axis, L);
            if (abs(nd) > 1e-3) {
                float t = -dot(axis, Pw) / nd;
                if (t > 0.0) {
                    float rr = length(Pw + L * t) / R;
                    if (rr > ring_inner && rr < ring_outer) {
                        float u = (rr - ring_inner) / max(ring_outer - ring_inner, 1e-4);
                        float op = 0.55 * (1.0 - 0.92 * exp(-pow((u - 0.62) / 0.045, 2.0)));
                        col *= 1.0 - op;
                    }
                }
            }
        }

        // The limb itself, which is what makes it read as a sphere and not a
        // net: a thin bright edge all the way round, brightest where lit.
        float limb = abs(sqrt(rr2) - R);
        col += PALE * (0.22 + 0.42 * nl) * globe_gain * hudLine(limb * Hf, lw * 1.1);
    }

    // ---------------------------------------------------------------- rings
    {
        float rr, zr;
        if (planeRadius(d, axis, R, rr, zr) &&
            rr >= ring_inner && rr <= ring_outer) {

            // Visible unless it passes behind the globe.
            bool hidden = onDisc && (zr < zFront);
            if (!hidden) {
                float u  = (rr - ring_inner) / max(ring_outer - ring_inner, 1e-4);

                // Pixel size of the ringlet spacing, from the analytic radius
                // one pixel away - the rings compress enormously toward the
                // ansae and this is what keeps their width constant.
                float rrx, rry, zz;
                planeRadius(d + float2(px, 0.0), axis, R, rrx, zz);
                planeRadius(d + float2(0.0, px), axis, R, rry, zz);
                float ux = (rrx - ring_inner) / max(ring_outer - ring_inner, 1e-4);
                float uy = (rry - ring_inner) / max(ring_outer - ring_inner, 1e-4);

                float ph  = ringPhase(u);
                float gph = max(length(float2(ringPhase(ux) - ph,
                                              ringPhase(uy) - ph)), 1e-7);
                float dph = abs(frac(ph + 0.5) - 0.5);
                float dpx = dph / gph;

                // One wide division, and a soft fade at both edges, so the
                // system has structure rather than being a solid band.
                float gap  = 1.0 - 0.92 * exp(-pow((u - 0.62) / 0.045, 2.0));
                float edge = smoothstep(0.0, 0.05, u) * (1.0 - smoothstep(0.93, 1.0, u));

                // Per-ringlet brightness, so the annulus is not uniform.
                float idx = floor(ph);
                float b   = 0.35 + 0.65 * obHash(idx * 1.7 + 3.1);

                // The hit flashes every ringlet at once.
                b *= 1.0 + 1.8 * hitE;

                col += AMBER * ring_gain * b * gap * edge * hudLine(dpx, lw * 0.85);
            }
        }
    }

    // ------------------------------------------------------- moon orbits
    {
        // Each moon's plane is the ring plane leaned a little differently, so
        // the two dashed ellipses are visibly distinct rather than concentric.
        for (int mi = 0; mi < 2; ++mi) {
            float a_   = (mi == 0) ? moon1_a : moon2_a;
            float lean = (mi == 0) ? radians(6.0) : radians(-11.0);
            float ph   = (mi == 0) ? s0.y : s0.z;

            float3 n = float3(axis.x * cos(lean) - axis.y * sin(lean),
                              axis.x * sin(lean) + axis.y * cos(lean),
                              axis.z);
            n = normalize(n);

            float rr, zr;
            if (!planeRadius(d, n, R, rr, zr)) continue;
            if (abs(rr - a_) > 1.2) continue;                 // cheap reject

            float rrx, rry, zz;
            planeRadius(d + float2(px, 0.0), n, R, rrx, zz);
            planeRadius(d + float2(0.0, px), n, R, rry, zz);
            float g = max(length(float2(rrx - rr, rry - rr)), 1e-7);
            float dpx = abs(rr - a_) / g;

            // Dash it along the orbit's own angle, so the dashes are evenly
            // spaced ON THE ORBIT and therefore foreshorten correctly.
            float X = d.x, Y = -d.y;
            float3 P = float3(X, Y, zr);
            float3 b1 = normalize(cross(n, float3(0.0, 0.0, 1.0)));
            float3 b2 = cross(n, b1);
            float ang = atan2(dot(P, b2), dot(P, b1));
            // The dash pattern CRAWLS along the orbit, slowly and in the
            // direction of travel. It costs nothing, it is what a tracking
            // display does, and on a wall this wide it is the difference
            // between an orbit that is drawn and one that is being followed.
            float crawl = s1.x * 6.2831853 * 3.0 * ((mi == 0) ? 1.0 : -0.7);
            float dash = hudDash(ang * a_ * R * Hf + crawl * 4.0, 26.0, 0.58);

            // Behind the globe it dims rather than disappearing - the orbit is
            // an annotation, and a dotted line that vanishes reads as a bug.
            float occ = (onDisc && zr < zFront) ? 0.22 : 1.0;

            col += AMBER * moon_gain * 0.55 * dash * occ * hudLine(dpx, lw * 0.8);

            // The moon itself, and a leader to its label.
            float th = ph * 6.2831853;
            float3 MP = (b1 * cos(th) + b2 * sin(th)) * (a_ * R);
            float2 mpx = (cen + float2(MP.x, -MP.y)) * Hf;
            col += PALE * moon_gain * hudLine(hudRing(ppx, mpx, 5.0), 2.6);

            float2 lab = mpx + float2(14.0, -16.0);
            col += AMBER * moon_gain * 0.7 *
                   hudLine(hudSeg(ppx, mpx + float2(4.0, -4.0), lab), lw * 0.7);
            col += AMBER * moon_gain * 0.9 *
                   hudInk(hudNumSDF(ppx, lab + float2(3.0, -3.0),
                                    label_size * 1.4328 * 0.85, 2u, a_, 2), 0.12);
        }
    }

    // ------------------------------------------------------- range arcs
    {
        float dist = length(d);
        float dpxBest = 1e4;

        // THE GRATICULE BREATHES. This look's whole fault in the time audit
        // is that the globe turns and nothing else happens - motion in 19% of
        // the width over 64 s, the lowest novelty in the show at 0.0016. The
        // range arcs are the only thing here that spans the 26 m, and they
        // were perfectly static.
        //
        // Rescaling them is the right second action because it is what a plot
        // does, and because it moves content across the WHOLE width: a 5.5%
        // change on the 5.9 H arc is about 150 px of travel at the far end.
        //
        // Read at WHOLE TURNS off the two moon accumulators, per this file's
        // own rule, and not off a new clock: the moons run at 20 s and 45 s,
        // so the pair returns to the same relative phase only after 180 s -
        // three times the one-minute bar. A rotating graticule was the
        // obvious alternative and is wrong: with ticks every 10 degrees it
        // would repeat every 10 degrees of turn, which is about a second.
        float gm = 1.0 + 0.055 * sin(s0.y * 6.2831853)
                       + 0.035 * sin(s0.z * 6.2831853);

        [unroll] for (int i = 0; i < 5; ++i) {
            float Ri = (1.3 + 1.15 * (float)i) * gm;     // 1.3 .. 5.9 H
            dpxBest = min(dpxBest, abs(dist - Ri) * Hf);
        }
        col += AMBER * arc_gain * 0.30 * hudLine(dpxBest, lw * 0.75);

        // Ticks every 10 degrees on the arcs.
        float ang = atan2(-d.y, d.x);
        float tick = abs(frac(ang / radians(10.0) + 0.5) - 0.5) * radians(10.0) * dist * Hf;
        col += AMBER * arc_gain * 0.30 * hudLine(max(dpxBest, tick), lw * 0.75) * 0.9;

        // Range labels where each arc meets the top of the frame. These are
        // the arc's real radius in screen heights, and they are what gives the
        // upper band of the reference its texture - without them the top third
        // of a 26 m wall is empty black between the path and the planet.
        {
            float TSZ = label_size * 1.4328 * 0.78;
            float dLab = 1e4;
            float labE = 0.0;   // per-label intensity, so each faults alone
            [unroll] for (int li = 0; li < 5; ++li) {
                // SAME breathing factor as the arcs, or the labels detach
                // from the rings they name.
                float Ri = (1.3 + 1.15 * (float)li) * gm;
                // Where this circle crosses y = 0.20 H, on the right side.
                float dy = 0.20 - 0.5;
                float dx2 = Ri * Ri - dy * dy;
                if (dx2 <= 0.0) continue;
                float xr = planet_x + sqrt(dx2);
                if (xr > aspect - 0.3) continue;
                // Ring index in the element id: five labels spread across
                // the wall folded into one distance would have faulted as a
                // group, which is a whole-wall flicker rather than a
                // per-element one.
                // Base 50, not 33: `33u + li` spans 33..37 and would have
                // collided with the literal 34u, 35u and 36u elements in
                // this same pass. Indexed ids get a range of their own.
                FgTubeEv eR = fgTube(50u + (uint)li, tubeT, tubeA);
                float dR1 = hudNumSDF(ppx, float2(xr * Hf + 6.0, 0.20 * Hf - 5.0),
                                      TSZ, 2u, Ri, 1);
                labE = max(labE, hudInk(dR1, 0.12) * eR.gain * eR.drop);
                dLab = min(dLab, dR1);
            }
            col += AMBER * arc_gain * 0.55 * labE;
        }

        // The kick pulse: one ring expanding outward from the planet.
        float pr = s1.z * 2.2;
        float pw = abs(dist - pr) * Hf;
        col += PALE * s1.w * 0.75 * hudLine(pw, lw * 1.4);
    }

    // ------------------------------------------------------- trajectory
    {
        float yc = trajY(p.x);
        float sl = trajSlope(p.x);
        float dpx = abs(p.y - yc) / sqrt(1.0 + sl * sl) * Hf;
        float inX = (p.x > TJ_X0 - 0.4 && p.x < TJ_X1 + 0.4) ? 1.0 : 0.0;

        col += AMBER * traj_gain * 0.85 * hudLine(dpx, lw) * inX;

        // Range ticks along the path, long ones every fifth.
        float tphase = p.x / 0.62;
        float tdist  = abs(frac(tphase + 0.5) - 0.5) * 0.62 * Hf;
        float longT  = (fmod(floor(tphase + 0.5), 5.0) < 0.5) ? 11.0 : 6.0;
        float tickOn = (dpx < longT) ? 1.0 : 0.0;
        col += AMBER * traj_gain * 0.7 * hudLine(max(tdist, 0.0), lw * 0.8) * tickOn * inX;

        // The probe, and the red closest-approach marker.
        float2 pp  = float2(s3.x, s3.y) * Hf;
        float  dia = min(hudSeg(ppx, pp + float2(0.0, -7.0), pp + float2(7.0, 0.0)),
                     min(hudSeg(ppx, pp + float2(7.0, 0.0), pp + float2(0.0, 7.0)),
                     min(hudSeg(ppx, pp + float2(0.0, 7.0), pp + float2(-7.0, 0.0)),
                         hudSeg(ppx, pp + float2(-7.0, 0.0), pp + float2(0.0, -7.0)))));
        // Red only when the probe is genuinely near its closest approach -
        // within 5 % of that range, which is a fact about the real geometry.
        bool near = abs(s2.z - s2.y) < 0.05 * max(s2.y, 1e-3);
        float blink = near ? (0.45 + 0.55 * step(0.5, frac(_Beat * 2.0))) : 1.0;
        col += (near ? RED : PALE) * traj_gain * blink * hudLine(dia, lw * 1.1);

        // THE ONE RED THING IN THE FRAME, and it is a measurement: the arc of
        // the path that lies within a tenth of a screen height of the closest
        // approach, plus a cross on the point itself. The brief allows a
        // single accent colour and the reference spends it here, which is
        // right - it is the only part of this diagram that answers the
        // question the diagram exists to ask.
        float dCA = abs(p.x - s2.x);
        if (dCA < 0.55 && dpx < 40.0) {
            float seg = 1.0 - smoothstep(0.30, 0.55, dCA);
            col += RED * traj_gain * 1.10 * seg * hudLine(dpx, lw * 1.15) * inX;
        }
        float2 cx = float2(s2.x, trajY(s2.x)) * Hf;
        col += RED * traj_gain * 0.85 * hudLine(hudCross(ppx, cx, 9.0), lw * 0.9);
        col += RED * traj_gain * 0.55 * hudLine(hudRing(ppx, cx, 13.0), lw * 0.7);
    }

    // ------------------------------------------------------- data block
    {
        float TSZ = label_size * 1.4328;
        float2 o  = float2(0.085 * Hf, 0.60 * Hf);
        float  lh = label_size * 1.5;
        float  vx = o.x + label_size * 2.6;

        uint4 sRNG = uint4(FG_C4(82u, 78u, 71u, 32u), 0u, 0u, 0u);   // "RNG"
        uint4 sVEL = uint4(FG_C4(86u, 69u, 76u, 32u), 0u, 0u, 0u);   // "VEL"
        uint4 sCA  = uint4(FG_C4(67u, 65u, 32u, 32u), 0u, 0u, 0u);   // "CA"
        uint4 sTLT = uint4(FG_C4(84u, 76u, 84u, 32u), 0u, 0u, 0u);   // "TLT"

        float dL = 1e4, dV = 1e4;
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 0.0 * lh), TSZ, 1u, sRNG, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 1.0 * lh), TSZ, 1u, sVEL, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 2.0 * lh), TSZ, 1u, sCA,  2u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 3.0 * lh), TSZ, 1u, sTLT, 3u));

        // Range and closest approach in PLANET RADII, which is the unit the
        // rest of the diagram is drawn in.
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 0.0 * lh), TSZ, 2u, s2.z / max(R, 1e-4), 2));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 1.0 * lh), TSZ, 2u, s2.w, 3));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 2.0 * lh), TSZ, 2u, s2.y / max(R, 1e-4), 2));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 3.0 * lh), TSZ, 2u, tilt, 1));

        FgTubeEv e34 = fgTube(34u, tubeT, tubeA);
        col += AMBER * 0.70 * hudInk(dL, 0.14) * e34.gain * e34.drop;
        FgTubeEv e35 = fgTube(35u, tubeT, tubeA);
        col += AMBER * 1.00 * hudInk(dV, 0.14) * e35.gain * e35.drop;

        // A bar strip of the REAL ring density: the ringlet brightness
        // function sampled across the annulus. It is a readout of the thing
        // drawn above it, not decoration.
        float2 b0 = o + float2(0.0, 4.2 * lh);
        float  bw = 5.0, bh = 22.0;
        if (ppx.x > b0.x && ppx.x < b0.x + 32.0 * bw && ppx.y > b0.y && ppx.y < b0.y + bh) {
            int bi = (int)((ppx.x - b0.x) / bw);
            float u = ((float)bi + 0.5) / 32.0;
            float amp = 0.35 + 0.65 * obHash(floor(ringPhase(u)) * 1.7 + 3.1);
            amp *= 1.0 - 0.92 * exp(-pow((u - 0.62) / 0.045, 2.0));
            float top = b0.y + bh * (1.0 - amp);
            if (ppx.y > top && frac((ppx.x - b0.x) / bw) < 0.72)
                col += AMBER * 0.45;
        }
    }

    // ------------------------------------------------------- telemetry log
    // Sixteen REAL range samples, newest at the top, scrolling as the ring is
    // pushed. The reference clips this show borrows from are full of columns
    // of changing figures; the difference here is that these are the probe's
    // own range, so the column is an instrument and not wallpaper.
    {
        float TSZ = label_size * 1.4328 * 0.74;
        float lh  = label_size * 1.06;
        float2 o  = float2(0.085 * Hf, 0.085 * Hf);
        float  nlog = St[4].y;

        if (ppx.x > o.x - 8.0 && ppx.x < o.x + label_size * 6.0 &&
            ppx.y > o.y - 12.0 && ppx.y < o.y + 16.0 * lh) {
            float dLog = 1e4;
            [loop] for (uint q = 0u; q < 16u; ++q) {
                float v = St[8u + (q >> 2u)][q & 3u];
                if (v <= 0.0) continue;
                dLog = min(dLog, hudNumSDF(ppx, o + float2(0.0, (float)q * lh),
                                           TSZ, 2u, v / max(R, 1e-4), 2));
            }
            // The head row is the live one and is brighter; the tail fades.
            float fade = 1.0 - saturate((ppx.y - o.y) / (16.0 * lh)) * 0.72;
            FgTubeEv e36 = fgTube(36u, tubeT, tubeA);
            col += AMBER * telemetry * 0.80 * fade * hudInk(dLog, 0.10) * e36.gain * e36.drop;
        }

        // Three status lamps that actually blink on the transport, so the
        // panel has something switching even when the probe is far away.
        float2 lb = float2(0.085 * Hf, 0.86 * Hf);
        [unroll] for (int li2 = 0; li2 < 3; ++li2) {
            float2 c2 = lb + float2((float)li2 * 26.0, 0.0);
            float on = hudBlink(_Beat * (0.5 + 0.25 * (float)li2) + (float)li2 * 0.31, 0.32);
            col += AMBER * telemetry * (0.18 + 0.82 * on) *
                   hudLine(hudRect(ppx, c2, float2(8.0, 6.0)), lw * 0.7);
        }
    }

    // ------------------------------------------------------- heading dial
    {
        float2 dc = float2(aspect - 0.52, 0.30) * Hf;
        float  dr = 0.17 * Hf;
        col += AMBER * 0.55 * hudLine(hudRing(ppx, dc, dr), lw * 0.8);
        col += AMBER * 0.35 * hudLine(hudRing(ppx, dc, dr * 0.62), lw * 0.7);

        // Twelve ticks.
        float2 rel = ppx - dc;
        float  ra  = atan2(rel.y, rel.x);
        float  rl  = length(rel);
        float  tk  = abs(frac(ra / radians(30.0) + 0.5) - 0.5) * radians(30.0) * rl;
        if (rl > dr * 0.80 && rl < dr)
            col += AMBER * 0.5 * hudLine(tk, lw * 0.7);

        // The needle IS the probe's heading: the slope of the path where the
        // probe is, turned into an angle. Nothing here is decorative.
        float head = atan2(s3.z, 1.0);
        float2 tip = dc + float2(cos(head), sin(head)) * dr * 0.86;
        col += PALE * 0.95 * hudLine(hudSeg(ppx, dc, tip), lw);
        col += PALE * 0.9  * hudLine(hudDisc(ppx, dc, 3.0), 2.5);

        uint4 sHD = uint4(FG_C4(72u, 68u, 71u, 32u), 0u, 0u, 0u);    // "HDG"
        float TSZ = label_size * 1.4328;
        col += AMBER * 0.75 * hudInk(hudTextSDF(ppx, dc + float2(-dr, dr + label_size * 1.4),
                                                TSZ, 1u, sHD, 3u), 0.14);
        col += AMBER * 0.95 * hudInk(hudNumSDF(ppx, dc + float2(-dr + label_size * 2.6,
                                                                dr + label_size * 1.4),
                                               TSZ, 2u, degrees(head), 1), 0.14);
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        float2 cOrg = float2(aspect - 2.40, 0.075) * Hf;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 7u,
                                float4(s1.y * 1000.0, s0.x * 360.0, s1.z, spin),
                                float3(saturate(chaos + chaos_audio * 0.5), saturate(hit), step(0.001, audio_depth)),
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
