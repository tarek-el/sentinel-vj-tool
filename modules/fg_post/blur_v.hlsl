// CAMERA CHAIN, stage 2 of 4: the shape of the scatter. Vertical half.
//
// Same Lorentzian kernel as the horizontal pass, for the reasons given there.
//
// ANISOTROPY, on purpose. The vertical step is scaled by `glare_aniso`. A
// spherical lens scatters evenly, but this wall is 13:1 and only 432 px tall:
// an isotropic scatter measured in texels reaches 13 times further across the
// wall than it does up it, and on a strip that extreme the vertical half of the
// halo hits the top and bottom edges and flattens into a band. Pulling the
// vertical spread in keeps the glare reading as a halo around a source instead
// of as a horizontal stripe.
//
// It is also the anamorphic tell: anamorphic glass scatters more along one axis
// than the other, which is where the horizontal streak on a bright light in a
// widescreen frame comes from. Leaning into that suits a 26 m wall.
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

    float  step_ = max(glare_spread, 0.05) * max(glare_aniso, 0.02) / res.y;

    float3 acc = 0.0;
    float  wsum = 0.0;
    [unroll] for (int i = -12; i <= 12; ++i) {
        float r = (float)i;
        float w = 1.0 / (1.0 + r * r * 0.28);
        acc  += _Tex0.SampleLevel(LinearSampler, uv + float2(0.0, r * step_), 0).rgb * w;
        wsum += w;
    }

    OutputUAV[pix] = float4(acc / max(wsum, 1e-5), 1.0);
}
