// 03 PIXEL SORT, part 1 — the field that gets sorted.
//
// A sort can only rearrange what it is given: a flat field sorts into a flat
// field, and a noisy one sorts into noise. What makes long clean streaks is
// CONTRAST in the brightness channel, with the hue carried separately so the
// streak runs through a gradient rather than through grey.
//
// HALF SCALE: _Resolution is the module's resolution, not this target's, so
// extents come from GetDimensions.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 res    = float2(W, H);
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;
    float2 p      = (uv - 0.5) * float2(aspect, 1.0);

    float t   = St[0].x;
    int   oct = (int)clamp(floor(field_detail), 1.0, 6.0);

    // Hue runs in bands along the wall; brightness is its own field. Keeping
    // them separate is what lets a sorted block sweep the whole gradient.
    float hue = fbm2D(float2(p.x * band_scale * 0.18 + t * 0.21, p.y * 0.7), 3);
    float lum = fbm2D(float2(p.x * band_scale, p.y * band_scale * 0.55) + float2(t * 0.3, 0.0), oct);

    lum = saturate((lum - 0.5) * contrast + 0.5);
    lum = pow(lum, 1.35);

    // A VALUE RAMP, not a single hue. The reference's shadows sit at about 317
    // degrees (magenta/crimson), its midtones near 338, and its highlights at 30
    // (amber-gold) running up into white. That hue-with-value shift IS the look:
    // tinting one hue by brightness, which is what I had, gives a flat red-orange
    // wall and loses every highlight. `hue` now only jitters the ramp position
    // slightly so the bands are not perfectly stratified.
    float v = saturate(lum * (0.88 + 0.24 * hue));
    float3 shadow = tint_a;                                  // magenta/crimson
    float3 mid    = lerp(tint_a, tint_b, 0.55);              // red
    float3 hi     = tint_b;                                  // amber
    float3 ramp   = (v < 0.5) ? lerp(shadow, mid, v * 2.0)
                              : lerp(mid, hi, (v - 0.5) * 2.0);
    // The top of the range goes to white: a sorted run's leading edge is the
    // brightest thing in the reference panel, and without it the sort has no
    // signature at all.
    ramp = lerp(ramp, float3(1.0, 0.97, 0.92), smoothstep(0.80, 1.0, v));

    // COVERAGE GATE. The ramp's dark end is a saturated magenta, so every pixel
    // of the field came out lit and the look covered 68% of the wall. The ramp
    // POSITION still uses the ungated v, so the hues are unchanged; what is gated
    // is how much light each pixel emits, which sends the bottom of the range to
    // black and leaves the sorted streaks and their white leading edges at full
    // strength. Cutting coverage, not gain: lowering field_gain instead would
    // have dimmed the streaks too and left a murky wall.
    float vis = saturate((v - floor_cut) / max(1.0 - floor_cut, 1e-3));
    float3 col = ramp * vis * field_gain;

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
