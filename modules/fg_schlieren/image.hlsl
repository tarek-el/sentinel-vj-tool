// 27 SCHLIEREN - the bench optics. Full resolution.
//
// Nothing here draws the flow. It draws the DERIVATIVES of the flow, which is
// the whole conceit: a schlieren bench is blind to a uniform medium and sees
// only where the medium bends light.
//
// Two terms, and both are needed:
//   - the first derivative is the knife-edge term, the soft billowing body of
//     a plume or a wake;
//   - the second derivative is the shadowgraph term, which vanishes wherever
//     density varies smoothly and spikes where it KINKS. That is what makes a
//     shock photograph as a razor line.
// The first alone gives mush; the second alone gives wire.

#include "fg_tunnel.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t2);

float fieldAt(float2 uv)
{
    return _Tex0.SampleLevel(LinearSampler, saturate(uv), 0).r;
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;
    float2 p   = float2(uv.x * FG_TUN_ASPECT, uv.y - 0.5);

    // Sample step. Taken in UV, sized from the FIELD's resolution rather than
    // the screen's: the field is half scale, so a one-screen-pixel step would
    // sample inside a single field texel and return the bilinear slope of
    // that texel instead of the slope of the flow.
    //
    // TWO field texels, not one. The shadowgraph term is a Laplacian, and a
    // Laplacian on a one-texel stencil is a high-pass filter with its gain
    // peaking exactly at the texel frequency - so it amplifies the
    // semi-Lagrangian sampler's own texel-scale noise harder than it
    // amplifies the flow. That showed as a fan of fine vertical striations
    // downstream of every body. A two-texel stencil moves the peak down an
    // octave and the striations go with it.
    uint FW, FH;
    _Tex0.GetDimensions(FW, FH);
    float2 e = 2.0 / float2(FW, FH);

    float c  = fieldAt(uv);
    float xp = fieldAt(uv + float2(e.x, 0.0));
    float xm = fieldAt(uv - float2(e.x, 0.0));
    float yp = fieldAt(uv + float2(0.0, e.y));
    float ym = fieldAt(uv - float2(0.0, e.y));

    // Knife edge. A real bench puts a mid-grey field on the film and the
    // disturbance swings it either side of grey. A mid-grey field across 26 m
    // is a lamp, not a picture, so this is a DARK-FIELD bench: the magnitude
    // of the gradient is the light and the undisturbed medium stays black.
    // Physically honest - dark-field schlieren is a real configuration - and
    // it is the only version of this that obeys the house rule that black
    // stays black.
    float2 g = float2(xp - xm, yp - ym) * 0.5;
    float  k = length(g);

    // Shadowgraph: the Laplacian, rectified. Only the positive side is kept,
    // so a front reads as one bright line rather than as a bright line beside
    // a dark one, which at this scale just looks like embossing.
    // Normalised for the wider stencil. The discrete Laplacian approximates
    // h^2 * grad^2 f, so DOUBLING the stencil makes the raw number four times
    // LARGER, not smaller. Getting that backwards and multiplying by four
    // instead of dividing put the term up by sixteen: measured mean 0.57 with
    // 36% of the wall above 0.9.
    float lap = (xp + xm + yp + ym - 4.0 * c) * 0.25;
    float sh  = max(lap, 0.0);

    float lum = k * knife * 7.0 + sh * shock * 26.0;

    // The bodies are opaque to the bench: they are what the gas flows round,
    // and a wake with nothing visible at its head reads as an accident.
    int nb = (int)round(clamp(bodies, 0.0, (float)FG_TUN_MAXBODY));
    float bm = fgtBodyMask(p, nb, body_size);
    lum *= 1.0 - bm;
    // A thin bright edge where the body meets the gas - the only hard
    // geometric line in the picture, and the thing that gives the eye
    // somewhere to sit between wakes.
    float2 gm = float2(fgtBodyMask(p + float2(0.004, 0.0), nb, body_size)
                     - fgtBodyMask(p - float2(0.004, 0.0), nb, body_size),
                       fgtBodyMask(p + float2(0.0, 0.004), nb, body_size)
                     - fgtBodyMask(p - float2(0.0, 0.004), nb, body_size));
    lum += length(gm) * 0.55;

    // Vignette: the section is imaged through a circular mirror pair, so it
    // is always brightest on the axis.
    float2 vz = (uv - 0.5) * float2(1.0, 0.30);
    lum *= 1.0 - vignette * saturate(dot(vz, vz) * 3.4);

    // Grain, scaled by local brightness the way real grain is: silver is only
    // noisy where silver was exposed. Unscaled grain over black is sensor
    // noise and it is the single thing that most makes a dark frame look
    // rendered rather than filmed.
    float gn = fgtHash31(float3((float)pix.x, (float)pix.y, floor(St[1].x * 24.0)));
    lum *= 1.0 + grain * 0.38 * (gn - 0.5) * saturate(lum * 2.4);

    // Monochrome, with the faintest cool cast: a bench is lit by a mercury
    // arc through a slit and the film is orthochromatic.
    float3 col = float3(0.86, 0.92, 1.02) * max(lum, 0.0);

    OutputUAV[pix] = float4(col, 1.0);
}
