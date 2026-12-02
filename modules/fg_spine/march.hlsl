// 25 SPINE SCAN - the 3D solve. Runs ONCE into buffer:beauty.
//
// Rays come from the NATIVE INTERNAL CAMERA via _InvViewProjMatrix. There is
// no shader-local orbit, no authored hero view and no second camera: the
// annotation pass receives the same injected matrices, so registration
// between bone and label is not a thing that can drift at any distance.
//
// Linear depth is published in alpha so the annotation layer can depth-test
// against real geometry.

#include "../_shared/fg_spine.hlsli"
#include "../_shared/fg_lacquer.hlsli"

RWTexture2D<float4>      OutputUAV : register(u0);
StructuredBuffer<float4> Rec : register(t0);
StructuredBuffer<float4> St  : register(t2);

// --- surface relief -------------------------------------------------------
// Bone is porous. A perfectly smooth analytic normal is what made the first
// pass read as a row of inflated rubber apples at 1:1 on the wall, and no
// amount of rim or glow fixes that, because the eye reads MATERIAL off the
// break-up of the highlight, not off its brightness.
//
// Evaluated in WORLD space, so the texture is fixed to the bone and does not
// swim as the column rolls - a relief that swims reads as sensor noise.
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

// Two octaves: the coarse one is the cortical undulation, the fine one the
// pitting. Both are needed - one octave reads as a regular bumpy pattern.
float fgBoneRelief(float3 p)
{
    return fgVNoise(p * 38.0) * 0.64 + fgVNoise(p * 97.0) * 0.36;
}

static const float3 BONE = float3(0.92, 0.90, 0.85);
static const float3 COOL = float3(0.55, 0.68, 0.86);
static const float3 AMB  = float3(1.00, 0.62, 0.16);

// Scene distance. Only the handful of vertebrae whose span can reach p are
// evaluated: spacing varies smoothly by under 2x, so a linear estimate plus a
// +/-3 window is exact, and it turns 25 evaluations per step into 7.
// `len` is the SWEPT column length, not the raw `column_len` parameter. The
// records are laid out at the swept length, so a window computed from the
// unswept one drifts by up to a quarter of the column at the extremes of the
// sweep and the marcher evaluates the wrong seven vertebrae - which shows as
// bones vanishing and reappearing, not as a subtle error.
float mapScene(float3 p, float rib, float len, out float regOut)
{
    float d = 1e9;
    regOut = 0.0;

    float fi = fgSpineIndexAt(p.x, len);
    int c = (int)round(fi);

    [loop] for (int k = -3; k <= 3; ++k) {
        int i = c + k;
        if (i < 0 || i >= FG_SPINE_N) continue;
        float4 A = Rec[i * 2 + 0];
        float4 B = Rec[i * 2 + 1];
        float dv = fgSdVertebra(p, A, B, rib * B.z);
        if (dv < d) { d = dv; regOut = B.x; }
    }
    return d;
}

float mapD(float3 p, float rib, float len) { float r; return mapScene(p, rib, len, r); }

float3 calcNormal(float3 p, float rib, float len)
{
    const float e = 0.0025;
    float2 k = float2(1.0, -1.0);
    return normalize(
        k.xyy * mapD(p + k.xyy * e, rib, len) +
        k.yyx * mapD(p + k.yyx * e, rib, len) +
        k.yxy * mapD(p + k.yxy * e, rib, len) +
        k.xxx * mapD(p + k.xxx * e, rib, len));
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    // Ray from the injected internal camera, with the DirectX Y flip.
    float2 screenUV = ((float2)pix + 0.5) / float2(W, H);
    float2 ndc = float2(screenUV.x * 2.0 - 1.0, 1.0 - screenUV.y * 2.0);

    float4 nearW = mul(_InvViewProjMatrix, float4(ndc, 0.0, 1.0));
    float4 farW  = mul(_InvViewProjMatrix, float4(ndc, 1.0, 1.0));
    nearW /= nearW.w;
    farW  /= farW.w;

    float3 ro = _CameraPos;
    float3 rd = normalize(farW.xyz - nearW.xyz);

    // Roll is applied to the RAY, not to the records, so the shared anatomy
    // stays in one canonical frame for every consumer.
    // Static Roll plus the CONTINUOUS accumulated roll from the state pass.
    float rollT = roll + St[2].w * 6.2831853;
    float cr = cos(rollT), sr = sin(rollT);
    float2x2 R = float2x2(cr, -sr, sr, cr);
    ro.yz = mul(R, ro.yz);
    rd.yz = mul(R, rd.yz);

    // NOD: a slow tilt of the whole column in the picture plane, applied to
    // the ray AFTER the roll, so the composite operator on a ray is N . R and
    // the annotation pass must undo it as R-inverse . N-inverse. This is the
    // look's LAYOUT action - see the manifest note on `nod`. Its clock is
    // deliberately incommensurate with the roll's.
    float nodA = radians(nod) * sin(St[3].x * 6.2831853);
    float cn = cos(nodA), sn = sin(nodA);
    float2x2 N = float2x2(cn, -sn, sn, cn);
    ro.xy = mul(N, ro.xy);
    rd.xy = mul(N, rd.xy);

    // The same swept length the records were laid out at.
    float colLen = column_len * (1.0 + sweep * sin(St[3].y * 6.2831853));

    float scanIdx = St[0].x;
    float kickE   = St[2].y;
    float hitE    = St[0].z;

    // Where the scan plane sits in world X. Read from the SAME records the
    // geometry uses, so the plane lands on the bone and not beside it.
    int si = clamp((int)round(scanIdx), 0, FG_SPINE_N - 1);
    float scanX = Rec[si * 2 + 0].x;
    float swid  = scan_width * (1.0 + 0.9 * kickE + 1.6 * hitE);

    float t = 0.0;
    float3 col = 0.0;
    float  hitT = -1.0;
    float  region = 0.0;
    float  through = 0.0;            // accumulated translucency along the ray

    // Bounding slab: the column is about 1.2 units tall and `column_len` long.
    [loop] for (int s = 0; s < 96; ++s) {
        float3 p = ro + rd * t;
        // BOUNDING SLAB. Give up only once the ray is outside the slab AND
        // TRAVELLING AWAY from it.
        //
        // This used to be `if (outside) { if (t > 2.0) break; }`, which quietly
        // assumed the camera sits within about two units of the column. That
        // held while the canvas was 13:1 and the camera sat at z = -2.2, and it
        // broke the moment the camera pulled back to frame a wider aspect: a
        // ray starting 16 units away is outside the slab from its FIRST step,
        // so the march gave up at t = 2 and never reached the bone. The grid
        // and the scanner still drew, because those project through the
        // matrices rather than marching - so the look appeared to lose only its
        // subject, which is a very misleading symptom.
        {
            float3 away = sign(p) * rd;     // > 0 means moving further out
            if ((abs(p.x) > colLen * 0.62 + 1.2 && away.x > 0.0) ||
                (abs(p.y) > 2.2 && away.y > 0.0) ||
                (abs(p.z) > 2.2 && away.z > 0.0)) break;
        }
        float reg;
        float d = mapScene(p, rib_sweep, colLen, reg);

        // GHOSTED SHELL. Inside the scan plane the bone is let through much
        // harder, which is the whole conceit of the reference: the scanner
        // does not light the surface, it makes the surface transparent.
        float inScan = exp(-pow((p.x - scanX) / max(swid, 1e-3), 2.0));
        float shell  = exp(-abs(d) * lerp(34.0, 11.0, saturate(ghost + inScan)));
        // SCALED BY THE STEP, not per iteration. Accumulating a fixed amount
        // each step makes the result depend on how many steps the marcher
        // happened to take, so a grazing ray that creeps picks up far more
        // light than one that converges - which is what blew the first
        // version to a p99 of 1.0 and 24% of the wall lit.
        float stepLen = max(d * 0.85, 0.0015);
        through += shell * stepLen * (0.42 + 1.5 * inScan * scan_gain);

        if (d < 0.0015) { hitT = t; region = reg; break; }
        t += max(d * 0.85, 0.0015);
        if (t > 40.0) break;
    }

    float depth = (hitT > 0.0) ? hitT : _CameraFar;

    if (hitT > 0.0) {
        float3 p = ro + rd * hitT;
        float3 n = calcNormal(p, rib_sweep, colLen);

        // Monochrome by intent. The reference is dark, monochromatic and
        // brutalist: the form comes from the edge, not from hue.
        // Perturb the normal by the relief gradient, projected into the
        // surface so the bump never tips the normal through the surface.
        // Perturbing the NORMAL rather than the colour is the whole point: a
        // colour-only grain is sensor noise, a perturbed normal is a surface.
        // Ridged relief, from the shared material include. Crests rather
        // than bumps: a highlight crossing a rounded bump just widens, which
        // is why the first lacquer pass still read as polished pills.
        n = fgLacquerNormal(n, p, relief_scale, relief * 0.010);

        float ndv = saturate(dot(n, -rd));

        // WET BLACK LACQUER, shared with G26 through fg_lacquer.hlsli.
        //
        // This replaced a pale matte bone lit by a broad diffuse key. The
        // reference's column is black on black and is drawn entirely by tight
        // specular running along its contours; the note at the head of the
        // include sets out why every term of the old material was the wrong
        // way round for that.
        //
        // `bone_gain` now scales the HIGHLIGHT rather than a diffuse term,
        // which is the right meaning for it here: it is this look's exposure.
        // `rim` scales the Fresnel edge, which is still an edge light and so
        // keeps its name honestly.
        //
        // Porosity still modulates, but it modulates the AMBIENT floor,
        // because there is no diffuse key left for it to modulate. The house
        // rule it used to serve is unchanged and is now structural rather
        // than tuned: with an ambient of 0.03 the frame cannot help but keep
        // its blacks.
        float pore = fgBoneRelief(p * 1.7);
        float amb  = 0.030 * (0.75 + 0.50 * pore);

        col = fgLacquer(n, -rd, BONE, gloss, 1.15 * bone_gain, 0.55 * rim, amb);

        // The scanned slice: this is the ONE place hue is spent, because it
        // carries information nothing else in the frame carries - which
        // vertebra is currently being read.
        float inScan = exp(-pow((p.x - scanX) / max(swid, 1e-3), 2.0));
        col += AMB * inScan * scan_gain * 0.42 * (0.55 + 0.9 * ndv);
        col = lerp(col, col * float3(0.86, 0.94, 1.08), 0.35);   // cold cast
    }

    // The translucent shell rides on top of whatever was hit, so a rib in
    // front of the column ghosts rather than cutting a hole in it. Saturated:
    // this is a shell, not a light source, and it must not be able to outrun
    // the surface it is standing in for.
    col += COOL * saturate(through) * (0.30 + 0.55 * ghost) * bone_gain;

    OutputUAV[pix] = float4(max(col, 0.0), depth);
}
