// 25 SPINE SCAN - THE PLAN AUTHORITY.
//
// 25 threads, one per vertebra, writing the anatomy records that the marcher
// and the annotation layer both read. Placement is decided HERE and nowhere
// else, so a label cannot drift off the bone it names and the scanner cannot
// stop on a vertebra that is drawn somewhere other than where it was aimed.
//
// Record i occupies two float4s at 2*i and 2*i+1.

#include "../_shared/fg_spine.hlsli"

RWStructuredBuffer<float4> Rec : register(u0);
StructuredBuffer<float4>   St  : register(t1);

[numthreads(32, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    uint i = id.x;
    if (i >= (uint)FG_SPINE_N) return;

    // The column extends and contracts along its own axis on its own clock.
    // Applied HERE, in the plan authority, so the marcher and the annotation
    // layer both see one column of one length and a label cannot end up on
    // the vertebra next door at the extremes of the sweep.
    float len = column_len * (1.0 + sweep * sin(St[3].y * 6.2831853));

    float4 A, B;
    fgSpineNode((int)i, len, A, B);

    // Breathing acts on the records, not on the marcher, so every consumer
    // sees the same expanded cage. Costal breathing lifts and widens the
    // thoracic ribs and barely touches the neck or the pelvis.
    float ph  = St[0].y * 6.2831853;
    float env = 0.5 - 0.5 * cos(ph);                  // 0..1, smooth
    float u   = (float)i / (float)(FG_SPINE_N - 1);
    float band = exp(-pow((u - 0.47) / 0.26, 2.0));   // thoracic only

    B.z *= 1.0 + breathe * 0.28 * band * (env - 0.35);
    A.y += breathe * 0.020 * band * (env - 0.35);

    // The kick tightens the whole column very slightly toward its own axis.
    float kickE = St[2].y;
    A.w *= 1.0 + 0.05 * kickE;

    Rec[i * 2u + 0u] = A;
    Rec[i * 2u + 1u] = B;
}
