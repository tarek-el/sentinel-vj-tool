// 26 AXIAL SERIES - the 3D solve. Runs ONCE into buffer:beauty.
//
// Rays come from the NATIVE INTERNAL CAMERA via _InvViewProjMatrix. The plates
// are real geometry placed in world space - an evenly pitched row along X,
// each vertebra turned so its column axis points at the camera - and not a
// contact sheet of orthographic cells. That distinction is the whole reason
// this reads as a second projection of one object rather than as 25 pictures:
// one perspective serves them all, so plates near the frame centre are seen
// face-on and plates near the ends nearly edge-on, and every plate travels
// through that gradient as the series scrolls.
//
// Linear depth is published in alpha so the annotation layer can depth-test.

#include "../_shared/fg_spine.hlsli"

RWTexture2D<float4>      OutputUAV : register(u0);
StructuredBuffer<float4> Rec : register(t0);
StructuredBuffer<float4> St  : register(t2);

static const float3 BONE = float3(0.92, 0.90, 0.85);
static const float3 COOL = float3(0.55, 0.68, 0.86);
static const float3 AMB  = float3(1.00, 0.62, 0.16);

// --- surface relief, as G25 ------------------------------------------------
// World-space value noise perturbing the NORMAL. A colour-only grain is
// sensor noise; a perturbed normal is a surface. Fixed in world space so the
// texture does not swim as a plate turns.
float fgHash31(float3 p)
{
    p = frac(p * 0.3183099 + float3(0.11, 0.17, 0.13));
    p *= 17.0;
    return frac(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float fgVNoise(float3 p)
{
    float3 i = floor(p), f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(lerp(fgHash31(i + float3(0, 0, 0)), fgHash31(i + float3(1, 0, 0)), f.x),
                     lerp(fgHash31(i + float3(0, 1, 0)), fgHash31(i + float3(1, 1, 0)), f.x), f.y),
                lerp(lerp(fgHash31(i + float3(0, 0, 1)), fgHash31(i + float3(1, 0, 1)), f.x),
                     lerp(fgHash31(i + float3(0, 1, 1)), fgHash31(i + float3(1, 1, 1)), f.x), f.y), f.z);
}

float fgBoneRelief(float3 p)
{
    return fgVNoise(p * 38.0) * 0.64 + fgVNoise(p * 97.0) * 0.36;
}

// Wrap a slot index onto a vertebra. Slot i and slot i+25 are the SAME
// vertebra, which is what makes the scroll wrap invisible.
int wrapIdx(int i)
{
    int n = FG_SPINE_N;
    return ((i % n) + n) % n;
}

// World point -> the local frame of the plate in `slot`.
// Local x is the vertebra's own column axis, which this projection points at
// the camera; local y is posterior-up; local z is lateral.
float3 toPlate(float3 p, int slot, float pitchW, float scroll, float ang)
{
    float cx = ((float)slot - scroll) * pitchW;
    float3 q = p - float3(cx, 0.0, 0.0);
    float3 l = float3(q.z, q.y, q.x);
    float cs = cos(ang), sn = sin(ang);
    l.yz = float2(cs * l.y - sn * l.z, sn * l.y + cs * l.z);
    return l;
}

// Scene distance. Only the three slots whose plate can reach p are evaluated:
// the pitch is uniform, so the nearest slot is one divide and a round.
float mapScene(float3 p, float pitchW, float scroll, float spin, float twist,
               float thick, out int slotOut, out int vertOut)
{
    float d = 1e9;
    slotOut = 0;
    vertOut = 0;

    int c = (int)round(p.x / pitchW + scroll);

    [loop] for (int k = -1; k <= 1; ++k) {
        int slot = c + k;
        int vi   = wrapIdx(slot);
        float ang = spin + (float)slot * twist;
        float3 l  = toPlate(p, slot, pitchW, scroll, ang);
        float dv  = fgSdVertebraAxial(l, Rec[vi * 2 + 0], Rec[vi * 2 + 1],
                                      rib_sweep * Rec[vi * 2 + 1].z, thick);
        if (dv < d) { d = dv; slotOut = slot; vertOut = vi; }
    }
    return d;
}

float mapD(float3 p, float pitchW, float scroll, float spin, float twist, float thick)
{
    int a, b;
    return mapScene(p, pitchW, scroll, spin, twist, thick, a, b);
}

float3 calcNormal(float3 p, float pitchW, float scroll, float spin, float twist, float thick)
{
    const float e = 0.0022;
    float2 k = float2(1.0, -1.0);
    return normalize(
        k.xyy * mapD(p + k.xyy * e, pitchW, scroll, spin, twist, thick) +
        k.yyx * mapD(p + k.yyx * e, pitchW, scroll, spin, twist, thick) +
        k.yxy * mapD(p + k.yxy * e, pitchW, scroll, spin, twist, thick) +
        k.xxx * mapD(p + k.xxx * e, pitchW, scroll, spin, twist, thick));
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 screenUV = ((float2)pix + 0.5) / float2(W, H);
    float2 ndc = float2(screenUV.x * 2.0 - 1.0, 1.0 - screenUV.y * 2.0);

    float4 nearW = mul(_InvViewProjMatrix, float4(ndc, 0.0, 1.0));
    float4 farW  = mul(_InvViewProjMatrix, float4(ndc, 1.0, 1.0));
    nearW /= nearW.w;
    farW  /= farW.w;

    float3 ro = _CameraPos;
    float3 rd = normalize(farW.xyz - nearW.xyz);

    float scanIdx = St[0].x;
    float kickE   = St[2].y;
    float hitE    = St[0].z;
    float spin    = St[2].w * 6.2831853;
    float scroll  = St[3].x;

    // WHOLE turns across the series, and nothing else. The series wraps every
    // FG_SPINE_N slots, so a per-plate twist that is not an exact 2*pi/N
    // multiple makes the wrap jump by the remainder, and that jump travels
    // across the wall as a seam.
    float twist = round(helix) * 6.2831853 / (float)FG_SPINE_N;

    float pitchW = max(pitch, 0.05);
    float thick  = max(plate_thick, 0.005);

    int si = clamp((int)round(scanIdx), 0, FG_SPINE_N - 1);

    float t = 0.0;
    float3 col = 0.0;
    float  hitT = -1.0;
    int    hitVert = 0;
    float  through = 0.0;

    // The series lies in the plane z = 0 and is at most about half a unit
    // deep, so a ray that has passed it has nothing left to find.
    [loop] for (int s = 0; s < 88; ++s) {
        float3 p = ro + rd * t;
        if (p.z > 1.6 && t > 1.0) break;
        if (abs(p.y) > 2.0 && t > 1.0) break;

        int slot, vert;
        float d = mapScene(p, pitchW, scroll, spin, twist, thick, slot, vert);

        // GHOSTED SLAB. A plate under the reader is let through much harder,
        // which is the conceit the reference is built on: the reader does not
        // light the section, it makes the section transparent.
        float isRead = (vert == si) ? 1.0 : 0.0;
        float shell  = exp(-abs(d) * lerp(30.0, 10.0, saturate(ghost + isRead)));
        // SCALED BY THE STEP, never per iteration: accumulating a fixed amount
        // per step makes the result depend on how many steps the marcher
        // happened to take, which is what blew G25's first build to a p99 of
        // 1.0 before it was caught.
        float stepLen = max(d * 0.85, 0.0015);
        through += shell * stepLen * (0.40 + 1.4 * isRead * scan_gain);

        if (d < 0.0016) { hitT = t; hitVert = vert; break; }
        t += stepLen;
        if (t > 30.0) break;
    }

    float depth = (hitT > 0.0) ? hitT : _CameraFar;

    if (hitT > 0.0) {
        float3 p = ro + rd * hitT;
        float3 n = calcNormal(p, pitchW, scroll, spin, twist, thick);

        {
            const float he = 0.0014;
            float b0 = fgBoneRelief(p);
            float3 gr = float3(fgBoneRelief(p + float3(he, 0, 0)) - b0,
                               fgBoneRelief(p + float3(0, he, 0)) - b0,
                               fgBoneRelief(p + float3(0, 0, he)) - b0) / he;
            gr -= dot(gr, n) * n;
            n = normalize(n - gr * 0.0016);
        }

        float ndv  = saturate(dot(n, -rd));
        float rimT = pow(1.0 - ndv, 4.2);

        // Monochrome by intent: the reference is dark, monochromatic and
        // brutalist, and the form comes from the edge rather than from hue.
        // Keyed low on purpose - the house rules for this wall are a dark
        // frame with moving highlights and black that stays black.
        float key = 0.22 + 0.78 * saturate(dot(n, normalize(float3(-0.35, 0.80, -0.48))));
        float pore = fgBoneRelief(p * 1.7);
        key *= 0.80 + 0.40 * pore;

        col  = BONE * key * 0.30 * bone_gain;
        // 0.95, not G25's 1.20. These are thin slabs seen at every angle
        // across a 115-degree field, so a plate near the frame edge is almost
        // entirely grazing and the rim covers the whole of it. The same gain
        // that gives a fat bone an edge turns a slab into a lamp.
        col += BONE * rimT * rim * 0.95;

        // The read plate: the ONE place hue is spent, because it carries what
        // nothing else in the frame carries - which vertebra is being read.
        float isRead = (hitVert == si) ? 1.0 : 0.0;
        float flare  = scan_gain * (0.55 + 0.9 * kickE + 1.5 * hitE);
        col += AMB * isRead * flare * 0.34 * (0.5 + 0.9 * ndv);
        col  = lerp(col, col * float3(0.86, 0.94, 1.08), 0.35);   // cold cast
    }

    // The translucent slab rides on top of whatever was hit, so a plate in
    // front ghosts rather than cutting a hole. Saturated: this is a shell, not
    // a light source, and it must not outrun the surface it stands in for.
    col += COOL * saturate(through) * (0.30 + 0.55 * ghost) * bone_gain;

    OutputUAV[pix] = float4(max(col, 0.0), depth);
}
