// 04 TOPO SCAN.
//
// Contour lines over drifting terrain, lit by a survey sweep.
//
// The line width comes from the TERRAIN'S GRADIENT. A contour is the set where
// elevation hits a multiple of the step, and how wide that set is on screen
// depends on how fast elevation changes there: steep ground crowds the lines,
// flat ground spreads them. Dividing the distance-to-contour by |grad h| turns
// an elevation distance into a screen distance, so every line lands the same
// couple of pixels wide. Thresholding frac(h/step) without it is what makes a
// contour plot look like a shader rather than a map.
//
// Compute shaders have no quad derivatives - fwidth() does not exist here - so
// the gradient is two explicit extra samples of the height field.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

// The terrain. Stretched horizontally so the landforms draw out along a 13:1
// wall instead of churning in a narrow band.
float terrain(float2 q, float t, int oct) {
    float2 w = float2(q.x * terrain_aniso, q.y) * terrain_scale;
    // A SMALL residual pan only. Panning a 2D field is the wrong motion for
    // terrain: the landforms slide past like a map being dragged, and on a 26 m
    // wall that reads as a texture scrolling rather than ground evolving.
    w += float2(t * 0.04, t * 0.012);
    // THE THIRD AXIS. The field is sampled as a 3D noise and the Z coordinate is
    // what advances with time, so the terrain MORPHS IN PLACE - hills rise and
    // subside where they stand instead of travelling. Same cost, completely
    // different motion: it is the difference between flying over a landscape and
    // watching one form.
    float z = t * evolve;
    // DOMAIN WARP. Plain fbm with many octaves gives wiggly mush once the
    // contour step is small; the reference's landforms are large, smooth and
    // rounded, with lines sparse on the flats and bunched on the slopes. Warping
    // the lookup with a low-frequency field bends big smooth shapes into each
    // other, which is what produces that distribution from few octaves.
    // The warp travels through Z too, at its own slower rate, so the big shapes
    // bend into each other over time instead of the warp being a fixed distortion
    // that the terrain slides through.
    // fbm3D returns about -1..1, where fbm2D returns 0..1 - hence the halving
    // here (to match the old centred warp) and the remap on the return.
    float2 warp = float2(fbm3D(float3(w * 0.45 + 11.3, z * 0.55), 2),
                         fbm3D(float3(w * 0.45 + 47.1, z * 0.55 + 19.0), 2)) * 0.5;
    w += warp * warp_amount * 2.6;
    return fbm3D(float3(w, z), oct) * 0.5 + 0.5;
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res    = _Resolution.xy;
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    float2 p = (uv - 0.5) * float2(aspect, 1.0);

    float t    = St[0].x;
    float scan = St[0].y;
    int   oct  = (int)clamp(floor(octaves), 1.0, 6.0);

    float amp = relief * (1.0 + bass_relief * bass);

    // Height, and its gradient by central differences. One pixel in wall units
    // is the natural step: smaller and the difference is numerical noise.
    float e  = 1.0 / res.y;
    float h  = terrain(p, t, oct) * amp;
    float hx = (terrain(p + float2(e, 0.0), t, oct) - terrain(p - float2(e, 0.0), t, oct)) * amp;
    float hy = (terrain(p + float2(0.0, e), t, oct) - terrain(p - float2(0.0, e), t, oct)) * amp;
    // Per wall-unit, hence the 2e.
    float2 grad = float2(hx, hy) / (2.0 * e);
    float  gl   = max(length(grad), 1e-4);

    // ---- contours ----------------------------------------------------------
    float step_ = max(contour_step, 1e-3);
    int   every = (int)clamp(floor(index_every), 2.0, 10.0);

    float band  = h / step_;
    float level = floor(band + 0.5);
    // Elevation distance to the nearest contour, converted to a SCREEN distance
    // by the gradient. This division is the whole technique.
    float dElev = abs(band - level) * step_;
    float dPix  = (dElev / gl) * res.y;

    bool  isIndex = (((int)abs(level)) % every) == 0;
    float wPix    = max(line_weight, 0.3) * (isIndex ? index_weight : 1.0);

    float ink = 1.0 - smoothstep(wPix * 0.5, wPix * 0.5 + 1.0, dPix);
    // Index contours also carry more weight in VALUE, as they do in ink.
    ink *= isIndex ? 1.0 : 0.72;

    // ---- the sweep ---------------------------------------------------------
    // OFF BY DEFAULT. The client's reference panel has no scan bar at all - the
    // whole chart is simply drawn - so the sweep ships disabled and survives
    // only as an optional cue. Scan Speed 0 and Ahead Level 1.0 is the reference
    // reading; raise Sweep Gain to bring the bar back.
    float xw   = uv.x;
    float back = frac(scan - xw + 1.0);
    float bar  = 1.0 - smoothstep(0.0, max(scan_width, 1e-4), back);
    float tail = exp(-back / max(trail, 1e-3));
    float lit  = saturate(ahead + (1.0 - ahead) * tail);

    // ---- ground --------------------------------------------------------------
    // Mottled, not flat. The reference's navy has slow tonal variation across it
    // and darkens toward the top and bottom edges; a flat fill is what made the
    // first version read as lines floating on a colour rather than as ink on a
    // chart.
    float mott = 0.72 + 0.56 * fbm2D(p * 0.55 + float2(t * 0.05, 0.0), 3);
    float edgeFade = 1.0 - 0.55 * pow(abs(uv.y - 0.5) * 2.0, 2.2);
    float3 col = ground_color * mott * edgeFade;

    // Minor contours in blue, index contours in amber: on a chart the index
    // lines carry the numbers, so they are drawn in a different ink, not merely
    // a heavier one.
    float3 inkCol = isIndex ? index_color : contour_color;

    // Each line carries a glow. At 4.63 mm pitch a hairline alone is a row of
    // lit diodes; the glow is what gives it a presence on the wall, and the
    // reference's amber index lines plainly bloom.
    float glowPx = wPix * (isIndex ? 5.0 : 3.0);
    float lineGlow = exp(-dPix / max(glowPx, 1e-4)) * (isIndex ? 0.55 : 0.30);

    col += inkCol * (ink + lineGlow) * lit;
    col += scan_color * bar * sweep_gain * (0.55 + kick_sweep * kick);

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
