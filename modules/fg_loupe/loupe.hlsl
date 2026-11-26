// 1:1 window onto the wall. Inspection only.
//
// Load(), never Sample(): a sampler would interpolate, and interpolation is
// exactly the thing being measured. An integer texel fetch at an integer offset
// is the only way to guarantee that one output pixel IS one wall pixel, with no
// filtering anywhere in the path.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    uint sw, sh;
    _Tex0.GetDimensions(sw, sh);

    int ox = (int)(crop_x + 0.5);
    ox = clamp(ox, 0, max((int)sw - (int)_Resolution.x, 0));

    int3 src = int3(ox + (int)pix.x, (int)pix.y, 0);
    src.x = clamp(src.x, 0, (int)sw - 1);
    src.y = clamp(src.y, 0, (int)sh - 1);

    OutputUAV[pix] = float4(_Tex0.Load(src).rgb, 1.0);
}
