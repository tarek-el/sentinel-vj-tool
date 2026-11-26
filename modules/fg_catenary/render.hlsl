// 12 CATENARY — my own look, offered alongside the look book's ten.
//
// The book's ten are all FIELDS - glass, dust, water, fog, terrain, noise. Not
// one has a drawn object in it. This one does, which gives the set a structural
// register it is otherwise missing, inside the same amber-on-dark palette.
//
// It is also the right shape for this wall: a cable hung across 26 m sags into a
// curve that is nearly flat in the middle and steep at the ends, so it fills the
// width without ever needing more than the 2 m of height.
//
// THE CURVE is a catenary - cosh, not a parabola. A hanging chain minimises its
// own potential energy and the solution is cosh; the difference shows exactly
// where this wall puts it, in the steep run-out at each anchor.
//
// THE WAVE travels and is enveloped to nothing at both ends, because a wave on a
// cable moves at a speed set by its tension and reflects off fixed anchors. A
// cable that wobbles in place as one sine is a rubber band.
//
// LINE WIDTH is corrected by the local slope, as the contours in look 04 are:
// dividing the vertical distance by sqrt(1 + slope^2) converts it to a true
// perpendicular distance, so a cable is the same thickness in the flat middle as
// it is at the steep ends.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

float ctHash(float n) { return frac(sin(n * 12.9898) * 43758.5453); }

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res    = _Resolution.xy;
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    p.y = -p.y;                       // +y UP, one unit is the wall height

    float t  = St[0].x;
    float t2 = St[0].y;
    int   n  = (int)clamp(floor(cable_count), 1.0, 10.0);
    float halfW = aspect * 0.5;

    float3 col = ground_color;

    // ---- lamps under the wall ---------------------------------------------
    // A cable is only as bright as whatever is lighting it, so the rig's bright
    // and dark stretches come from here rather than from a gradient painted
    // along the cables.
    int nl = (int)clamp(floor(lamp_count), 0.0, 6.0);
    float lampAt[6];
    [unroll] for (int li = 0; li < 6; ++li) {
        float fl = (float)li;
        lampAt[li] = ((fl + 0.5) / max((float)nl, 1.0) - 0.5) * 2.0 * halfW
                   + sin(t2 * (0.4 + 0.3 * ctHash(fl)) + fl) * 0.8;
    }

    float wv = wave_amp * (1.0 + bass_wave * bass);

    for (int i = 0; i < n; ++i) {
        float fi = (float)i;
        float h1 = ctHash(fi * 1.7 + 0.3);
        float h2 = ctHash(fi * 3.1 + 9.1);
        float h3 = ctHash(fi * 5.9 + 21.7);

        // Anchors, spread so the cables cross instead of nesting.
        float x0 = -halfW - 0.4 + (h1 - 0.5) * span_var * aspect;
        float x1 =  halfW + 0.4 + (h2 - 0.5) * span_var * aspect;
        float mid = 0.5 * (x0 + x1);
        float halfSpan = max(0.5 * (x1 - x0), 1e-3);

        // Where the cable hangs from, and how deep it sags.
        float top  = 0.42 - 0.085 * fi + (h3 - 0.5) * 0.06 + sway * sin(t2 * 0.6 + fi * 1.9);
        float sg   = sag * (1.0 - sag_var * h1);

        // The catenary. a is the scale length; cosh(s/a)-1 normalised so the sag
        // at the anchors is exactly sg.
        float a   = 0.75;
        float s   = (p.x - mid) / halfSpan;          // -1..1 across the span
        float den = cosh(1.0 / a) - 1.0;
        float curve = (cosh(s / a) - 1.0) / max(den, 1e-4);
        float yCab = top - sg * curve;

        // The travelling wave, enveloped to nothing at both anchors.
        float env = pow(saturate(1.0 - s * s), 0.9);
        float k   = wave_len * 3.14159265;
        float spd = wave_speed * (0.7 + 0.6 * h2);
        float ph  = k * s - t * spd * 3.0 + fi * 2.2;
        yCab += wv * env * sin(ph);

        // Slope, for the width correction. d/ds of the curve, chain-ruled into x.
        float dCurve = (sinh(s / a) / a) / max(den, 1e-4);
        float dy = -sg * dCurve / halfSpan
                 + wv * env * cos(ph) * (k / halfSpan);
        float perp = abs(p.y - yCab) / sqrt(1.0 + dy * dy);

        // Thickness in pixels, nearer cables thicker.
        float near_ = 1.0 - 0.07 * fi;
        float th = (max(thickness, 0.3) / res.y) * near_;

        float core = 1.0 - smoothstep(th * 0.5, th * 0.5 + th * 0.8, perp);
        float halo = exp(-perp / max(th * 7.0, 1e-5)) * glow;

        // How well lit this stretch is.
        float litAmt = 0.14;
        [unroll] for (int lj = 0; lj < 6; ++lj) {
            if (lj < nl) {
                float dl = abs(p.x - lampAt[lj]) / max(lamp_reach, 0.05);
                litAmt += exp(-dl * dl) * (1.0 + kick_lamp * kick);
            }
        }
        litAmt = saturate(litAmt);

        col += cable_color * (core + halo) * litAmt * near_ * cable_gain;
    }

    OutputUAV[pix] = float4(max(col * output_gain, 0.0), 1.0);
}
