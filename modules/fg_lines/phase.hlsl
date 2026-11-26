// Drift accumulator. One thread.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    s.x += (max(_DeltaTime, 0.0) * speed_mul) * drift_speed;
    s.y += (max(_DeltaTime, 0.0) * speed_mul);   // scaled clock for the sample-and-hold
    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y / 1000.0) * 1000.0;
    St[0] = s;
}
