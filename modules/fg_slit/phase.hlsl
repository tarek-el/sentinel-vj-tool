// Fog drift accumulator. One thread.
//
// `phase += rate * dt` rather than `_Time * rate`, so moving Fog Drift mid-set
// bends the motion from where it is instead of teleporting the fog.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    s.x += (max(_DeltaTime, 0.0) * speed_mul) * fog_drift;
    s.y += (max(_DeltaTime, 0.0) * speed_mul) * fog_drift * 0.43;   // incommensurate second rate
    // THE SLIT TRAVELS. Two slow accumulators, not one, for the same reason
    // every other wandering rate in this project uses two: one wrapped phase
    // read at two multiples gives the motion the period of its own
    // accumulator.
    //
    // This look measured novelty 0.0010 and a frame-to-frame motion of
    // 0.00055 - the second-lowest in the show and effectively a still. The
    // cause was not drift and not a bug: the slit was authored at a FIXED
    // x, so the wedge it throws is a fixed wedge, and a fixed wedge on a
    // 26 m wall is a painting. Its own description promises "the hard-edged
    // wedge of light it throws across the 26 m" - across being the word the
    // build never delivered.
    //
    // 0.0197 and 0.0129 turns per second are 50.8 s and 77.5 s, incommensurate
    // with each other and far longer than the one-minute bar, so the slit
    // never retraces a path inside a set.
    s.z = frac(s.z + (max(_DeltaTime, 0.0) * speed_mul) * 0.0197);
    s.w = frac(s.w + (max(_DeltaTime, 0.0) * speed_mul) * 0.0129);

    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y / 1000.0) * 1000.0;
    St[0] = s;
}
