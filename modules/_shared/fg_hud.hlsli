// FG HUD KIT - the drawing vocabulary shared by the instrument looks.
//
// Everything here works in PIXELS and returns SIGNED DISTANCES in pixels, so a
// line width is stated in the only unit that matters on this wall: the house
// rule is a minimum of 2.5 native px (about 12 mm on a 4.63 mm pitch), below
// which a line on a 26 m LED wall crawls and breaks up. Call hudLine with a
// width, never compare a distance against a magic number.
//
// TEXT IS REAL TEXT. The glyphs come from the signed-distance atlas the
// workspace ships for its UI kit (IBM Plex Sans Condensed and IBM Plex Mono,
// SIL OFL 1.1), vendored into this project at ../_shared/type/ together with
// its licence, which the agent manual permits for generic infrastructure with
// no creative identity of its own. hudGlyph is the workspace kit's
// ilRasterGlyph; the run and number layout below are this project's, because
// the kit's own text path is a display-list renderer built for interactive
// panels and this is a per-pixel show look with a handful of short labels.
//
// A look including this file must declare the atlas and point IL_TYPE_TEX at
// its slot:
//
//   assets:
//     - { name: type, type: texture, file: ../_shared/type/il_type.png, srgb: false }
//   ...
//     inputs:
//       - { slot: 1, source: "asset:type" }
//
//   #define IL_TYPE_TEX _Tex1
//   #include "../_shared/fg_hud.hlsli"

#ifndef FG_HUD_HLSLI
#define FG_HUD_HLSLI

// Resolved relative to the INCLUDING MODULE's directory, not to this file's,
// which is how the compiler's include handler works here - so it reads the
// same as the include of this file itself.
#include "../_shared/ui/il_type_metrics.hlsli"

// ---------------------------------------------------------------- strokes

// The house minimum, in native pixels. On a 4.63 mm pitch this is about 12 mm
// on the wall; below it a line crawls between pixel columns as it moves, which
// on a 26 m LED wall is the most visible defect a line look can have.
#define FG_MIN_STROKE   2.5
#define FG_EMPH_STROKE  3.5

// Anti-aliased coverage of a stroke of width w (px) from a signed distance.
// The +0.5 is the half-pixel that makes a w-wide line actually measure w wide
// rather than w-1 after rasterisation.
//
// THE WIDTH IS FLOORED HERE, not left to each caller. Every annotation in a
// HUD look wants to sit visually behind the main subject, and the obvious way to
// do that is a thinner line - which is exactly how a look ends up with 1.8 px
// leaders and 2.0 px ticks while its headline figure says 2.6. Hierarchy comes
// from BRIGHTNESS in this show, never from going under the floor, so the floor
// is applied where it cannot be forgotten.
float hudLine(float d, float w)
{
    return saturate(0.5 * max(w, FG_MIN_STROKE) - d + 0.5);
}

// Coverage of a filled region (d < 0 inside).
float hudFill(float d)
{
    return saturate(0.5 - d);
}

// INK FOR GLYPHS, and the one thing that must not go through hudLine.
//
// The 2.5 px floor is a rule about LINES - strokes whose width the author
// chose, and which crawl on a 4.63 mm pitch if they are too thin. A glyph's
// stroke width is chosen by the typeface, and dilating it to meet the floor
// adds about 1.25 px of ink on every side: at the briefed 15 px cap height
// that closes the counters of 0, 6, 8 and 9, and the readouts turn into rows
// of blobs. Measured on look 20's data block, where "2.00" rendered as two
// filled discs.
//
// Text is therefore drawn at its true shape with a half-pixel antialiased
// edge. `weight` adds a touch of ink for small sizes without closing
// anything; keep it under about 0.3.
float hudInk(float d, float weight)
{
    return saturate(0.5 + weight - d);
}

// ---------------------------------------------------------------- distances

float hudSeg(float2 p, float2 a, float2 b)
{
    float2 pa = p - a, ba = b - a;
    float h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-6));
    return length(pa - ba * h);
}

float hudRing(float2 p, float2 c, float r)   { return abs(length(p - c) - r); }
float hudDisc(float2 p, float2 c, float r)   { return length(p - c) - r; }

float hudBox(float2 p, float2 c, float2 half_)
{
    float2 d = abs(p - c) - half_;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// Outline of a rectangle.
float hudRect(float2 p, float2 c, float2 half_) { return abs(hudBox(p, c, half_)); }

float hudCross(float2 p, float2 c, float s)
{
    return min(hudSeg(p, c - float2(s, 0.0), c + float2(s, 0.0)),
               hudSeg(p, c - float2(0.0, s), c + float2(0.0, s)));
}

// A corner bracket, as used at the ends of an instrument frame.
float hudBracket(float2 p, float2 c, float2 half_, float len, float2 dir)
{
    float2 k = c + half_ * dir;
    return min(hudSeg(p, k, k - float2(len * dir.x, 0.0)),
               hudSeg(p, k, k - float2(0.0, len * dir.y)));
}

// Gate a stroke into dashes along a measured distance (both in px).
float hudDash(float along, float period, float duty)
{
    float f = frac(along / max(period, 1e-3));
    return (f < duty) ? 1.0 : 0.0;
}

// ---------------------------------------------------------------- liveness
//
// An instrument that holds perfectly still reads as a picture of an
// instrument. These are the cheap, honest ways to make one look switched on:
// things that blink on a clock, and things that tear.

// Hard on/off on a phase, with a duty cycle. Not a fade - a panel lamp is
// either lit or it is not, and the abruptness is the point.
float hudBlink(float phase, float duty)
{
    return (frac(phase) < duty) ? 1.0 : 0.0;
}

// A horizontal tear: how far this row is displaced, in screen heights.
//
// `amt` drives both how many bands are live and how far they throw. Each band
// is a hard-edged slab of rows with its own offset, so the image breaks into
// displaced strips rather than smearing - which is what the reference clips
// do and what a dropped frame on a real video link looks like. Returns 0 for
// every row outside a band, so the cost away from a tear is one hash.
float hudTear(float y, float seed, float amt)
{
    if (amt <= 0.001) return 0.0;
    float band = floor(y * 22.0 + seed * 7.0);
    float h    = frac(sin(band * 91.17 + seed * 53.7) * 43758.5453);
    if (h > 0.10 + 0.45 * amt) return 0.0;
    float g = frac(sin(band * 17.31 + seed * 11.9) * 24634.6345) - 0.5;
    return g * amt * 0.55;
}

// ---------------------------------------------------------------- CHAOS
//
// THE SHOW CONTROL. Every look in this set exposes one `chaos` parameter,
// 0 to 1, and one `chaos_audio` depth that adds the live kick on top of it.
// This is the fader the operator rides into a drop: at 0 the look is the
// clean instrument it was designed as, and at 1 it is coming apart.
//
// It is ONE number deliberately. A dozen separate glitch controls cannot be
// played live - by the time the operator has found the right one the drop has
// gone - so each look spends its single chaos value on whatever actually
// wrecks that particular image, and all of them agree on the range.
//
// Call fgChaos once, at the top of the draw pass, and feed its result to the
// tear, the jitter and whatever else the look does with it.
float fgChaos(float slider, float audioDepth, float kickEnv)
{
    return saturate(slider + audioDepth * kickEnv);
}

// Hard per-band colour separation, the way a failing link splits channels.
// Returns the x offset for a given channel, in screen heights.
float fgChaosSplit(float ch, float amt, float seed)
{
    float h = frac(sin(seed * 71.13 + ch * 19.7) * 43758.5453) - 0.5;
    return h * amt * 0.012;
}

// Blocky vertical jitter: quantises a coordinate into chunks that jump.
float fgChaosJitter(float x, float amt, float seed)
{
    if (amt <= 0.001) return 0.0;
    float blk = floor(x * 9.0 + seed * 3.0);
    float h   = frac(sin(blk * 37.71 + seed * 13.1) * 24634.6345) - 0.5;
    return h * amt * 0.09;
}

// ---------------------------------------------------------------- GOTHIC
//
// THE HOUSE STYLE FOR THESE INSTRUMENTS IS DYSTOPIC, not clean.
//
// The difference is mostly weight and dirt. A modern instrument is thin,
// even, cyan and pristine; a grim-future one is heavy, riveted, lit
// unevenly, stencilled rather than typeset, and marked with hazard chevrons
// because the machine is dangerous. Nothing here is decoration for its own
// sake - every piece is apparatus the panel would actually carry.
//
// Deliberately NO skulls, no iconography, no ornament. The menace comes from
// the engineering: thick armour, warning stripes, oxide instead of cyan, and
// a surface that is visibly worn.

static const float3 FG_IRON  = float3(0.60, 0.63, 0.68);   // cold steel chrome
static const float3 FG_OXIDE = float3(1.00, 0.42, 0.10);   // rust warning amber
static const float3 FG_BLOOD = float3(0.95, 0.10, 0.06);   // alarm only
static const float3 FG_BILE  = float3(0.62, 0.86, 0.22);   // sickly secondary
static const float3 FG_BONE  = float3(0.92, 0.88, 0.76);   // stencil text

// Grime: slow, large-scale unevenness plus fine pitting. Multiplicative, so
// it dims rather than adds - a dirty screen loses light, it does not gain it.
// GRIME, with a direction.
//
// The first version was two crossed sine products, which makes an even
// quilt: every part of the panel equally dirty, which reads as a texture
// overlay rather than as a surface that has been somewhere. Real staining on
// a vertical plate has a direction, because water and dust run DOWN it, and
// it pools at the bottom and in the corners where nothing wipes.
//
// Three layers:
//   - the original mottle, for unevenness in the glass itself
//   - vertical streaks that run from the top edge and fade out downward,
//     each at its own width and darkness, which is what actually reads as
//     neglect
//   - a bottom-edge and corner pool, darkest where muck collects
//
// It only ever DARKENS. A grime function that can brighten is a lighting
// effect wearing a dirt costume.
float hudGrime(float2 uv, float seed, float amt)
{
    float a = sin(uv.x * 7.3 + seed) * sin(uv.y * 5.1 - seed * 0.7);
    float b = sin(uv.x * 23.0 - seed * 1.3) * sin(uv.y * 17.0 + seed);
    float mottle = 0.5 + 0.5 * (0.60 * a + 0.40 * b);

    // Streaks. Hashing a quantised x gives hard-edged runs of varying width
    // instead of a smooth wobble, which is how a drip track actually looks.
    float col = floor(uv.x * 190.0 + seed * 13.0);
    float h1 = frac(sin(col * 12.9898 + seed) * 43758.5453);
    float h2 = frac(sin(col * 78.2330 + seed * 2.1) * 24634.6345);
    float runLen = 0.25 + 0.75 * h2;                   // how far down it goes
    float streak = step(h1, 0.26) * saturate(1.0 - uv.y / runLen) * (0.4 + 0.6 * h1 * 3.8);

    // Pooling along the bottom edge and into the corners.
    float pool = pow(saturate(uv.y * 1.06), 3.5) * 0.55;
    float cornr = pow(saturate(abs(uv.x * 2.0 - 1.0)), 6.0) * 0.45;

    float dirt = saturate(mottle * 0.55 + streak * 0.75 + pool + cornr);
    return 1.0 - amt * dirt;
}

// A hazard chevron band: diagonal stripes, as painted on anything that moves
// or bites. `h` is the band's half height about `cy`, in pixels.
float hudChevrons(float2 ppx, float cy, float h, float period)
{
    if (abs(ppx.y - cy) > h) return 0.0;
    float d = frac((ppx.x + (ppx.y - cy) * 1.6) / period);
    float edge = smoothstep(0.0, 0.06, min(d, 1.0 - d));
    float fade = 1.0 - smoothstep(h * 0.55, h, abs(ppx.y - cy));
    return (d < 0.5 ? 1.0 : 0.0) * edge * fade;
}

// A rivet: a small filled stud with a darker centre, as on a bolted plate.
float hudRivet(float2 ppx, float2 c, float r)
{
    float d = length(ppx - c);
    return saturate(1.0 - smoothstep(r * 0.55, r, d)) -
           0.55 * saturate(1.0 - smoothstep(r * 0.18, r * 0.34, d));
}

// THE ARMOURED FRAME. Heavy chamfered corner blocks with rivets, a double
// rule inset from the edge, and a notch at the top and bottom centre. This
// replaces the thin four-bracket frame every look started with - that frame
// read as a modern viewfinder, which is exactly the wrong century.
//
// Returns coverage, so the caller multiplies by its own colour.
float hudGothicFrame(float2 ppx, float2 res, float lw, out float rivets)
{
    rivets = 0.0;
    float2 c = res * 0.5;
    float2 h = res * 0.5 - 10.0;

    // Double rule.
    float d = abs(hudBox(ppx, c, h));
    float d2 = abs(hudBox(ppx, c, h - 9.0));
    float cov = hudLine(d, lw * 1.5) + 0.45 * hudLine(d2, lw * 0.8);

    // Chamfered corner blocks.
    float blk = 1e4;
    [unroll] for (int q = 0; q < 4; ++q) {
        float2 sgn = float2((q & 1) ? 1.0 : -1.0, (q & 2) ? 1.0 : -1.0);
        float2 k = c + h * sgn;
        float2 bc = k - sgn * float2(58.0, 30.0);
        blk = min(blk, abs(hudBox(ppx, bc, float2(56.0, 28.0))));
        // Three rivets per block.
        [unroll] for (int r = 0; r < 3; ++r) {
            float2 rp = bc + float2(((float)r - 1.0) * 30.0, 0.0);
            rivets += hudRivet(ppx, rp, 5.0);
        }
    }
    cov += hudLine(blk, lw * 1.2);

    // Angled corner gussets - the brace a heavy housing needs, and the
    // single cheapest thing that stops the frame reading as a rectangle.
    [unroll] for (int g = 0; g < 4; ++g) {
        float2 sgn = float2((g & 1) ? 1.0 : -1.0, (g & 2) ? 1.0 : -1.0);
        float2 k = c + h * sgn;
        float2 p0 = k - sgn * float2(104.0, 0.0);
        float2 p1 = k - sgn * float2(0.0, 52.0);
        cov += 0.75 * hudLine(hudSeg(ppx, p0, p1), lw * 1.1);
        // and the stub that ties the diagonal back to the rule
        cov += 0.55 * hudLine(hudSeg(ppx, lerp(p0, p1, 0.5),
                                     k - sgn * float2(40.0, 20.0)), lw * 0.8);
    }

    // Centre notches, top and bottom.
    [unroll] for (int t = 0; t < 2; ++t) {
        float yy = (t == 0) ? (c.y - h.y) : (c.y + h.y);
        float2 nc = float2(c.x, yy);
        cov += hudLine(abs(hudBox(ppx, nc, float2(46.0, 7.0))), lw);
    }

    return cov;
}

// ---------------------------------------------------------------- glyphs

// Signed distance (px) to one glyph of the atlas, with `pen` at its origin.
// face 0 sans, 1 semibold, 2 mono. g is the glyph index (ASCII - 32).
// This is the workspace UI kit's ilRasterGlyph, unchanged.
float hudGlyph(float2 p, float2 pen, float k, uint face, uint g)
{
    float2 q = (p - pen) / k + IL_TYPE_ORIGIN;
    if (any(q < 0.5) || any(q > IL_TYPE_CELL - 0.5)) return 1e4;
    float2 cell = float2((float)(g % IL_TYPE_COLS), (float)(g / IL_TYPE_COLS)) * IL_TYPE_CELL;
    float4 t = IL_TYPE_TEX.SampleLevel(LinearSampler, (cell + q) / IL_TYPE_ATLAS, 0);
    float v = (face == 0u) ? t.r : ((face == 1u) ? t.g : t.b);
    return (0.5 - v) * 2.0 * IL_TYPE_SPREAD * k;
}

float hudAdv(uint face, uint g)
{
    return IL_TYPE_ADV[face * IL_TYPE_COUNT + min(g, IL_TYPE_COUNT - 1u)];
}

// A string of up to 16 characters, packed four per uint, low byte first.
// Returns the signed distance to the run, with `pen` at the baseline origin.
//
// The whole run is rejected against its own bounding box before any glyph is
// touched, so a label costs one compare for the overwhelming majority of the
// wall. Only pixels actually inside a label's box pay for its glyph loop.
float hudTextSDF(float2 p, float2 pen, float size, uint face, uint4 s, uint n)
{
    float k = size / IL_TYPE_EM;

    // Run width, for the bound and for alignment.
    float w = 0.0;
    [loop] for (uint i = 0u; i < n; ++i) {
        uint c = (s[i >> 2] >> ((i & 3u) * 8u)) & 0xFFu;
        w += hudAdv(face, (c < 32u) ? 0u : (c - 32u));
    }
    w *= k;

    float asc  = IL_TYPE_ASC[face]  * k;
    float desc = IL_TYPE_DESC[face] * k;
    float ox   = IL_TYPE_ORIGIN.x   * k;
    if (p.x < pen.x - ox || p.x > pen.x + w + ox ||
        p.y < pen.y - asc || p.y > pen.y + desc) return 1e4;

    float d = 1e4;
    float x = pen.x;
    [loop] for (uint j = 0u; j < n; ++j) {
        uint c = (s[j >> 2] >> ((j & 3u) * 8u)) & 0xFFu;
        uint g = (c < 32u) ? 0u : (c - 32u);
        d = min(d, hudGlyph(p, float2(x, pen.y), k, face, g));
        x += hudAdv(face, g) * k;
    }
    return d;
}

// Width of a packed run, in px. For right-aligning a readout against a value
// that changes width as it counts.
float hudTextW(uint4 s, uint n, float size, uint face)
{
    float w = 0.0;
    [loop] for (uint i = 0u; i < n; ++i) {
        uint c = (s[i >> 2] >> ((i & 3u) * 8u)) & 0xFFu;
        w += hudAdv(face, (c < 32u) ? 0u : (c - 32u));
    }
    return w * size / IL_TYPE_EM;
}

// ---------------------------------------------------------------- numbers
//
// THIS IS WHY THE HUD LOOKS CAN BE HONEST: a readout is built from the number
// the look actually holds this frame, so it cannot drift away from the thing
// it labels.
//
// NO LOCAL ARRAYS. The obvious implementation builds the digits into a char
// buffer and packs it, but a dynamically indexed local array cannot be written
// in a loop the compiler is not allowed to unroll, and the loop here cannot be
// unrolled because its length depends on the value. So each character is
// derived arithmetically from its own position instead - which costs a divide
// per glyph and removes the buffer altogether.

// How many characters hudNumSDF will draw for this value.
uint hudNumLen(float v, int decimals)
{
    float a = abs(v);
    float scale = pow(10.0, (float)max(decimals, 0));
    float ip = floor(a);
    if (floor((a - ip) * scale + 0.5) >= scale) ip += 1.0;

    uint nd = 1u;
    [loop] for (uint q = 0u; q < 11u; ++q) {
        if (ip < 10.0) break;
        ip = floor(ip / 10.0);
        nd++;
    }
    return (v < 0.0 ? 1u : 0u) + nd + (decimals > 0 ? 1u + (uint)decimals : 0u);
}

float hudNumW(float v, int decimals, float size, uint face)
{
    // The mono face has one advance for every glyph, which is the whole point
    // of setting a readout in it: the number does not shuffle sideways as it
    // counts.
    return (float)hudNumLen(v, decimals) * IL_MONO_ADV * size / IL_TYPE_EM;
}

// Draw a live value. Returns the signed distance to the run.
float hudNumSDF(float2 p, float2 pen, float size, uint face, float v, int decimals)
{
    float k = size / IL_TYPE_EM;

    bool  neg = (v < 0.0);
    float a   = abs(v);
    float scale = pow(10.0, (float)max(decimals, 0));
    float ip = floor(a);
    float fp = floor((a - ip) * scale + 0.5);
    if (fp >= scale) { ip += 1.0; fp -= scale; }

    uint nd = hudNumLen(v, decimals);
    uint ni = nd - (neg ? 1u : 0u) - (decimals > 0 ? 1u + (uint)decimals : 0u);

    float w = (float)nd * IL_MONO_ADV * k;
    float asc  = IL_TYPE_ASC[face]  * k;
    float desc = IL_TYPE_DESC[face] * k;
    float ox   = IL_TYPE_ORIGIN.x   * k;
    if (p.x < pen.x - ox || p.x > pen.x + w + ox ||
        p.y < pen.y - asc || p.y > pen.y + desc) return 1e4;

    float d = 1e4;
    float x = pen.x;

    [loop] for (uint i = 0u; i < nd; ++i) {
        uint c;
        if (neg && i == 0u) {
            c = 45u;                                     // '-'
        } else {
            uint j = i - (neg ? 1u : 0u);
            if (j < ni) {
                float div = pow(10.0, (float)(ni - 1u - j));
                c = 48u + (uint)fmod(floor(ip / div), 10.0);
            } else if (j == ni) {
                c = 46u;                                 // '.'
            } else {
                uint kk = j - ni - 1u;
                float div = pow(10.0, (float)((uint)decimals - 1u - kk));
                c = 48u + (uint)fmod(floor(fp / div), 10.0);
            }
        }
        d = min(d, hudGlyph(p, float2(x, pen.y), k, face, c - 32u));
        x += IL_MONO_ADV * k;
    }
    return d;
}

// Pack a literal, for the fixed part of a label. Written as four uints by the
// caller; this is only a readability helper.
#define FG_C4(a, b, c, d) ((uint)(a) | ((uint)(b) << 8) | ((uint)(c) << 16) | ((uint)(d) << 24))


// ===================================================================== CHATTER
//
// The instruments were too calm. A real one that is working hard is
// never still: counters run, a line logs a fault and clears it, and
// there is always some notation on it that you do not have the key to.
//
// Three pieces, all on stepped clocks so they read as EVENTS rather
// than as animation. Nothing here invents a measurement and presents
// it as one of the look's real readings - these are deliberately
// unlabelled registers and machine notation, sitting apart from the
// labelled telemetry so they cannot be mistaken for it.

// An alien glyph. NOT the Latin atlas with the serial numbers filed
// off: it is constructed from a stem, hashed crossbars, an optional
// hook and an optional counter-dot, so it has the regularity of a
// script without resembling one. 64 distinct marks from the index.
float hudAlien(float2 ppx, float2 c, float s, uint idx)
{
    uint h = idx * 2654435761u; h ^= h >> 13; h *= 2246822519u; h ^= h >> 16;

    float d = 1e9;
    float hs = s * 0.5;

    // Stem: vertical, or leaning one way or the other.
    float lean = ((h & 3u) == 0u) ? 0.30 : (((h & 3u) == 1u) ? -0.30 : 0.0);
    d = min(d, hudSeg(ppx, c + float2(-lean * hs, -hs), c + float2(lean * hs, hs)));

    // One to three crossbars at hashed heights, each its own width.
    uint nb = 1u + ((h >> 2) & 1u) + ((h >> 9) & 1u);
    [unroll] for (uint b = 0u; b < 3u; ++b) {
        if (b >= nb) break;
        uint hb = h >> (3u * b + 4u);
        float ty = -0.55 + 0.55 * (float)(hb & 3u);          // -0.55 .. 1.1
        float w  = 0.20 + 0.14 * (float)((hb >> 2) & 3u);
        float side = ((hb >> 4) & 1u) ? 1.0 : -1.0;
        float2 a0 = c + float2(0.0, ty * hs);
        float2 a1 = a0 + float2(side * w * s, 0.0);
        d = min(d, hudSeg(ppx, a0, a1));
    }

    // A hook at one end, which is what stops them reading as tally marks.
    if ((h & 16u) != 0u) {
        float2 e = c + float2(lean * hs, hs);
        d = min(d, hudRing(ppx, e + float2(s * 0.17, 0.0), s * 0.17));
    }
    // A detached dot: punctuation in a script nobody here reads.
    if ((h & 64u) != 0u)
        d = min(d, hudDisc(ppx, c + float2(s * 0.34, -hs * 0.6), s * 0.055));

    return d;
}

// A run of alien glyphs, advancing left to right.
float hudAlienRun(float2 ppx, float2 pen, float s, uint seed, uint n)
{
    float d = 1e9;
    float adv = s * 1.02;   // crossbars reach 0.46; 0.62 collided
    [loop] for (uint i = 0u; i < n; ++i)
        d = min(d, hudAlien(ppx, pen + float2((float)i * adv, 0.0), s, seed * 31u + i));
    return d;
}

// A register that CHANGES. Two ways to feed it:
//
//   hudRegister     - a REAL value, held and re-read on a slow clock, so it
//                     reads as an instrument sampling rather than as a
//                     number animating every frame.
//   hudRegisterFree - a hashed value, for the handful of slots where no real
//                     quantity exists to show.
//
// Prefer the first. The manual is explicit that every number must derive
// from live state, and a real value also moves irregularly, which is most
// of what stops a readout looking like a loop.
float hudRegister(float2 ppx, float2 pen, float size, uint face,
                  float v, int decimals)
{
    return hudNumSDF(ppx, pen, size, face, v, decimals);
}

float hudRegisterFree(float2 ppx, float2 pen, float size, uint face,
                      float t, float rate, uint seed, int decimals, float scale)
{
    uint step = (uint)max(floor(t * rate + (float)(seed % 17u) * 0.37), 0.0);
    uint h = (step + seed * 7919u) * 2654435761u;
    h ^= h >> 15; h *= 2246822519u; h ^= h >> 13;
    float v = (float)(h & 0xffffu) / 65535.0 * scale;
    return hudNumSDF(ppx, pen, size, face, v, decimals);
}

// Machine status words, as packed ASCII for hudTextSDF.
void hudFaultWord(uint k, out uint4 s, out uint n)
{
    switch (k % 8u) {
        case 0u: s = uint4(0x4C554146u, 0x00000054u, 0x00000000u, 0x00000000u); n = 5u; break; // FAULT
        case 1u: s = uint4(0x4B434F4Cu, 0x534F4C20u, 0x00000054u, 0x00000000u); n = 9u; break; // LOCK LOST
        case 2u: s = uint4(0x41434552u, 0x0000004Cu, 0x00000000u, 0x00000000u); n = 5u; break; // RECAL
        case 3u: s = uint4(0x5245564Fu, 0x004E5552u, 0x00000000u, 0x00000000u); n = 7u; break; // OVERRUN
        case 4u: s = uint4(0x52474544u, 0x44454441u, 0x00000000u, 0x00000000u); n = 8u; break; // DEGRADED
        case 5u: s = uint4(0x53494F4Eu, 0x00000045u, 0x00000000u, 0x00000000u); n = 5u; break; // NOISE
        case 6u: s = uint4(0x53414942u, 0x00000000u, 0x00000000u, 0x00000000u); n = 4u; break; // BIAS
        default: s = uint4(0x4C494146u, 0x00004445u, 0x00000000u, 0x00000000u); n = 6u; break; // FAILED
    }
}

// The chatter block.
//
// `rv` carries FOUR REAL QUANTITIES from the calling look - whatever that
// instrument actually knows - and they are shown directly. `cond` carries
// the look's real trouble: chaos, the hit envelope, and whether audio is
// arriving. The fault line is raised BY THAT, not by a timer.
//
// The timer version was a metronome: up for one second in every 5.9, words
// in fixed order, identical on all eight looks. Over a minute that is ten
// identical cycles and it is exactly what makes a scene read as looping.
// Driven by real conditions it fires when the show does something, which is
// both honest and unpredictable.
float hudChatter(float2 ppx, float2 origin, float size, uint face,
                 float t, uint seed, float4 rv, float3 cond,
                 out float alien, out float alarm, out float faultMask)
{
    float lh = size * 1.35;
    float d = 1e9;

    d = min(d, hudRegister(ppx, origin,                       size * 0.78, face, rv.x, 0));
    d = min(d, hudRegister(ppx, origin + float2(0.0, lh),     size * 0.78, face, rv.y, 2));
    d = min(d, hudRegister(ppx, origin + float2(0.0, 2.0*lh), size * 0.78, face, rv.z, 1));
    d = min(d, hudRegister(ppx, origin + float2(0.0, 3.0*lh), size * 0.78, face, rv.w, 0));

    alien = hudAlienRun(ppx, origin + float2(0.0, 4.4 * lh), size * 0.85,
                        seed, 5u + (seed % 4u));

    // Which fault, and whether it is up, both from real conditions.
    //   cond.x  chaos 0..1          -> NOISE / DEGRADED / FAILED
    //   cond.y  hit envelope 0..1   -> OVERRUN
    //   cond.z  audio present 0/1   -> LOCK LOST when absent
    uint which = 0u;
    float up = 0.0;
    if (cond.z < 0.5)            { which = 1u; up = 1.0; }                 // LOCK LOST
    else if (cond.y > 0.55)      { which = 3u; up = saturate(cond.y); }    // OVERRUN
    else if (cond.x > 0.72)      { which = 7u; up = 1.0; }                 // FAILED
    else if (cond.x > 0.45)      { which = 4u; up = 1.0; }                 // DEGRADED
    else if (cond.x > 0.18)      { which = 5u; up = 1.0; }                 // NOISE
    else if (rv.y > 0.0 && frac(rv.y * 0.37 + (float)seed * 0.11) > 0.94) {
        // Rare housekeeping, keyed off a real value rather than the clock,
        // so its spacing follows the instrument and not a metronome.
        which = 2u; up = 1.0;                                              // RECAL
    }

    uint4 w; uint n;
    hudFaultWord(which, w, n);
    faultMask = up * hudBlink(t * 6.0 + (float)seed, 0.72);
    alarm = hudTextSDF(ppx, origin + float2(0.0, 5.9 * lh), size * 0.82, face, w, n);

    return d;
}


#endif // FG_HUD_HLSLI
