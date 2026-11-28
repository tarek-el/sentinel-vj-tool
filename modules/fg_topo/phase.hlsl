// Terrain drift and sweep position. One thread.
//
// The sweep is an accumulator, not `_Time * speed`: changing Scan Speed mid-set
// has to continue from where the bar is, or the sweep jumps across the wall.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    float dt = max(_DeltaTime, 0.0) * speed_mul;

    s.x += dt * drift;                                          // terrain creep

    // THE SWEEP RATE WANDERS, so the bar is not a metronome.
    //
    // This was a constant rate, and a constant rate across a wrapping
    // coordinate is a metronome by construction: at the live Scan Speed of
    // 0.623 wall-widths per second the bar crossed and re-entered every
    // 1/0.623 = 1.605 s, which is exactly the 1.6 s repeat the time audit
    // measured and the worst loop in the show.
    //
    // Scan Speed is the operator's value and is left alone - it is still the
    // MEAN rate, so the control means what it meant. What changes is that
    // successive passes take different times, between about 0.6 and 1.6 of
    // the nominal, so no two crossings are the same length and there is no
    // period to lock onto. The modulator has its own slow accumulator at a
    // rate that shares no common period with the sweep.
    s.z = frac(s.z + dt * 0.0413);
    float m = 6.2831853 * s.z;
    float rateMod = 1.0 + 0.42 * sin(m) + 0.26 * sin(m * 2.17 + 1.1);

    s.y += dt * scan_speed * rateMod;                           // wall widths

    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y);                              // wraps every pass across
    St[0] = s;
}
