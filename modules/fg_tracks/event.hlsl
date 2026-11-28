// One thread per track: write the records for the current event.
//
// Seeded by the EVENT NUMBER, so every event is a different collision and
// the same event always regenerates identically - which matters because the
// draw pass runs after this one and must agree with it.

RWStructuredBuffer<float4> Trk : register(u0);
StructuredBuffer<float4>   St  : register(t1);

float evHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

[numthreads(64, 1, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint i = DTid.x;
    if (i >= 64u) return;

    float ev = St[0].x;
    float n  = St[1].y;

    float s1 = evHash(ev * 7.13 + (float)i * 1.77);
    float s2 = evHash(ev * 3.31 + (float)i * 5.21 + 11.0);
    float s3 = evHash(ev * 9.77 + (float)i * 2.13 + 31.0);

    // Momentum on a heavy-tailed draw: most tracks are soft and curl, a few
    // are stiff and run the length of the detector. That ratio is what makes
    // an event read as an event.
    // A floor under the momentum. Without one the softest tracks bend so
    // hard they leave the frame within two screen heights and the right half
    // of a 26 m wall is empty, where the reference carries tracks the whole
    // way across.
    float mom = 0.22 + 2.4 * pow(s1, 3.0);

    // Slope out of the vertex, signed, within the fan.
    float sl = (s2 - 0.5) * 2.0 * spread;

    float charge = (s3 < 0.5) ? -1.0 : 1.0;

    // Two stiff tracks per event are the cyan pair in the reference.
    float kind = (i < 2u) ? 1.0 : 0.0;
    if (kind > 0.5) { mom = 6.0; sl = (s2 - 0.5) * 0.09; }

    float live = (float)i < n ? 1.0 : 0.0;

    Trk[i] = float4(sl, mom * charge, kind, live);
}
