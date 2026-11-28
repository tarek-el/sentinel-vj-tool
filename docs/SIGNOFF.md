# Cinematic sign-off ledger

## THE STANDING GOAL (re-set 2026-11-28; read this, not the table below)

> Every scene looks realistic, high def, detailed and has more than just one
> action going on. It is continuous with no apparent looping (exception is the
> signal scene) and could be played for a minute or more without getting bored.

Three of those four criteria are about TIME and cannot be judged from a still.
Measure with `docs/timelapse.py`; the per-look results are in
`docs/TIME-AUDIT.md`.

What that goal did NOT replace, and still stands:

- **Photographic, not rendered.** As if filmed: chromatic aberration, depth of
  field, grain, halation, sensor response. The look book is a floor, not a
  ceiling.
- **The advisor is the acceptance gate**, not my own judgement. Nothing counts
  as signed off until it says so, on evidence in the transcript: the
  motion-inventory row, self-similarity with periods in SECONDS, the filmstrip
  actually opened, and a plain description of what is on screen. Healthy frames,
  or statistics that match a still, do not earn a yes.
- **An intuitive desk** whose faders and knobs can be MIDI-mapped.

### Added 2026-11-28, second clause

> Furthermore use more post processing effects and tricks to make these HUDs
> feel analoge. Do a deep research here with the advisor. CRT, analgue,
> subtle glitches and flickers that only affect individual elements, not the
> whole scene etc.

Two things in that are load-bearing and easy to get wrong:

- **A CRT is a DISPLAY, and `fg_post` is a CAMERA.** The existing chain is
  lens -> sensor -> encode: dispersion, falloff, highlight shoulder, grain,
  gamma. Those are the artefacts of photographing something. Scanlines,
  phosphor persistence, interlace, composite chroma bleed and high-voltage
  sag are artefacts of DISPLAYING something, and they happen upstream of a
  camera, not downstream. Stacking them in the wrong order is the single
  thing that makes this effect read as a filter preset.
- **"Only individual elements, not the whole scene" is an ARCHITECTURAL
  requirement.** A post pass cannot know what an element is; it sees pixels.
  Per-element flicker has to be applied where the elements are drawn, or an
  element id has to be carried to post in a buffer. The existing `chaos` and
  `hudTear` are whole-frame by construction and cannot satisfy this clause.

Scope is **every wired look** - 21 at the time the goal was set, plus the five
being added for the 2026-11-29 techno set.

The obsolete target "12 existing looks reviewed + 3 new = 15" is superseded.
The status table below is the *stills* review from before the goal changed; it
is kept as history. It is not the bar.

## Status

| # | Look | Float out | Reviewed | Advisor | Notes |
|---|------|-----------|----------|---------|-------|
| 01 | frosted | yes | no | - | frost brushes horizontally; reference is isotropic mottle |
| 02 | reeded | yes | no | - | brighter overall than reference (which is 31% pure black) |
| 03 | sort | yes | no | - | field ~2x too dark; magenta shadows weak |
| 04 | topo | yes | no | - | index contours barely read at 1.6 px |
| 05 | caustics | yes | partial | **NO** | see below |
| 06 | dust | yes | no | - | sun core is a clean oval, reads pasted on |
| 07 | slit | yes | no | - | |
| 08 | lines | yes | no | - | |
| 09 | behind | yes | no | - | six isolated pools vs continuously lit pane |
| 10 | eclipse | yes | no | - | corona is smooth bloom; reference is noisy radial streamers |
| 11 | horizon | yes | no | - | |
| 12 | catenary | yes | no | - | reads as travelling waves, not hanging cables |
| 13-15 | (new) | - | - | - | not started |

## What IS established

- **The chain carries scene-referred radiance end to end.** Every look declares
  `output_format: RGBA16F`; `look_switch` adopts it automatically (BGRA8 ->
  RGBA16F, published format 10); `fg_post` consumes float and still writes
  RGBA8 for Spout. Verified in code, not just manifests: `bright.hlsl` has no
  clamp, `post.hlsl`'s `shoulder()` is asymptotic and unbounded-input-safe.
- All 19 nodes healthy after the conversion.

## What is NOT established

- **Nothing is advisor-signed-off.** No look has passed the gate.
- **Every tuned number in fg_post and the README is stale.** All were measured
  against 8-bit input. Chromatic aberration (0.03) is the first suspect: tuned
  to ~1 px on input that could never exceed 1.0. At the wall end (`crop_x`
  3696) fringing is visibly stronger than at centre - plausible as lens
  character, but unmeasured, and entangled with the look's own `dispersion`.
- **No peak measurement.** How far above 1.0 any look actually reaches is
  unknown. Needed to judge the knee.
- **Depth of field does not exist anywhere in the project.** The goal names it
  explicitly. It is per-look (needs depth layers), not an fg_post pass, and a
  uniform blur is not DoF. Eclipse is focused at infinity so its absence there
  is correct - record that as a decision, not an omission.
- **05 caustics, from one centre crop:** highlights are much better - white-hot
  core grading through amber, where 8-bit gave flat cream blobs. But it still
  reads as LINE ART: even-width hairlines with symmetric falloff on an empty
  black floor. A real caustic fold is brighter on one side than the other,
  tails off asymmetrically, and varies in brightness along its length.

## Evidence set required per look

One centre crop is not enough. For each look:

1. wide capture of the whole wall;
2. 1:1 crops at wall centre (`crop_x` 1848) and wall end (`crop_x` 3696);
3. the matching reference crop from the pack;
4. a 4-6 frame filmstrip (motion, and to catch a look that is secretly static);
5. numbers: peak, black fraction, high-frequency residual.

## Method notes

- **Detail review goes through `fg_loupe`, never a capture region.** Every
  capture route downscales the full 5616-wide frame to 1920 and forces 8-bit;
  `capture_at`'s `region` argument does NOT defeat this (tested, ignored in two
  syntaxes). `fg_loupe` is `resolution: [1920, 432]` with `crop_x` in SOURCE
  pixels, so it crops inside the graph and its capture is genuinely 1:1.
- `capture_at` `overrides` are keyed by BARE parameter name (`{"crop_x": 3696}`),
  and are restored automatically afterwards.
- Frame-lock an A/B by setting `root.master_speed` to 0 before both captures.
- `sentinel_vision` is NOT configured (`key_present: false`). Setting it up
  needs the user to paste a key into `workspace/vision.json`; never ask in chat.

---

## 27 Nov: measured pass against the client pack

Two things changed that the rest of this ledger predates.

**The licence is active.** `tier: licensed`. `FairGround_Wall` now delivers the
full 5616 x 432 to Spout (it was being scaled to 3460 x 266), and captures are
no longer clamped to 1920, so everything below is measured at 1:1 on the real
master. The "trial clamp" caveats elsewhere in this project's docs are stale.

**There is now a measurement, not an opinion.** `docs/compare_to_reference.py`
compares a look's `fg_post` output against the pack's own still on mean,
median, p99, lit fraction, black floor, chroma and a six-band row profile.
`docs/measure_strokes.py` measures stroke width as FWHM with INTERPOLATED
half-max crossings, on both axes.

### Stroke width - the house 2.5 px minimum

| Look | result |
|---|---|
| L04 topo | **passes**, 0.7 % / 0.0 % under 2.5 px, median 3.39 / 3.62. The note above about "index contours barely read at 1.6 px" is stale. |
| L08 lines | **was failing**, 37 % of its rules under 2.5 px, min 1.37. Fixed: the fault patch compresses the coordinate by up to 14x, and the line width was not compensated, so inside the fault a 4 px line landed at 1.4 px. Now 0.0 % under, min 2.61. |
| G20 flow | passes, 1.8 % under on the flow layer, p05 2.75. `hudLine` now floors every stroke at 2.5 px so no HUD look can thin an annotation below it. |

Text stems are the exception and are accepted: at the briefed label size
(0.03 H, which the guide calls texture rather than reading matter) IBM Plex
stems are 1.5 to 2 px. The phosphor glow carries them. Raising label size is
the lever if they crawl on the day.

### Level and colour against the pack's stills

Measured warm (5 s on air); re-measuring cold changed nothing, so these are
real and not warm-up.

| Look | verdict |
|---|---|
| G12 water | **accepted.** Matches on every statistic. |
| G20 flow | **accepted.** Matches on every statistic. |
| L04 topo, L06 dust | within tolerance |
| L09 behind | close; chroma about half the still |
| **L02 reeded** | **genuine defect.** 2 % pure black against the still's 25 %. The house rule is "black stays black" and this look does not. |
| L01, L03, L07, L08 | 2.4x to 3.7x darker than the stills |
| L10 eclipse | not judgeable from one still - it is a timed sequence and the still is totality. Compare against `motion_tests/` per phase. |
| L11, L12 | no reference exists; they are our own. |

**On L01/L03/L07/L08 being darker: this is probably correct, and the stills are
probably wrong for this show.** Stills 01 and 03 are 81 to 85 % lit with 2 %
pure black. The house rules from the look review say "dark frame, moving
highlights, no large bright areas, black must stay black". Those two stills
break all four. Being darker than them is conformance, not drift. L02 is the
one that fails in the direction that matters.

This needs the user's call before anyone "fixes" it, because matching the
stills and obeying the house rules are mutually exclusive for those four.

---

## PAUSED 27 Nov, mid-session. Pick up here.

### Done and verified since the pack arrived

- **G12 water** (pack look 12) - built, measured, matches the still on every
  statistic. Accepted.
- **G20 flow** (pack look 20) - built. Line widths pass, text renders correctly,
  `hit` fixed. **Its level is NOT re-verified - see below.**
- **L08 lines** - the one existing line look that failed the 2.5 px rule
  (37.6 % of strokes under, min 1.32). Fixed in three steps and verified both
  numerically (0.0 % under, min 2.51) and by eye (the fault still reads as a
  hard-edged corrupted block, mean level unchanged at 0.052).
- **Desk** - HIT pad added and proven end to end with a `hits` counter;
  `time.now()` confirmed to be in SECONDS by measurement; command notes moved
  below `midi_base_note` so no look pad can ever collide with them; pad grid
  rows now derive from the look count instead of a fixed 12.
- **Licence is ACTIVE.** Full 5616 x 432 to Spout, captures unclamped.

### OPEN - the first thing to do next

**G20's accepted tuning is invalid and must be re-measured.** Its "matched on
every statistic" reading was taken while `flow_speed` sat at 0.49 and
`line_density` at 25 - but 0.49 was not intentional. A stray click of mine
landed on the desk's Speed macro knob, and later clicks moved Lines to 72,
Wake to 1.27 and Cylinder X to 0.70. All four are now restored to their baked
defaults (1.0 / 25 / 0.46 / 3.35), but that means `line_density: 25` was chosen
to match the reference AT THE WRONG FLOW SPEED.

Re-run against the still at `flow_speed` 1.0 and re-bake `line_density`:

```
python docs/compare_to_reference.py <pack>/raw_3328x256/20_hud_flow_field.png REF captures/<new>.png MINE
```

The last reading at density 72 was mean 0.147 against the reference's 0.053,
so the correct density is well below 72 and probably near 25 - but it has not
been measured, and it must not be declared until it has.

**Lesson worth keeping:** the desk's macro knobs sit directly under the HIT pad.
Clicking in that area during testing silently retunes the live look. Check the
four macro values before trusting any measurement taken after a desk click.

### Still open from the earlier review

- **L02 reeded** - 2 % pure black against the still's 25 %. Genuine defect.
- **L07 slit** - 2.4x level and 3.5x chroma gap; its still is 22 % black, so
  the house rules do NOT explain it. Needs looking at.
- **L01, L03** - 2.4x to 3.7x darker than stills whose stills are themselves
  81-85 % lit with 2 % black, which breaks the show's own house rules. **User's
  call** which wins. Do not "fix" without asking.
- **L04 topo** - passes stroke width; level within tolerance. Provisional only
  because the stroke filter discards peaks under 0.055.
- **L05 caustics** - never stroke-measured; carries the only advisor NO on file.
- **L10 eclipse** - judge per phase against `motion_tests/`, not the one still.
- **L11, L12** - our own designs, no reference.
- Pack looks 11, 13-19, 21-24 - not started.


## 2026-11-27 - dystopic pass, cinematic chaos, desk columns

**Looks 17-24 all wired to `look_switch`** (slots 14-20 plus G20 at 13); G24 Artifact
was the last one and is now on input 20. Desk macro banks added for G21-G24, each
with CHAOS in slot 2 like the rest.

**CHAOS rebuilt as a post stage.** It used to displace the drawing coordinate in the
draw pass and nothing else, which gives exactly one effect - blocks sliding sideways -
and reads cheap. It now runs in `compose` through `modules/_shared/fg_chaos_post.hlsli`,
where the finished picture can be sampled three times and the colour channels pulled
apart. Six layered failures: sync tear, macroblock displacement, channel split, chroma
lag, row dropout, and grain plus scanline inside torn bands only. The draw-side tear is
kept at about a third, because it moves the frame and the type in a way a post effect
cannot.

- The effect is clocked at 11 Hz (`floor(_Time * 11.0)`), NOT from a state-buffer seed.
  The first version took `St[0].z`, which is a different quantity in every module: the
  static routing seed in the circuit (chaos frozen solid), the reticle position in the
  star chart (frozen between slews), the core spin phase in the artifact (re-rolled
  every frame). Proof: at chaos 0.5 through `fg_post`, the frame-to-frame difference
  resolves into 8 contiguous full-width bands, which is a held tear; per-frame noise
  would be a flat wash.

**Artifact spin no longer resets.** One phase was kept and the second axis derived as
`phase * 0.41`; `frac()` wraps the phase at a whole turn, which is invisible for the
axis using it directly but is NOT a whole turn for the derived one, so every wrap
snapped the solid to a new orientation. Each axis now has its own accumulator wrapped
at 1.0 (`St[2]` added, buffer widened to 12 elements).

**Dystopic treatment** across all eight HUDs: armoured double-rule frame with chamfered
riveted corner blocks and angled gussets, hazard tape along the top and bottom edges,
and directional grime that streaks downward from the top edge and pools at the bottom
and corners. The furniture was briefly halved twice while chasing the old reference's
edge rows; that was the wrong call - the brief says the lookbook is a floor - and it is
back up. The deeper grime pulls the overall level down at the same time, and the build
was already brighter than the reference (black floor 0.75 against 0.86), so the two
changes move in opposite directions and roughly cancel.

G17 through `fg_post`, against the native 5616x432 reference:

| | mean | median | p99 | lit>0.08 | black<0.02 | sat |
|---|---|---|---|---|---|---|
| REF 17 | 0.0228 | 0.0039 | 0.354 | 0.076 | 0.858 | 0.0288 |
| G17 before | 0.0392 | 0.0078 | 0.646 | 0.088 | 0.754 | 0.0402 |
| G17 after | 0.0396 | 0.0078 | 0.606 | 0.112 | 0.750 | 0.0394 |

Still brighter than the reference overall. Deliberate for now: the stage photo shows
the wall behind a row of chevron bars in heavy haze, and haze lifts blacks and eats
contrast, so a wall matched to a clean reference still would read flat in the room.

**Desk** is a real two-column grid (`ui.grid_begin` 2x1, cells 1-based). Previews stack
in the left cell, the cue parameter list takes the full height of the right. `ui.rows`
draws a node's rows exactly as Properties does and takes no filter, so the Project_dir
and Resolution boilerplate at the top of that list is the host's and cannot be hidden
from the script.

**Not done / open**
- G18-G24 have not been captured and measured since the dystopic pass; only G17 has.
- `cylinder_x` 3.35 is set live on G20 but not baked into its manifest default.
- The G21-G24 macro parameter names and defaults were written from the manifests but
  not exercised knob by knob.
- L02 blacks still crushed (2% against 25%); L05 never stroke-measured; L10 needs a
  per-phase comparison. Duplicate Spout sender `output_0` still awaiting a decision.


## 2026-11-27 - verified measurement pass, 17 to 24

**The hazard tape is gone** at the user's request. The armoured frame, riveted
corner blocks, angled gussets and directional grime stay; the frame was then halved
again (FG_IRON 0.30 -> 0.15) because the top sixth measured 0.047 / 0.048 / 0.049 /
0.025 against references of 0.016 / 0.009 / 0.031 / 0.008 across four looks at once.

**A measurement trap worth recording.** Several earlier captures were of the WRONG
LOOK. The desk script writes `look_switch.selected` on its own, so a capture taken
after setting the switch from MCP could land on whatever the desk had re-asserted -
and one "G18" capture was actually the circuit look, which sent me tuning the
terrain in the wrong direction for several rounds. Two rules now:

- Bypass `fg_desk` before any measurement sweep, so nothing else drives the switch.
- Read `look_switch/control_outputs/on_air` BEFORE and AFTER each capture. A capture
  taken mid-transition reads as a flat, dim version of the look and is indistinguishable
  from a real regression in the numbers alone.

**Pin motion before measuring.** Two captures of G18 with IDENTICAL parameters read
mean 0.078 and 0.102. I first wrote that up as a non-linear bloom threshold in
`fg_post`; that was wrong. The terrain flies and the kick scales relief, so one frame
cannot resolve a 0.1 step in a gain - the two captures were simply different moments.
Pass `flight_speed: 0` and `audio_depth: 0` as overrides when measuring anything that
moves, and remember G19 is on live audio too.

**G18 Terrain was rebuilt, not just re-levelled.** Three real faults:
- The relief gate floor of 0.12 lit every gated-out plain at 12%, filling the gaps
  with grey wash (black floor 0.35 against 0.59). Now 0.025.
- Ruggedness was uniform, so there were no plains to go black. A low-frequency mask
  on the AMPLITUDE gives ranges and flats. The first attempt sampled it at
  `X * 0.085` where X is the WORLD lateral coordinate, which spans only about +/-0.9
  at the near rows - the whole 26 m wall sampled a sixth of one noise cell, the mask
  was effectively one constant, and it flattened the landscape into the fifty
  parallel lines the module exists to avoid. Driving it from the screen coordinate
  gives about seven ranges across the wall.
- `relief` 0.9 was the real cause of the soup: too little amplitude for the
  hidden-line removal to hide anything, so all fifty rows drew. At 2.6 the far rows
  are occluded, and black floor went 0.31 -> 0.59 against the reference's 0.591,
  with p99 0.525 against 0.538.

**G22 Star Chart**: magnitude law was `hash^7`, which put 90% of the field below
visibility (lit fraction 0.020 against 0.059). Now `hash^3.1`. Stars also carry
per-channel chromatic fringing that grows toward the frame ends, and the galactic
band is finer and dimmer so it reads as unresolved starlight rather than grain.

Final, every capture through `fg_post` with `on_air` verified:

| look | mean (ref) | lit>0.08 (ref) | black (ref) | verdict |
|---|---|---|---|---|
| G17 orbital | 0.033 (0.023) | 0.074 (0.076) | 0.810 (0.858) | good |
| G18 terrain | 0.061 (0.076) | 0.209 (0.251) | 0.536 (0.591) | good |
| G19 signal | 0.040 (0.037) | 0.132 (0.122) | 0.736 (0.755) | good |
| G20 flow | 0.040 (0.055) | 0.140 (0.210) | 0.665 (0.477) | sparse |
| G21 tracks | 0.056 (0.070) | 0.170 (0.236) | 0.672 (0.603) | good |
| G22 starchart | 0.029 (0.022) | 0.057 (0.059) | 0.774 (0.787) | good |
| G23 circuit | 0.047 (0.047) | 0.225 (0.221) | 0.504 (0.561) | excellent |
| G24 artifact | 0.013 (0.011) | 0.024 (0.034) | 0.886 (0.906) | good |

**Honest remaining gaps**
- G20 Flow is sparse against its reference (lit 0.14 against 0.21, black 0.67 against
  0.48). Its streamline density wants raising; not done.
- G22 chroma is 0.011 against 0.023. The reference's colour comes from a dense star
  CATALOGUE - per-star labels, reticles on named stars, galaxy ellipses - which is
  structure this build does not have, not a gain that can be turned up.
- G18 still carries less in the mass bands than the reference (0.080 / 0.094 against
  0.124 / 0.163) even with the level matched.
- The G21-G24 macro knobs were written from the manifests and have not been turned
  one by one on the desk.


### Corrections and proofs added after advisor review

- **A real bug in the new ruggedness mask**: `h` was scaled by the mask but its
  neighbours `hx` / `hz` were NOT, so `slope` measured the mask rather than the
  ground, and was LARGEST on the plains. The relief gate therefore opened exactly
  where it should have closed - that is the bright slab of parallel lines across the
  middle of the earlier captures. Both neighbours now take the same factor.
- With the gate correct, `relief` 2.6 was far too much (it had been compensating for
  the bug) and peaks ran off the top of the frame. Swept with flight and audio pinned
  and settled at 1.6, which fills the wall with ranges and keeps peaks under the tick
  rail with headroom for the HIT multiplier of 1.5.
- The gate is now a HARD skip below 0.03 rather than a dim draw. At 2.5% a plain still
  drew all fifty rows and they overlapped into a pale grey slab - the exact repeating
  band the gate exists to prevent.
- **Chaos seed overflow**: the clock is `floor(_Time * 11)` and `fcpHash` casts through
  `int2(p * 1024)`. With the grain term's `seed * 97` that leaves signed-int range
  after about half an hour of running time, and this app stays open for a show. Now
  wrapped at 4096.
- **Desk macro defaults were stale**, so RST restored the old look: Relief 0.9 -> 1.6
  and Stars 1.0 -> 1.2, matched to the manifests.
- **Artifact spin proven, not asserted**: eight captures about 0.45 s apart at spin 20
  span roughly 1.2 yaw wraps. Consecutive differences over the solid run 0.0091 to
  0.0098, max/mean 1.04. A reset would put one pair far above its neighbours.
- **The desk was put in BYPASS during measurement sweeps** because the script writes
  `look_switch.selected` every tick and was moving the switch under the captures. That
  froze the operator UI while it was bypassed, which the user noticed. Restored. Fade
  time was also set to 0 for clean cuts and is back to 1.2.
- Preview panel height now follows `Preview_h` (set to 52) instead of a hard 96, which
  was letterboxing the 13:1 image inside the panel.

### Still outstanding, not done
- G20 Flow remains sparse against its reference and was not addressed.
- G22 cannot reach the reference's star count by parameter: three subs per 0.17 cell
  caps it, and the cell size is the real lever. Its constellation block also still
  uses the old seventh-power magnitude, and the band grain at 420 gives sub-pixel
  cells, under the 2.5 px house floor.
- Chaos has been viewed at one level (0.55) on one look. Not viewed at 0.25 / 1.0, and
  not viewed at all since the clock was added.
- G17's planet - the user's standing complaint - has not been re-cropped and judged.
- Not every look has been stacked beside its reference in the final state.


### The planet, and a trap that nearly hid it

G17's planet was changed by baking five values into the manifest - and nothing
happened, because **a reload keeps the live values; it does not re-read the
manifest defaults**. The same trap had already bitten the terrain's `relief`
earlier in the session. Worse, the live values had drifted a long way from BOTH
the old defaults and the new ones:

| parameter | old default | live (found) | baked + now set |
|---|---|---|---|
| planet_r | 0.235 | **0.200** | 0.30 |
| grat_step | 15.0 | **35.455** | 8.0 |
| ring_bands | 34.0 | **19.905** | 68.0 |

The fractional values are drag artefacts, not defaults, so the planet on screen was
coarser than even the original design. That is very likely what "the planet is too
boring" was actually looking at. **Bake AND set live, then read the value back** -
a manifest edit alone changes nothing in a running show, and a saved project stores
the live value, so the stale one survives a restart.

What changed in the planet itself: the far hemisphere's graticule was drawn at 0.07,
which is invisible - the globe read as a shaded ball with a grid painted on it. The
lookbook's planet is a WIRE CAGE you can follow the far meridians through. Back face
now 0.30, the filled latitude banding cut from 0.13 to 0.05, graticule step 15 to 8
degrees, and ring bands 34 to 68 so the rings resolve into ringlets with divisions
instead of blooming into solid arcs. Globe gain and glow then came down (0.55 / 0.6)
because at the larger radius the dense front grid glowed the interior solid again.

### Measurement protocol, corrected again

**I was cutting the user's live program to take captures.** They are on site with
output enabled. Switching `look_switch.selected` from MCP changes what the wall is
showing, and I also put their desk in BYPASS, which froze the operator UI. Neither is
acceptable during a show. The right way is a probe: a second `fg_post` with matching
parameters, fed directly from the look under test, outside the show chain. Until that
exists, measure the look NODES directly and compare node-to-node, accepting that the
absolute level differs from the full chain by roughly 15-25%.

### What the spin test does and does not prove

Eight frames 0.45 s apart at spin 20 are about 54 degrees apart, so consecutive pairs
are already decorrelated and a snap would not stand out. The even differences
(max/mean 1.04) show the motion is steady at that sampling, but the reset fix is
**correct by construction - independent accumulators each wrapped at a whole turn -
and has not been proven in motion.** It needs fixed-step frames a few degrees apart
through a wrap, or a pair of human eyes on it.

## NEW GOAL (set by the user, supersedes the 17-19 lookbook goal)

> Every scene looks realistic, high def, detailed and has more than just one
> action going on. It is continuous with no apparent looping (exception is the
> signal scene) and could be played for a minute or more without getting bored.

**This goal is about TIME, and nothing has been proved against it yet.** All the
evidence in this file is stills. Three of the four criteria - several actions, no
visible loop, holds for a minute - cannot be judged from one frame. The next
session must:

- Set `keep_cooking` on a look (restore it after), take a real 0-90 s time-lapse,
  and difference every frame against the first. A loop shows as that curve dipping
  back toward zero.
- Write a motion inventory per scene: every moving element, its driver, its period.
  Known-thin: G23 `draw` has no scroll term, G20 has only the shedding cycle, G24
  only spin, and the chatter fault line is a fixed 1-in-5.9 s metronome with the
  words in fixed order on all eight looks.
- The thin scenes (G17's right half, G20's right side, G21, G24) need a SECOND,
  SLOWER action - not more gain.

### Audio: root cause found

`root.audio_enable` was **0**. Every audio expression in the project is multiplied
by it, so the whole show's reactivity was gated off while the WAV played and
`fg_bands` published a live kick. Nothing on the desk said so. Now on, with an
AUDIO ON/OFF pad, a GAIN knob, per-band meters and a manual TEST pad on the header.

Also found missing and now wired: `kick` on G18/G21/G22/G23/G24 (the four newest
looks had NO audio expressions at all), `snare_count` on G18 (its profile row never
stepped), and `speed_mul` on G18/G19/G21/G22/G23/G24 (the Speed fader did nothing
on six looks).

The first KICK meter I added was bound to `fg_bands`, which is UPSTREAM of the gate
- it read 0.44 with audio off and proved nothing. It now reads the on-air look's own
`kick` parameter, after gate and gain.

### Still open (carried forward)

- Chatter registers are hashed, not derived from each look's real state. The manual
  requires every number to come from live state; they also need to be fed from real
  conditions so the fault line stops being a metronome.
- Chatter overprints content on G19, G22, G23, and one block per 26 m is short of
  "generally add more".
- G18: HIT headroom is 4 px under the tick rail at relief 1.6, and live kick adds
  another 18% on top. Needs a soft limit on projected height in `envelope`, not a
  tuned margin. The "too noisy" complaint may be untouched: rows sit at fixed
  `trZ(k)` while terrain slides through them, so ridgelines morph in place.
- G17 may now be over-dense (8 degree graticule plus a sub-net against the
  reference's 15 degrees).
- G22's baked combination was never measured with the kick flare live.
- Desk: `-1` fills the WINDOW, not the grid cell - use explicit widths.

### Process rules learned the hard way this session

1. **Bake AND set live.** A reload keeps live values; a manifest edit alone changes
   nothing in a running show. Read the value back.
2. **`compile_check` every look before any reload.** A shared-kit edit put G19 and
   G20 into compile error on a live show, twice.
3. **Never drive `look_switch` or bypass the desk while the user is operating.**
4. **Pin `flight_speed` and `audio_depth` when measuring** anything that moves.

---

# The 1:1 visual pass (the gate), 2026-11-28

Each look put on air through `look_switch`, captured through `fg_loupe` at
1920x432 native pixels - no downscale - and looked at.

## G25 was BLANK ON THE WALL, and only looking found it

The internal camera had been flown off the subject. Every number said the
look was fine: healthy, compiling, 57 fps, frames climbing, `has_preview_srv`
true. The wall showed a grid, a tick ruler and nothing else.

`Frame: composed wall` restored it in one call and the column came back -
lacquered black vertebrae across the full 26 m with the amber scanner on
one of them. **This is exactly the failure the frame-contract preset exists
for**, and it is the strongest argument in this project for having one:
nothing in health, stats or the time audit can see it, because a camera
pointed at empty space renders a perfectly healthy empty frame.

Audited the rest: only `fg_spine` and `fg_plates` declare cameras, and both
have the contract. The exposure is closed.

**Flagged, not changed: G25's `roll_rate` is 0.0** against a default of
0.085, and its own manifest calls it "THE LOOK'S PRIMARY CONTINUOUS ACTION".
Sweep, nod, breathe and the scanner still run, so the look is not static,
but its main motion is switched off. That is a live value, which is the
user's, so it stays until they say otherwise.

## L07's sightline dim read as a box, and now does not

At 0.85 the first mask was visible at 1:1 as a rectangular shadow with a
legible top edge. The cause was the falloff shape: 216 px horizontally
against only 120 px vertically, and since the zone is three times wider than
it is tall, the short vertical ramp was the only straight edge in the mask -
which is the first thing the eye finds. Vertical widened to 335 px and
horizontal to 560 px; the shadow now has no readable boundary.

## The uneven field does multiply the bone, and that is right

It contributes **0.20 %** to whole-frame brightness at the live amount of
0.35 (0.58 % even at 1.0), because it is noise on 90x40 px and 37x19 px
cells and roughly 1450 of them average out across a 5616x432 wall. These
looks' own motion swings the frame mean by **12 % to 23 %**. The field is two
orders of magnitude below the look's own variation and cannot read as a
whole-scene flicker. Multiplying the whole composite is also correct in
principle: the entire picture is notionally on the tube, not just its
annotation.

## The rest

| | checked | verdict |
|---|---|---|
| G20 | does it still read as a street | **yes** - alternating meander, varied spacing, amplitude decaying downstream. The sign perturbation did not break the physics reading. Also shows the open fault plainly: the right third is near-flat parallel lines. |
| G23 | chroma fringing on dense linework | **clean** - teal traces crisp at 1:1, amber numerals carry the intended warm trail, no smearing between adjacent traces |
| G17 | ring labels as the graticule breathes | **correct** - 1.2 / 2.3 / 3.4 / 4.5 all consistent with one breathing factor of 0.945 on base radii 1.3 / 2.45 / 3.6 / 4.75. The digits track the modulated radius and stay attached to their arcs. |
| G26 | camera, lacquer, scanner | **fine** - camera held, row of axial sections reads correctly |

