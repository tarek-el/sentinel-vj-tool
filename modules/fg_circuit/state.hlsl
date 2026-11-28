// Pulse clock and the routing seed.
//   St[0] = (pulse phase, hit envelope, routed seed, spare)
//   St[1] = (drift phase, spare, spare, spare)

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);
    float4 a = St[0];
    float4 b = St[1];

    a.y = max(saturate(hit), a.y * pow(0.25, dt));
    // Integrated, so a speed change never jumps the pulses.
    a.x = frac(a.x + dt * pulse_speed * speed_mul * (1.0 + 1.5 * a.y));
    a.z = floor(reroute);
    b.x = frac(b.x + dt * 0.041 * speed_mul);

    St[0] = a;
    St[1] = b;
}
