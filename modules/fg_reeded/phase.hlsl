// Motion clocks. One thread.
//
// SIX independent clocks, because the look has six independent motions and a
// shared one would lock them into a single rhythm. Each is an accumulator -
// `phase += rate * dt`, never `_Time * rate` - so changing any rate mid-set
// bends that motion from where it currently is instead of teleporting it, which
// matters for every one of these: a pool that jumps, a pane that snaps, or a
// chase that restarts are all visible failures on a 26 m wall.
//
// Two elements of the buffer, four floats each:
//
//   St[0] = (wander, travel, pane slide, chase)
//   St[1] = (breathe, ripple, -, -)

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float dt = (max(_DeltaTime, 0.0) * speed_mul);

    float4 a = St[0];

    float4 b = St[1];
    a.x += dt * swing_speed;                 // pools wandering about their homes
    a.y += dt * travel;                      // pools travelling ALONG the wall
    a.z += dt * pane_slide;                  // the pane itself sliding
    // THE CHASE RATE WANDERS, so it is not a metronome.
    //
    // `travel` and `pane_slide` are both at 0 live, so the chase is the only
    // wrapping motion this look has, and a constant rate across a wrapping
    // coordinate repeats by construction: at chase_speed 0.65 it came round
    // every 1/0.65 = 1.538 s, and three of those is 4.6 s - exactly the
    // repeat the time audit measured. The audit found the third multiple
    // because that is where its detector happened to look; the fundamental
    // was always 1.5 s.
    //
    // chase_speed stays the operator's control and is still the MEAN rate.
    // Its own slow modulator shares no common period with it, so successive
    // passes down the flutes take different lengths of time.
    // TWO ACCUMULATORS, for the reason set out in fg_topo/phase.hlsl: one
    // wrapped phase read at 1x and 2.31x gives the modulator the period of
    // its own accumulator. 1/0.0371 is 27.0 s and the look measured exactly
    // a 27.0 s repeat afterwards - my own modulator, not the look.
    b.z = frac(b.z + dt * 0.0371);
    b.w = frac(b.w + dt * 0.0214);
    a.w += dt * chase_speed * (1.0 + 0.40 * sin(6.2831853 * b.z)
                                   + 0.24 * sin(6.2831853 * b.w + 0.7));

    b.x += dt * breathe_rate;                // the lens breathing in and out
    b.y += dt * ripple_speed;                // a wave running through the glass

    // Wrapped well away from the precision cliff a long set would otherwise hit.
    a.x = frac(a.x / 1000.0) * 1000.0;
    a.y = frac(a.y);                         // in wall widths, so wrap at 1
    a.z = frac(a.z);                         // likewise
    a.w = frac(a.w);                         // likewise
    b.x = frac(b.x / 1000.0) * 1000.0;
    b.y = frac(b.y / 1000.0) * 1000.0;

    St[0] = a;
    St[1] = b;
}
