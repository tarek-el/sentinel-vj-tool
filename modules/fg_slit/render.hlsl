// 07 LIGHT SLIT IN FOG.
//
// REBUILT against the look book. The first version was a hard-edged wedge
// raking across the wall from an aperture. The book's panel is not that at all:
// it is a single bright vertical slit, seen face on, glowing into a soft grey
// fog that fills the whole 26 m. So this is a LINE SOURCE, and the physics that
// matters is a line source's falloff rather than an aperture's shadow edges.
//
// The distance used is the distance to the SEGMENT, not to a point and not to an
// infinite line. That is what gives the field its shape for free: directly
// across from the slit the falloff is the line's, and past the ends it rounds
// off into a point source's, which is exactly how a real strip of light behaves
// and is why the glow tapers at the top and bottom of the wall instead of
// running off the edges in a band.
//
// Fog is three octaves stretched hard along the wall, drifting on two
// incommensurate rates. It MULTIPLIES the illumination rather than being added
// to it: fog is only visible where there is light to scatter, which is what
// keeps the far end of the wall dark instead of grey.

#include "../_shared/fg_venue.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res    = _Resolution.xy;
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    // One unit is the wall height, so every distance below reads as a fraction
    // of the real 2 m.
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    p.y = -p.y;

    float t  = St[0].x;
    float t2 = St[0].y;

    // Slit X is now the CENTRE the slit travels about, not a fixed post.
    // The excursion is scaled by `traverse`; at 0 the look is exactly the
    // fixed-slit version it used to be, so the old framing is one slider
    // away. Two incommensurate terms, so the path is a wander rather than a
    // pendulum - a pendulum would simply trade a still image for a metronome.
    float4 tphase = St[0];
    float travel = 0.62 * sin(6.2831853 * tphase.z)
                 + 0.38 * sin(6.2831853 * tphase.w + 1.7);
    float slitX = (saturate(slit_x + traverse * travel * 0.5) - 0.5) * aspect;
    float halfH = slit_height * 0.5;

    // ---- distance to the slit, as a segment -------------------------------
    float dx = p.x - slitX;
    float dy = max(abs(p.y) - halfH, 0.0);      // zero while level with the slit
    float r  = sqrt(dx * dx + dy * dy);

    // ---- the fog ----------------------------------------------------------
    // Stretched 12:1 along the wall: on a 13:1 panel round cells read as
    // sparkle, stretched ones read as air.
    // 5:1, not 12:1. Hard stretching turned the fog into horizontal banding;
    // the look book's fog has masses in it a few metres across, which needs the
    // cells to be closer to round than the other looks want.
    float2 fq  = float2(p.x * fog_scale * 0.20 + t * 0.35, p.y * fog_scale + t2 * 0.22);
    float  fog = 0.55 + 0.80 * fbm2D(fq, 3);
    // A second, much slower and larger layer, so the fog has masses in it rather
    // than one uniform grain.
    float  fog2 = 0.70 + 0.60 * fbm2D(fq * 0.28 - float2(t * 0.11, 0.0), 2);
    fog *= fog2;

    float dens = fog_density * (1.0 + bass_fog * bass);

    // ---- illumination ------------------------------------------------------
    // Near field falls off fast, far field slowly: two terms, because a strip of
    // light in haze has both a bright core region and a long reach, and a single
    // exponential cannot be both.
    float reach = max(glow_reach, 0.02);
    float near_ = exp(-r / (reach * 0.22));
    float far_  = exp(-r / reach);

    // SCALED DOWN HARD. Unscaled this peaks at 1.75 beside the slit and stays
    // above 1.0 for about 56 cm either side, which is a blown metre-wide column -
    // the slit's own hairline then has nothing to stand out against, and no
    // narrowing of slit_width can fix it because the clipping is the FOG, not the
    // core. Peaking around 0.38 leaves the whole top of the range to the slit.
    float illum = (near_ * 0.45 + far_) * 0.26 * exp(-r * dens * 0.35);

    // Fog multiplies the light rather than adding to it: there is nothing to see
    // in fog that nothing is lighting.
    float3 col = light_color * illum * fog * wedge_gain
               * (1.0 + kick_pop * kick * exp(-r * 1.4));

    // ---- the slit itself ---------------------------------------------------
    // A hard, bright vertical line. You are looking straight into the gap, so it
    // clips - and at 5616 px across, slit_width 0.012 is about 3 px of core.
    float core = exp(-pow(dx / max(slit_width, 1e-4), 2.0))
               * (1.0 - smoothstep(halfH * 0.90, halfH * 1.02, abs(p.y)));
    col += light_color * core * slit_gain * (1.0 + kick_pop * kick);

    // ---- dust in the beam --------------------------------------------------
    // Discrete motes catching the light. The reference carries hundreds of them
    // and they are the single most visible thing my version was missing: fog
    // alone is a gradient, and it is the specks that say the air has something
    // IN it. Gated by the illumination, so they only exist where there is light
    // to catch - a speck in the dark end would be a dead pixel.
    if (motes > 0.001) {
        float cell = max(mote_px, 1.0);
        float2 gq = floor(uv * res / cell);
        float h1 = frac(sin(dot(gq, float2(12.9898, 78.233))) * 43758.5453);
        float h2 = frac(sin(dot(gq, float2(39.3468, 11.135))) * 24634.6345);
        // Sparse: only a small fraction of cells hold a mote at all.
        if (h1 < mote_density) {
            // Slow vertical drift, so they hang and rise rather than flicker.
            float tw = 0.55 + 0.45 * sin(t2 * 2.1 + h2 * 6.2831);
            col += light_color * tw * motes * saturate(illum * 3.0);
        }
    }

    // ---- ambient -----------------------------------------------------------
    // Fog lit by the room rather than by the slit, so the dark end of the wall
    // is still air and not a hole. Deliberately tiny.
    col += light_color * ambient * fog * 0.5;

    // The DJ stands in front of part of this wall. This look measured 3x to
    // 5x its own average brightness inside that rectangle, so the level is
    // taken down there with a soft falloff. See _shared/fg_venue.hlsli for
    // the zone, the measurement and why the edges must be soft.
    col *= fgVenueSightline(uv, res, dj_dim);

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
