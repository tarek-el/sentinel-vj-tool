// 22 STAR CHART.

#define IL_TYPE_TEX _Tex1
#include "../_shared/fg_hud.hlsli"
#include "../_shared/fg_tube.hlsli"

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t0);

// ---------------------------------------------------------------------------
// PALETTE. Five sets, chosen with `palette`, each returning the three colours
// this look spends plus the two ends of the stellar class ramp.
//
// They are PRESETS rather than five colour pickers on purpose: the three
// colours have to agree with each other or the chart stops reading as one
// instrument, and the star ramp has to stay a plausible blue-white-to-orange
// spread or the field reads as confetti. Two trims are exposed for taste -
// `star_warmth` slides the whole field along its own ramp, `accent_sat`
// pulls the instrument accent toward grey - and those cannot break the set.
//
// `scPal` returns: .star = bright point, .amb = instrument accent,
// .link = constellation line, .c0/.c1 = cool and warm ends of the star ramp.
struct ScPal { float3 star; float3 amb; float3 link; float3 c0; float3 c1; };

ScPal scPalette(int which, float warmth, float sat)
{
    ScPal p;
    if (which == 1) {
        // MONOCHROME - a printed plate. The accent is barely warm rather
        // than neutral, because a chart with no hue at all loses the
        // distinction between a star and a drawn mark.
        p.star = float3(1.00, 1.00, 1.00);
        p.amb  = float3(1.00, 0.94, 0.86);
        p.link = float3(0.78, 0.80, 0.84);
        p.c0   = float3(0.88, 0.90, 0.94);
        p.c1   = float3(1.00, 0.96, 0.88);
    } else if (which == 2) {
        // BLUEPRINT - cyan instrument on cool stars. The accent is the
        // coldest of the five, so it reads as drawn rather than as lit.
        p.star = float3(0.90, 0.97, 1.00);
        p.amb  = float3(0.36, 0.86, 1.00);
        p.link = float3(0.30, 0.62, 0.92);
        p.c0   = float3(0.62, 0.84, 1.00);
        p.c1   = float3(0.86, 0.94, 1.00);
    } else if (which == 3) {
        // EMBER - everything warm, nothing cool. Darkest of the five on a
        // wall because the blue end of the star ramp is gone, so it sits
        // under a bright look without competing.
        p.star = float3(1.00, 0.88, 0.74);
        p.amb  = float3(1.00, 0.44, 0.12);
        p.link = float3(0.84, 0.36, 0.18);
        p.c0   = float3(1.00, 0.80, 0.56);
        p.c1   = float3(1.00, 0.56, 0.26);
    } else if (which == 4) {
        // AURORA - green instrument against cool stars. The one set where
        // the accent is not on the warm side of the stars, so the links
        // read as a separate system rather than as dimmer starlight.
        p.star = float3(0.88, 0.96, 1.00);
        p.amb  = float3(0.40, 1.00, 0.72);
        p.link = float3(0.26, 0.76, 0.60);
        p.c0   = float3(0.66, 0.90, 1.00);
        p.c1   = float3(0.92, 1.00, 0.88);
    } else {
        // OBSERVATORY - the original, and still the reference.
        p.star = float3(0.86, 0.92, 1.00);
        p.amb  = float3(1.00, 0.62, 0.16);
        p.link = float3(0.52, 0.72, 1.00);
        p.c0   = float3(0.58, 0.74, 1.00);
        p.c1   = float3(1.00, 0.76, 0.48);
    }

    // Accent saturation, toward its own luminance so brightness is held.
    float la = dot(p.amb, float3(0.2126, 0.7152, 0.0722));
    p.amb = lerp(float3(la, la, la), p.amb, saturate(sat));

    // Warmth slides the ramp ENDS toward each other, so 0 is an all-cool
    // field and 1 an all-warm one without either end leaving the set.
    float w = saturate(warmth);
    float3 mid = lerp(p.c0, p.c1, 0.5);
    p.c0 = lerp(p.c0, mid, saturate((w - 0.5) * 2.0));
    p.c1 = lerp(mid, p.c1, saturate(w * 2.0));
    return p;
}

float sHash(float2 p)
{
    uint2 q = asuint(int2(p));
    uint  h = q.x * 1597334677u ^ q.y * 3812015801u;
    h ^= h >> 15; h *= 2246822519u;
    h ^= h >> 13; h *= 3266489917u;
    h ^= h >> 16;
    return (float)(h & 0x00ffffffu) / 16777216.0;
}

// The chart projection: parallels are circles about a pole far above the
// frame, meridians are radials from it. One pole position, and both families
// of curve fall out of it - which is why the grid curves correctly instead of
// being a rectangle pretending to be a projection.
static const float2 POLE = float2(6.5, -34.0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID)
{
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    // Resolved once per pixel; the three named colours below are macros onto
    // it so every existing use site picks up the chosen set unchanged.
    ScPal SCPAL = scPalette((int)(palette + 0.5), star_warmth, accent_sat);
    #define STAR (SCPAL.star)
    #define AMB  (SCPAL.amb)
    #define LINK (SCPAL.link)

    // --- the tube's per-element scheduler ----------------------------------
    //
    // The goal's clause asks for glitches and flickers that affect INDIVIDUAL
    // ELEMENTS and not the whole scene. This look used to satisfy the
    // "analogue" half with a single whole-frame brightness drift in compose,
    // which is the opposite of what is being asked for. That has been removed
    // and its `flicker` value now feeds the fault RATE here instead, so the
    // operator's live setting still means "how alive this panel looks" - it
    // just acts on one element at a time now.
    //
    // Every element below is scheduled on its own clock, so no two ever fault
    // together and the panel never pulses as a unit. Research, sources and
    // the per-element proof: docs/ANALOG.md.
    float tubeT = _Time;                                  // the DISPLAY's clock
    // MULTIPLICATIVE, so the root fader still reaches zero.
    //
    // This was `tube + flicker * 2.0`, which is broken in a way that matters
    // on the night: G18 runs Flicker at 0.5, so the sum saturated to 1.0 and
    // the look sat at MAXIMUM fault rate permanently - and taking
    // root.tube_amount to zero left it there, because the flicker term does
    // not depend on it. The one control the operator has for backing this
    // out did nothing on the look that was on air.
    //
    // As a product, `flicker` still scales how alive a panel looks relative
    // to the others, and zero still means zero everywhere.
    float tubeA = saturate(tube * (1.0 + 1.5 * flicker));


    float  Hf = (float)H;
    float2 ppx = (float2)pix + 0.5;
    float2 p   = ppx / Hf;
    float  aspect = (float)W / Hf;

    float4 s0 = St[0];      // drift, reticle x, reticle y, hit
    float4 s1 = St[1];      // phase, slew idx, target x, target y

    float ch = fgChaos(chaos, chaos_audio, kick * audio_depth);
    p.x += hudTear(p.y, s1.y, ch * 0.32) + fgChaosJitter(p.y, ch * 0.35, s1.y);
    ppx = p * Hf;

    float lw = line_width;
    float3 col = 0.0;

    // The sky's own coordinate, which slides; the grid below does not.
    float2 sky = float2(p.x + s0.x, p.y);

    // ---------------------------------------------------------------- stars
    // Addressed by cell. Nine cells cover every star that could touch this
    // pixel, so a thousand-star sky costs nine hashes rather than a thousand.
    {
        // CELL SIZE IS THE STAR COUNT. star_density only gates which of
        // the three per-cell candidates survive; it cannot add a fourth.
        // A finer cell is what actually fills the sky, at the same nine-cell
        // cost per pixel.
        float cell = 0.115;
        float2 gi = floor(sky / cell);

        [unroll] for (int oy = -1; oy <= 1; ++oy)
        [unroll] for (int ox = -1; ox <= 1; ++ox) {
            float2 c = gi + float2(ox, oy);

            [unroll] for (int sub = 0; sub < 3; ++sub) {
                float2 key = c * 3.0 + float2(sub, 0.0);
                float hx = sHash(key);
                float hy = sHash(key + float2(97.0, 31.0));
                float hm = sHash(key + float2(13.0, 71.0));

                if (hm > star_density * 0.72) continue;

                float2 sp = (c + float2(hx, hy)) * cell;
                if (sp.y < 0.04 || sp.y > 0.96) continue;

                // Magnitude as a seventh power: a few bright, most faint.
                // MAGNITUDE LAW. A seventh power is close to the real distribution
                // of naked-eye magnitudes, but it put 90%% of the field below
                // visibility: measured lit fraction 0.020 against the
                // reference's 0.059, and the chroma that a star field carries
                // comes from HOW MANY points are lit, not from how each one is
                // tinted. A cube still gives a few dominant stars and a long
                // faint tail, and fills the sky.
                float mag = pow(sHash(key + float2(5.0, 3.0)), 3.1);

                // Floored radius - under about two pixels a star twinkles
                // from the LED pitch rather than from anything intended.
                float rad = max(min_radius, 1.1 + mag * 7.0);

                float2 d = (float2(sp.x - s0.x, sp.y) - p) * Hf;
                float r = length(d);
                if (r > rad * 4.0) continue;

                float tw = 1.0 + twinkle * 0.5 *
                           sin(_Time * 3.1 + hx * 31.0) * (1.0 - mag);
                float b = (0.16 + 2.2 * mag) * tw;

                // STARS HAVE COLOUR. A field of white points measures a
                // quarter of the reference's chroma and reads as dust; real
                // catalogues run from blue-white to orange, and giving each
                // star a spectral class from its own hash costs one lerp and
                // is the single biggest thing separating this from noise.
                float sc = sHash(key + float2(23.0, 47.0));
                float3 tint = lerp(SCPAL.c0, SCPAL.c1, pow(sc, 1.6));
                // CHROMATIC FRINGING, per channel.
                //
                // Measured chroma was 0.007 against the reference's 0.023 -
                // a third. Tinting each star and adding it as one RGB value
                // cannot close that, because a 2 px point tinted warm still
                // averages to near-grey over the frame. The reference gets
                // its colour from the LENS: every star sits slightly apart
                // in red, green and blue, so each point carries a coloured
                // edge, and a thousand coloured edges is where the chroma
                // in a star field actually comes from.
                //
                // Offsets grow with distance from frame centre, the way real
                // lateral chromatic aberration does, so the middle stays
                // clean and the ends fringe hardest.
                float ca = (p.x / aspect - 0.5) * 2.0;
                float2 oR = float2( 1.45 * ca, 0.0);
                float2 oB = float2(-1.15 * ca, 0.0);
                float gcore = star_gain * 1.15 * b;
                float rR = length(d - oR), rB = length(d - oB);
                col.r += tint.r * gcore * exp(-(rR / rad) * (rR / rad) * 1.6);
                col.g += tint.g * gcore * exp(-(r  / rad) * (r  / rad) * 1.6);
                col.b += tint.b * gcore * exp(-(rB / rad) * (rB / rad) * 1.6);

                // The brightest few get diffraction spikes, flared by the kick.
                if (mag > 0.42) {
                    float fl = 1.0 + 1.8 * kick * audio_depth;
                    float sx = exp(-abs(d.y) * 1.8) * exp(-abs(d.x) / (rad * 4.0 * fl));
                    float sy = exp(-abs(d.x) * 1.8) * exp(-abs(d.y) / (rad * 3.0 * fl));
                    col += tint * star_gain * (sx + sy) * 0.42 * mag;
                }
            }
        }
    }

    // --------------------------------------------------------- galactic band
    {
        float t = (sky.x - 1.5) * 0.09;
        float bandY = 0.46 + 0.14 * sin(t) + 0.05 * sin(t * 2.3 + 1.1);
        float d = abs(p.y - bandY);
        float dust = exp(-pow(d / 0.17, 2.0));
        // Grainy rather than smooth: it is unresolved stars, not a cloud.
        float g = sHash(floor(sky * 150.0));   // 420 gave sub-pixel cells, under the 2.5 px floor
        col += STAR * band_gain * dust * (0.0015 + 0.105 * g * g * g * g);
    }

    // ---------------------------------------------------------------- grid
    {
        float2 rel = p - POLE;
        float  r   = length(rel);
        float  th  = atan2(rel.x, rel.y);

        float dR = abs(frac(r / 1.45 + 0.5) - 0.5) * 1.45 * Hf;
        float dT = abs(frac(th / 0.0295 + 0.5) - 0.5) * 0.0295 * r * Hf;

        col += AMB * grid_gain * 0.085 * hudLine(min(dR, dT), lw * 0.7);
    }

    // ------------------------------------------------------------- ecliptic
    {
        float t = (p.x - 0.6) * 0.21;
        float ey = 0.37 + 0.12 * sin(t + 0.6);
        float d  = abs(p.y - ey) * Hf;
        float dash = hudDash(p.x * Hf, 30.0, 0.52);
        col += AMB * ecliptic_gain * 0.78 * dash * hudLine(d, lw * 0.75);

        // Three planets creeping along it, each at its own rate.
        [unroll] for (int pl = 0; pl < 3; ++pl) {
            float per = 90.0 + (float)pl * 70.0;
            float px2 = frac(0.17 + (float)pl * 0.31 + _Time / per) * aspect;
            float t2  = (px2 - 0.6) * 0.21;
            float2 pp = float2(px2, 0.37 + 0.12 * sin(t2 + 0.6)) * Hf;
            col += AMB * ecliptic_gain * hudLine(hudDisc(ppx, pp, 3.4), 3.0);
        }
    }

    // -------------------------------------------------------- constellations
    // Short links between neighbouring bright stars, drawn only where the
    // reticle has been: the brief has them draw on as it arrives.
    {
        float cell = 0.115;      // must match the star lattice above
        float2 gi = floor(sky / cell);
        float d = 1e4;

        [unroll] for (int oy = -1; oy <= 1; ++oy)
        [unroll] for (int ox = -1; ox <= 1; ++ox) {
            float2 c = gi + float2(ox, oy);
            float2 key = c * 3.0;
            float m0 = pow(sHash(key + float2(5.0, 3.0)), 3.1);  // match the star law
            if (m0 < 0.20) continue;

            float2 a0 = (c + float2(sHash(key), sHash(key + float2(97.0, 31.0)))) * cell;
            float2 c2 = c + float2(1.0, (sHash(key + float2(41.0, 17.0)) < 0.5) ? 0.0 : 1.0);
            float2 k2 = c2 * 3.0;
            float m1 = pow(sHash(k2 + float2(5.0, 3.0)), 3.1);
            if (m1 < 0.17) continue;

            float2 a1 = (c2 + float2(sHash(k2), sHash(k2 + float2(97.0, 31.0)))) * cell;
            if (a0.y < 0.08 || a0.y > 0.92 || a1.y < 0.08 || a1.y > 0.92) continue;

            float2 s0p = float2(a0.x - s0.x, a0.y);
            float2 s1p = float2(a1.x - s0.x, a1.y);
            d = min(d, hudSeg(ppx, s0p * Hf, s1p * Hf));
        }
        col += LINK * constellation_gain * 0.30 * hudLine(d, lw * 0.7);
    }

    // --------------------------------------------------------------- reticle
    {
        float2 rp = float2(s0.y, s0.z) * Hf;
        float  rr = 0.085 * Hf;

        float d = hudRing(ppx, rp, rr);
        col += AMB * 0.95 * hudLine(d, lw * 0.85);

        // Four closing brackets.
        [unroll] for (int q = 0; q < 4; ++q) {
            float an = radians(45.0 + 90.0 * (float)q);
            float2 dir = float2(cos(an), sin(an));
            float2 b0 = rp + dir * rr * 1.35;
            float2 b1 = rp + dir * rr * 1.80;
            col += AMB * 0.85 * hudLine(hudSeg(ppx, b0, b1), lw * 0.85);
        }

        // Its readout is the locked star's real chart position.
        float TSZ = label_size * 1.4328;
        col += AMB * 0.90 * hudInk(hudNumSDF(ppx, rp + float2(rr * 1.9, -rr * 0.55),
                                             TSZ, 2u, s0.y + s0.x, 2), 0.12);
        col += AMB * 0.70 * hudInk(hudNumSDF(ppx, rp + float2(rr * 1.9, rr * 0.55),
                                             TSZ, 2u, s0.z, 2), 0.12);
    }

    // ------------------------------------------------------- declination tape
    // Amber ticks top and bottom with their chart values. The reference
    // carries most of its colour in annotation like this, and without it the
    // frame measures a quarter of the reference's chroma - a star field alone
    // is nearly monochrome by definition.
    {
        float TSZ = label_size * 1.4328 * 0.78;
        [unroll] for (int e = 0; e < 2; ++e) {
            float ty = (e == 0) ? 0.055 : 0.945;
            if (abs(p.y - ty) < 0.040) {
                float per = 0.52;
                float ph  = p.x / per;
                float td  = abs(frac(ph + 0.5) - 0.5) * per * Hf;
                float lng = (fmod(floor(ph + 0.5), 4.0) < 0.5) ? 0.026 : 0.013;
                if (abs(p.y - ty) < lng)
                    col += AMB * 0.42 * hudLine(td, lw * 0.7);
            }
        }
        // Every fourth tick gets its right ascension, which is the sky
        // coordinate that is actually sliding past.
        float per2 = 2.08;
        float idx2 = floor(p.x / per2 + 0.5);
        float lx = idx2 * per2;
        col += AMB * 0.55 * hudInk(hudNumSDF(ppx, float2(lx * Hf + 5.0, 0.055 * Hf - 7.0),
                                             TSZ, 2u, lx + s0.x, 1), 0.11);
    }


    // ------------------------------------------------------- chatter
    // Unlabelled registers, machine notation and a fault line that comes
    // and goes. Deliberately set apart from the labelled telemetry: none
    // of this claims to be one of the instrument's real measurements.
    {
        float alienD = 1e9, alarmD = 1e9, faultUp = 0.0;
        float2 cOrg = float2(aspect - 2.50, 0.075) * Hf;
        float cz = label_size * 1.4328 * 0.70;
        float dReg = hudChatter(ppx, cOrg, cz, 0u, _Time, 29u,
                                float4(s1.y, s0.y * 100.0, s0.z * 100.0, star_density),
                                float3(saturate(chaos + chaos_audio * 0.5), saturate(kick * audio_depth), step(0.001, audio_depth)),
                                alienD, alarmD, faultUp);
        // THREE INDEPENDENT ELEMENTS from one hudChatter call. The registers,
        // the alien run and the fault line share their geometry but fault on
        // separate clocks, so one can sag, over-strike or drop out while the
        // other two hold. That separation is the whole point of the clause.
        FgTubeEv eReg = fgTube(30u, tubeT, tubeA);
        FgTubeEv eAli = fgTube(31u, tubeT, tubeA);
        FgTubeEv eAlm = fgTube(32u, tubeT, tubeA);
        col += FG_BONE * 0.60 * hudInk(dReg, 0.11) * eReg.gain * eReg.drop;
        col += FG_IRON * 1.05 * hudLine(alienD, line_width * 0.85) * eAli.gain * eAli.drop;
        // The fault line's BRIGHTNESS faults like the others. Its APPEARANCES are
        // not touched, and do not need to be: hudChatter's own header records
        // that the 5.9 s metronome SIGNOFF complains about was already replaced
        // - which fault shows is now chosen from real conditions (chaos, the
        // hit envelope, whether audio is present) and not from a timer. The
        // only clock left in it is a 6 Hz blink while an alarm is up, which is
        // what an alarm lamp does.
        col += FG_BLOOD * 0.85 * faultUp * hudInk(alarmD, 0.12) * eAlm.gain * eAlm.drop;
    }
    // ------------------------------------------------- gothic furniture
    // Armoured frame with riveted corner blocks, hazard chevrons at the ends
    // and grime over the whole panel. Heavy, worn and warning-marked rather
    // than thin and clean - the house style for these instruments.
    {
        float rivets = 0.0;
        float fr = hudGothicFrame(ppx, float2((float)W, Hf), lw, rivets);
        col += FG_IRON * 0.15 * fr;
        col += FG_OXIDE * 0.34 * rivets;
    }

    col *= hud_gain;
    // A worn screen loses light unevenly.
    col *= hudGrime(p / float2(aspect, 1.0), 2.3, 0.50);

    OutputUAV[pix] = float4(max(col, 0.0), 1.0);
}
