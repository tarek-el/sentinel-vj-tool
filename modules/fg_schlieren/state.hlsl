// 27 SCHLIEREN - clocks and the tunnel's state. One thread.
//
// St[0] = (flow phase, eddy clock, kick envelope, hit envelope)
// St[1] = (elapsed, front position, front strength, -)

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1) * speed_mul;

    float4 a = St[0];
    float4 b = St[1];

    float kickE = saturate(kick) * audio_depth;
    a.z = max(kickE, a.z * pow(0.10, dt));
    a.w = max(saturate(hit), a.w * pow(0.22, dt));

    b.x += dt;

    // Two clocks, deliberately separate. The flow clock carries parcels
    // downstream; the eddy clock evolves the stream function in place. With
    // one clock for both, the turbulence rides along unchanged and the wake
    // repeats as soon as the pattern has travelled its own wavelength.
    // The flow phase integrates the KICKED speed, so it is a distance, not a
    // time. That matters for the vortex shedding: its frequency used to be
    // 0.2*U/(2r) evaluated against this accumulator, so every change in the
    // kick envelope changed f and the shedding phase f*t jumped by
    // (delta f) * t - hundreds of cycles once t is large. The wake would have
    // been torn apart on every kick, and a CONSTANT kick override could never
    // have shown it. With the speed inside the integral the frequency becomes
    // a per-distance constant and the phase is continuous whatever the kick
    // does.
    a.x += dt * flow_speed * (1.0 + 0.55 * a.z);
    a.y += dt * turb_rate;

    // A compression front launched by HIT, and nudged along by the kick.
    // It travels faster than the stream, the way a pressure wave does, so it
    // overtakes the structure already in the section and steepens against it.
    if (a.w > 0.85 && b.z < 0.05) { b.y = 0.0; b.z = 1.0; }
    if (b.z > 0.001) {
        b.y += dt * flow_speed * 2.6;
        b.z *= pow(0.62, dt);
        if (b.y > 14.0) { b.z = 0.0; }
    }

    St[0] = a;
    St[1] = b;
}
