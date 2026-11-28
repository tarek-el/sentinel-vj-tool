// 29 FOCAL - clocks. One thread.
//
// St[0] = (elapsed, kick envelope, hit envelope, focus travel phase in turns)

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1) * speed_mul;

    float4 a = St[0];

    float kickE = saturate(kick) * audio_depth;
    a.y = max(kickE, a.y * pow(0.14, dt));
    a.z = max(saturate(hit), a.z * pow(0.25, dt));

    a.x += dt;

    // The focus phase. Wrapped at a whole turn so the wrap is exactly
    // continuous, and slow: a rack focus that hurries is a zoom.
    a.w = frac(a.w + dt * focus_rate);

    St[0] = a;
}
