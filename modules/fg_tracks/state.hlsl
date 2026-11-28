// Event clock.
//   St[0] = (event number, age in seconds, hit envelope, previous kick count)
//   St[1] = (drift phase, tracks this event, spare, spare)

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);
    float4 a = St[0];
    float4 b = St[1];

    a.z = max(saturate(hit), a.z * pow(0.25, dt));
    a.y += dt * speed_mul;

    // A NEW EVENT ON THE KICK COUNTER. A counter edge cannot fire twice on
    // one drum the way an envelope threshold does, and a detector that
    // retriggered mid-readout would be nonsense.
    // ONE EVENT PER BAR, not per kick. The drawing front takes 0.4 s to
    // cross the wall and the afterglow runs for seconds; firing on every
    // kick at 132 BPM restarts it every 0.45 s, so the sweep never finishes
    // and the wall shows a permanent half-drawn event. Dividing by four
    // gives the front time to arrive and the glow time to be seen.
    float bar = floor(kick_count / 4.0);
    bool fire = (bar != a.w && kick_count > 0.0);
    a.w = bar;

    // The hit forces one immediately, at three times the multiplicity.
    if (a.z > 0.85 && a.y > 0.12) fire = true;

    if (fire) {
        a.x += 1.0;
        a.y  = 0.0;
        b.y  = clamp(multiplicity * (1.0 + 2.0 * step(0.85, a.z)), 4.0, 64.0);
    }
    if (b.y < 1.0) b.y = multiplicity;

    b.x = frac(b.x + dt * 0.041 * speed_mul);

    St[0] = a;
    St[1] = b;
}
