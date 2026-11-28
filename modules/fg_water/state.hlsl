// Phase, hit and the per-tube flash envelopes. One thread, once per cook.
//
// Everything here is integrated against _DeltaTime rather than counted per
// cook, because this Module cooks at whatever rate the GPU allows and a fixed
// per-cook decay would empty in milliseconds on a fast machine and crawl on a
// slow one.

#include "tubes.hlsli"

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);

    // ---- globals ---------------------------------------------------------
    float4 g = St[0];

    // Swell phase. Advected in world Z, so it is a distance, not a screen
    // offset, and the perspective makes the far ripples slow on their own.
    g.x += dt * speed_mul * ripple_speed;
    g.x = frac(g.x / 4096.0) * 4096.0;          // keep float precision usable

    // Gust envelope. `hit` is a momentary from the desk; this holds and
    // releases it over about a bar so a tap gives a swell rather than a click.
    float target = saturate(hit);
    g.y = max(target, g.y * pow(0.30, dt));

    // A slow secondary clock for the sheen's own drift, deliberately
    // incommensurate with the swell so the two never beat into one period.
    g.z += dt * speed_mul * 0.137;
    g.z = frac(g.z / 4096.0) * 4096.0;

    St[0] = g;

    // ---- per tube --------------------------------------------------------
    int n = (int)clamp(floor(tube_count), 1.0, 16.0);

    for (int i = 0; i < 16; ++i) {
        float4 t = St[1 + i];

        float lvl = 0.0;
        int lane = TUBE_LANE[i];
        if (lane == 0) lvl = kick;
        else if (lane == 1) lvl = snare;

        // Envelope follower: snap up to the band, fall away smoothly. The
        // band outputs are already envelopes, so this only adds the tail that
        // makes a tube read as a lamp with thermal lag rather than a gate.
        float e = max(lvl, t.y * pow(0.08, dt));

        t.x = TUBE_X[i];
        t.y = e;
        t.z = (i < n) ? 1.0 : 0.0;              // live flag
        t.w = TUBE_W[i];

        St[1 + i] = t;
    }
}
