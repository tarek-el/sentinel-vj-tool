// Orbital mechanics bookkeeping. One thread, once per cook.
//
// Slot layout:
//   St[0] = (spin turns, moon1 phase, moon2 phase, hit envelope)
//   St[1] = (drift phase, probe progress, kick ring age, kick ring amplitude)
//
// EVERY PHASE IS INTEGRATED and wrapped at a WHOLE TURN, so the wrap lands
// exactly on a period of every sine that reads it and nothing jumps. The flow
// field look had this wrong at first - a phase wrapped with frac() but read at
// 0.21 of a turn, which stepped the whole image twice a second.

#include "traj.hlsli"

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);
    float sp = speed_mul;

    float4 a = St[0];
    float4 b = St[1];

    // The hit: planet swells and the rings flash, released over about a bar.
    a.w = max(saturate(hit), a.w * pow(0.25, dt));

    // Spin is given in turns per minute, so the integration is in turns.
    a.x = frac(a.x + dt * sp * (spin / 60.0));

    // The two moons. 20 s and 45 s periods, as the brief asks.
    a.y = frac(a.y + dt * sp / 20.0);
    a.z = frac(a.z + dt * sp / 45.0);

    b.x = frac(b.x + dt * sp * 0.041);          // slow drift for the panel finish

    // The probe crosses the wall in 32 bars of the project transport. Reading
    // the transport rather than counting seconds means the fly-by arrives on a
    // musical boundary, which is the whole reason it is worth locking.
    if (probe_auto > 0.5) {
        float bars = _Beat / 4.0;
        b.y = frac(bars / 32.0);
    } else {
        b.y = saturate(probe_progress);
    }

    // The kick ring: one expanding circle, restarted on a rising kick.
    float k = saturate(kick * audio_depth);
    if (k > 0.45 && b.w < 0.25) {
        b.z = 0.0;            // age
        b.w = 1.0;            // amplitude
    }
    b.z += dt * sp * 1.6;
    b.w *= pow(0.12, dt);

    // ---- derived facts the readouts and the red marker need ---------------
    //
    // Computed HERE, in the one thread that runs once a cook, rather than in
    // the draw pass where it would be recomputed 2.4 million times for the
    // same answer. The closest approach is a search along the curve; at 64
    // samples it is free here and would be ruinous per pixel.
    float2 pc = float2(planet_x, 0.5);

    float bestX = TJ_X0, bestD = 1e9;
    [loop] for (int i = 0; i <= 64; ++i) {
        float x = lerp(TJ_X0, TJ_X1, (float)i / 64.0);
        float2 q = float2(x, trajY(x));
        float  d = length(q - pc);
        if (d < bestD) { bestD = d; bestX = x; }
    }

    float2 pp = trajPoint(b.y);
    float  prange = length(pp - pc);

    // Speed along the path: the probe covers TJ_X1 - TJ_X0 in x over 32 bars,
    // and the curve's slope turns that into a real speed in screen heights per
    // second. At 120 BPM, 32 bars is 64 s.
    float barsPerSec = max(_Tempo, 1.0) / 60.0 / 4.0;
    float dxdt = (TJ_X1 - TJ_X0) * barsPerSec / 32.0 * sp;
    float sl   = trajSlope(pp.x);
    float vel  = dxdt * sqrt(1.0 + sl * sl);

    St[2] = float4(bestX, bestD, prange, vel);

    // ---- the telemetry log -----------------------------------------------
    // Sixteen real range samples, newest first, pushed every 0.4 s. This is
    // what the scrolling column on the left actually prints, so the numbers
    // going past belong to the probe the diagram is drawing.
    float4 g2 = St[4];
    g2.x += dt;
    if (g2.x >= 0.40) {
        g2.x = 0.0;
        // Shift the ring down one and write the newest at the head.
        [unroll] for (int q = 15; q > 0; --q) {
            uint dstI = 8u + (uint)(q >> 2);
            uint srcI = 8u + (uint)((q - 1) >> 2);
            float4 dv = St[dstI];
            float4 sv = St[srcI];
            float val = sv[(q - 1) & 3];
            dv[q & 3] = val;
            St[dstI] = dv;
        }
        float4 h0 = St[8];
        h0.x = prange;
        St[8] = h0;
        g2.y += 1.0;                      // how many samples have been logged
    }
    St[4] = g2;

    // ---- the tear ---------------------------------------------------------
    // Fires on a kick and decays fast, so the frame breaks for a few frames
    // on the beat rather than shimmering continuously.
    float4 g3 = St[5];
    float kk = saturate(kick * audio_depth);
    if (kk > 0.5 && g3.y < 0.2) { g3.x += 1.0; g3.y = 1.0; }
    g3.y *= pow(0.004, dt);
    St[5] = g3;
    St[3] = float4(pp.x, pp.y, sl, 0.0);

    St[0] = a;
    St[1] = b;
}
