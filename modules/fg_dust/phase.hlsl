// Wind and gust accumulators. One thread.
//
// Two separate clocks: the dust travels, and the gust front travels. Both are
// accumulators so that changing Wind Speed or Gust Rate mid-set continues from
// where the storm is rather than teleporting it.

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 s = St[0];
    s.x += (max(_DeltaTime, 0.0) * speed_mul) * speed;        // wind
    s.y += (max(_DeltaTime, 0.0) * speed_mul) * gust_rate;    // gust front, in wall widths
    s.x = frac(s.x / 1000.0) * 1000.0;
    s.y = frac(s.y);
    St[0] = s;
}
