// Defocus, vertical half.
//
// ANISOTROPIC ON PURPOSE. The frame is 13:1 and the depth gradient runs top to
// bottom, so a circular kernel large enough to defocus the near rows also
// smears a row into its neighbours four hundred metres away in world terms.
// The vertical sigma is held to roughly 60 % of the horizontal, which keeps the
// depth banding honest and happens to match an anamorphic lens's oval bokeh.
//
// SCALED BUFFER: extent from GetDimensions, never _Resolution.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 res = float2(W, H);
    float2 uv  = ((float2)pix + 0.5) / res;

    float step_ = 1.0 / res.y;

    float4 acc = 0.0;
    float  wsum = 0.0;
    [unroll] for (int i = -4; i <= 4; ++i) {
        float r = (float)i;
        float w = exp(-r * r * 0.50);
        acc  += _Tex0.SampleLevel(LinearSampler, uv + float2(0.0, r * step_), 0) * w;
        wsum += w;
    }

    OutputUAV[pix] = acc / max(wsum, 1e-5);
}
