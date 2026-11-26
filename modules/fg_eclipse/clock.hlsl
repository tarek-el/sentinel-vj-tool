// The run clock. One thread.
//
// A phase accumulator rather than `_Time * speed`, so changing Run Speed mid-set
// bends the rest of the run instead of teleporting it.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    float clock     = s.x;
    float prevReset = s.y;
    float held      = s.z;
    float texClock  = s.w;   // surface/corona texture clock

    // Edge, not level: holding Restart down should not pin the clock at zero.
    if (restart > 0.5 && prevReset <= 0.5) { clock = 0.0; held = 0.0; }

    if (play > 0) clock += (max(_DeltaTime, 0.0) * speed_mul);

    // After totality the run HOLDS - the corona keeps breathing but the discs
    // stop. Clamping the clock is what makes the hold a real state rather than
    // the discs drifting apart again.
    // Run Length IS the end of the run. Every phase inside it is a fraction of
    // this, so setting the duration rescales the whole eclipse.
    // Always runs: the corona breathes through the hold.
    texClock += (max(_DeltaTime, 0.0) * speed_mul);
    texClock = frac(texClock / 1000.0) * 1000.0;

    float tEnd = max(run_seconds, 0.1);
    if (clock >= tEnd) { clock = tEnd; held = 1.0; }

    St[0] = float4(clock, restart, held, texClock);
}
