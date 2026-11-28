# Time audit: all 21 looks measured in motion

2026-11-28. The first evidence in this project that is not a still.

> ## CORRECTION, same day - read this before the table
>
> **The "STATIC" verdicts below are wrong.** They came from a 256x20 thumbnail,
> which is a 22x box average of a 5616x432 frame, and that average destroys
> exactly the motion these looks have: a rotating 8-degree graticule, shimmer
> at `shimmer_scale` 43.7, a probe glyph, scrolling hairlines. Re-measured at
> NATIVE resolution on a centre crop with no averaging:
>
> | look | native adj | native 1 s | native 15 s | thumb adj | 15 s / adj |
> |---|---|---|---|---|---|
> | G17 orbital | 0.0067 | 0.0058 | 0.0072 | 0.0010 | **1.08** |
> | G24 artifact | 0.0066 | 0.0117 | 0.0123 | 0.0007 | 1.85 |
> | L07 slit | 0.0111 | 0.0222 | 0.0226 | 0.0032 | 2.03 |
> | L11 horizon | 0.0080 | 0.0091 | 0.0206 | 0.0005 | 2.58 |
> | G21 tracks | 0.0163 | 0.0330 | 0.0843 | 0.0091 | 5.16 |
> | L09 behind | 0.00034 | 0.0014 | 0.0155 | 0.0004 | **45.7** |
>
> **L11 horizon is not static** - the thumbnail understated it 15x. Only L09
> is frame-to-frame still, and even it progresses steadily over 15 s; it is the
> slowest look in the show (`drift_speed` 0.18), not a frozen one.
>
> **The real metric is the last column: `d(15 s) / d(0.1 s)`, how far a look
> gets versus how much it twitches.** Near 1.0 means it oscillates in place.
>
> **G17 orbital scores 1.08.** After fifteen seconds it is no more different
> from where it started than after a tenth of a second. The globe turns and
> nothing else happens. That is the precise, measured form of the user's
> standing "the planet is too boring" complaint - and it survives the
> correction, where the other static verdicts do not.
>
> Two further corrections: **audio DOES advance during `render_sequence`** (the
> G18 filmstrip's ROW readout steps 40-48-8-17-25-32, driven by `snare_count`),
> so the caveat below is wrong - audio runs on wall clock while content steps
> on fps, so the two are decoupled but both live. And `layout_churn` rewards
> noise; prefer the saturation ratio above.

The goal:

> Every scene looks realistic, high def, detailed and has more than just one
> action going on. It is continuous with no apparent looping (exception is the
> signal scene) and could be played for a minute or more without getting bored.

Three of those four criteria are about TIME. Every earlier document in this
project judged single frames, so none of them could speak to it.

## Method

`sentinel_capture render_sequence`, 600 frames at fps 10 = **60 s of content
time per look**, rendered straight from each look node. Analysis in
`docs/timelapse.py`, re-runnable for free from cached thumbnails with
`docs/tl_reanalyse.py`.

Four decisions that matter:

- **fps 10 is a floor, not a preference.** All nine G-series looks clamp
  `_DeltaTime` to 0.1, so at any lower rate their accumulators advance slower
  than content time and the frame-to-time mapping silently breaks.
- **Off-air looks render.** `render_sequence` cooks a gated node, so all 21
  were measured without switching the programme or disturbing the wall.
- **Every frame is compared against every frame**, not against frame 0. A phase
  accumulator that wraps lands wherever it lands, so most loops never pass back
  through the opening frame.
- **Global per-frame brightness is removed first.** Several looks run Flicker
  at maximum and fg_post adds grain; without this the noise swamps the signal.
  Measured on G18 through fg_post: adjacent-frame distance was 78 % of the
  distance between unrelated frames, which is noise, not motion.

### What this method does NOT see

`render_sequence` steps content time. **The audio and the project transport do
not advance with it.** Any motion driven by `kick`, `snare_count` or the
transport is therefore absent from these numbers. That matters most for G17,
G21 and G24. G17 was re-checked live, with audio and transport running (below);
G21 and G24 were not, and their verdicts are provisional.

## Results

`churn` is layout churn: how much the LARGE-SCALE composition moves, after
block-averaging to 32x4. It is the number that separates "busy" from "going
somewhere", and it is the one that predicts whether a look holds for a minute.

| Look | novelty | churn | active width | verdict |
|---|---|---|---|---|
| G12 water | 0.038 | **0.78** | 100 % | **pass** |
| G18 terrain | 0.019 | **0.70** | 82 % | **pass** |
| L06 dust | 0.079 | **0.65** | 100 % | **pass** |
| L08 lines | 0.051 | **0.61** | 100 % | pass (weak 2.2 s ripple, 82 %) |
| G19 signal | 0.065 | 0.59 | 100 % | **pass** (loop-exempt by the goal) |
| L05 caustics | **0.161** | 0.57 | 100 % | **pass - liveliest in the show** |
| L12 catenary | 0.063 | 0.55 | 86 % | **pass** |
| G22 starchart | **0.152** | 0.48 | 100 % | **pass** |
| G21 tracks | 0.025 | 0.39 | 43 % | thin; event-driven, provisional |
| G17 orbital | 0.0016 | 0.42 | 19 % | **FAIL - static** |
| G24 artifact | 0.0024 | 0.42 | 7 % | **FAIL - static** |
| G20 flow | 0.014 | 0.31 | 16 % | **FAIL - loops at 29 s** |
| G23 circuit | 0.0032 | 0.30 | 99 % | **FAIL - loops at 30 s** |
| L02 reeded | 0.055 | 0.28 | 100 % | **FAIL - loops at 4.6 s** |
| L04 topo | 0.009 | 0.21 | 100 % | **FAIL - loops at 1.6 s** |
| L01 frosted | 0.018 | 0.18 | 79 % | texture only |
| L03 sort | 0.031 | 0.14 | 99 % | texture only |
| L07 slit | 0.0022 | 0.12 | **6 %** | **FAIL - near-static, 19 % dead** |
| L10 eclipse | 0.014 | 0.10 | 16 % | sequence; 60 s window may be one phase |
| L09 behind | 0.0017 | **0.08** | 21 % | **FAIL - near-static, 32 % dead** |
| L11 horizon | 0.0014 | **0.04** | 46 % | **FAIL - STATIC** |

## The failures, in order of how badly they miss

**1. L11 horizon is simply not moving.** Adjacent-frame step 0.0005, flicker
0.0 %, churn 0.04. Its manifest has `drift` 0.06 and `shimmer_rate` 0.85, but
`shimmer` amplitude is 0.15 and the drift is so slow that nothing resolves over
a minute. This is the "filmstrip finds static looks" failure mode: it has
plausible-looking motion parameters and produces a still image.

**2. G17 orbital is static, and this one is confirmed LIVE.** Rendered it
scored novelty 0.0016. Because its probe is supposed to travel the wall over 32
bars of the transport, which `render_sequence` does not advance, it was
re-measured on air with audio and transport running: three captures spanning
**64 seconds** differ by only **0.0027 to 0.0044** structurally. For scale, a
single 0.1 s step of caustics is 0.045. So over more than a full minute the
planet frame changes by a tenth of what a lively look changes in a tenth of a
second. **This is the user's standing "the planet is too boring" complaint,
now measured rather than argued.**

**3. L07 slit and L09 behind are near-static with large dead bands.** Motion in
6 % and 21 % of the width; 19 % and 32 % of the wall unlit in every single
frame. On a 26 m wall a 32 % dead band is more than eight metres of nothing.

**4. L04 topo loops every 1.6 seconds.** Predicted from the live `scan_speed` of
0.623 (1 / 0.623 = 1.61 s) and then confirmed independently by the lag curve at
1.6 s. The manifest ships this scan OFF; it is on, live, with three coordinated
values, so somebody turned it on deliberately. It is still the fastest, most
obvious repeat in the show.

**5. G23 circuit and G20 flow loop at 30 s and 29 s**, both with low novelty.
G23 confirms the ledger's own note that its `draw` pass has no scroll term.
G20 additionally has motion in only 16 % of the width.

**6. L02 reeded loops at 4.6 s** - but it is also the busiest look in the show
(adjacent step 0.073, 100 % active), so this is a rhythm to retune rather than
a dead look to rebuild.

## Corrections to the earlier inventory

`MOTION-INVENTORY.md` predicted four looks would fail for having a single phase
accumulator. Measurement overturned three of the four:

- **L05 caustics**: predicted FAIL, measured the **liveliest look in the show**.
  One clock feeds six wave trains, each with its own direction, spatial
  frequency and its own temporal rate, plus bass on amplitude and kick on
  focus.
- **L03 sort**: predicted FAIL, measured continuous and 99 % active. Its one
  clock drives two decorrelated noise fields, and its sort pass is additionally
  driven by `snare_roll * snare` and `bass_thresh * bass`.
- **G21 tracks**: predicted FAIL, measured thin but event-driven, not dead.
- **L07 slit**: predicted FAIL, **measured FAIL**. The only one that held.

**The lesson: counting phase accumulators does not predict perceived motion.**
Audio terms never appear in the phase buffer at all, and one clock can drive
many decorrelated motions. Measure it.

## Open

- G21 and G24 verdicts are provisional: both lean on `kick` and bar events that
  the render excludes. They need the same live re-check G17 got.
- L10 eclipse is a timed sequence; a 60 s window may sit inside one phase. It
  needs measuring per phase, or over its full `corona_life` cycle.
- The "SNAP" flags at t=0.0 s on L09 and L05 are first-frame transients, not
  defects; the detector should skip the opening frames.
- Nothing here judges whether a look is REALISTIC or PHOTOGRAPHIC. That is the
  other half of the goal and it needs stills at 1:1 through `fg_loupe`.
