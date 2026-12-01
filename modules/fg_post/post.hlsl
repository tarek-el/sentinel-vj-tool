// CAMERA CHAIN, stages 3 and 4: the sensor, and the encode. The last thing
// before Spout.
//
// THE BRIEF: every look should read as a recording, not a rendering. What
// actually separates the two is not a grain overlay - it is that a recording
// has been through GLASS and a SENSOR, and each leaves its own signature. So
// the order below is the physical order, and the order is most of the effect:
//
//   light -> glass (scatter, dispersion, falloff) -> sensor (response, noise)
//         -> encode (level, gamma, dither)
//
// Put the grain before the glare and it reads as a filter stack, because the
// grain gets bloomed - which cannot happen, since grain is made in the sensor
// and the scatter happened in front of it. Put the clip before the shoulder and
// the highlights flatten. The sequence is the craft here, not the individual
// terms.
//
// WHAT WAS GIVING THESE AWAY, measured before this rewrite:
//
//   1. saturate() at the end. A hard clip at 1.0. Several looks peak at exactly
//      max 1.000 - caustics, catenary, the slit - so they were clipping to a
//      flat white plateau. A sensor has no such cliff: it rolls into a shoulder
//      and asymptotes. A flat clipped region is the loudest CG tell there is.
//   2. No scatter at all, so a bright pool simply stopped at its own edge.
//   3. Pixel-perfect resolution. No real lens resolves a single pixel.
//   4. Grain scaled by (1 - luma): right for dither, wrong for a camera. Photon
//      noise is SIGNAL-DEPENDENT and grows as the square root of the signal,
//      while the blacks carry a fixed read-noise floor instead. Getting that
//      relationship the right way round is what makes noise read as a sensor
//      rather than as an overlay.
//
// The wall is still dimmed to roughly 10-20%, so the dither duty of the old
// grain has to survive: `read_noise` is the floor that breaks up banding in the
// dark gradients, and it is deliberately not allowed to go to zero.

RWTexture2D<float4> OutputUAV : register(u0);

float hash3(float3 p) {
    p = frac(p * float3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return frac((p.x + p.y) * p.z);
}

// The sensor's highlight shoulder. Linear below the knee, asymptotic to 1.0
// above it, continuous in value and slope at the knee. Nothing can clip.
float3 shoulder(float3 x, float knee) {
    float k = clamp(knee, 0.05, 0.99);
    float3 t = max(x - k, 0.0) / max(1.0 - k, 1e-3);
    return min(x, k) + (1.0 - k) * (t / (1.0 + t));
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res = _Resolution.xy;
    float2 uv  = ((float2)pix + 0.5) / res;
    float  cam = saturate(camera);

    // ---- GATE WEAVE ------------------------------------------------------
    // A rendered frame is welded to the pixel grid. Anything that physically
    // moved film or a sensor past a lens never is: there is always a little
    // sub-pixel wander between frames. A third of a pixel is invisible as
    // motion and still removes the machined stillness.
    float  fq = floor(_Time * 24.0);
    float2 weave = float2(hash3(float3(fq, 7.0, 1.0)) - 0.5,
                          hash3(float3(fq, 19.0, 2.0)) - 0.5)
                 * (weave_px * cam) / res;

    // ---- LATERAL CHROMATIC ABERRATION ------------------------------------
    // The common mistake is a flat RGB offset across the frame. Real lateral CA
    // comes from the focal length differing with wavelength, so each channel is
    // imaged at a slightly different MAGNIFICATION: the error is exactly zero on
    // the optical axis and grows toward the edges. A uniform offset reads as a
    // 3D-glasses effect; this reads as glass.
    //
    // On a 13:1 frame the radial term is dominated by x, so the fringing lands
    // mostly on the far ends of the wall - which is where a real ultra-wide puts
    // it too.
    float2 d = uv - 0.5;
    float  k = ca_amount * cam * 0.01;
    float2 uvR = 0.5 + d * (1.0 + k) + weave;
    float2 uvG = uv + weave;
    float2 uvB = 0.5 + d * (1.0 - k) + weave;

    // ---- OPTICAL LOW-PASS -------------------------------------------------
    // No lens plus sensor stack resolves a single pixel: there is an optical
    // low-pass filter, a demosaic, and the glass's own MTF, and the result is
    // that fine detail is always slightly softened. A render has none of that
    // and looks electronically crisp. Four diagonal taps at sub-pixel radius.
    float2 s = (soften_px * cam) / res;
    float3 col;
    col.r = _Tex0.SampleLevel(LinearSampler, uvR, 0).r;
    col.g = _Tex0.SampleLevel(LinearSampler, uvG, 0).g;
    col.b = _Tex0.SampleLevel(LinearSampler, uvB, 0).b;
    if (soften_px > 0.001) {
        float3 a1 = float3(_Tex0.SampleLevel(LinearSampler, uvR + float2( s.x,  s.y), 0).r,
                           _Tex0.SampleLevel(LinearSampler, uvG + float2( s.x,  s.y), 0).g,
                           _Tex0.SampleLevel(LinearSampler, uvB + float2( s.x,  s.y), 0).b);
        float3 a2 = float3(_Tex0.SampleLevel(LinearSampler, uvR + float2(-s.x,  s.y), 0).r,
                           _Tex0.SampleLevel(LinearSampler, uvG + float2(-s.x,  s.y), 0).g,
                           _Tex0.SampleLevel(LinearSampler, uvB + float2(-s.x,  s.y), 0).b);
        float3 a3 = float3(_Tex0.SampleLevel(LinearSampler, uvR + float2( s.x, -s.y), 0).r,
                           _Tex0.SampleLevel(LinearSampler, uvG + float2( s.x, -s.y), 0).g,
                           _Tex0.SampleLevel(LinearSampler, uvB + float2( s.x, -s.y), 0).b);
        float3 a4 = float3(_Tex0.SampleLevel(LinearSampler, uvR + float2(-s.x, -s.y), 0).r,
                           _Tex0.SampleLevel(LinearSampler, uvG + float2(-s.x, -s.y), 0).g,
                           _Tex0.SampleLevel(LinearSampler, uvB + float2(-s.x, -s.y), 0).b);
        col = lerp(col, (a1 + a2 + a3 + a4) * 0.25, 0.5);
    }

    // ---- VEILING GLARE AND HALATION ---------------------------------------
    // Added as LIGHT, before the sensor sees any of it, which is why it is here
    // and not after the noise. _Tex1 is the scattered copy from the blur chain.
    float3 glare = _Tex1.SampleLevel(LinearSampler, uvG, 0).rgb;
    col += glare * glare_gain * cam;

    // ---- VIGNETTE ----------------------------------------------------------
    // Natural falloff follows roughly cos^4 of the field angle, plus whatever
    // the barrel cuts off. Normalised so r = 1 at the corners.
    float r  = length(d) / 0.7071;
    float vg = 1.0 / (1.0 + 1.6 * r * r);
    col *= lerp(1.0, vg, saturate(vignette * cam));

    // ---- SENSOR RESPONSE ---------------------------------------------------
    // The shoulder, before any clip. This is what keeps a bright pool from
    // turning into a flat white shape with a hard edge.
    col = max(col, 0.0);
    col = shoulder(col, lerp(1.0, highlight_knee, cam));

    // ---- SENSOR NOISE ------------------------------------------------------
    // Two different noises, because a sensor has two:
    //
    //   READ NOISE   a fixed floor, independent of signal, living in the blacks.
    //                This is also the dither that keeps the wall's dark
    //                gradients from banding, so it never goes to zero.
    //   SHOT NOISE   photon arrival is Poisson, so its amplitude scales as the
    //                SQUARE ROOT of the signal. This is the term that was
    //                backwards before: grain must grow with brightness, not
    //                fade out with it.
    //
    // Still quantised to CELLS and held at a frame rate: a one-pixel grain on a
    // 4.63 mm pitch shimmers in the room and beats against every camera in front
    // of the stage.
    float cell = max(grain_cell, 1.0);
    float2 cellId = floor((float2)pix / cell);
    float  tq = floor(_Time * max(grain_rate, 1.0));

    float  lum = dot(col, float3(0.2126, 0.7152, 0.0722));
    float  amp = read_noise + shot_noise * sqrt(saturate(lum));

    float  gY = hash3(float3(cellId, tq)) - 0.5;
    float3 gC = float3(hash3(float3(cellId, tq + 11.0)) - 0.5,
                       hash3(float3(cellId, tq + 23.0)) - 0.5,
                       hash3(float3(cellId, tq + 37.0)) - 0.5);
    // Chroma noise is real in a sensor - the colour channels are independent -
    // but on an LED wall it reads as dead pixels, so it stays low by default.
    col += lerp(gY.xxx, gC, saturate(grain_chroma)) * amp;

    // ---- GRADE --------------------------------------------------------------
    //
    // A COLOUR GRADE IS A CAMERA OPERATION, which is why it lives here and not
    // in any look's compose: this is the one node all 26 looks funnel through
    // on their way out, so grading here grades the show rather than a look.
    // (The reverse of the rule for the CRT/tube stage, which is a DISPLAY and
    // must stay in each look's own compose.)
    //
    // IT RUNS BEFORE level/gamma/black_lift, in scene-referred light, because
    // white balance is a property of the light that reached the sensor. Doing
    // it after the gamma encode would tint the blacks and shift the midpoint.
    //
    // EXACT IDENTITY AT THE DEFAULTS, and by construction rather than by
    // tuning: temperature 0 and tint 0 give a gain of exactly (1,1,1), and
    // saturation 1 returns `col` unchanged with no luminance round-trip at
    // all. This is the kit's identity contract and it is what lets the grade
    // be left in the chain permanently.
    if (abs(grade_temp) > 1e-6 || abs(grade_tint) > 1e-6)
    {
        // Warm raises red and drops blue; tint trades green against magenta.
        // Deliberately a simple channel gain, not a chromatic-adaptation
        // transform: the control has to be predictable on a wall at a gig,
        // and the whole range is a nudge rather than a correction.
        float3 g = float3(1.0 + 0.30 * grade_temp,
                          1.0 + 0.18 * grade_tint,
                          1.0 - 0.30 * grade_temp);
        col *= g;
    }
    if (abs(grade_sat - 1.0) > 1e-6)
    {
        // Rec.709 luma, so desaturating holds perceived brightness instead of
        // darkening the reds. Values above 1 push saturation and are allowed
        // to clip at the encode below, which is where clipping belongs.
        float y = dot(col, float3(0.2126, 0.7152, 0.0722));
        col = lerp(y.xxx, col, grade_sat);
    }

    // ---- ENCODE ------------------------------------------------------------
    col *= level;
    col = max(col, 0.0);
    col = pow(col, 1.0 / max(gamma_out, 0.01));
    col += black_lift;

    // A recording almost never contains absolute zero: there is always a little
    // flare and a little bias on the sensor. Pure 0,0,0 across a large area is a
    // CG signature, and on an LED wall it is also the point the drivers behave
    // worst at.
    OutputUAV[pix] = float4(saturate(col), 1.0);
}
