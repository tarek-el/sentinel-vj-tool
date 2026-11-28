// FG 35 Biomech Frieze - relighting pass.
//
// The geometry is BAKED. Three maps hold height, occlusion, masks and flow,
// and this pass only lights them, so the whole look costs one pass and every
// light is a live parameter. Nothing here moves the body: all motion is light
// travelling across a surface that never changes. That is the discipline the
// supplied pack asks for and it is also why the look is cheap.
//
//   _Tex0 = bio_A : R,G = height (high byte, low byte), B = body mask
//   _Tex1 = bio_B : R = ambient occlusion, G = core mask, B = core spill (half)
//   _Tex2 = bio_C : R = hose mask, G = position along each hose, B = cell random
//
// The maps hold DATA, not colour, so they are loaded srgb: false and read with
// Load at exact texels. The two height bytes in particular cannot be
// interpolated - a filtered sampler would blend the high byte of one texel
// with the low byte of its neighbour and produce height spikes of tens of
// centimetres.

RWTexture2D<float4> OutputUAV : register(u0);

static const float2 MAPSZ = float2(5616.0, 432.0);

// Shadow march offsets, in pixels. Geometric rather than linear so a short
// overhang close to the surface and a tall mass far away both get sampled
// without paying for 100 uniform steps.
static const float STEPS[10] = { 3, 6, 10, 15, 22, 31, 43, 58, 78, 104 };

float hgt(int2 p)
{
    p = clamp(p, int2(0, 0), int2(5615, 431));
    float3 a = _Tex0.Load(int3(p, 0)).rgb;
    return (a.r * 255.0 * 256.0 + a.g * 255.0) / 65535.0 * 260.0 - 60.0;   // px
}

// One tilted bar light hanging in front of the wall.
//
// A bar, not a point: on wet black the highlight you actually see is the
// REFLECTED IMAGE of the source, so a long source gives the long vertical
// streaks this material is about, and a point source would give a dot. It
// hangs close to the surface, so it lights a pool and the rest of the wall
// stays black - which is what keeps the picture made of travelling highlights
// instead of an evenly lit relief.
//
// P = (map x, map y, height in px). Returns specular + a trace of diffuse.
float barLight(float3 P, float3 N, float3 R, float ao,
               float lx, float lz, float tilt, float reach, int shadowSteps)
{
    // The bar spans the full wall height and beyond, so it covers the frame
    // whatever its tilt.
    float3 A = float3(lx - tilt * 380.0, -160.0, lz);
    float3 B = float3(lx + tilt * 380.0,  592.0, lz);

    float3 L0 = A - P, Ld = B - A;
    float  rdl = dot(R, Ld);
    // Closest point on the bar to the reflection ray: this is what makes the
    // highlight an image of the source rather than a blob at its centre.
    float  t = saturate((dot(R, L0) * rdl - dot(L0, Ld))
                        / (dot(Ld, Ld) - rdl * rdl + 1e-6));
    float3 L = L0 + t * Ld;

    float dxy  = length(L.xy) + 1e-4;
    float dist = length(L);
    float2 u   = L.xy / dxy;          // toward the light, in the wall plane
    float slope = L.z / dxy;
    L /= dist;

    float ndl = saturate(dot(N, L));
    float3 Hv = normalize(L + float3(0, 0, 1));
    float ndh = dot(N, Hv);

    float a2 = roughness * roughness; a2 *= a2;
    float d  = ndh * ndh * (a2 - 1.0) + 1.0;
    float D  = a2 / (3.14159265 * d * d);
    float F  = f0 + (1.0 - f0) * pow(1.0 - Hv.z, 5.0);

    float win = saturate(1.0 - (dxy / reach) * (dxy / reach)); win *= win;

    // Height-field shadow: march toward the light and keep the largest
    // overhang. Without it the deep lattice cavities light up as readily as
    // the crests and the relief goes flat.
    float ex = 0.0;
    for (int i = 0; i < 10; i++)
    {
        if (i >= shadowSteps) break;
        float s  = STEPS[i];
        float hs = hgt(int2(round(P.xy + u * s)));
        ex = max(ex, (hs - P.z - s * slope) / (1.0 + 0.06 * s));
    }
    float sh = 1.0 - saturate(ex / 5.0);

    return (D * F * ndl * pow(ao, 1.5) + 0.012 * ndl * ao) * win * sh;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    uint w, h; OutputUAV.GetDimensions(w, h);
    if (id.x >= w || id.y >= h) return;

    // Map coordinates, so the pass is correct at any output size.
    float2 p  = (id.xy + 0.5) / float2(w, h) * MAPSZ - 0.5;
    int2   ip = int2(round(p));

    float3 ta = _Tex0.Load(int3(ip, 0)).rgb;
    float3 tb = _Tex1.Load(int3(ip, 0)).rgb;
    float3 tc = _Tex2.Load(int3(ip, 0)).rgb;

    float hc = hgt(ip);

    // RELIEF BREATHES, very slowly, when motion is up. The pack offers this
    // as an option and it earns its place: it is the one thing that changes
    // the surface itself rather than the light on it, so the frieze reads as
    // something alive rather than a photograph being panned over.
    float rel = relief * (1.0 + 0.12 * breathe * sin(0.4 * _Time));

    float gx = (hgt(ip + int2(1, 0)) - hgt(ip - int2(1, 0))) * 0.5 * rel;
    float gy = (hgt(ip + int2(0, 1)) - hgt(ip - int2(0, 1))) * 0.5 * rel;
    float3 N = normalize(float3(-gx, -gy, 1.0));
    float3 R = float3(2.0 * N.z * N.x, 2.0 * N.z * N.y, 2.0 * N.z * N.z - 1.0);
    float3 P = float3(p, hc);
    float  ao = tb.r;

    // ---- motion ------------------------------------------------------------
    // All of it is light. Bar 1 crosses left to right in four bars, bar 2 the
    // other way in six, so the two pools meet at a different place every pass
    // and the pair only returns to the same arrangement after twelve bars.
    // The kick lifts the bars and the cores together, which is what ties the
    // wall to the rig.
    float bts = _Beat;
    float k   = exp(-6.0 * _BeatPhase) * kick * audio_depth;

    float x1 = lerp(l1_x, -0.0712 + 1.1396 * frac(bts / 16.0), motion);
    float x2 = lerp(l2_x,  1.0712 - 1.1396 * frac(bts / 24.0), motion);
    float z1 = l1_z + 40.0 * sin(1.3 * _Time) * motion;

    float g1 = l1_gain * (1.0 + 0.9 * k);
    float g2 = l2_gain * (1.0 + 0.6 * k);
    float cg = core + 1.3 * k;

    int steps = clamp((int)round(shadow_steps), 2, 10);

    float3 col = 0;
    col += l1_col * g1      * barLight(P, N, R, ao, x1 * 5616.0, z1,   l1_tilt, l1_reach, steps);
    col += l2_col * g2      * barLight(P, N, R, ao, x2 * 5616.0, l2_z, l2_tilt, l2_reach, steps);
    col += l3_col * l3_gain * barLight(P, N, R, ao, l3_x * 5616.0, l3_z, l3_tilt, l3_reach, steps);

    // A trace of light from above, so the silhouette never vanishes entirely
    // in the gaps between pools. It lifts the whole wall, so it is the LAST
    // thing to raise when the look reads too dark - gain and roughness first.
    col += env * ao * ao
         * (f0 + (1.0 - f0) * pow(1.0 - N.z, 5.0))
         * pow(saturate(0.5 - 0.5 * R.y), 2.0) * float3(0.8, 0.9, 1.0);

    // Cores, their spill on nearby surfaces, and the pulse running the hoses.
    float3 hot = lerp(core_col, float3(1, 1, 1), 0.3);
    col += tb.g * cg * 3.0 * hot + tb.b * 2.0 * cg * 0.55 * core_col;

    float fl = lerp(flow, frac(bts / 8.0), motion);
    float q  = (frac(tc.g - fl) - 0.5) / 0.03;
    col += tc.r * exp(-q * q) * 0.7 * pow(N.z, 4.0) * core_col;

    // ta.b is the body mask: everything off the creature stays black.
    OutputUAV[id.xy] = float4(max(col * ta.b, 0.0) * output_gain, 1.0);
}
