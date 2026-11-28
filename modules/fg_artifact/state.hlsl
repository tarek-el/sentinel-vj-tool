// Rotation, scan and the hit.
//   St[0] = (spin turns, inner turns, core turns, hit envelope)
//   St[1] = (drift phase, scan position -1..1, spare, spare)

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);
    float4 a = St[0];
    float4 b = St[1];

    a.w = max(saturate(hit), a.w * pow(0.25, dt));

    // EVERY AXIS GETS ITS OWN WRAPPED PHASE.
    //
    // The first version kept one phase and derived the second axis as
    // phase * 0.41. frac() wraps the phase at a whole turn, which is
    // invisible for the axis that uses it directly - but 0.41 of a turn is
    // not a whole turn, so every wrap snapped the solid back to a different
    // orientation. That is the reset: roughly once a minute the artifact
    // jumped. Independent accumulators, each wrapped at 1.0, rotate for ever
    // without ever discontinuing.
    float rate = spin / 60.0 * speed_mul;
    a.x = frac(a.x + dt * rate);                 // yaw
    a.y = frac(a.y + dt * rate * 0.41);          // pitch, its own phase
    a.z = frac(a.z + dt * rate * 3.4);           // the core spins fast

    float4 v2 = St[2];
    v2.x = frac(v2.x - dt * rate * 0.63);        // inner solid, counter-rotating
    v2.y = frac(v2.y - dt * rate * 0.50);        // inner pitch
    v2.z = frac(v2.z + dt * rate * 2.1);         // core pitch
    St[2] = v2;

    // The scan plane sweeps through and back, locked to the transport.
    b.y = sin(6.2831853 * _Beat / 4.0 / max(scan_rate, 1.0));
    b.x = frac(b.x + dt * 0.041 * speed_mul);

    St[0] = a;
    St[1] = b;
}
