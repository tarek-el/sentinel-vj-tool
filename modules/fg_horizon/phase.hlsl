// Mass drift and shimmer rise. One thread.
//
// Two clocks because the two motions are unrelated: the sky masses travel along
// the wall, the convection cells rise. Both accumulators, so changing either
// rate mid-set continues from where it is.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    s.x += (max(_DeltaTime, 0.0) * speed_mul) * drift;
    s.y += (max(_DeltaTime, 0.0) * speed_mul) * shimmer_rate;
    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y / 1000.0) * 1000.0;
    St[0] = s;
}
