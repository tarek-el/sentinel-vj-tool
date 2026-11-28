// The fly-by path, defined ONCE.
//
// The state pass needs it to find the closest approach and the probe's range
// and heading; the draw pass needs it to stroke the curve and place the
// marker. Two copies of a curve is how a readout ends up describing a path
// that is not the one on screen, so there is one.
//
// A parabola in screen heights, vertex left of the planet, falling away to the
// lower right - the reference's path enters high on the left, grazes the
// planet's upper limb and leaves at the bottom right corner.

#ifndef FG_TRAJ_HLSLI
#define FG_TRAJ_HLSLI

// NOT A PARABOLA. A parabola is symmetric about its vertex, so it falls away
// from the top as fast on the left as on the right and the path spends most
// of the wall in the middle of the frame. The reference's path hugs the top
// for two thirds of the width and only then dives for the bottom right
// corner, which is what leaves the middle of the strip free for the planet
// and keeps the composition's weight high. A power curve above 2 does that,
// and it is still closed-form in both value and slope.
//
// The exponent was set by measurement, not taste: at 2.6 the path clung to
// the very top and crossed the second sixth of the frame in barely two screen
// heights, leaving that band at 0.020 against the reference's 0.034. At 1.9
// the descent begins earlier and the path actually occupies the upper middle,
// which is where the reference puts its weight.
static const float TJ_Y0 = 0.090;     // height along the flat part
static const float TJ_A  = 0.780;     // total fall
static const float TJ_P  = 1.90;      // how long it stays flat before diving
static const float TJ_SX = 1.00;      // where the fall starts
static const float TJ_SW = 12.00;     // and over what width
static const float TJ_X0 = 0.40;      // where the probe starts
static const float TJ_X1 = 12.60;     // and ends

float trajY(float x)
{
    float u = saturate((x - TJ_SX) / TJ_SW);
    return TJ_Y0 + TJ_A * pow(u, TJ_P);
}

float trajSlope(float x)
{
    float u = saturate((x - TJ_SX) / TJ_SW);
    return TJ_A * TJ_P * pow(max(u, 1e-4), TJ_P - 1.0) / TJ_SW;
}

float2 trajPoint(float s)
{
    float x = lerp(TJ_X0, TJ_X1, saturate(s));
    return float2(x, trajY(x));
}

#endif
