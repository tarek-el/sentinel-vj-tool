// 26 AXIAL SERIES - clocks and the reader's state machine. One thread.
//
// The same target-and-hold reader as G25, for the same reason: a reader that
// advances at a constant rate is a bar crossing the wall on a fixed period,
// which is the 1.6 s repeat the time audit caught on L04.
//
// What is different here is that the SERIES ITSELF travels, continuously, so
// unlike G25 this look is never a still photograph between retargets. The
// scroll and the spin are deliberately incommensurate.
//
// St[0] = (reader position in vertebra index, breathe phase, hit envelope, -)
// St[1] = (visit counter, target index, previous index, travel progress)
// St[2] = (dwell timer, kick envelope, total elapsed, spin accumulator turns)
// St[3] = (scroll position in slots, -, -, -)

#include "../_shared/fg_spine.hlsli"

RWStructuredBuffer<float4> St : register(u0);

float spHash(float n) { return frac(sin(n * 127.1 + 311.7) * 43758.5453123); }

[numthreads(1, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    float dt = clamp(_DeltaTime, 0.0, 0.1) * speed_mul;

    float4 a = St[0];
    float4 b = St[1];
    float4 c = St[2];
    float4 d = St[3];

    float kickE = saturate(kick) * audio_depth;
    c.y = max(kickE, c.y * pow(0.12, dt));          // kick envelope, fast decay
    a.z = max(saturate(hit), a.z * pow(0.25, dt));  // hit envelope

    c.z += dt;                                      // elapsed, for the readouts

    a.y = frac(a.y + dt * breathe_rate);            // breathe, own accumulator

    // Spin, in turns, wrapped at a whole turn so the wrap is exactly
    // continuous rather than an arbitrary numeric jump.
    c.w = frac(c.w + dt * spin_rate / 6.2831853);

    // SCROLL, wrapped at the series length. Wrapping at FG_SPINE_N rather than
    // letting the accumulator grow matters twice over: it keeps the slot
    // arithmetic in the marcher inside single-precision comfort for a set that
    // runs for hours, and because slot i and slot i+25 show the SAME vertebra,
    // the wrap is invisible instead of being a cut.
    // d.x is in SLOTS, so the advance is added in slots and the wrap divides
    // by the series length before frac and multiplies back after.
    //
    // The first version of this line was
    //     d.x = frac(d.x + dt * scroll_rate / N) * N;
    // which mixes the two scales: frac() of a slot position at, say, 12.0
    // throws the 12 away. The position then went 0.014, 0.37, 9.24, 6.02,
    // 0.39 on consecutive frames - chaos, not a scroll. It LOOKED fine in
    // stills and even in a six-frame filmstrip, because every frame is a
    // plausible picture of a spine. What caught it was the lag curve: frames
    // 0.1 s apart differed as much as frames 30 s apart, which no motion this
    // slow can do.
    d.x = frac((d.x + dt * scroll_rate) / (float)FG_SPINE_N) * (float)FG_SPINE_N;

    float last = (float)(FG_SPINE_N - 1);

    if (b.x < 0.5) {
        b.x = 1.0;
        b.z = 9.0;
        b.y = 17.0;
        b.w = 0.0;
        a.x = 9.0;
        c.x = 0.0;
        d.x = 0.0;
    }

    bool retarget = false;

    if (b.w < 1.0) {
        b.w = saturate(b.w + dt / max(scan_travel, 0.05));
        float t = b.w;
        t = t * t * (3.0 - 2.0 * t);
        // TRAVEL THE SHORT WAY ROUND. The series is a ring - vertebra 24 and
        // vertebra 0 are neighbouring slots on the wall - so a plain lerp
        // from 23 to 1 walks backwards through all twenty-two plates between
        // them and flashes every one of them on the way. The reader has to
        // take the shortest wrapped path, which is also the one it looks
        // like it is taking.
        float dlt = b.y - b.z;
        dlt -= round(dlt / (float)FG_SPINE_N) * (float)FG_SPINE_N;
        a.x = fmod(b.z + dlt * t + (float)FG_SPINE_N, (float)FG_SPINE_N);
    } else {
        c.x += dt;
        a.x = b.y;
        if (c.x >= scan_dwell) retarget = true;
    }

    if (a.z > 0.85 && b.w > 0.25) retarget = true;

    if (retarget) {
        b.x += 1.0;
        c.x = 0.0;
        b.z = a.x;
        float h  = spHash(b.x * 1.7);
        float h2 = spHash(b.x * 3.1 + 5.0);
        float nearT = b.z + (h < 0.5 ? -1.0 : 1.0) * (1.0 + floor(h2 * 2.0));
        float farT  = h2 * last;
        float tgt   = lerp(nearT, farT, step(1.0 - scan_jump * 0.55, h));
        // KEEP THE READER ON A PLATE THAT IS ACTUALLY ON THE WALL. The series
        // shows about thirteen of the twenty-five vertebrae at a time, so a
        // reader free to target any index spends half of a set accenting a
        // plate nobody can see - and that accent is the only hue in the frame.
        // The first 60 s filmstrip had no amber at all in four of its six
        // frames, which is not subtle once you look for it. No reflection off
        // the ends is needed any more: the series wraps, so there are no ends.
        //
        // The vertebra at frame centre is the one whose slot the scroll is on,
        // so targets are pulled to within five plates of it - inside the
        // visible thirteen, with a margin for the dwell's own drift.
        float vc  = fmod(round(d.x), (float)FG_SPINE_N);
        float rel = tgt - vc;
        rel -= round(rel / (float)FG_SPINE_N) * (float)FG_SPINE_N;
        rel  = clamp(rel, -5.0, 5.0);
        tgt  = fmod(vc + rel + (float)FG_SPINE_N, (float)FG_SPINE_N);
        b.y = clamp(tgt, 0.0, last);
        b.w = 0.0;
    }

    St[0] = a;
    St[1] = b;
    St[2] = c;
    St[3] = d;
}
