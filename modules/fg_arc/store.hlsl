// 28 ARC - commit the afterglow.
//
// The trail lives in ONE persistent buffer. Both readers above are declared
// before this pass, so they see the previous cook; this pass writes the new
// contents. That pair is the whole feedback loop.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    if (DTid.x >= W || DTid.y >= H) return;
    OutputUAV[DTid.xy] = _Tex0.Load(int3(DTid.xy, 0));
}
