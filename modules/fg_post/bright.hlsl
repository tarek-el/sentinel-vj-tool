// CAMERA CHAIN, stage 1 of 4: what the glass scatters.
//
// Veiling glare is the big one. Light entering a lens does not all land where
// geometry says it should - some scatters off every air/glass boundary, off the
// barrel, off the sensor's own cover glass, and lands as a broad low-contrast
// wash around anything bright. It is the reason a photographed highlight has a
// presence in the frame and a rendered one just stops at its own edge.
//
// Film adds HALATION on top: light that makes it through the emulsion reflects
// off the back of the base and re-exposes the layers from behind. The red layer
// is deepest, so the halo is warm - the orange bloom around a practical lamp in
// any film frame. The show is already amber, so this sits naturally in it.
//
// This pass collects the light to be scattered. The weighting matters: glare is
// not a threshold effect. A real lens scatters a fixed FRACTION of everything,
// so the dim parts contribute too - they are simply swamped by the bright ones.
// A hard bright-pass gives the tell-tale "bloom switched on at 0.8" look, so
// here it is a smooth power curve with no knee at all.
//
// SCALED BUFFER: this writes at `scale`, so its extent is NOT _Resolution.
// Everything comes from GetDimensions. (knowledge/module-pipeline.md)

RWTexture2D<float4> OutputUAV : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 res = float2(W, H);
    float2 uv  = ((float2)pix + 0.5) / res;

    // Box-average the full-res source over this cell so nothing aliases into
    // the glare as the wall scrolls. Four taps inside the cell footprint.
    float2 t = 0.5 / res;
    float3 c = _Tex0.SampleLevel(LinearSampler, uv + float2(-t.x, -t.y), 0).rgb
             + _Tex0.SampleLevel(LinearSampler, uv + float2( t.x, -t.y), 0).rgb
             + _Tex0.SampleLevel(LinearSampler, uv + float2(-t.x,  t.y), 0).rgb
             + _Tex0.SampleLevel(LinearSampler, uv + float2( t.x,  t.y), 0).rgb;
    c *= 0.25;

    // Smooth response, no threshold. `glare_curve` above 1 biases the scatter
    // toward the highlights without ever introducing a hard cut-in.
    float lum = dot(c, float3(0.2126, 0.7152, 0.0722));
    float w   = pow(max(lum, 0.0), max(glare_curve, 0.1));

    // Halation is warm because the red layer sits deepest in the stack. Mixing
    // toward the tint rather than multiplying by it keeps a blue highlight from
    // losing its own colour entirely.
    float3 tint = float3(halation_r, halation_g, halation_b);
    float3 scat = lerp(c, lum * tint, saturate(halation));

    OutputUAV[pix] = float4(max(scat * w, 0.0), 1.0);
}
