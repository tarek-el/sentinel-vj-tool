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
