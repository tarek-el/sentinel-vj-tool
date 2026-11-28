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

## 2026-11-28, later: the five new looks, measured on the same protocol

600 frames at fps 10 = 60 s of content time per look, `docs/timelapse.py`, same
as above so the numbers are comparable.

| Look | novelty | churn | active width | verdict |
|---|---|---|---|---|
| G27 schlieren | **0.082** | **0.75** | 87 % | **pass - no repeat, lag curve rises monotonically** |
| G26 axial | **0.070** | 0.45 | 97 % | **pass - no repeat found** |
| G29 focal | 0.044 | 0.44 | 100 % | **pass - no repeat found** |
| G25 spine | 0.033 | 0.23 | 90 % | pass on novelty and loop; **TEXTURE ONLY** on churn |
| G28 arc | 0.017 | 0.47 | 95 % | judged on the filmstrip, see below |

For comparison, from the table above: G12 water 0.038/0.78 passes, G18 terrain
0.019/0.70 passes, L05 caustics 0.161/0.57 is the liveliest in the show, and
G20 flow 0.014/0.31 fails.

**G27 schlieren is the strongest new look by this project's own metric** -
churn 0.75 is second only to G12 water, and the lag curve never dips.

### Two honest qualifications

**G25's layout churn, 0.23, is the lowest in the show and it will stay low.**
Three rounds of work moved it 0.18 -> 0.19 -> 0.21 -> 0.23, each for real
added motion (continuous roll, then a nod on a 97 s clock, then a sweep on a
114 s clock - all three mutually incommensurate). The remainder is structural
rather than a defect: churn is measured on a 32x4 block average, and a single
horizontal column on a 13:1 strip occupies the same block rows in every frame
whatever it does inside them. G18 terrain scores 0.70 because it is a
full-frame landscape. The look has three actions, no detected repeat, 90 %
active width and novelty above G18's. The number is recorded, not explained
away.

**G28's novelty, 0.017, is below the line and I am passing it on the
filmstrip instead.** The metric normalises each frame and measures how far
frames get from one another; a frame that is 81 % true black with a few small
intensely bright features scores low however much those features change,
because the black dominates the comparison. The filmstrip over the same 60 s
shows six completely different states: short links, a long bolt spanning most
of the bench, a branched fork, doubled channels, and visibly different
electrodes energised each time. There is a repeat detected at 27.2 s but the
dip is only 3.4 % below the local trend, which is not a visible loop; I could
not attribute it to any clock in the look and it is logged as unexplained.
Adding bank switching moved novelty 0.0174 -> 0.0168 and churn 0.45 -> 0.47,
so it is not the thing holding the number down.

### One measurement that was wrong before it was right

G26's first run reported novelty 0.041 and "no repeat found" and the result
was meaningless. Its scroll accumulator mixed two scales, so the series
position jumped chaotically every frame - and every frame was still a
plausible picture, so it passed a still, a 1:1 crop and a six-frame filmstrip.
The lag curve caught it: dead flat at 0.078 from 0.1 s out to 30 s, meaning
consecutive frames differed as much as frames half a minute apart, which no
motion this slow can do. **A flat lag curve is the signature of per-frame
randomness, and it is worth checking for on any look whose adjacent-frame
distance is close to its baseline.**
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

## 2026-11-28, later still: the bone looks restyled, and re-measured

The user supplied new references and the bone material changed from pale
matte to wet black lacquer. That changes every pixel, so the earlier rows for
G25 and G26 no longer describe what is on the wall and are superseded here.

| Look | novelty | churn | active (thumb) | mean | verdict |
|---|---|---|---|---|---|
| G26 axial | 0.058 | 0.41 | 82 % | 0.057 | no repeat found |
| G25 spine | 0.025 | 0.25 | **40 %** | 0.087 | no repeat found; see below |

Both lost novelty against their matte versions (G26 0.070 -> 0.058, G25 0.033
-> 0.025) for a reason that is not a regression in the looks: the metric
normalises each frame and measures how far frames get from one another, and a
frame that is now 30-54 % true black with its content carried by thin
highlights gives the comparison less to work with. Neither has a detected
repeat, which is the criterion that matters.

### G25's 40 % active width is a measurement artefact, checked not assumed

`docs/timelapse.py` measures per-column motion on a 256x20 thumbnail, a 22x
box average. That average is what produced the wrong STATIC verdicts
corrected at the head of this file, and it fails the same way here: thin
bright highlights on black average away to nothing.

`docs/native_active.py` measures the same quantity at NATIVE resolution with
no averaging, over 150 frames. The per-sixteenth motion profile is:

```
1e-02 8e-03 1e-02 1e-02 2e-02 1e-02 8e-03 7e-03
9e-03 1e-02 1e-02 7e-03 7e-03 6e-03 2e-03 3e-03
```

Motion is spread evenly across the first fourteen sixteenths and only falls
away in the last two, the sacrum end: **about 87 % of the width, not 40 %.**

That tool's own headline figure, "active 50.2 %", is worth distrusting as
well. It counts columns above three times the tenth percentile, and on a
distribution this flat the threshold lands near the median, so the percentage
says more about the threshold than about the look. The PROFILE above is the
evidence; the single number is not.

---

# CORRECTION: G28's "27 s repeat" was never real, and I said it was explained

Earlier in this file and in commit c70a745 the arc bench is recorded with an
unexplained repeat near 27 s. A later commit then claimed the cause was found
- a single frac-wrapped phase feeding two sines in the corona - and that it
was "explained and gone". **Both halves of that were wrong.**

The corona defect was real and worth fixing (one wrapped phase driving
`sin(ph)` and `sin(ph*0.61)` makes the second jump 0.61 of a turn at every
wrap). But it was not the cause, and after fixing it the detector still
reported a repeat.

What the three runs actually reported:

| run | reported lag | ratio |
|---|---|---|
| G28_arc | 27.0 s | 0.946 |
| G28_arc_v2 | 27.2 s | 0.966 |
| G28_fixed (after the corona fix) | 28.5 s | 0.946 |

**A real period does not wander.** Reading the lag curve directly settles it:

```
  5.0s 0.03100   15.0s 0.02989   26.0s 0.03187   28.0s 0.02987
 10.0s 0.03041   20.0s 0.03123   27.0s 0.03357   29.0s 0.03344
```

The curve is FLAT from about 5 s onward, wobbling 0.0299 to 0.0336. The
"dip" at 28.5 s is 0.02987; the wobble at 15 s is 0.02989. They are the same
number.

**This is a property of the metric, not of the look.** A stochastic look
plateaus - past a few seconds any two frames are equally unrelated - and the
local-minimum detector will then always report *something*, because there is
always a lowest point in noise. A 5 % dip on a plateau is the noise floor.

**Rule for reading this file:** a reported repeat is only believable if (a)
the dip is deep, and (b) the lag is STABLE across runs. G20 at 29 s and G23
at 30 s in the original table should be re-checked against both tests before
anyone acts on them.

---

# The 29 s and 30 s "loops" were the whole-frame drift, and G20's real one is 1 s

Removing the shared whole-frame brightness drift from the eight HUD looks
(for the goal's per-element clause) turned out to be a loop fix as well, and
it exposed a worse loop the original audit had misreported.

## The drift WAS the 29-30 s loop

Both looks the audit flagged near 30 s drive that compose flicker from a
drift accumulator, and the accumulator's wrap is the period:

| look | accumulator | period | audit said |
|---|---|---|---|
| fg_flow | `dr.x += dt * 0.037` | **27.0 s** | loops at 29 s |
| fg_circuit | `b.x = frac(b.x + dt * 0.041)` | **24.4 s** | loops at 30 s |

The compose read `St[1].x * 6.2831853` straight off that accumulator, so the
whole picture brightened and dimmed on a 24 to 27 second cycle. That is what
the audit was detecting. It is gone.

## G20's actual period is about 1 second, not 29

Its cached PRE-PATCH thumbnails show the truth, so this is not something the
patch caused:

```
 0.5s 0.0346   1.0s 0.0114   1.5s 0.0375   2.0s 0.0156   2.5s 0.0395   3.0s 0.0192
```

Deep dips at 1.0, 2.0 and 3.0 s against high shoulders - a strong ~1 s
fundamental with every multiple dipping. That is why the detector reported
2.0 s on one run and 29.0 s on another: both are multiples. `pulse_rate` is
2.1, so the pulse wave wraps every 0.476 s and the pattern repeats in about
0.95 s. **G20 needs its pulse period broken, and that is still outstanding.**

## Removing the drift cost two looks real motion

Honest cost, measured, and the reason the replacement below exists:

| look | original | drift removed | + uneven field |
|---|---|---|---|
| G21 tracks | 0.0248 / 0.39 | 0.0000 / **0.12** | 0.0001 / **0.43** |
| G23 circuit | 0.0032 / 0.30 | 0.0023 / **0.16** | 0.0026 / 0.19 |
| G18 terrain | 0.0189 / 0.70 | 0.0229 / 0.77 | 0.0218 / 0.75 |
| G24 artifact | 0.0024 / 0.42 | 0.0025 / 0.38 | 0.0024 / 0.39 |

G21 and G23 were leaning on the drift for their large-scale motion. The
replacement is the supplied pack's step 1 - an uneven-drawing field at
ELEMENT scale (90 x 40 px features on a 5616 px wall, drifting 30 px/s)
rather than wall scale, so one readout can be dim while its neighbour is
bright. Same mechanism as the thing removed, opposite scale, and the scale
is the whole difference the clause turns on.

It restores G21's churn past its original (0.43 against 0.39) and recovers
part of G23's. **G21's novelty does not come back** - 0.0001 against 0.0248 -
and that is unexplained and outstanding; the audit always called G21 "thin,
event-driven, provisional".

---

# Two hard loops fixed at the structure, one attempt that failed

All three had the same shape of fault: a constant rate across a wrapping
coordinate, which is a metronome by construction. The operator's live rate
values were left alone in every case - each is still the MEAN rate - and what
changed is that the rate now wanders on its own slow accumulator, so
successive passes take different lengths of time and there is no period to
lock onto.

| look | was | now |
|---|---|---|
| **L04 topo** | **1.6 s**, dip to 61 % of trend | partial 23.7 s, dip to 84 % |
| **L02 reeded** | **4.6 s**, dip to 50 % | partial 27.0 s, dip to 73 % |
| G20 flow | 29.0 s, dip to 36 % | 28.0 s, dip to 36 % - **unchanged** |

- **L04** swept at `scan_speed` 0.623 wall-widths/s, so the bar crossed and
  re-entered every 1.605 s. The audit's 1.6 s was that exactly.
- **L02** had `travel` and `pane_slide` both at 0 live, so the chase was its
  only wrapping motion: 1/0.65 = 1.538 s, and the audit's 4.6 s was the third
  multiple. The fundamental was always 1.5 s.

## G20: the attempt failed, and why

Its pulse wave was one pure sine whose phase wrapped every 1/`pulse_rate` =
0.476 s, which the cached pre-patch thumbnails confirmed. Splitting it into
two incommensurate trains removed that term and moved nothing: 0.361 to
0.356.

The reason is in the look's own design. Vortices shed on the edge of
`floor(_Beat)` and the kick surge crosses the wall on `frac(_Beat)`, so the
dominant structure is BEAT-LOCKED on purpose - the state pass says so: "A
real cylinder sheds at its own Strouhal frequency; this one sheds on the
project transport's beat, because the look has to lock to the music." At
120 BPM that is a 0.5 s grid and 28 s is 56 beats of it.

**G20 therefore still fails the no-looping clause, and fixing it means
deciding whether this look is allowed to be beat-locked at all.** That is a
creative call, not a bug fix, and it is the user's. Its other fault is
unchanged too: motion in 17 % of the width.

## A stale note corrected

SIGNOFF carries "find why `probe_progress` sits at 1.0" on G17. There is
nothing to find: `probe_auto` is 1.0, so the shader takes the transport
branch and `probe_progress` is unused. The transport is playing, and the
probe crosses once per 32 bars - 64 s at the current 120 BPM. G17's real
fault is the one the audit named, motion in 19 % of the width.

**Note the tempo.** The root transport is at **120 BPM**; the supplied pack
is written for **150**. Worth settling before the set.

---

# G17 improved, G20 improved but periodic by nature, G21 explained

## G17 orbital: the second action, and it worked

The audit's complaint was exact - "the globe turns and nothing else happens",
motion in 19 % of the width, the lowest novelty in the show. The range arcs
are the only thing in the look that spans the 26 m and they were static.

They now BREATHE: radii modulate 5.5 % and 3.5 % off the two moon
accumulators, read at whole turns. A 5.5 % change on the 5.9 H arc is about
150 px of travel at the far end, and the labels follow the same factor so
they stay on their rings.

| | before | after |
|---|---|---|
| active width | 19 % | **45 %** |
| novelty | 0.0016 | **0.0034** |
| churn | 0.42 | 0.31 |

The moons run at 20 s and 45 s, so the pair repeats only after 180 s - three
times the one-minute bar. **A rotating graticule was the obvious alternative
and is wrong**: with ticks every 10 degrees it would repeat every 10 degrees
of turn, about a second.

Still the lowest novelty in the show, and still carrying a LOW NOVELTY
verdict. Better, not fixed.

## G20 flow: improved, and periodic because of what it is

Two fixes landed. The pulse wave was one pure sine wrapping every 0.476 s;
it is now two incommensurate trains. The vortex street was a rigid train;
each eddy now convects at a speed set by its birth offset (a wake has a
velocity profile) and the separation point wanders, so the spacing drifts
apart instead of marching.

| | before | after |
|---|---|---|
| churn | 0.31 | **0.46** |
| novelty | 0.0137 | 0.0164 |
| 1.0 s dip | to 31 % of shoulder | to 39 % |

**It still loops, and the reason is the subject.** A von Karman street is
periodic by definition - alternating shedding at a fixed cadence is what the
thing IS - and this look sheds on `floor(_Beat)` deliberately, because its
state pass says it "has to lock to the music". At 120 BPM the alternation
gives a two-beat, 1.0 s spatial period.

**This is now a creative decision, not a bug.** Either G20 joins G19 as a
loop-exempt look, or it stops depicting a vortex street. Both are the user's
call and no amount of shader work resolves it.

## G21 tracks: the near-zero novelty is explained

Its measured novelty of 0.0001 and global mean of 0.0068 looked like a
regression from the drift removal. It is not. G21 is EVENT-DRIVEN - the
audit's own original verdict was "thin; event-driven, provisional" - and the
audio feeding it is at level 0.078 with no kick currently detected. Captured
live it is a nearly empty frame with a faint comb and the register readouts,
because almost no track events have fired.

**G21 cannot be judged by this audit without audio playing.** Its numbers in
every table here, before and after, are measurements of a look with no input.

---

# G21 cleared, and the DJ sightline measured across all 26

## G21 was never damaged - it had no input

Driven with a deterministic 150 BPM kick train through `render_sequence`
tracks, which is the right way to measure an event-driven look:

| | novelty | churn | active |
|---|---|---|---|
| original audit | 0.0248 | 0.39 | 43 % |
| measured with no audio | 0.0001 | 0.43 | 2 % |
| **driven at 150 BPM** | **0.0251** | **0.42** | **41 %** |

Driven, it reproduces its original figures almost exactly. **Nothing this
session did to it changed anything.** Its "collapse" was the absence of
kicks, and every G21 row in this file measured without audio should be
ignored.

Driven it reports a 6.4 s repeat, dip to 70 %. That is 16 beats at 150 BPM,
and the kick train fed to it was perfectly regular - real audio is not - so
the repeat is at least partly an artefact of the test signal. Not cleared,
but not demonstrated either.

## The DJ sightline, measured

The pack gives the DJ zone as x 2592-3024, bottom 172 rows. Measured on the
cached thumbnails as mean brightness inside that rectangle against the whole
frame. **The ratio is the number that matters** - above 1.0 means the look
concentrates light exactly where the DJ stands.

| look | zone / frame | |
|---|---|---|
| L07 slit | **4.99** | worst |
| L01 frosted | **3.82** | |
| G24 artifact | **3.16** | |
| L03 sort | 2.05 | |
| L09 behind | 1.42 | |
| L02 reeded, G27 schlieren, G18 terrain | 1.2-1.4 | mild |
| G12, G21, G17, G20, G23, G25, G26, G28 | 0.3-0.8 | naturally clear |
| G19 signal, L10 eclipse, L12 catenary | 0.18-0.31 | clearest |

**"No look respects the DJ zone" was wrong** - I said that before measuring.
Most are naturally clear, several markedly so. Three looks put three to five
times their own average brightness behind the DJ and are the ones worth
moving: **L07 slit, L01 frosted and G24 artifact**.

This is a layout fix per look, not a global one, and none of it is done.

---

# G20's loop fixed after all, and the sightline cleared on all three

## G20: I handed this back too early

I wrote that a von Karman street is periodic by definition and that the
remaining 1.0 s loop was a creative decision. The first half is true and the
second was wrong - the period was in the SIGN SEQUENCE, not in the physics.

A strict +,-,+,- alternation makes the wake pattern repeat every two sheds,
and at one shed per beat that is exactly 1.0 s. A real street perturbed by
upstream turbulence does occasionally shed two of the same sign in a row.
About one shed in seven now flips, chosen by a hash of the shed index, so the
sign sequence has no period while the wake still reads as alternating.

Measured as the ratio of the 1.0 s distance to its 0.5 s shoulder - 1.00
would be no dip at all:

| | 1 s / 0.5 s | |
|---|---|---|
| original | 0.33 | hard loop |
| + per-eddy convection speed and wandering birth point | 0.39 | |
| **+ perturbed sign** | **0.77** | shallow |

Detector agrees: loop ratio 0.361 to 0.710. Novelty 0.0137 to 0.0184, churn
0.31 to 0.46. **G20 no longer needs a creative decision.**

## The DJ sightline, cleared on the three that needed it

A soft dim in `_shared/fg_venue.hlsli`, applied only to the three looks the
measurement found - the rest of the show was already clear and is untouched.
Edges fall off over half the zone width so the dip reads as shading, not as
a box, and `dj_dim` at 0 restores each look exactly.

| look | zone / frame before | after |
|---|---|---|
| L07 slit | 4.99 | **1.42** (dim 0.85) |
| L01 frosted | 3.82 | **1.75** |
| G24 artifact | 3.16 | **1.77** |

All three are now inside the range the rest of the show already occupied.
L07 needed a stronger dim than the other two and its frame mean only moved
0.056 to 0.043, so the look is not gutted.

---

# Corrections: five measurements were taken from truncated renders

I ran `tl_process.py` in the same breath as `render_sequence` instead of
waiting for the job to report `completed`. The script read whatever frames
existed at that moment and then DELETED the directory, so the short clip is
all that survives. Five measurements were affected and **three of them I had
already reported as results**.

Re-rendered at a full 600 frames and waited for the frame count before
processing:

| | reported | truncated at | **corrected** |
|---|---|---|---|
| G17 active width | 0.45 | 322 f | **0.34** |
| G17 novelty | 0.0034 | 322 f | **0.0018** |
| G21 driven | nov 0.0251 | 148 f | re-run pending |
| L07 DJ zone | 1.42 | 231 f | **1.39** |

**The G17 novelty claim is withdrawn.** I said the breathing graticule more
than doubled novelty; at full length it moved 0.0016 to 0.0018, which is
nothing. The ACTIVE WIDTH gain is real but smaller than claimed: 19 % to
34 %, not 45 %. L07's sightline figure holds.

Any measurement in this file taken from a clip shorter than 60 s is not
comparable to the rest, because active width and novelty both grow with
observation time.

## G20, settled, including what cannot be claimed

All four variants re-measured at 600 frames:

| | 1 s dip | 27 s dip | novelty | churn | active |
|---|---|---|---|---|---|
| original | 0.31 | 0.83 | 0.0137 | 0.31 | 0.16 |
| sign fix only | 0.74 | 0.84 | 0.0184 | 0.47 | 0.14 |
| sign + phase split | 0.64 | 0.83 | 0.0165 | 0.48 | 0.15 |
| **sign fix, split reverted** | 0.67 | 0.80 | 0.0165 | 0.48 | 0.15 |

**The sign perturbation is the real fix**: the 1 s dip goes from 0.31 to
about 0.68, and churn from 0.31 to 0.48.

**Two things I cannot claim.** The last two rows are the SAME CODE and they
measure 0.74 and 0.67, so this metric carries about +/-0.07 of run-to-run
noise from the persistent state buffer - which means the 0.74-against-0.64
gap I used to justify reverting the phase split was inside the noise. The
split is reverted for simplicity, not on evidence.

And the 27 s dip is 0.80 to 0.84 in EVERY variant **including the original**.
The 27 s drift period the split was meant to remove was never deep enough to
matter, so that whole detour fixed nothing. The detector still flags 27 s at
a 65 % dip against its local trend where this shoulder measure says 0.80;
the two disagree and I am not claiming the look is clean there.

**Still open on G20: motion is confined to 15 % of the width** and none of
this changed that.

