// 27 SCHLIEREN - commit the advected field.
//
// The field lives in ONE persistent buffer. The advect pass is declared above
// the only writer of that buffer so it reads the previous cook's contents;
// this pass writes the new contents back. That pair is the whole feedback
// loop, and it is why the picture is a consequence of its own history rather
// than a function of the clock.
//
// SCALED BUFFER: extent from GetDimensions, never _Resolution.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    if (DTid.x >= W || DTid.y >= H) return;
    OutputUAV[DTid.xy] = _Tex0.Load(int3(DTid.xy, 0));
}
