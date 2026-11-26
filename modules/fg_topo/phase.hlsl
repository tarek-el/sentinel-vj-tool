// Terrain drift and sweep position. One thread.
//
// The sweep is an accumulator, not `_Time * speed`: changing Scan Speed mid-set
// has to continue from where the bar is, or the sweep jumps across the wall.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    s.x += (max(_DeltaTime, 0.0) * speed_mul) * drift;          // terrain creep
    s.y += (max(_DeltaTime, 0.0) * speed_mul) * scan_speed;     // sweep, in wall widths
    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y);                              // wraps every pass across
    St[0] = s;
}
