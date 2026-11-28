// Flight distance, scan phase, the highlighted profile row and the hit.
//
//   St[0] = (flight distance, scan phase, profile row, hit envelope)
//   St[1] = (drift phase, previous snare count, spare, spare)

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);
    float4 a = St[0];
    float4 b = St[1];

    // The highlighted profile starts partway back, not on the nearest row.
    // On row 0 it is the lower boundary of the whole drawing and reads as a
    // baseline rather than as one contour picked out of the set.
    if (b.z < 0.5) { a.z = 10.0; b.z = 1.0; }

    a.w = max(saturate(hit), a.w * pow(0.25, dt));

    // FLIGHT IS AN INTEGRATED DISTANCE, never time x speed: the speed is on a
    // desk fader and on the master, and time*rate would jump the whole
    // landscape the instant either moved.
    a.x += dt * flight_speed * speed_mul * (1.0 + 1.6 * a.w);

    // THE SURFACE MOVES ON ITS OWN CLOCK.
    //
    // With one motion, everything in the frame rushed at the flight rate and
    // the whole landscape read as noise streaming past. Real terrain seen
    // from a moving vehicle has TWO motions that do not match: the ground
    // going by, and the weather or swell crossing it. Separating them is
    // what lets the flight be fast without the picture turning to hash -
    // and it means the frame never repeats, because two drifts at unrelated
    // rates do not come back into phase.
    //
    // Integrated, not time x speed, for the same reason flight is.
    float4 c = St[2];
    c.x += dt * wave_speed * speed_mul * 0.37;      // across the view
    c.y += dt * wave_speed * speed_mul * 0.11;      // and a slow one along it
    St[2] = c;

    // The scan line is locked to the transport, so it crosses the wall in a
    // whole number of bars and arrives on the music.
    a.y = frac(_Beat / 4.0 / max(scan_rate, 0.1));

    // The highlighted profile steps one row forward per snare - a counter, so
    // one drum is exactly one step.
    if (snare_count != b.y && snare_count > 0.0) {
        a.z = fmod(a.z + 1.0, 50.0);
        b.y = snare_count;
    }

    b.x = frac(b.x + dt * 0.041 * speed_mul);

    St[0] = a;
    St[1] = b;
}
