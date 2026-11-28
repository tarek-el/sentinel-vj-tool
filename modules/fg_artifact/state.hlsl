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

    // The scan plane sweeps through and back, locked to the transport - and
    // NO TWO SWEEPS ARE THE SAME, which is the whole of this look's loop fix.
    //
    // It was a bare sine on the beat. A bare sine is exactly periodic, so the
    // plane retraced the same path every 4 * scan_rate beats: at the live
    // scan_rate of 11.891 and 120 BPM that is 47.56 beats, 23.78 s, and the
    // time audit measured the repeat at 23.8 s in two separate runs. The
    // arithmetic and the measurement agree to two decimal places, so there
    // was nothing else to look for.
    //
    // The TIMING stays locked to the transport - that was deliberate and it
    // still is. What changes is the GEOMETRY: the sweep's extent and its
    // centre drift on two slow accumulators that share no period with the
    // beat or with each other (57.8 s and 90.1 s), so each pass cuts a
    // different slice. The plane still arrives on the beat; it just never
    // arrives at the same place twice.
    //
    // b.x used to accumulate at 0.041 and WAS NEVER READ - dead code whose
    // 24.4 s period happened to sit right next to the real one, which is
    // exactly the kind of coincidence that sends you chasing the wrong term.
    // It is now the amplitude drift.
    b.x = frac(b.x + dt * 0.0173 * speed_mul);
    b.z = frac(b.z + dt * 0.0111 * speed_mul);
    float scanAmp = 0.78 + 0.22 * sin(6.2831853 * b.x);
    float scanCen = 0.10 * sin(6.2831853 * b.z);
    b.y = scanCen + scanAmp * sin(6.2831853 * _Beat / 4.0 / max(scan_rate, 1.0));

    St[0] = a;
    St[1] = b;
}
