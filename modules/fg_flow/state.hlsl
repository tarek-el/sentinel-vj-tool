// Vortex shedding and the pulse phase. One thread, once per cook.
//
// SHEDDING IS AN EDGE, NOT A TIMER. A real cylinder sheds at its own Strouhal
// frequency; this one sheds on the project transport's beat, because the look
// has to lock to the music. The edge is taken from floor(_Beat) changing,
// which is a counter comparison and cannot double-fire inside one beat however
// fast this Module cooks - unlike a phase-crossing test, which fires on every
// cook where the phase happens to be small.
//
// Slot layout:
//   St[0] = (pulse phase, last beat index, shed count, hit envelope)
//   St[1 + i] = (x, y, circulation, age) per vortex, in screen heights

RWStructuredBuffer<float4> St : register(u0);

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1);

    float4 g = St[0];

    // The hit: flow speed x3 for about a bar, released on its own.
    g.w = max(saturate(hit), g.w * pow(0.25, dt));

    float U = flow_speed * speed_mul * (1.0 + 2.0 * g.w);

    // PHASE IS INTEGRATED, never time x rate: the speed changes live, from the
    // hit and from the master fader, and a rate change in time*rate makes the
    // whole pulse train jump to a new position.
    g.x += dt * pulse_rate * speed_mul * (1.0 + 2.0 * g.w);
    g.x = frac(g.x);

    // THE SLOW DRIFT GETS ITS OWN ACCUMULATOR, and it is read with WHOLE-TURN
    // multipliers only. The pulse phase above wraps with frac() once a cycle,
    // which is correct for the pulses because they are read as one full turn;
    // but the free-stream unsteadiness and the panel flicker were reading that
    // same phase at 0.21 and 0.13 of a turn, so every wrap moved them by a
    // fraction of a cycle and the whole upstream field hopped, about twice a
    // second. Two captures six seconds apart cannot see that - it is invisible
    // to every check in this project except watching it.
    float4 dr = St[17];
    dr.x += dt * 0.037 * speed_mul;
    dr.x = frac(dr.x);

    // A SECOND PULSE PHASE, at a rate that shares no common period with the
    // first. The pulse wave was one pure sine whose phase wrapped with g.x,
    // so the entire train repeated exactly once per 1/pulse_rate - 0.476 s at
    // the live value of 2.1. Measured on the cached pre-patch thumbnails: the
    // lag curve dipped to 0.0114 at 1.0 s and 0.0156 at 2.0 s against
    // shoulders of 0.0346 and 0.0395, so every multiple of the pulse period
    // was a near-repeat. That is the deepest loop in the show and the audit
    // had misread it as 29 s, which was only a far multiple of the same thing.
    //
    // 0.6137 is deliberately not a simple ratio: two trains at 1 and 0.6137
    // come back into phase only after about 1600 pulses, which at this rate
    // is over ten minutes.
    dr.y = frac(dr.y + dt * pulse_rate * 0.6137 * speed_mul * (1.0 + 2.0 * g.w));
    St[17] = dr;

    float beat = floor(_Beat);
    bool shed = (beat != g.y) && (_Playing > 0.5);
    g.y = beat;

    float a = cyl_radius;

    // Advect and age every vortex first, so a newly shed one is not moved on
    // the frame it is born.
    for (int i = 0; i < 16; ++i) {
        float4 v = St[1 + i];
        if (v.w > 0.0) {
            // A vortex street convects at roughly 80 % of the free stream.
            // STRETCHED by 2.75 here, deliberately and knowingly: at the
            // textbook rate a street shed one eddy per beat occupies about
            // six screen heights, so on a 13:1 wall the whole wake would sit
            // in the left half and the right half would be empty ruled lines.
            // Stretching the convection spreads one street across the full 26
            // m, which is the composition the reference frame shows. It makes
            // the drawing a slow-motion street rather than a wrong one: the
            // spacing-to-diameter ratio is what changes, not the physics of
            // any single eddy.
            // EACH VORTEX CONVECTS AT ITS OWN SPEED, set by how far off the
            // wake axis it was born. A wake has a velocity profile, so an
            // eddy nearer the axis is carried faster - and because the birth
            // offset already varies per shed, every eddy gets a slightly
            // different speed and the street's spacing drifts apart as it
            // travels instead of marching as a rigid train.
            //
            // This is the other half of the 1.0 s loop fix. A uniform
            // convection speed plus an alternating sign makes the whole wake
            // pattern repeat every TWO sheds, which at 120 BPM is exactly the
            // 1.0 s dip measured on the lag curve - 0.0127 against 0.0411 at
            // half the lag, a 69% dip and the deepest in the show.
            float yc = (_Resolution.y / max(min(_Resolution.y,
                        _Resolution.x / 2.0), 1.0)) * 0.5;
            float off = abs(v.y - yc) / max(a * 0.72, 1e-4);
            v.x += dt * U * 0.80 * 2.75 * (1.12 - 0.26 * saturate(off));
            v.w += dt;
            v.z *= pow(max(vortex_decay, 0.001), dt);
            // Retire it once it is off the right-hand end of the wall.
            if (v.x > 15.0) { v = float4(0.0, 0.0, 0.0, 0.0); }
        }
        St[1 + i] = v;
    }

    if (shed) {
        int slot = (int)fmod(g.z, 16.0);
        // Alternating sign above and below the wake axis: that alternation IS
        // the von Karman street, and it is why the wake snakes rather than
        // spreading.
        // THE ALTERNATION IS PERTURBED, and this is the 1.0 s loop's root.
        //
        // A strict +,-,+,- sequence makes the wake pattern repeat every TWO
        // sheds. At one shed per beat and 120 BPM that is exactly 1.0 s, and
        // the lag curve showed it as a dip to 31% of its shoulder - the
        // deepest periodicity in the show. Varying the convection speed and
        // the birth point only softened it to 39%, because the SIGN was
        // still a two-element cycle.
        //
        // A real street perturbed by upstream turbulence does occasionally
        // shed two of the same sign in a row and then recover. Here that
        // happens on about one shed in seven, chosen by a hash of the shed
        // index, so the sign sequence has no period at all while the street
        // still reads as an alternating wake.
        float flip = frac(sin(g.z * 45.233 + 9.1) * 13758.1234);
        float par  = fmod(g.z, 2.0) < 0.5 ? 1.0 : -1.0;
        float sgn  = (flip < 0.14) ? -par : par;
        float seed = frac(sin(g.z * 12.9898) * 43758.5453);

        // The separation point wanders, so births are not evenly spaced.
        // With a fixed birth point and a fixed cadence the street is a ruler;
        // a real separation point oscillates along the body.
        float seed2 = frac(sin(g.z * 78.233 + 3.7) * 24634.6345);

        St[1 + slot] = float4(
            // Vortices spawn just downstream of the cylinder, so this follows
            // the SCALED centre or they would shed where the cylinder is not.
            // `aspect` is not in scope in this pass, so it is derived here from
            // _Resolution rather than assumed. FG_REF_ASPECT 13.0 keeps the
            // reference frame exact: at 5616x432 this multiplier is 1.0.
            // Same pixel<->world pair as draw.hlsl: u = min(H, W / Xmin).
            // Derived locally because `aspect` is not in scope in this pass.
            cylinder_x * ((_Resolution.x / max(min(_Resolution.y,
                           _Resolution.x / 2.0), 1.0)) / 13.0)
                + a * (1.15 + 0.55 * (seed2 - 0.5)),
            (_Resolution.y / max(min(_Resolution.y, _Resolution.x / 2.0), 1.0)) * 0.5
                - sgn * a * (0.62 + 0.10 * seed),
            sgn * wake_strength * (0.80 + 0.35 * seed),
            0.0001);

        g.z += 1.0;
    }

    St[0] = g;
}
