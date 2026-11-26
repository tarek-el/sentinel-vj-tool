// Drift phase accumulator. One thread.
//
// `phase += rate * dt` rather than `_Time * rate`, so moving the Drift fader
// mid-set bends the motion from where it is instead of teleporting the fields.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    s.x += (max(_DeltaTime, 0.0) * speed_mul) * drift_speed;
    s.y += (max(_DeltaTime, 0.0) * speed_mul) * drift_speed * 0.41;   // a second, incommensurate rate
    // Wrapped well away from the precision cliff a long set would otherwise hit.
    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y / 1000.0) * 1000.0;
    St[0] = s;
}
