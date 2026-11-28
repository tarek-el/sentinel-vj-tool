#ifndef FG_TUNNEL_HLSLI
#define FG_TUNNEL_HLSLI

// ---------------------------------------------------------------------------
// FG 27 SCHLIEREN - the working section.
//
// ONE definition of the flow, included by the pass that advects the field and
// by the pass that images it, so the bodies the image draws are in exactly the
// places the flow goes round. Nothing downstream re-decides a body's position.
//
// Coordinates are working-section units: x runs 0..ASPECT across the 26 m,
// y runs -0.5..+0.5 top to bottom. Everything in this file is in those units,
// never in pixels, so the sim is resolution independent and the half-scale
// field and the full-resolution image agree about where a body is.
// ---------------------------------------------------------------------------

#define FG_TUN_ASPECT 13.0
#define FG_TUN_MAXBODY 7

float fgtHash21(float2 p)
{
    p = frac(p * float2(0.1031, 0.1030));
    p += dot(p, p.yx + 33.33);
    return frac((p.x + p.y) * p.x);
}

float fgtHash31(float3 p)
{
    p = frac(p * 0.3183099 + float3(0.71, 0.113, 0.419));
    p *= 17.0;
    return frac(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float fgtNoise3(float3 p)
{
    float3 i = floor(p), f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(lerp(fgtHash31(i + float3(0, 0, 0)), fgtHash31(i + float3(1, 0, 0)), f.x),
                     lerp(fgtHash31(i + float3(0, 1, 0)), fgtHash31(i + float3(1, 1, 0)), f.x), f.y),
                lerp(lerp(fgtHash31(i + float3(0, 0, 1)), fgtHash31(i + float3(1, 0, 1)), f.x),
                     lerp(fgtHash31(i + float3(0, 1, 1)), fgtHash31(i + float3(1, 1, 1)), f.x), f.y), f.z);
}

// Stream function. Two octaves, sampled in THREE dimensions with the eddy
// clock as the third, so the eddy field is continuously reborn instead of
// being one fixed pattern convected downstream. That distinction is the
// difference between a wake that never repeats and one that repeats every
// time the pattern has travelled its own wavelength.
float fgtStream(float2 p, float t, float scale)
{
    float3 q = float3(p * scale, t);
    return fgtNoise3(q) * 0.66 + fgtNoise3(q * 2.17 + 11.3) * 0.34;
}

// Body i: centre and radius, derived from one hash so the arrangement is
// fixed for the life of the show but is not a hand-typed row.
void fgtBody(int i, float size, out float2 c, out float r)
{
    float fi = (float)i;
    float hx = fgtHash21(float2(fi, 3.7));
    float hy = fgtHash21(float2(fi, 9.1));
    float hr = fgtHash21(float2(fi, 17.3));
    // Spread along the section with a jittered stride, so the bodies are
    // neither evenly spaced (which makes the wakes march in step) nor
    // clustered.
    c.x = (fi + 0.5) * (FG_TUN_ASPECT / 7.0) + (hx - 0.5) * 0.7;

    // STRATIFIED in height, not drawn freely. A free draw put the first five
    // bodies inside a band 0.06 of the section tall - they rendered as a row
    // of circles on one line joined by their own wakes, which is a necklace
    // and not a working section. Three lanes with a jitter inside each
    // guarantees the spread by construction instead of by luck, which is the
    // same reason this project stratifies every other arrangement it draws.
    float lane = (float)(i % 3) - 1.0;
    c.y = lane * 0.27 + (hy - 0.5) * 0.17;
    r   = size * (0.62 + 0.76 * hr);
}

// Velocity at p. Free stream plus the exact doublet solution for each
// cylinder plus the curl of the stream function.
//
// The doublet is the real potential-flow answer for a cylinder, not a painted
// swirl: the streamlines close correctly ahead of the body, which is what
// makes the stagnation point and the upstream compression read as physics.
// Behind the body the solution is wrong - a real wake separates - and that is
// where the eddy field takes over, which is also where a real wake street
// comes from.
float2 fgtVelocity(float2 p, float t, float tf, float U, float turb, float scale,
                  int nb, float size, float shed)
{
    float2 v = float2(U, 0.0);

    [loop] for (int i = 0; i < FG_TUN_MAXBODY; ++i) {
        if (i >= nb) break;
        float2 c; float r;
        fgtBody(i, size, c, r);
        float2 d = p - c;
        float r2 = max(dot(d, d), 1e-5);
        float a2 = r * r;
        if (r2 < a2) { v = 0.0; continue; }            // inside the body
        float k = a2 / (r2 * r2);
        v.x += -U * k * (d.x * d.x - d.y * d.y);
        v.y += -U * k * (2.0 * d.x * d.y);

        // VORTEX SHEDDING. The doublet above is the exact potential-flow
        // answer and potential flow has no separation, so on its own it gives
        // streamlines that close neatly behind every body and a picture of
        // laminar stripes with circles in it. A real bluff body sheds
        // alternately at a Strouhal number near 0.2, and that street is the
        // single most recognisable thing in a wind-tunnel photograph.
        //
        // Modelled as a transverse velocity wave launched at the body and
        // convected downstream at about the free-stream speed, decaying as it
        // goes. Each body has its own frequency because each has its own
        // radius, so the streets never fall into step with one another.
        if (shed > 0.001 && d.x > r * 0.6) {
            // PER DISTANCE, not per time. `tf` is the integral of the kicked
            // free-stream speed, so a Strouhal number of 0.2 becomes a spatial
            // frequency and U must NOT appear here as well. Leaving it in made
            // the phase jump by (delta f) * tf on every change of the kick.
            float f  = 0.20 / max(2.0 * r, 1e-4);
            float ph = 6.2831853 * (f * tf - d.x / max(5.0 * r, 1e-4));
            float env = exp(-d.x / max(10.0 * r, 1e-4))
                      * exp(-pow(d.y / max(1.7 * r, 1e-4), 2.0));
            v.y += shed * U * 0.75 * sin(ph) * env;
        }
    }

    // Curl of the stream function: exactly divergence free in 2D, so the
    // advection neither creates nor destroys density. An eddy field made by
    // sampling two independent noises for u and v is NOT divergence free and
    // puts visible sources and sinks in the picture.
    const float e = 0.004;
    float sx1 = fgtStream(p + float2(e, 0.0), t, scale);
    float sx0 = fgtStream(p - float2(e, 0.0), t, scale);
    float sy1 = fgtStream(p + float2(0.0, e), t, scale);
    float sy0 = fgtStream(p - float2(0.0, e), t, scale);
    // 0.055, not 0.012. At 0.012 the eddy field was about 14% of the free
    // stream, which is far too weak to compete with the coherent shedding
    // wave: the streets stayed perfect sinusoids the whole length of the
    // section and the wall read as a rack of bright ropes. A real street
    // seeds a breakdown and the breakdown is most of the picture, so the
    // stirring has to be of the same order as the thing it is breaking up.
    v += turb * float2((sy1 - sy0), -(sx1 - sx0)) / (2.0 * e) * 0.055;

    return v;
}

// How far inside a body p is, 0 outside. Used to mask the field and to draw
// the bodies as the opaque silhouettes a bench would see.
float fgtBodyMask(float2 p, int nb, float size)
{
    float m = 0.0;
    [loop] for (int i = 0; i < FG_TUN_MAXBODY; ++i) {
        if (i >= nb) break;
        float2 c; float r;
        fgtBody(i, size, c, r);
        m = max(m, 1.0 - smoothstep(r * 0.92, r * 1.02, length(p - c)));
    }
    return saturate(m);
}

// Seeding at the bodies. A thin shell of fresh density hugging each cylinder,
// alternating top and bottom with the shedding phase so it feeds the street
// rather than haloing the body evenly.
//
// This is not decoration, it is what makes the downstream half of the wall
// alive. With the upstream edge as the only source the gas diffuses as it
// travels and the gradient dies with it: the first tuned build measured 0.14
// mean luminance in the first sixteenth of the width and 0.004 in the last,
// a 35:1 fall-off. It is also the honest configuration - the classic
// schlieren subject is a HEATED cylinder, and what the bench is imaging is
// its thermal plume.
float fgtBodySeed(float2 p, int nb, float size, float tf, float U)
{
    float acc = 0.0;
    [loop] for (int i = 0; i < FG_TUN_MAXBODY; ++i) {
        if (i >= nb) break;
        float2 c; float r;
        fgtBody(i, size, c, r);
        float2 d = p - c;
        float dist = length(d);
        float shell = exp(-pow((dist - r * 1.22) / (r * 0.42), 2.0));
        // Alternate which side is fed, in step with the street this body is
        // shedding, so the plume leaves as discrete puffs and not as a ring.
        // Per distance, for the same reason as the shedding above: `tf` is an
        // integrated speed and U must not be counted twice.
        float f  = 0.20 / max(2.0 * r, 1e-4);
        float sw = 0.5 + 0.5 * sin(6.2831853 * f * tf);
        float side = lerp(1.0 - smoothstep(-r * 0.2, r * 0.6, d.y),
                          smoothstep(-r * 0.6, r * 0.2, d.y), sw);
        // Only the downstream half: a body does not trail a plume upstream.
        float lee = smoothstep(-r * 0.9, r * 0.5, d.x);
        acc += shell * side * lee;
    }
    return saturate(acc);
}

#endif // FG_TUNNEL_HLSLI
