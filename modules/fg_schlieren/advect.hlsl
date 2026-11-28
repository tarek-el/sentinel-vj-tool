// 27 SCHLIEREN - the simulation. Semi-Lagrangian advection of the seeded
// density through the working section.
//
// Reads the PREVIOUS cook's field (this pass is declared above the only
// writer of buffer:dens, which is the pipeline's feedback contract) and
// writes the new one to buffer:work, which the store pass commits.
//
// SCALED BUFFER: this runs at half resolution, so every extent comes from
// GetDimensions and never from _Resolution.

#include "fg_tunnel.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t2);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    float2 res = float2(W, H);
    float2 uv  = ((float2)pix + 0.5) / res;

    // Working-section coordinates. Derived from the buffer's OWN extent, so
    // the half-scale sim and the full-resolution image agree about where a
    // body is to within a texel.
    float2 p = float2(uv.x * FG_TUN_ASPECT, uv.y - 0.5);

    float flowT = St[0].x;
    float eddyT = St[0].y;
    float kickE = St[0].z;
    float frontX = St[1].y;
    float frontS = St[1].z;

    int   nb = (int)round(clamp(bodies, 0.0, (float)FG_TUN_MAXBODY));
    float U  = flow_speed * (1.0 + 0.55 * kickE);

    float2 v = fgtVelocity(p, eddyT, flowT, U, turbulence, turb_scale, nb, body_size, shedding);

    // Semi-Lagrangian step: look back along the velocity and take what was
    // there. Unconditionally stable, which matters because _DeltaTime is not
    // ours to control and a forward step would blow up on a long frame.
    float dt = clamp(_DeltaTime, 0.0, 0.1) * speed_mul;
    float2 back = p - v * dt;

    float2 bu = float2(back.x / FG_TUN_ASPECT, back.y + 0.5);
    float d = 0.0;
    if (bu.x > 0.0 && bu.x < 1.0 && bu.y > 0.0 && bu.y < 1.0) {
        d = _Tex0.SampleLevel(LinearSampler, bu, 0).r;
    }

    // Dissipation. Without it old structure accumulates until the section is
    // uniformly grey, and a uniform medium is exactly what a schlieren bench
    // CANNOT see - the image would fade to black with the field at maximum.
    d *= exp(-dissipation * dt);

    // --- seeding at the upstream edge --------------------------------------
    // A bench sees gradients, not density, so the working gas is seeded with
    // a banded profile and the picture is what the flow does to those bands.
    // The band pattern itself drifts, so the wake is not stamped from one
    // fixed comb.
    // PRIME THE WHOLE SECTION ON A COLD START. The field is persistent, so
    // once it is running it stays running, but from zeros it takes about ten
    // seconds for gas to reach the far end - and the 60 s filmstrip's first
    // frame is almost empty because of it. A look that fades up from black
    // over ten seconds when it is selected cold is not something to discover
    // during a set.
    if (St[1].x < 0.25) {
        float pr = fgtNoise3(float3(p.x * 2.3, p.y * 14.0, 0.0)) * 0.5
                 + fgtNoise3(float3(p.x * 7.1, p.y * 31.0, 4.0)) * 0.5;
        d = max(d, pr * inject * 0.5);
    }

    if (p.x < 0.30) {
        float edge = 1.0 - smoothstep(0.0, 0.30, p.x);
        // A soft, drifting band profile. The first version squared a
        // sin(y*46) comb, which is a near-square wave: its gradient is huge
        // and narrow, and a bench images the GRADIENT, so the upstream third
        // of the wall came out four times brighter than anywhere else. The
        // seeding has to be gentle precisely because the optics differentiate
        // it.
        // Broken up in BOTH axes. A band profile that varies only with y is a
        // comb, and a comb at the inlet photographs as a ruled grid stuck to
        // the left edge of the wall - which is what the 60 s filmstrip showed
        // in five of its six frames. Adding an x-varying term and a second
        // octave turns it into texture the flow can take hold of.
        // The x-dependence has to be GENTLE. Breaking the comb up in both
        // axes was right, but swinging the phase by eleven radians over an
        // x-noise of scale five put a hard ripple into the seeding along the
        // flow direction, and a bench images gradients - so the first eighth
        // of the wall came out as regular vertical striations. That was my
        // own fix creating a second artefact in place of the first. Slower in
        // x, and a smaller swing.
        float band = 0.5 + 0.5 * sin(p.y * 15.0
                        + fgtNoise3(float3(p.x * 1.5, p.y * 3.0, eddyT * 0.8)) * 5.0);
        band *= 0.55 + 0.45 * fgtNoise3(float3(p.x * 2.5, p.y * 17.0, eddyT * 1.3));
        d = max(d, edge * band * inject * 0.62);
    }

    // Each body is a heated cylinder trailing its own plume, so the
    // downstream half of the section has sources of its own instead of
    // living on whatever survives the trip from the upstream edge.
    // A BLEND TOWARD A TARGET, not an unbounded add. An add of 3.6 per second
    // against a dissipation of 0.07 per second settles at an equilibrium
    // density near fifty, so the field pinned at 1.0 over wide areas - and a
    // saturated region has no gradient, so what the bench then imaged was the
    // EDGES of the clipped patches: measured mean 0.27 with 6% of the wall
    // blown, while the actual flow structure inside them had been erased.
    // Blending can never exceed the target, so the balance holds whatever the
    // dissipation is set to.
    float seed = fgtBodySeed(p, nb, body_size, flowT, U);
    d = lerp(d, body_seed, saturate(seed * dt * 7.0));

    // --- the compression front ---------------------------------------------
    // A thin, intense sheet travelling faster than the stream. It is added to
    // the field rather than drawn in the image pass, so it is advected and
    // distorted by the bodies it passes, which is what makes it steepen into
    // something that photographs as a shock instead of sliding across as a
    // bar.
    if (frontS > 0.001) {
        float w = 0.055;
        float g = exp(-pow((p.x - frontX) / w, 2.0));
        d = max(d, g * frontS * 0.95);
    }

    // Inside a body there is no gas.
    d *= 1.0 - fgtBodyMask(p, nb, body_size);

    OutputUAV[pix] = float4(saturate(d), 0.0, 0.0, 1.0);
}
