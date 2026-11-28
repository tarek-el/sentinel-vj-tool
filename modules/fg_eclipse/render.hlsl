// 10 ECLIPSE — the hero moment.
//
// A dark red sun enters from the right and the moon from the left. Both slow
// sharply at first contact and stop at totality, off-centre so the discs clear
// the DJ. Coverage comes from real circle-circle overlap AREA, not from the
// centre distance, so the sun's glow and the ambient haze dim on the fraction
// of the photosphere actually hidden.
//
// WHAT MAKES IT READ AS AN ECLIPSE RATHER THAN A SUNBURST GRAPHIC
//
// 1. The light leaves from the CRESCENT, not from the disc centre. A glow
//    centred on the sun while 95 % of it is hidden is the loudest fake tell:
//    the wall lights up from a place that is behind the moon. The bloom origin
//    tracks the centroid of the uncovered lune instead.
// 2. The corona is STRUCTURED, not a sunburst. A real corona is an inner white
//    collar that falls off steeply, long equatorial streamers along a tilted
//    magnetic axis, and short fine plumes at the poles. One noise field with
//    one exponential falloff is a star logo.
// 3. It is PEARLY, not amber. The corona is scattered photospheric light, so it
//    is near-white, warm at the collar and faintly cool out in the streamers.
//    corona_color is still there if the look wants amber back.
// 4. The CHROMOSPHERE flashes pink at second and third contact and the
//    PROMINENCES stay up through totality. This is the detail an audience has
//    seen in every eclipse photograph, and its absence is what made the hole
//    read as a cut-out.
// 5. Granulation lives in SUN-LOCAL coordinates. It was sampled in screen
//    space, so the sun slid through a static noise field like a window moving
//    over wallpaper.
// 6. Limb darkening is PER CHANNEL on the linear law. Blue darkens toward the
//    limb about half again as hard as red, which is what gives a red sun its
//    deep ember edge instead of a flat gradient.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

static const float PI = 3.14159265;

// Prominence anchors: angle on the limb, height in moon radii, angular width.
// Fixed rather than seeded - these are the three loops of THIS eclipse, and a
// re-roll per frame would make them boil.
static const float3 PROM[3] = {
    float3( 2.10, 0.085, 0.26),
    float3(-1.15, 0.055, 0.16),
    float3(-2.68, 0.115, 0.20)
};

// Sunspot groups, in sun-local disc units: centre x, centre y, umbra radius.
// Fixed, like the prominences: an active region that re-rolled every frame would
// crawl, and the sun does not resurface itself in eleven seconds.
static const float3 SPOT[3] = {
    float3( 0.30,  0.17, 0.085),
    float3(-0.44, -0.29, 0.062),
    float3( 0.04, -0.53, 0.048)
};

// Fraction of circle R (at distance d) hidden by circle r.
float overlapFrac(float d, float R, float r) {
    if (d >= R + r) return 0.0;
    if (d <= abs(R - r)) return (r >= R) ? 1.0 : (r * r) / (R * R);
    float d2 = d * d, R2 = R * R, r2 = r * r;
    float a1 = acos(clamp((d2 + R2 - r2) / (2.0 * d * R), -1.0, 1.0));
    float a2 = acos(clamp((d2 + r2 - R2) / (2.0 * d * r), -1.0, 1.0));
    float area = R2 * (a1 - sin(2.0 * a1) * 0.5) + r2 * (a2 - sin(2.0 * a2) * 0.5);
    return saturate(area / (PI * R2));
}

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 pix = DTid.xy;
    if (pix.x >= (uint)_Resolution.x || pix.y >= (uint)_Resolution.y) return;

    float2 res    = _Resolution.xy;
    float  aspect = res.x / res.y;
    float2 uv     = ((float2)pix + 0.5) / res;

    // Aspect-corrected: y spans [-0.5, 0.5] so one unit IS the wall height, and
    // every radius below reads directly as a fraction of the 2 m.
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    p.y = -p.y;
    float px = 1.0 / res.y;                 // one pixel, in those same units

    float halfW = aspect * 0.5;
    float tx    = (totality_x - 0.5) * aspect;

    float rSun  = 0.5 * disc_scale;
    float rMoon = rSun * moon_oversize;     // >1 so totality is complete

    // ---- the run -----------------------------------------------------------
    // Run Length is the whole eclipse, start to totality. First contact is a
    // FRACTION of it, so changing the duration rescales both phases instead of
    // letting contact fall off the end of the run.
    float tEnd     = max(run_seconds, 0.1);
    float tContact = clamp(contact_frac, 0.05, 0.95) * tEnd;

    float t = (manual > 0) ? (progress * tEnd) : St[0].x;
    // Scaled texture clock, so the master speed reaches the granulation and
    // the streamers. Never `_Time * speed`: that teleports on a speed change.
    // Scaled by corona_life because this clock is the only thing still moving
    // once the run holds at totality - see the manifest note.
    float texT = St[0].w * max(corona_life, 0.0);

    float dContact = rSun + rMoon;
    float dStart   = 2.0 * (halfW - tx + rSun + 0.35);

    float d;
    if (t < tContact) {
        // Approach: fast travel, easing only slightly into first contact.
        float u = saturate(t / max(tContact, 1e-3));
        d = lerp(dStart, dContact, 1.0 - pow(1.0 - u, 1.6));
    } else {
        // Contact to totality: speed drops hard, then eases to exactly zero.
        float u = saturate((t - tContact) / max(tEnd - tContact, 1e-3));
        // Nearly linear, easing to zero only at the very end. A cubic here put
        // coverage at 100 % by t=8.8 s of an 11.6 s run, which both rushed the
        // partial phase and squeezed the diamond-ring window (93-100 % covered)
        // down to a few frames. At 1.35 the partial phase fills its six seconds
        // and the ring lands just before totality, where it belongs.
        d = dContact * pow(1.0 - u, 1.35);
    }

    // HEIGHT, per disc. y spans [-0.5, 0.5] across the 2 m, so these are a
    // fraction of the wall height and +-0.5 puts a disc centre on the top or
    // bottom edge. The two are separate on purpose: moving them together
    // raises the whole event, moving them apart changes the ANGLE the moon
    // crosses the sun on, which is the difference between a central eclipse
    // and a grazing one - and a grazing pass never reaches totality, which
    // is a real look rather than a broken one.
    float2 sunC  = float2(tx + d * 0.5, sun_y);
    float2 moonC = float2(tx - d * 0.5, moon_y);
    // The drop trigger: the moon retreats the way it came and the sun blazes out.
    moonC.x -= moon_off * (halfW + rMoon) * 2.0;

    float2 sdRaw = sunC - moonC;
    float  sep   = length(sdRaw);
    // At exact totality the centres coincide and the axis is undefined. Every
    // consumer of sd is gated to a window that has closed by then, but the
    // guard keeps the frame finite rather than NaN.
    float2 sd    = (sep > 1e-4) ? (sdRaw / sep) : float2(1.0, 0.0);
    float  cov   = overlapFrac(sep, rSun, rMoon);
    float  unc   = 1.0 - cov;

    float3 col = float3(0.0, 0.0, 0.0);

    float dSun  = length(p - sunC);
    float dMoon = length(p - moonC);

    // Dust softens the sun's limb by a few pixels. The edge of a star is sharp,
    // and in vacuum it should stay sharp - but there is a desert's worth of air
    // between this sun and the room, and a perfectly hard edge is what makes a
    // bright disc read as cut paper. The moon's limb is NOT softened: it is a
    // silhouette, and dust in front of it scatters light into the eye rather
    // than blurring its outline.
    float dustPx   = px * (1.0 + dust * 12.0);
    float sunMask  = 1.0 - smoothstep(rSun  - dustPx, rSun  + dustPx, dSun);
    float moonMask = 1.0 - smoothstep(rMoon - px, rMoon + px, dMoon);

    // The disc embers down as the moon covers it: bright amber while the whole
    // sun is on the wall, the look book's dark red by the time it is a crescent.
    // Physically honest as well as dramatic - a crescent is all limb, and the
    // limb of a star is its coolest and reddest part.
    float3 discCol = lerp(sun_color, sun_ember, pow(saturate(cov), 0.85) * ember_shift);

    // ---- photosphere -------------------------------------------------------
    // Limb darkening on the linear law I(mu)/I(0) = 1 - u(1 - mu), per channel.
    // Unlike pow(mu, k) the law does NOT fall to zero at the limb, which is
    // right: the sun's edge is sharp, not feathered, and feathering it was part
    // of why the disc read as an airbrushed circle.
    float2 sp  = (p - sunC) / max(rSun, 1e-4);
    float  mu  = sqrt(saturate(1.0 - dot(sp, sp)));
    float3 uCo = float3(0.62, 0.78, 0.92);
    float3 limb = 1.0 - uCo * (1.0 - mu);

    // Granulation in SUN-LOCAL coords so the cells belong to the surface and
    // travel with it. Two scales: supergranules and the fine mottle. Both fade
    // toward the limb, where the line of sight crosses the cells sideways.
    float g1 = fbm2D(sp *  9.0 + float2(texT * 0.012, 0.0), 3) - 0.5;
    float g2 = fbm2D(sp * 26.0 - float2(texT * 0.020, 0.0), 2) - 0.5;
    float gran = 1.0 + granulation * (g1 * 0.75 + g2 * 0.45) * saturate(mu * 1.4);

    // Sunspot groups: umbra, penumbra, ragged edge. The disc spends most of the
    // run as a plain crescent, and a crescent with no features on it is a red gel
    // no matter how good the limb darkening is. Spots are the cue that says the
    // thing has a surface.
    float spots = 1.0;
    [unroll] for (int s = 0; s < 3; ++s) {
        float rough = 0.82 + 0.36 * fbm2D(sp * 20.0 + (float)s * 7.0, 2);
        float dsp = (length(sp - SPOT[s].xy) / max(SPOT[s].z, 1e-3)) * rough;
        float pen = 1.0 - smoothstep(0.90, 2.10, dsp);
        float umb = 1.0 - smoothstep(0.35, 0.95, dsp);
        spots *= 1.0 - saturate(0.34 * pen + 0.55 * umb) * spot_gain;
    }

    // Faculae: the bright network only visible near the limb, where you look
    // along the walls of the granules instead of down into them. Physically the
    // counterpart of limb darkening, and the reason a real limb is mottled
    // rather than smoothly shaded.
    float fac = pow(saturate(1.0 - mu), 2.0)
              * saturate(fbm2D(sp * 16.0 + 5.0, 3) * 1.60 - 0.55);

    // The overexposed core bleaches toward white from the middle outward, while
    // the limb keeps its amber. An exposure effect, not a temperature one.
    float3 bleached = lerp(discCol, float3(1.00, 0.95, 0.86), pow(saturate(mu), 2.5) * core_white);

    float3 photo = (bleached * limb * gran * spots + discCol * fac * 0.28 * spot_gain) * sun_gain;
    col += photo * sunMask * (1.0 - moonMask);

    // ---- the moon ----------------------------------------------------------
    // Drawn BEFORE the light so that glow, corona and prominences can spill over
    // its edge. Scattering in air and in the eye does not respect the limb, and
    // a moon that cuts the corona dead is the cut-out look.
    if (moonMask > 0.001) {
        float3 moonCol = float3(0.011, 0.012, 0.016) * moon_gain;
        // "Barely there" is the brief: during the approach the moon should be a
        // disc you only half-notice, so the cold rim stays well under the sun.
        float rim = smoothstep(rMoon * 0.90, rMoon, dMoon);
        // The rim is BIASED TOWARD THE SUN. An even outline all the way round is
        // the second graphic tell after the glow origin: it turns the partial
        // phase into two overlapping circles, because nothing in the scene could
        // light the far side of the moon. Most of what is left is light from the
        // crescent wrapping the limb, so most of the rim sits on that side. The
        // 0.3 floor keeps the disc faintly readable on approach, which is how the
        // audience sees it coming.
        float2 mdir = (p - moonC) / max(dMoon, 1e-5);
        float  lit  = 0.30 + 0.70 * pow(saturate(dot(mdir, sd)), 1.5);
        moonCol += float3(0.014, 0.022, 0.042) * rim * lit * moon_rim * (1.0 - 0.55 * cov);
        col = lerp(col, moonCol, moonMask);
    }

    // Everything from here is ADDITIVE light, attenuated but never killed inside
    // the moon.
    float overMoon = 1.0 - 0.72 * moonMask;

    // ---- bloom from the crescent -------------------------------------------
    // The emitting region is the uncovered lune, whose centroid slides out to the
    // far limb as the moon eats the disc. Both lobes dim on the uncovered AREA,
    // which is why coverage is an area and not a centre distance.
    float2 lightC = sunC + sd * (rSun * 0.95 * pow(cov, 0.65));
    float  dL     = length(p - lightC) / max(rSun, 1e-4);
    // Measured from the EDGE of the emitting region, not from its centroid. This
    // is the whole difference between a halo that touches the sun and one that
    // floats off it: an exponential started at the centroid has already decayed
    // to nothing by the time it reaches the limb, so the disc gets a dark collar
    // and the wash reappears, unexplained, further out. The emitting radius
    // shrinks with coverage because the crescent does.
    float  rEmit  = lerp(1.0, 0.25, pow(saturate(cov), 0.80));
    float  hGlow  = max(dL - rEmit, 0.0);
    float  tight  = exp(-hGlow * (3.4 / max(glow_reach, 0.05)));
    float  wide   = exp(-hGlow * 0.55);
    // Scattered light is hotter than the photosphere it came from: the red is the
    // cool limb of an optically thick disc, while what gets scattered forward is
    // the brighter core.
    float3 bloomCol = lerp(discCol, float3(1.00, 0.82, 0.55), 0.35);
    float  bright   = pow(unc, 0.65);
    col += bloomCol * (tight * glow_gain + wide * haze_gain) * bright * overMoon;

    // Dust: the broad forward-scattered halo a vacuum does not have. Wider than
    // the glow, tighter than the ambient wash, and it is the term that makes the
    // sun sit IN something rather than on top of it.
    if (dust > 0.001) {
        float dusty = exp(-pow(hGlow / (0.35 + 1.60 * dust), 1.25));
        col += lerp(discCol, float3(1.00, 0.78, 0.46), 0.50) * dusty * dust * 0.50
             * bright * overMoon;
    }

    // ---- corona -------------------------------------------------------------
    float coronaAmt = smoothstep(0.86, 0.995, cov) * corona_gain;
    if (coronaAmt > 0.001) {
        float2 cp  = p - moonC;
        float  lcp = max(length(cp), 1e-5);
        float  rr  = lcp / max(rMoon, 1e-4);
        float2 dir = cp / lcp;
        float  h   = max(rr - 1.0, 0.0);

        // The magnetic axis. Streamers crowd the equator of the dipole and the
        // poles carry short fine plumes - that asymmetry is most of what tells a
        // corona apart from a sunburst.
        float  tilt = radians(corona_tilt);
        float2 axE  = float2(cos(tilt), sin(tilt));
        float  ce   = abs(dot(dir, axE));
        float  eqW  = pow(ce, 2.6);
        float  polW = pow(saturate(1.0 - ce), 3.0);

        // Streamers are noise on the UNIT CIRCLE, not on atan2: an angle has a
        // seam at +-pi and the seam lands as a hard radial crack. Sampling the
        // direction alone makes each feature exactly radial, which is what a
        // streamer is - but ONLY that is a pinwheel of hard wedges converging on
        // the centre. The sampling direction is sheared with height, so each
        // streamer leans as it climbs and the wedge edges break up.
        float  shear = h * 0.16;
        float  cs = cos(shear), sn = sin(shear);
        float2 sdir = float2(dir.x * cs - dir.y * sn, dir.x * sn + dir.y * cs);

        float s1 = fbm2D(sdir * 2.2 + float2(0.0, texT * 0.030), 4);
        s1 = pow(saturate(s1 * 1.50), 2.1);
        float s2 = fbm2D(sdir * 6.5 - float2(texT * 0.020, 0.0), 3);
        float streak = saturate(s1 * (0.55 + 0.85 * s2));
        float plume  = pow(saturate(fbm2D(sdir * 17.0 + 11.0, 2) * 1.50), 3.0);
        // Fine filaments, for the collar only. Without them the brightest part of
        // the frame is its smoothest, which is backwards: the inner corona is
        // where the structure is finest.
        float fine   = pow(saturate(fbm2D(sdir * 13.0 + 21.0, 3) * 1.55), 2.6);

        float breathe = 1.0 + corona_breathe * bass;

        // Per-channel radial scale about the centre: red reaches slightly further
        // than blue, which is the rim fringing the look book asks for.
        float3 chan = float3(1.0 + corona_fringe, 1.0, 1.0 - corona_fringe);
        float3 fall;
        [unroll] for (int c = 0; c < 3; ++c) {
            float hc = h / max(chan[c], 0.05);
            // Three falloffs, not one. The collar is steep and smooth, the mid
            // field carries the streamers, the outer field carries the few that
            // run a long way. A single exponential cannot be both tight at the
            // limb and long in the streamers, and splitting the difference is
            // exactly what produced an even spiky halo.
            float inner = exp(-hc * 14.0);
            float mid   = exp(-hc * (2.30 / max(corona_reach, 0.05)));
            float outer = exp(-hc * (0.90 / max(corona_reach, 0.05)));
            // The collar carries the same structure as the streamers it feeds.
            // Unmodulated it blows out into a solid white band hugging the limb,
            // which is a lens flare, not a corona.
            fall[c] = inner * (0.16 + 0.34 * streak + 0.26 * fine)
                    + mid   * ((0.30 + 1.45 * streak) * (0.35 + eqW) + plume * polW * 0.90)
                    + outer * (0.10 + 0.90 * streak) * eqW * 0.80;
        }

        // The limb OCCLUDES. Every term above is measured from h = rr - 1, which
        // is clamped at zero, so without this the whole corona is painted at full
        // collar brightness across the moon's face and totality turns into a gold
        // pinwheel. The bloom below is the only thing allowed over the disc.
        float occl = (rr >= 1.0) ? (1.0 - moonMask) : 0.0;

        // WARM THROUGHOUT: hot and pale at the collar, deepening to amber out in
        // the streamers. The look book's totality frames are amber, not pearly -
        // a white corona is the astronomically honest reading and it is the wrong
        // one for this show, because it fights the amber sun it belongs to.
        float3 pearl = lerp(float3(1.00, 0.90, 0.74), float3(1.00, 0.62, 0.26), saturate(h * 0.80));
        col += corona_color * pearl * fall * breathe * coronaAmt * occl;

        // The aureole: sky lit by the corona itself, so the wall around the discs
        // is not dead black at the one moment everyone is looking at it.
        col += corona_color * exp(-h * 0.30) * 0.045 * coronaAmt * occl;
    }

    // ---- chromosphere, Baily's beads, prominences ---------------------------
    // All three live in a thin shell just outside the moon's limb.
    float  hM   = max(dMoon / max(rMoon, 1e-4) - 1.0, 0.0);
    float2 dirM = (p - moonC) / max(dMoon, 1e-5);
    // About +-40 deg of limb either side of the last contact point. Narrower than
    // this and the chromosphere is a dot rather than an arc.
    float  arc  = pow(saturate(dot(dirM, sd)), 6.0);
    // Same clamp, same trap as the corona: hM is zero everywhere inside the moon,
    // so each shell term below would paint its full edge value across the disc.
    float  outside = (dMoon >= rMoon) ? (1.0 - moonMask) : 0.0;

    // Second and third contact: the last of the limb is the chromosphere, and it
    // is H-alpha pink. The window closes before totality because a 2.5 % oversize
    // moon really does cover it.
    // Deliberately the SAME window as the diamond ring. A real flash lasts a
    // couple of seconds, but tied to a narrower window it never cleared the
    // collar at all, and the pink is the single cue that reads as "eclipse"
    // from the back of the room.
    float contactWin = smoothstep(0.930, 0.992, cov) * (1.0 - smoothstep(0.992, 0.9995, cov));
    if (contactWin > 0.001) {
        // 1.8 % of a moon radius thick: about 3 px of the 432, which is the
        // thinnest a feature can be and still survive the wall's 4.63 mm pitch.
        col += float3(1.00, 0.25, 0.32) * exp(-pow(hM / 0.018, 2.0))
             * arc * contactWin * chromo_gain * 4.5 * outside;

        // Baily's beads: the last light coming through lunar valleys, so it
        // breaks into discrete points along the limb rather than fading evenly.
        float beads = pow(saturate(fbm2D(dirM * 30.0 + 3.7, 2) * 1.75), 7.0);
        col += float3(1.00, 0.80, 0.62) * beads * exp(-pow(hM / 0.020, 2.0))
             * arc * contactWin * beads_gain * outside;
    }

    // Prominences stand off the limb through the whole of totality, which is why
    // this gate has no upper bound.
    float promGate = smoothstep(0.930, 0.990, cov);
    if (promGate > 0.001) {
        float prom = 0.0;
        [unroll] for (int i = 0; i < 3; ++i) {
            float2 pa = float2(cos(PROM[i].x), sin(PROM[i].x));
            float  cw = cos(PROM[i].z);
            float  ac = saturate((dot(dirM, pa) - cw) / max(1.0 - cw, 1e-4));
            ac = ac * ac * (3.0 - 2.0 * ac);
            // Height in units of the loop's own nominal height, so the profile
            // below is the same shape for all three.
            float hh = hM / max(PROM[i].y, 1e-3);
            // A bright footpoint PLUS a detached arch. A bare exponential decay
            // gives a smudge against the collar; the arch is what makes it read
            // as a loop standing off the limb.
            float body = exp(-hh * 1.60);
            float arch = exp(-pow((hh - 0.55) / 0.30, 2.0)) * 0.70;
            float wob  = 0.55 + 0.90 * fbm2D(dirM * 13.0 + (float)i * 5.0, 2);
            prom += ac * (body + arch) * wob;
        }
        // H-alpha, and it has to fight a white collar to be seen, so it carries
        // real gain rather than a tint.
        col += float3(1.00, 0.16, 0.22) * prom * 2.2 * prom_gain * promGate * outside;
    }

    // ---- diamond ring -------------------------------------------------------
    // The last sliver of limb, on the side the sun is still peeking out of. A hot
    // point plus a soft halo: the eye blooms, it does not grow spikes.
    float dr = smoothstep(0.930, 0.994, cov) * (1.0 - smoothstep(0.994, 1.0, cov));
    if (dr > 0.001) {
        float2 ringPt = moonC + sd * rMoon;
        float dd   = length(p - ringPt) / max(rSun * 0.055, 1e-4);
        float hot  = exp(-dd * dd);
        float halo = exp(-dd * 0.55);
        col += float3(1.0, 0.88, 0.70) * (hot + halo * 0.18) * dr * diamond_gain;
    }

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
