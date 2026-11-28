#ifndef FG_SPINE_HLSLI
#define FG_SPINE_HLSLI

// ---------------------------------------------------------------------------
// FG SPINE - the shared anatomy record.
//
// ONE authority for where every vertebra is. The marcher and the HUD both read
// the same 25 records out of the same buffer, so a label can never drift off
// the bone it names. Nothing downstream re-decides placement.
//
// 25 records, which is the real column: 7 cervical, 12 thoracic (the ones that
// carry ribs), 5 lumbar, 1 sacrum. The spine runs along +X across the 26 m,
// head at the left. Anterior is -Y, so the vertebral bodies sit low and the
// spinous processes comb upward - that is the silhouette a lateral radiograph
// gives, and it is the one that reads at 13:1.
//
// Record layout, float4 x 2 per vertebra:
//   A.xyz = centre of the vertebral body, world
//   A.w   = body radius
//   B.x   = region (0 cervical, 1 thoracic, 2 lumbar, 3 sacrum)
//   B.y   = spinous process length
//   B.z   = rib sweep (0 where there are no ribs)
//   B.w   = wedge, the anterior-posterior tilt that makes the S-curve
// ---------------------------------------------------------------------------

#define FG_SPINE_N 25

// Region of vertebra i.
int fgSpineRegion(int i)
{
    if (i < 7)  return 0;       // C1..C7
    if (i < 19) return 1;       // T1..T12
    if (i < 24) return 2;       // L1..L5
    return 3;                   // sacrum
}

// Body radius. The column thickens almost monotonically head to pelvis, which
// is the single strongest cue that this is a spine and not a stack of discs.
float fgSpineRadius(int i)
{
    float u = (float)i / (float)(FG_SPINE_N - 1);
    float r = lerp(0.055, 0.135, pow(u, 0.80));
    if (i >= 24) r *= 1.55;                       // sacrum is a fused wedge
    return r;
}

// Spacing to the NEXT vertebra. Derived from size, so the column is naturally
// uneven without anything being randomised - small tight cervicals, long
// lumbars. Even spacing is what makes procedural anatomy read as a machine.
float fgSpineGap(int i)
{
    return fgSpineRadius(i) * 2.25 + 0.022;
}

// The S-curve. Real curvature, not a sine: cervical lordosis forward, thoracic
// kyphosis back, lumbar lordosis forward again, sacrum tipping back hard.
float fgSpineCurve(float u)
{
    return  0.085 * exp(-pow((u - 0.10) / 0.13, 2.0))      // cervical, forward
          - 0.130 * exp(-pow((u - 0.47) / 0.22, 2.0))      // thoracic, back
          + 0.115 * exp(-pow((u - 0.84) / 0.13, 2.0))      // lumbar, forward
          - 0.090 * smoothstep(0.93, 1.0, u);              // sacrum tips back
}

// Fill the record for vertebra i. `len` scales the whole column along the wall.
void fgSpineNode(int i, float len, out float4 A, out float4 B)
{
    // Cumulative placement. 25 iterations once per record is nothing, and it
    // keeps spacing and size in one definition instead of two that can drift.
    float x = 0.0;
    for (int k = 0; k < i; ++k) x += fgSpineGap(k);

    float total = 0.0;
    for (int k2 = 0; k2 < FG_SPINE_N - 1; ++k2) total += fgSpineGap(k2);

    float u = (float)i / (float)(FG_SPINE_N - 1);
    float s = len / max(total, 1e-5);

    int reg = fgSpineRegion(i);

    A.xyz = float3((x - total * 0.5) * s, fgSpineCurve(u), 0.0);
    A.w   = fgSpineRadius(i);

    // Spinous process: longest in the mid thoracic, where a real one is a long
    // downward-raking blade, and almost absent at the sacrum.
    float sp = 0.085 + 0.075 * exp(-pow((u - 0.45) / 0.26, 2.0));
    if (reg == 0) sp *= 0.62;
    if (reg == 3) sp *= 0.30;

    B = float4((float)reg, sp, (reg == 1) ? 1.0 : 0.0, fgSpineCurve(u));
}

// ---------------------------------------------------------------------------
// SDF primitives
// ---------------------------------------------------------------------------

float fgSdCapsule(float3 p, float3 a, float3 b, float r)
{
    float3 pa = p - a, ba = b - a;
    float h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-6));
    return length(pa - ba * h) - r;
}

float fgSdRoundBox(float3 p, float3 b, float r)
{
    float3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float fgSdTorusArc(float3 p, float R, float r)
{
    float2 q = float2(length(p.xz) - R, p.y);
    return length(q) - r;
}

// Torus whose ring lies in the XY plane - the SCREEN plane for this camera.
// This orientation matters more than it looks. A torus around the X axis has
// its ring in YZ, which projects to a vertical bar; one around Y projects to a
// ring seen edge-on, which is the flying-saucer the first version drew under
// every vertebra. Only the XY ring reads as an arc from a lateral view.
float fgSdArcXY(float3 p, float3 c, float R, float t)
{
    float2 q = float2(length(p.xy - c.xy) - R, p.z - c.z);
    return length(q) - t;
}

// One vertebra, in world space. `rib` scales the rib cage in and out.
//
// Built for the SILHOUETTE, because that is all that survives at 13:1 on a
// 4.63 mm pitch. A spine is read from three things and nothing else: a drum
// of a body, a long blade raking down-and-aft, and ribs sweeping anteriorly
// in a shallow arc. The first version used a rounded BOX for the body and it
// read as a row of toasters.
float fgSdVertebra(float3 p, float4 A, float4 B, float rib)
{
    float3 q = p - A.xyz;
    int reg = (int)B.x;
    float r = A.w;

    // Body: a DRUM with flat endplates, not a ball.
    //
    // A capsule of radius 0.62r and half-length 0.26r is geometrically a
    // sphere with a slight stretch - the radius dominates the segment - and at
    // 1:1 on the wall it rendered as a row of smooth inflated apples. A real
    // centrum photographs as a near-rectangle on a lateral film: straight
    // superior and inferior endplates, a slightly concave anterior border,
    // square-ish corners. That rectangle is the single strongest cue that the
    // thing is bone and not a bubble, so the body is a rounded BOX whose
    // rounding is small enough to leave the corners legible.
    //
    // The waist survives from the capsule version and still earns its place:
    // without it consecutive bodies read as one extruded bar.
    // A rounded BOX is the other failure: flat faces have constant ndv, so the
    // whole face lights at once and a hard rim outlines it - the second pass
    // rendered a rack of cardboard crates. The truth is between the two and it
    // is simply the real shape: a CAPPED CYLINDER whose axis runs along the
    // column. Flat endplates at +/-x, curved lateral wall, which from this
    // lateral view gives a rectangular silhouette with a shading gradient
    // across its height - exactly how a centrum photographs.
    float waist = 1.0 - 0.15 * exp(-pow(q.x / (r * 0.34), 2.0));
    float rr = r * 0.54 * waist;
    float hx = r * 0.60;
    float3 qb = float3(q.x, q.y, q.z * 0.94);
    float2 cd = float2(length(qb.yz) - rr, abs(qb.x) - hx);
    float body = min(max(cd.x, cd.y), 0.0) + length(max(cd, 0.0)) - r * 0.08;

    // Spinous process: a long blade raking UP and AFT. Tapered by stacking two
    // capsules - a single one of constant radius reads as a peg.
    float3 mid = float3(-B.y * 0.22, r * 0.75 + B.y * 0.40, 0.0);
    float3 tip = float3(-B.y * 0.72, r * 0.75 + B.y * 1.05, 0.0);
    float sp1 = fgSdCapsule(q, float3(0.0, r * 0.45, 0.0), mid, r * 0.26);
    float sp2 = fgSdCapsule(q, mid, tip, r * 0.13);
    float spine_ = min(sp1, sp2);

    float d = min(body, spine_);

    // Transverse processes: short stubs out along Z. Kept SMALL - at this
    // scale they are depth cue, not shape, and the first version's long pair
    // projected end-on as a bright button in the middle of every body.
    // Starts at r*0.75 out in depth, not r*0.4: any nearer and the near stub
    // points almost straight at this camera and projects as a bright button
    // in the middle of every single body.
    if (reg != 3) {
        float tw = r * (reg == 1 ? 1.25 : 0.95);
        float trans = fgSdCapsule(float3(q.x, q.y - r * 0.20, abs(q.z)),
                                  float3(0.0, 0.0, r * 0.75),
                                  float3(0.0, r * 0.22, tw),
                                  r * 0.11);
        d = min(d, trans);
    }

    // Ribs, thoracic only: a pair of shallow arcs sweeping ANTERIORLY (down)
    // and caudally (toward the tail), which is how ribs read on a lateral
    // film. The arc lies in the screen plane; the pair is separated in depth.
    // 2.6, not 5.0, and a thinner tube. At 5.0 adjacent ribs overlapped into
    // a continuous wall across the bottom of the frame - the cage has to read
    // as SEPARATE arcs with black between them or it is just a dark band.
    // The centre is a CONSTANT OFFSET in the vertebra's local frame. It must
    // not be written in terms of q: `c = q + k` makes `length(p.xy - c.xy)`
    // collapse to `length(-k)`, a constant, and the torus degenerates into a
    // flat region of constant distance - which rendered as a solid white slab
    // across the whole thoracic span.
    //
    // |c| == R, so the circle passes through the vertebra itself, and the
    // centre is up-and-aft so the arc leaves the body heading down and
    // toward the tail, the way a rib does on a lateral film.
    if (B.z > 0.5 && rib > 0.001) {
        float R = r * 2.6 * rib;
        float3 c  = float3(R * 0.35, R * 0.937, 0.0);
        float3 pz = float3(q.xy, abs(q.z) - r * 1.05);
        float arc = fgSdArcXY(pz, c, R, r * 0.105);
        // Keep the descending limb only, so it is a rib and not a hoop.
        arc = max(arc, q.y - r * 0.15);
        arc = max(arc, -(q.x + R * 0.30));
        d = min(d, arc);
    }

    return d;
}

// Index of the vertebra nearest x, as a float. Spacing varies smoothly by
// under 2x, so a linear estimate plus a small window is exact enough and
// costs one divide instead of a search.
float fgSpineIndexAt(float x, float len)
{
    return saturate((x / max(len, 1e-5)) + 0.5) * (float)(FG_SPINE_N - 1);
}

#endif // FG_SPINE_HLSLI
