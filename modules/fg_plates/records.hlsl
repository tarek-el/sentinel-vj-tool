// 26 AXIAL SERIES - THE PLAN AUTHORITY, shared with G25.
//
// Both looks fill their records from fgSpineNode in ../_shared/fg_spine.hlsli,
// so the two projections are of the SAME column and cannot disagree about how
// thick a vertebra is, which region it belongs to or whether it carries ribs.
// Placement is decided here and nowhere else; the marcher below reads radius
// and region out of the record and never re-decides either.
//
// A.xyz - the along-column placement - is unused by this projection, which
// explodes the column into an evenly pitched row instead. It is still written,
// unchanged, so the record stays one shared layout rather than two that drift.

#include "../_shared/fg_spine.hlsli"

RWStructuredBuffer<float4> Rec : register(u0);
StructuredBuffer<float4>   St  : register(t1);

[numthreads(32, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    uint i = id.x;
    if (i >= (uint)FG_SPINE_N) return;

    float4 A, B;
    // 9.0 is G25's column length. It only scales A.xyz, which this projection
    // does not read, and passing the same number keeps the two records
    // byte-identical so the shared authority claim is literally true.
    fgSpineNode((int)i, 9.0, A, B);

    // Breathing acts on the records, not on the marcher, so every consumer
    // sees the same expanded cage.
    float ph   = St[0].y * 6.2831853;
    float env  = 0.5 - 0.5 * cos(ph);
    float u    = (float)i / (float)(FG_SPINE_N - 1);
    float band = exp(-pow((u - 0.47) / 0.26, 2.0));

    B.z *= 1.0 + breathe * 0.28 * band * (env - 0.35);
    A.y += breathe * 0.020 * band * (env - 0.35);

    float kickE = St[2].y;
    A.w *= 1.0 + 0.05 * kickE;

    Rec[i * 2u + 0u] = A;
    Rec[i * 2u + 1u] = B;
}
