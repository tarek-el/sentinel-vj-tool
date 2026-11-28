// Mix the sharp surface with its defocused copy, by row.
//
// The blend key was computed in the surface pass and carried in alpha, so the
// decision about what is in focus is made where the depth is known rather than
// re-derived here from screen position. It also means the key itself is never
// blurred: reading alpha from the SHARP buffer keeps the focus band's edge
// where it belongs instead of bleeding it by the blur radius.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;

    float4 s = _Tex0[pix];
    float3 b = _Tex1.SampleLevel(LinearSampler, uv, 0).rgb;

    // Smootherstep on the key: a linear ramp puts a visible seam at the edge of
    // the focus band, which no lens has.
    float k = saturate(s.a);
    k = k * k * (3.0 - 2.0 * k);

    float3 c = lerp(s.rgb, b, k);

    OutputUAV[pix] = float4(max(c, 0.0), 1.0);
}
