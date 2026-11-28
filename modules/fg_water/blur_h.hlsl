// Defocus, horizontal half. Runs at a quarter, which is the whole point: the
// widest circle of confusion in this look is about 7 native pixels, so two
// texels of a quarter-resolution buffer already reach it and a 9-tap Gaussian
// here is a 36-pixel kernel on the wall for a fortieth of the work.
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

    float step_ = 1.0 / res.x;

    // THE SOURCE IS FULL RESOLUTION AND THIS BUFFER IS A QUARTER, so a single
    // bilinear tap per texel reads a 2x2 native footprint and MISSES half the
    // rows and half the columns. That is invisible on a smooth field and very
    // visible on this one: the glints are one or two pixels of a hundred times
    // the local brightness, so whether a glint survives into the defocused rows
    // would depend on which side of a texel centre it happened to land, and it
    // would pop in and out as the surface drifted. Four offset bilinear taps
    // cover the whole 4x4 native footprint, which is the correct box for this
    // downsample and costs three extra samples on a quarter-size buffer.
    float2 q = 0.5 / res;

    float4 acc = 0.0;
    float  wsum = 0.0;
    [unroll] for (int i = -4; i <= 4; ++i) {
        float r = (float)i;
        float w = exp(-r * r * 0.18);
        float2 c = uv + float2(r * step_, 0.0);
        float4 s = _Tex0.SampleLevel(LinearSampler, c + float2(-q.x, -q.y), 0)
                 + _Tex0.SampleLevel(LinearSampler, c + float2( q.x, -q.y), 0)
                 + _Tex0.SampleLevel(LinearSampler, c + float2(-q.x,  q.y), 0)
                 + _Tex0.SampleLevel(LinearSampler, c + float2( q.x,  q.y), 0);
        acc  += s * 0.25 * w;
        wsum += w;
    }

    OutputUAV[pix] = acc / max(wsum, 1e-5);
}
