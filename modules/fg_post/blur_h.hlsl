// CAMERA CHAIN, stage 2 of 4: the shape of the scatter. Horizontal half.
//
// THE KERNEL IS THE WHOLE POINT. Almost every "bloom" is a Gaussian, and a
// Gaussian is the one shape lens glare is not. Scatter from a point source
// falls off roughly as an inverse power of the distance, which has a far longer
// tail: a Gaussian is essentially zero at three sigma, while real glare is
// still faintly lifting the frame at twenty times its core width. That long
// tail is exactly what the eye reads as "this was photographed" - it is the
// faint wash across the whole frame, not the tight halo.
//
// So the weights here are Lorentzian, 1/(1 + r^2), not exp(-r^2). Same cost,
// correct tail. The visible difference on a 26 m wall is large: a Gaussian
// bloom stops dead a metre from a bright pool, and this one is still very
// slightly lifting the far end of the wall.
//
// SCALED BUFFER: extent from GetDimensions, never _Resolution.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 res = float2(W, H);
    float2 uv  = ((float2)pix + 0.5) / res;

    // Step in texels of THIS buffer. The buffer is already heavily downscaled,
    // so a modest tap count reaches a long way across the full-resolution wall.
    float  step_ = max(glare_spread, 0.05) / res.x;

    float3 acc = 0.0;
    float  wsum = 0.0;
    [unroll] for (int i = -12; i <= 12; ++i) {
        float r = (float)i;
        float w = 1.0 / (1.0 + r * r * 0.28);      // Lorentzian, heavy tail
        acc  += _Tex0.SampleLevel(LinearSampler, uv + float2(r * step_, 0.0), 0).rgb * w;
        wsum += w;
    }

    OutputUAV[pix] = float4(acc / max(wsum, 1e-5), 1.0);
}
