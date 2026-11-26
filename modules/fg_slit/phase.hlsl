// Fog drift accumulator. One thread.
//
// `phase += rate * dt` rather than `_Time * rate`, so moving Fog Drift mid-set
// bends the motion from where it is instead of teleporting the fog.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    s.x += (max(_DeltaTime, 0.0) * speed_mul) * fog_drift;
    s.y += (max(_DeltaTime, 0.0) * speed_mul) * fog_drift * 0.43;   // incommensurate second rate
    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y / 1000.0) * 1000.0;
    St[0] = s;
}
