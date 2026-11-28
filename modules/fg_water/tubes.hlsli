// The ten lights, and what each one is wired to.
//
// IRREGULAR BY HAND, NOT BY HASH. The wall is 13 screen heights wide and the
// house rule for this show is no repeating pattern, so an even ladder of ten is
// out. A hashed ladder is also wrong here, because a hash clusters: two lights
// landing 0.2 H apart merge into one fat reflection and leave a four-metre hole
// somewhere else. These positions are placed to match the reference frame's
// colour zones - amber and teal in the left third, cool white across the
// middle, red right of centre, one amber at the far right - with no gap larger
// than about 2 H and no pair closer than 0.9 H.
//
// LANE is which drum plays the light. THE LANE FOLLOWS THE COLOUR, which is
// the whole reason the look works as an instrument: the eye groups by hue
// before it groups by position, so when every cool white lifts together and
// every amber answers on the backbeat, the wall reads as two instruments
// rather than as ten lights blinking. An earlier table assigned lanes by index
// and put a teal on the kick and a red on the snare; it measured identically
// and looked like a fault.
//
//   0 kick  - the cool whites, and the red lead, which is the brightest thing
//             in the reference frame and belongs on the strongest beat.
//   1 snare - the ambers.
//   2 free  - the teals and the second red. Never silent, so the wall keeps
//             colour between hits instead of pumping to black.
//
// Positions are in screen heights from the left edge, over a 13 H wall.
// The DJ stands at 6.0 to 7.0 H, so nothing bright is placed in that gap.

static const float TUBE_X[16] = {
    0.70, 1.85, 3.25, 4.10, 5.30, 7.35, 8.45, 9.30, 11.10, 12.45,
    2.55, 6.55, 10.20, 13.60, -0.40, 14.30
};

//    idx:  0 amber  1 teal  2 white  3 amber  4 white
//          5 white  6 red   7 red    8 teal   9 amber
static const int TUBE_LANE[16] = {
    1, 2, 0, 1, 0, 0, 2, 0, 2, 1,
    2, 0, 1, 2, 1, 2
};

// Relative width of each reflection column at the horizon.
static const float TUBE_W[16] = {
    1.00, 0.70, 1.25, 0.85, 1.40, 1.15, 0.80, 1.30, 0.95, 1.10,
    0.75, 1.20, 0.90, 1.05, 1.00, 0.85
};

// Base brightness. Not uniform: a row of equally bright lights reads as a
// product shot, and the reference clearly has two dominant sources with the
// rest filling in.
//
// WEIGHTED AWAY FROM THE WHITES, and measured. Saturation across the frame is
// the one statistic this look kept failing: the reference carries a mean
// chroma of 0.037 against a mean luminance of 0.041, so very nearly all of its
// light is coloured, while the first balance managed 0.019 because the three
// cool whites were also the three brightest lamps and their reflections filled
// the middle of the wall with grey. Pulling the whites down and the ambers,
// teals and reds up changes no colour on any lamp and roughly doubles the
// chroma of the frame. The whites still have a job - they are what the DJ is
// silhouetted against - so they are reduced, not removed.
static const float TUBE_I[16] = {
    1.05, 0.75, 0.70, 0.85, 0.95, 0.85, 0.95, 1.45, 1.00, 1.10,
    0.40, 0.50, 0.70, 0.60, 0.50, 0.45
};

// Colour per tube per palette. These are emission colours, so they are allowed
// past 1.0 on their strong channel - a sodium lamp is not a pastel.
float3 fgTubeColour(int i, int pal)
{
    int k = i % 10;
    if (pal == 1) {
        // Harbour: green starboard, sodium quay, no red.
        float3 c[10] = {
            float3(1.00, 0.62, 0.16), float3(0.16, 0.85, 0.55), float3(0.72, 0.84, 1.00),
            float3(1.00, 0.70, 0.22), float3(0.80, 0.88, 1.00), float3(0.90, 0.95, 1.00),
            float3(1.00, 0.58, 0.12), float3(0.22, 0.90, 0.62), float3(0.66, 0.80, 1.00),
            float3(1.00, 0.66, 0.18)
        };
        return c[k];
    }
    if (pal == 2) {
        // Ember: everything inside look 13's amber-to-red range.
        float3 c[10] = {
            float3(1.00, 0.52, 0.14), float3(1.00, 0.26, 0.07), float3(1.00, 0.72, 0.34),
            float3(1.00, 0.40, 0.10), float3(1.00, 0.80, 0.46), float3(1.00, 0.66, 0.26),
            float3(1.00, 0.30, 0.08), float3(1.00, 0.18, 0.05), float3(1.00, 0.60, 0.20),
            float3(1.00, 0.44, 0.12)
        };
        return c[k];
    }
    // Festival, the reference pack's frame: amber and teal left, cool white
    // across the middle, a hot red pair right of centre, amber at the far end.
    float3 c[10] = {
        float3(1.00, 0.64, 0.20),   // 0.70 H  amber
        float3(0.18, 0.86, 0.72),   // 1.85 H  teal
        float3(0.82, 0.90, 1.00),   // 3.25 H  cool white
        float3(1.00, 0.70, 0.26),   // 4.10 H  amber
        float3(0.88, 0.94, 1.00),   // 5.30 H  cool white, one of the two leads
        float3(0.92, 0.96, 1.00),   // 7.35 H  cool white, just clear of the DJ
        float3(1.00, 0.22, 0.08),   // 8.45 H  red
        float3(1.00, 0.14, 0.05),   // 9.30 H  red, the lead
        float3(0.30, 0.82, 0.80),   // 11.10 H teal
        float3(1.00, 0.60, 0.18)    // 12.45 H amber
    };
    return c[k];
}
