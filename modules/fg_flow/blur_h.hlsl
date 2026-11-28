// Phosphor halo, horizontal half. Used twice, at a half and at an eighth, so
// the same nine taps give a tight glow around every stroke and a wide lift
// across the whole panel.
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
    float  st  = 1.0 / res.x;

    // The source is full resolution and these buffers are not, so one tap per
    // texel would miss rows and columns of a line drawing whose strokes are
    // only a few pixels wide - a horizontal streamline could vanish from the
    // glow entirely depending on where it fell. Four offset bilinear taps
    // cover the whole footprint.
    float2 q = 0.5 / res;

    float4 acc = 0.0;
    float  wsum = 0.0;
    [unroll] for (int i = -4; i <= 4; ++i) {
        float r = (float)i;
        float w = exp(-r * r * 0.22);
        float2 c = uv + float2(r * st, 0.0);
        float4 s = _Tex0.SampleLevel(LinearSampler, c + float2(-q.x, -q.y), 0)
                 + _Tex0.SampleLevel(LinearSampler, c + float2( q.x, -q.y), 0)
                 + _Tex0.SampleLevel(LinearSampler, c + float2(-q.x,  q.y), 0)
                 + _Tex0.SampleLevel(LinearSampler, c + float2( q.x,  q.y), 0);
        acc  += s * 0.25 * w;
        wsum += w;
    }
    OutputUAV[pix] = acc / max(wsum, 1e-5);
}
