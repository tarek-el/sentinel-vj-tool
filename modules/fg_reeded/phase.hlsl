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
    a.x += dt * swing_speed;                 // pools wandering about their homes
    a.y += dt * travel;                      // pools travelling ALONG the wall
    a.z += dt * pane_slide;                  // the pane itself sliding
    a.w += dt * chase_speed;                 // the chase running down the flutes

    float4 b = St[1];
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
