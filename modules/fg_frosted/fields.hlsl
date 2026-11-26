// Five soft colour fields, rendered at quarter scale.
//
// Rendering the fields small and letting the bilinear upsample do the softening
// IS the blur: a real gaussian wide enough to look like this at 5616 px would be
// a large separable kernel for no visible gain, because the source is already
// nothing but low frequencies.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

float3 fieldColour(int i) {
    if (i == 0) return field_1;
    if (i == 1) return field_2;
    if (i == 2) return field_3;
    if (i == 3) return field_4;
    return field_5;
}
// Opening positions across the wall, 0..1. Spread unevenly on purpose: five
// fields at even spacing read as a repeating pattern, and the look book rules
// out repeats everywhere but the reed ribs.
float fieldHome(int i) {
    if (i == 0) return 0.08;
    if (i == 1) return 0.30;
    if (i == 2) return 0.52;
    if (i == 3) return 0.71;
    return 0.92;
}
// Home HEIGHT per field. The reference sets each pool at its own height - blue
// low, magenta high, amber low-middle, cyan high, violet middle - and that
// vertical scatter is most of why it reads as bloom in a dark room rather than
// as a row of columns. All five at mid-height is a gradient strip.
float fieldHomeY(int i) {
    if (i == 0) return 0.62;
    if (i == 1) return 0.30;
    if (i == 2) return 0.70;
    if (i == 3) return 0.33;
    return 0.52;
}
float fieldRate(int i) {
    if (i == 0) return  0.31;
    if (i == 1) return -0.44;
    if (i == 2) return  0.23;
    if (i == 3) return -0.17;
    return 0.37;
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    // This pass writes a scaled buffer, so its extent is NOT _Resolution.
    uint2 dim;
    OutputUAV.GetDimensions(dim.x, dim.y);
    uint2 pix = DTid.xy;
    if (pix.x >= dim.x || pix.y >= dim.y) return;

    float2 uv = ((float2)pix + 0.5) / (float2)dim;
    float ph  = St[0].x;
    float ph2 = St[0].y;

    float3 col = float3(0.0, 0.0, 0.0);

    [unroll] for (int i = 0; i < 5; ++i) {
        float home = fieldHome(i);
        // Each field wanders around its home rather than travelling, so the
        // composition stays balanced across the whole wall at any moment.
        float x = home + sin(ph * fieldRate(i) + (float)i * 2.399) * wander;
        float y = fieldHomeY(i) + sin(ph2 * fieldRate(4 - i) + (float)i * 1.117) * wander * 0.35;

        float dx = (uv.x - x) / max(field_width, 1e-3);
        float dy = (uv.y - y) / max(field_height, 1e-3);
        // SUPER-GAUSSIAN, not a plain gaussian. A gaussian's tails are long: at
        // twice the width it is still emitting 1.8%, and with five pools summed
        // across the wall those tails met in the middle and lit 55% of it. Taking
        // the squared radius to a power above 1 leaves the CORE untouched - at
        // r = 1 this is still exp(-1), the same soft shoulder - while the far
        // field falls away about twelve times faster. So each pool stays a soft
        // ellipse with no hard edge, and the wall between them goes black.
        float r2 = dx * dx + dy * dy;
        float g  = exp(-pow(r2, 1.35));
        col += fieldColour(i) * g;
    }

    col *= field_gain;
    OutputUAV[pix] = float4(col, 1.0);
}
