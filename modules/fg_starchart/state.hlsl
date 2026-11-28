// Sky drift and the reticle's slew.
//
//   St[0] = (drift offset, reticle x, reticle y, hit envelope)
//   St[1] = (panel drift phase, slew index, target x, target y)
//   St[2] = (reticle vx, reticle vy, spare, spare)

RWStructuredBuffer<float4> St : register(u0);

float scHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);
    float4 a = St[0];
    float4 b = St[1];
    float4 v = St[2];

    a.w = max(saturate(hit), a.w * pow(0.25, dt));
    a.x += dt * drift * speed_mul;                 // the sky slides

    // A new lock every `slew_interval` bars, on the transport.
    float idx = floor(_Beat / 4.0 / max(slew_interval, 0.5));
    if (idx != b.y) {
        b.y = idx;
        // Drawn from the same hash the renderer uses for star positions, so
        // the reticle always lands on a star that is really there.
        b.z = 0.6 + scHash(idx * 7.31) * 11.8;
        b.w = 0.20 + scHash(idx * 3.17 + 5.0) * 0.60;
    }

    // A SPRING, not a lerp. A tracking head overshoots a little and settles,
    // and that small overshoot is most of what makes it read as a machine
    // aiming itself rather than a value being interpolated.
    //
    // BOTH axes carry their own velocity. The first version kept one
    // velocity and used it for x only, so y crept to its target with no
    // dynamics at all and the reticle moved along an odd curved path.
    float k = 11.0;
    float damp = 2.0 * sqrt(k) * 0.52;
    float2 pos = float2(a.y, a.z);
    float2 vel = float2(v.x, v.y);
    float2 acc = (float2(b.z, b.w) - pos) * k - vel * damp;

    pos += vel * dt + 0.5 * acc * dt * dt;
    vel += acc * dt;

    a.y = pos.x; a.z = pos.y;
    v.x = vel.x; v.y = vel.y;

    b.x = frac(b.x + dt * 0.041 * speed_mul);

    St[0] = a;
    St[1] = b;
    St[2] = v;
}
