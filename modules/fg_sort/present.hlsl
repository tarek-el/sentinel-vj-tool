// 03 PIXEL SORT, part 3 — present.
//
// The sort runs at half resolution; this is the only pass at the wall's own
// resolution. Bilinear is right here: the streaks are long and smooth, and the
// block edges are a step in the data rather than in the sampling, so they stay
// crisp through the upsample.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 uv = ((float2)pix + 0.5) / _Resolution.xy;
    float3 col = _Tex0.SampleLevel(LinearSampler, uv, 0).rgb;

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
