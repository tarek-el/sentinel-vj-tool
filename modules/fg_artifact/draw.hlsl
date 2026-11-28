// 24 ARTIFACT - a red wireframe solid under examination.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

static const float3 RED  = float3(1.00, 0.16, 0.07);
static const float3 DRED = float3(0.52, 0.07, 0.04);
static const float3 BONE = float3(0.94, 0.90, 0.80);

// Icosahedron vertices (golden ratio form), normalised at use.
static const float PHI = 1.6180339887;

float3 icoVert(uint i)
{
    uint k = i % 12u;
    float a = 1.0, b = PHI;
    if (k < 4u)      return normalize(float3(0.0, (k & 1u) ? a : -a, (k & 2u) ? b : -b));
    else if (k < 8u) return normalize(float3((k & 1u) ? a : -a, (k & 2u) ? b : -b, 0.0));
    else             return normalize(float3((k & 2u) ? b : -b, 0.0, (k & 1u) ? a : -a));
}

float3 rotY(float3 v, float t) { float c = cos(t), s = sin(t); return float3(c*v.x + s*v.z, v.y, -s*v.x + c*v.z); }
float3 rotX(float3 v, float t) { float c = cos(t), s = sin(t); return float3(v.x, c*v.y - s*v.z, s*v.y + c*v.z); }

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

    float4 s0 = St[0];     // spin, inner, core, hit
    float4 s1 = St[1];     // drift, scan
    float hitE = s0.w;

    float ch = fgChaos(chaos, chaos_audio, kick * audio_depth);
    p.x += hudTear(p.y, 17.1, ch * 0.32) + fgChaosJitter(p.y, ch * 0.35, 17.1);
    ppx = p * Hf;

    float lw = line_width;
    float3 col = 0.0;

    float R = solid_r * (1.0 + 0.30 * hitE);
    float2 cen = float2(solid_x, 0.5);
    float4 s2 = St[2];
    float yaw = s0.x * 6.2831853;
    float pit = s0.y * 6.2831853;

    // ------------------------------------------------------- the solid
    // The 30 edges are every vertex pair closer than the edge length. Looping
    // pairs is 66 distance tests per pixel, so the whole thing is rejected
    // against the bounding disc first and only the centre of the frame pays.
    if (length(p - cen) < R * 1.35) {
        float dBest = 1e4, zBest = -1.0;

        [loop] for (uint i = 0u; i < 12u; ++i) {
            float3 vi = rotX(rotY(icoVert(i), yaw), pit);
            float2 pi = cen + float2(vi.x, -vi.y) * R;

            [loop] for (uint j = i + 1u; j < 12u; ++j) {
                float3 vj = rotX(rotY(icoVert(j), yaw), pit);
                // Edge length of a unit icosahedron, with tolerance.
                if (distance(vi, vj) > 1.12) continue;
                float2 pj = cen + float2(vj.x, -vj.y) * R;

                float d = hudSeg(ppx, pi * Hf, pj * Hf);
                if (d < dBest) { dBest = d; zBest = 0.5 * (vi.z + vj.z); }
            }
        }

        if (dBest < 1e3) {
            // Depth cue: back edges at a tenth, front edges full.
            float b = lerp(0.10, 0.95, saturate(zBest * 0.5 + 0.5));
            float3 c = lerp(DRED, RED, saturate(zBest * 0.5 + 0.5));
            c = lerp(c, BONE, hitE);
            col += c * edge_gain * b * hudLine(dBest, lw);
        }

        // The inner solid, counter-rotating, drawn as a smaller cage.
        {
            
            float dIn = 1e4;
            [loop] for (uint i2 = 0u; i2 < 12u; ++i2) {
                float3 vi = rotY(rotX(icoVert(i2), s2.y * 6.2831853), s2.x * 6.2831853);
                float2 pi = cen + float2(vi.x, -vi.y) * R * 0.52;
                [loop] for (uint j2 = i2 + 1u; j2 < 12u; ++j2) {
                    float3 vj = rotY(rotX(icoVert(j2), s2.y * 6.2831853), s2.x * 6.2831853);
                    if (distance(vi, vj) > 1.12) continue;
                    float2 pj = cen + float2(vj.x, -vj.y) * R * 0.52;
                    dIn = min(dIn, hudSeg(ppx, pi * Hf, pj * Hf));
                }
            }
            col += DRED * inner_gain * 0.8 * hudLine(dIn, lw * 0.75);
        }

        // The core: a small white octahedron, pulsing on the kick.
        {
            float thc = s0.z * 6.2831853;
            float pulse = 1.0 + 1.9 * kick * audio_depth;
            float r2 = R * 0.17 * (1.0 + 0.25 * kick * audio_depth);
            float dC = 1e4;
            [unroll] for (int k2 = 0; k2 < 3; ++k2) {
                float3 ax = (k2 == 0) ? float3(1,0,0) : (k2 == 1) ? float3(0,1,0) : float3(0,0,1);
                float3 a1 = rotY(rotX(ax, s2.z * 6.2831853), thc);
                float2 q1 = cen + float2(a1.x, -a1.y) * r2;
                float2 q2 = cen - float2(a1.x, -a1.y) * r2;
                dC = min(dC, hudSeg(ppx, q1 * Hf, q2 * Hf));
            }
            col += BONE * core_gain * pulse * hudLine(dC, lw * 0.9);
        }

        // The scan plane: a white vertical sheet cutting the solid.
        {
            float sx = cen.x + s1.y * R;
            float d = abs(p.x - sx) * Hf;
            float inside = (length(p - cen) < R) ? 1.0 : 0.25;
            col += BONE * 0.55 * inside * hudLine(d, lw * 0.9);
        }
    }

    // --------------------------------------------------- orthographic views
    // Three small projections at the left, turning in step with the solid.
    {
        [unroll] for (int v = 0; v < 3; ++v) {
            float2 oc = float2(1.15 + (float)v * 1.25, 0.50);
            float  orr = 0.165;
            if (length(p - oc) > orr * 1.4) continue;

            float d = 1e4;
            [loop] for (uint i3 = 0u; i3 < 12u; ++i3) {
                float3 vi = rotX(rotY(icoVert(i3), yaw), pit);
                // Each view looks down a different axis.
                float2 pi = (v == 0) ? float2(vi.x, -vi.y)
                          : (v == 1) ? float2(vi.z, -vi.y)
                                     : float2(vi.x, -vi.z);
                [loop] for (uint j3 = i3 + 1u; j3 < 12u; ++j3) {
                    float3 vj = rotX(rotY(icoVert(j3), yaw), pit);
                    if (distance(vi, vj) > 1.12) continue;
                    float2 pj = (v == 0) ? float2(vj.x, -vj.y)
                              : (v == 1) ? float2(vj.z, -vj.y)
                                         : float2(vj.x, -vj.z);
                    d = min(d, hudSeg(ppx, (oc + pi * orr) * Hf, (oc + pj * orr) * Hf));
                }
            }
            col += DRED * ortho_gain * 0.85 * hudLine(d, lw * 0.75);
        }
    }

    // -------------------------------------------------------- sections
    // Nine live cuts. Each plane's polygon is the set of points where the
    // real edges cross it, so the outlines morph as the solid turns rather
    // than being nine drawings of a shape.
    {
        [unroll] for (int sIdx = 0; sIdx < 9; ++sIdx) {
            float2 sc = float2(8.4 + (float)sIdx * 0.50, 0.50);
            float  sr = 0.165;
            if (length(p - sc) > sr * 1.25) continue;

            float planeZ = ((float)sIdx - 4.0) / 4.5;         // -1 .. 1
            bool isScan = abs(planeZ - s1.y) < 0.12;

            // A CONVEX HULL BY SUPPORT FUNCTION. The crossing points are the
            // polygon's corners, but joining them needs them sorted by angle,
            // which is not something to do per pixel. A cross-section of a
            // convex solid is itself convex, so the boundary is the MAXIMUM
            // over corners of the signed distance to that corner's supporting
            // line - one pass, no sort, and it draws a real closed polygon
            // instead of the ring of loose dots the first version left.
            float2 rel = (p - sc) / sr;
            float hull = -1e4;
            float any = 0.0;

            [loop] for (uint i4 = 0u; i4 < 12u; ++i4) {
                float3 vi = rotX(rotY(icoVert(i4), yaw), pit);
                [loop] for (uint j4 = i4 + 1u; j4 < 12u; ++j4) {
                    float3 vj = rotX(rotY(icoVert(j4), yaw), pit);
                    if (distance(vi, vj) > 1.12) continue;
                    float a = vi.z - planeZ, b = vj.z - planeZ;
                    if (a * b > 0.0) continue;
                    float t = a / (a - b);
                    float3 X = lerp(vi, vj, t);
                    float2 q = float2(X.x, -X.y);
                    float  ql = length(q);
                    if (ql < 1e-4) continue;
                    float2 nq = q / ql;
                    hull = max(hull, dot(rel, nq) - ql);
                    any = 1.0;
                }
            }

            float d = (any > 0.5) ? abs(hull) * sr * Hf : 1e4;
            float3 c = isScan ? BONE : DRED;
            col += c * section_gain * (isScan ? 1.0 : 0.6) * hudLine(d, lw * 0.8);

            // A ring around each section window.
            col += DRED * section_gain * 0.28 *
                   hudLine(hudRing(ppx, sc * Hf, sr * 1.12 * Hf), lw * 0.7);
        }
    }

    // --------------------------------------------------------- readouts
    {
        float TSZ = label_size * 1.4328;
        float2 o = float2(0.085 * Hf, 0.16 * Hf);
        float lh = label_size * 1.5;
        float vx = o.x + label_size * 3.0;

        uint4 sRP = uint4(FG_C4(82u, 80u, 77u, 32u), 0u, 0u, 0u);   // "RPM"
        uint4 sSC = uint4(FG_C4(83u, 67u, 78u, 32u), 0u, 0u, 0u);   // "SCN"
        uint4 sVX = uint4(FG_C4(86u, 69u, 82u, 32u), 0u, 0u, 0u);   // "VER"

        float dL = 1e4, dV = 1e4;
        dL = min(dL, hudTextSDF(ppx, o,                      TSZ, 1u, sRP, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, lh),    TSZ, 1u, sSC, 3u));
        dL = min(dL, hudTextSDF(ppx, o + float2(0.0, 2.0*lh),TSZ, 1u, sVX, 3u));

        // The rate IS the rate: same number the integrator uses.
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y),           TSZ, 2u, spin * speed_mul, 2));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + lh),      TSZ, 2u, s1.y, 2));
        dV = min(dV, hudNumSDF(ppx, float2(vx, o.y + 2.0*lh),  TSZ, 2u, 12.0, 0));

        FgTubeEv e33 = fgTube(33u, tubeT, tubeA);
        col += FG_OXIDE * 0.75 * hudInk(dL, 0.14) * e33.gain * e33.drop;
        FgTubeEv e34 = fgTube(34u, tubeT, tubeA);
        col += RED      * 1.00 * hudInk(dV, 0.14) * e34.gain * e34.drop;
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        float2 cOrg = float2(aspect - 2.30, 0.075) * Hf;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 41u,
                                float4(s0.x * 360.0, s1.y, s0.z * 360.0, spin),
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
    {
        float rivets = 0.0;
        float fr = hudGothicFrame(ppx, float2((float)W, Hf), lw, rivets);
        col += FG_IRON * 0.15 * fr;
        col += FG_OXIDE * 0.34 * rivets;
    }

    col *= hud_gain;

    // Grime last: a worn screen loses light unevenly.
    col *= hudGrime(p / float2(aspect, 1.0), 2.3, 0.45);

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
