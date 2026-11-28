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

RWTexture2D<float4>      OutputUAV : register(u0);
StructuredBuffer<float4> Rec : register(t0);
StructuredBuffer<float4> St  : register(t2);

static const float3 BONE = float3(0.92, 0.90, 0.85);
static const float3 COOL = float3(0.55, 0.68, 0.86);
static const float3 AMB  = float3(1.00, 0.62, 0.16);

// Scene distance. Only the handful of vertebrae whose span can reach p are
// evaluated: spacing varies smoothly by under 2x, so a linear estimate plus a
// +/-3 window is exact, and it turns 25 evaluations per step into 7.
float mapScene(float3 p, float rib, out float regOut)
{
    float d = 1e9;
    regOut = 0.0;

    float fi = fgSpineIndexAt(p.x, column_len);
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

float mapD(float3 p, float rib) { float r; return mapScene(p, rib, r); }

float3 calcNormal(float3 p, float rib)
{
    const float e = 0.0025;
    float2 k = float2(1.0, -1.0);
    return normalize(
        k.xyy * mapD(p + k.xyy * e, rib) +
        k.yyx * mapD(p + k.yyx * e, rib) +
        k.yxy * mapD(p + k.yxy * e, rib) +
        k.xxx * mapD(p + k.xxx * e, rib));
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
        if (abs(p.x) > column_len * 0.62 + 1.2 || abs(p.y) > 2.2 || abs(p.z) > 2.2) {
            if (t > 2.0) break;
        }
        float reg;
        float d = mapScene(p, rib_sweep, reg);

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
        float3 n = calcNormal(p, rib_sweep);

        // Monochrome by intent. The reference is dark, monochromatic and
        // brutalist: the form comes from the edge, not from hue.
        float ndv  = saturate(dot(n, -rd));
        float rimT = pow(1.0 - ndv, 2.6);

        // Keyed low on purpose. The house rules for this wall are a dark
        // frame with moving highlights and black that stays black; a lit
        // surface at anything like full value fills a 26 m strip with a
        // bright slab and the references sit near 0.02-0.06 mean.
        float key = 0.22 + 0.78 * saturate(dot(n, normalize(float3(-0.4, 0.8, 0.45))));
        col = BONE * key * 0.30 * bone_gain;
        col += BONE * rimT * rim * 0.75;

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
