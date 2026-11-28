// 28 ARC - build the next afterglow. Half resolution.
//
// Reads this cook's finished image and the PREVIOUS cook's trail (buffer:glow
// is written only by the store pass below, so this reader sees last cook's
// contents), and blends the two. The decay is per SECOND and converted with
// _DeltaTime, not a per-frame constant: a per-frame decay makes the trail
// length depend on the frame rate, so the look would be one thing in the
// editor and another on the wall.
//
// SCALED BUFFER: extent from GetDimensions, never _Resolution.

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 uv = ((float2)pix + 0.5) / float2(W, H);

    float dt = clamp(_DeltaTime, 0.0, 0.1) * speed_mul;
    float keep = exp(-max(trail_decay, 0.01) * dt);

    float3 fresh = _Tex0.SampleLevel(LinearSampler, uv, 0).rgb;
    float3 old   = _Tex1.SampleLevel(LinearSampler, uv, 0).rgb;

    // The trail takes the BRIGHTER of the decayed old value and a fraction of
    // the new frame, rather than summing them. Summing a feedback buffer with
    // its own source is a geometric series: with any decay slow enough to see
    // a trail, a channel that sits still blows the buffer to white.
    float3 next = max(old * keep, fresh * 0.55);

    OutputUAV[pix] = float4(next, 1.0);
}
