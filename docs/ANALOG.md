# Analogue / CRT research for the HUD looks

2026-11-28. Written before any code, for the goal's second clause:

> Furthermore use more post processing effects and tricks to make these HUDs
> feel analoge. CRT, analgue, subtle glitches and flickers that only affect
> individual elements, not the whole scene.

**Mechanisms and orderings are taken from the sources below. Parameters are
not** — no libretro shader is ported, and every number in this project is
measured here against our own 5616x432 wall.

## Scope: which looks this clause covers

The ten that include `_shared/fg_hud.hlsli`:

`fg_artifact` `fg_circuit` `fg_flow` `fg_orbital` `fg_plates` `fg_signal`
`fg_spine` `fg_starchart` `fg_terrain` `fg_tracks`

Outside it, and deliberately: `fg_schlieren`, `fg_arc`, `fg_focal`. Those are
photographs, not instruments — G27 has no annotation layer at all by design.
Putting a tube on them would undo the one thing that makes them contrast with
the other twenty-three.

## The ordering mistake to avoid

`fg_post` is a **camera**: lens -> sensor -> encode. Dispersion, falloff,
highlight shoulder, grain, gamma. Those are artefacts of PHOTOGRAPHING
something.

A CRT is a **display**. Scanlines, phosphor persistence, spot growth and
composite chroma bleed happen on the tube, which is in front of the camera.
So the tube stage belongs in each HUD look's own `compose` — already upstream
of `fg_post` — and **nothing to do with this clause goes in `fg_post`**, which
serves all 26 looks including the three that must not get it.

## 1. Beam speed sets brightness

A vector/oscilloscope trace is brighter where the beam moves SLOWLY, because
brightness is the integral of beam intensity over the time the beam spends on
a patch of phosphor. woscope draws each segment as a rectangle lit by a
Gaussian beam and integrates intensity over time along it; the Adafruit notes
and an oscilloscope-intensity patent make the same physical point from the
other direction — fast sweeps come out too dim to see.

**What this gives us:** the ends and corners of a stroke are where a beam
decelerates, reverses and dwells. Brightening stroke ENDS and CORNERS, rather
than whole strokes, is a per-element effect that is physically the reason
vector displays look the way they do. Call it beam dwell.

- [woscope: how to draw oscilloscope lines](https://m1el.github.io/woscope-how)
- [Adafruit, DAC oscilloscope images](https://learn.adafruit.com/dac-oscilloscope-images?view=all)
- [US6262543, oscilloscope intensity regulation](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/6262543)

## 2. Spot size grows with brightness

On a real tube a brighter signal does not just raise the value, it widens the
spot. crt-royale models exactly this with a beam sigma that runs between
`beam_min_sigma` and `beam_max_sigma`, shaped by `beam_spot_power`; a wide
range makes scanline width respond to brightness, a narrow one keeps it
nearly constant. Its full bloom path spreads light from the brighter
phosphors specifically, to hold brightness without clipping.

**What this gives us:** our HUD strokes are currently constant width with a
glow added. Letting the bright ones get FATTER as well as brighter — driven
off the existing `g1` tap, which is already a blurred copy — is the cheapest
honest version, and it is local by construction because it follows the image.

- [crt-royale parameters, libretro docs](https://docs.libretro.com/shader/crt_royale/)
- [CRT-Royale, Emulation General Wiki](https://emulation.gametechwiki.com/index.php/CRT-Royale)

## 3. Colour carries far less bandwidth than luminance

Composite NTSC transmits luma to about 4.2 MHz and the colour-difference
signals to a small fraction of that. Figures differ by source and by which
part of the chain is meant: SMPTE 170M allows narrow (+/-600 kHz) and wide
(+/-1.2 MHz) chroma sidebands; the classic Y/I/Q allocation is 4.2 / 1.6 /
0.6 MHz; a comb-filtering patent quotes >4.2 MHz luma against 1.2 MHz chroma.

**The ratio is the finding, not any single number: colour resolves
horizontally somewhere between a quarter and a seventh of luma.** That is why
colour on analogue video visibly runs past the edges of the shape it belongs
to, horizontally and not vertically.

**What this gives us:** our one spent hue — the amber accent — should bleed
horizontally beyond its own luma edge. Local by construction.

**Not established:** none of these sources discussed ringing or overshoot.
The search returned nothing on it and the inference that a gradual roll-off
limits ringing was the search engine's, not a source's. So ringing is
recorded here as a *candidate* and must not be described as sourced; if it is
built, it is built because it looks right on our wall, and labelled that way.

- [NI, composite video signals (CVBS)](https://www.ni.com/docs/en-US/bundle/video-measurement-suite/page/nivms/signals_cvbs.html)
- [TV Technology, understanding composite analog video](https://www.tvtechnology.com/miscellaneous/transition-to-digital-understanding-composite-analog-video)
- [US7327405, dynamic chroma bandwidth control](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/7327405)

## 4. Fault vocabulary, sorted by what the clause allows

This sort is the whole point of the research, because the clause is about
WHERE a fault lands, not how it looks.

### Local by physics — allowed, and what to build

| Fault | Why it is local |
|---|---|
| **Dropout** | A flake of missing oxide breaks head-to-tape contact and the head reads nothing for A FEW LINES. Short, confined, and the Archival Works piece argues it is diagnostic signal rather than damage to be scrubbed. |
| **Mistracking / crease** | Horizontal lines of random noise, or a rolling band — part of the frame, not all of it. |
| **Ringing** | Edge-bound. It comes from limited bandwidth, so it exists only where there is an edge. |
| **Blooming** | Bright areas spread into their neighbourhood; it goes where the light is. |

### Whole-raster — excluded by the clause

| Fault | Why it is excluded |
|---|---|
| **Sync loss** | Loss of vertical hold disturbs the whole frame's timing. |
| **Head clog** | A black or dark FRAME from bad head-to-tape contact. |
| **Skew** | The whole picture hooks left or right; a geometry error on the raster. |

**Head-switching noise sits between the two** — it is a band at one edge of
the frame (bottom on VHS, top in some formats). Confined, but not tied to any
element, so it fails the clause's spirit even though it is not frame-wide.

**Caveat, flagged by the search itself:** no single source sorts these into
local versus whole-raster. The table above is assembled from the per-artefact
descriptions plus general knowledge, and the AV Artifact Atlas entry for
luminance blooming was a bare tag with no description. Check the Atlas or the
vhs-decode wiki before relying on any individual row.

- [AV Artifact Atlas, tag index](https://www.avartifactatlas.com/tags.html)
- [AV Artifact Atlas, head switching noise](http://www.avartifactatlas.com/artifacts/head_switching_noise.html)
- [Archival Works, SNR and bit depth for analogue capture](https://www.archivalworks.com/blog/10-bit-video-in-archival-digitization-snr-and-bit-depth-for-analog-video-capture-part-1)
- [kott.io, VHS artefacts reproduced from real tape](https://kott.io/journal/vhs-glitch-effect-real-tape-artifacts)
- [modulate.to, NTSC broadcast-signal artefacts](https://modulate.to/effects/ntsc/)

## 5. What the existing code already gets wrong

- **Eight looks share one whole-frame flicker.** `fg_artifact`, `fg_circuit`,
  `fg_flow`, `fg_orbital`, `fg_signal`, `fg_starchart`, `fg_terrain` and
  `fg_tracks` all have the identical line in `compose.hlsl`:
  `c *= lerp(1.0, 0.82 + 0.18 * (0.5 + 0.5 * n), flicker / 0.13 * 0.6)`.
  That is a global brightness wobble — precisely what the clause excludes.
- **Element identity dies at `min()`.** Every draw pass folds its geometry
  into `dInk` / `dHot` and inks once. Anything per-element has to act BEFORE
  that fold, or carry a second accumulator alongside it.

## 6. Scanline caution, to be measured not assumed

The wall is 432 rows. The house stroke floor is 2.5 px. A scanline period
below about 5 px puts the dark gap under that floor and will eat strokes
rather than sit behind them. Judge from one 1:1 capture before adopting any
raster at all; for line-drawn looks a vector-tube reading — dwell and spot
growth, with no raster — may be the better answer.

## Build order

1. **Tier 1, draw pass only.** Per-element scheduler; beam dwell. No new
   buffers, no new passes.
2. **Tier 2, compose taps only.** Chroma bleed; spot growth off `g1`.
   Local by construction.
3. **Tier 3, new persistent buffer.** Phosphor persistence on HUD ink only,
   never on the beauty pass. Only after 1 and 2 pass.

Piloted on G25 alone, behind one root-level amount that can go to zero on the
night.

---

# Tier 1 results, G25 pilot

## The test, and the two that were wrong first

`docs/tube_step.py`. G25 has a persistent state buffer and keeps cooking live
between a reload and a render, so TWO renders are never at the same animation
phase. Diffing them measures the roll, not the tube.

- **Attempt 1**, two renders: 58% of pixels changed, every row and column.
- **Attempt 2**, reload between them: still frame-wide. `force_reload` is
  async and the node cooks for the second or two before the render starts.
  The diff IMAGE settled it by showing the whole bone differing, which no
  change to a HUD pass can do.
- **Attempt 3, correct**: step `tube` 0 -> value WITHIN one render, with
  `speed_mul` tracked to 0 throughout. The control is in the data - the
  tube-off half must have max drift 0 from its first frame, or the run is
  void and the script says so and exits.

## Measured, at the show default of 0.35, with `start_time` 40000

```
CONTROL  tube-off frames 0..99 max drift from frame 0: 0 (frozen, test valid)
tube-on frames: 100   quiet: 82 (82%)   with events: 18
widest event: 1.05% of width   largest: 0.0458% of pixels
```

Events last one to four frames and sit in row bands of 15 to 25 rows. **No
frame-wide event at any amount tested.** The clause is satisfied and
measured, not asserted.

## Three things the measurements changed

- **`amount` sets how OFTEN, not how much.** Scaling magnitudes by it too
  meant that at 0.35 slip was at most 0.9 px and sag 19% - invisible on 15 px
  text, so the only legible fault was the dropout. A real fault is full-sized
  when it happens; what makes it subtle is that it is rare. Magnitudes now
  have a floor: slip is a WHOLE 2 to 4 px, because a sub-pixel slip is just a
  resample and reads as blur.
- **The hash had to become an integer mix.** `sin(n) * 43758` loses its
  distribution once n is large, and `_Time` on a show that has been up for
  hours puts the slot index in the tens of thousands. Verified rather than
  assumed: at `start_time` 40000 and amount 1.0 the rate is 20% of frames
  against 30% at t=0 - lower, but nowhere near the collapse a broken hash
  would give.
- **The rate was tuned by SIMULATING the scheduler over 300 s in Python**,
  not by rendering guesses. The first render-based attempt showed 0 events in
  30 frames at the default and could not distinguish "too rare" from
  "broken"; the simulation predicted 14.5% and a longer render then measured
  18%, which agreed.

## Amount 0 is identity - the proof

`hudInk(d, w) = saturate(0.5 + w - d)` (`fg_hud.hlsli:80`) is non-increasing
in `d`. Therefore `max_i hudInk(d_i, w)` equals `hudInk(min_i d_i, w)`, and
every element folded into a given accumulator uses the same weight. The
per-element accumulators are algebraically identical to the old single
`hudInk(min(...))` whenever no event fires, and `fgTube` early-outs to the
identity at amount 0. Beam dwell is scaled by the same amount for the same
reason, so the root fader at zero returns exactly the signed-off look.

## Beam dwell radius

7 px was wrong on a 9 px tick - the middle got 53% of the end boost, so the
whole tick just brightened, which is gain and not dwell. The radius is now
the stroke width, so the boost falls off within a stroke of the end.

# Tier 2 results, G25

Both terms are local by construction - one follows edges, one follows light -
so neither can breach the clause however hard it is driven. Both are scaled
by the same `tube` amount, so one fader removes the whole display stage.

## Spot growth stays inside its light budget

Measured through `fg_post`, on air:

| | mean | p99 | > 0.9 | true black |
|---|---|---|---|---|
| tube 0.00 | 0.0866 | 0.811 | 0.38 % | 24.3 % |
| tube 0.35 | 0.0889 | 0.675 | 0.21 % | 18.7 % |

**Mean +2.7 %, against a +/-10 % budget.** Note p99 FELL and blown pixels
halved: widening the spot spreads peak energy instead of piling onto it,
which is what a tube does and is also better for the wall.

## Chroma trail: correct in direction, weak in asymmetry, and that is honest

Made one-sided and ADDITIVE rather than a symmetric low-pass that replaces
the colour. A replacing filter would have spread a 2.6 px amber stroke over
eight pixels and left the accent pale, and the accent is the only hue this
look spends. Measured at 1:1 with the geometry frozen: the amber stays fully
saturated.

Direction, measured on a frozen step render so the accent is at the same
pixel in both halves:

```
mean chroma delta  LEFT +0.2367   RIGHT +0.2535   -> trails right (lag)
```

**The asymmetry is only about 6 %, and the reason is worth recording rather
than tuning away:** the accent here is already a wide phosphor glow, not a
hard colour edge, so a 32 px trail is smearing something that is hundreds of
pixels across. Composite chroma lag reads strongly on hard-edged colour; on a
bloomed accent it is a subtle warm lean. At show settings it contributes
about +0.06 of warm shift near the accent. It is not doing nothing, and it is
not doing as much as the name suggests.

## A measurement trap, hit twice

Comparing two LIVE captures of an animating look measures the animation, not
the parameter. The first chroma attempt compared captures two seconds apart,
by which time the scanner had moved to a different vertebra, so the profile
was "accent minus background" and said the trail led to the LEFT. The frozen
step render says the opposite, and it is the one with a control.

**Any A/B on these looks goes through `docs/tube_step.py` or it is not
evidence.**

# Rollout status

| Look | Tier 1 (per-element faults) | Tier 2 (tube in compose) |
|---|---|---|
| G25 spine | yes, proven | yes, measured |
| G26 axial | yes, proven | yes |
| G19 signal, G20 flow, G17 orbital, G21 tracks, G22 starchart | **no** | yes |
| G27 schlieren, G28 arc, G29 focal | **no** | yes |
| G18 terrain, G23 circuit, G24 artifact | **no** | **declared but NOT wired** |

**CORRECTED 2026-12-02, counted from the live expression list against the
manifests.** The previous version of this table was wrong in BOTH directions:
it listed G18, G23 and G24 as wired when they are not, and omitted G27, G28
and G29, which are.

THIRTEEN looks declare a `tube` parameter. Only TEN carry the expression
`ref("root.tube_amount")` that binds it. So the desk's TUBE fader reaches ten
looks, and **G18_terrain, G23_circuit and G24_artifact keep whatever value
their `tube` parameter holds, whatever the fader is doing.**

Wiring the missing three is three `sentinel_expression set` calls, but it
would change three signed-off looks the moment the fader is non-zero, so it
is a decision rather than a repair.

G26 was proven with the same step test rather than assumed to inherit:
control drift 0, 18 of 100 frames carrying an event, widest 0.94 % of the
width, nothing frame-wide - the same figures as G25.

## The one thing still against the clause

The eight shared-compose looks keep this line:

```hlsl
c *= lerp(1.0, 0.82 + 0.18 * (0.5 + 0.5 * n), flicker / 0.13 * 0.6);
```

It is a slowly drifting uneven brightness across the whole frame. On
inspection it is closer to a CRT UNIFORMITY error than to a glitch - it
varies with uv.x and uv.y rather than pulsing the panel evenly - but it is
still whole-frame, and the clause asks for per-element.

**It is left in place deliberately**, not overlooked: the operator has live
`flicker` values on those looks, and deleting it the night before a set would
remove liveness from eight looks without putting per-element faults in their
place, which needs a bespoke edit to each draw pass. The one-line change is
to feed `flicker` into each look's `tube` amount and delete the multiply, and
it should happen as each look gets its Tier 1 pass.

## Not yet done

- Tier 1 for the eight. Each needs element ids in its own draw pass; the
  pattern is in `fg_spine/draw.hlsl`.
- Tier 3, phosphor persistence on HUD ink only, which needs a new persistent
  buffer.
- The 5.9 s chatter metronome, still unchecked.
- A TUBE fader on the desk bound to `root.tube_amount` - a root parameter
  cannot be reached from the desk mid-set otherwise.

