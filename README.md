# FairGround 2026 — Techno wall VJ setup

Sentinel 0.6.64. Project: `fairground_techno.sentinel`.
Target: Spout into Resolume, Sat 28 Nov.

---

## UNRESOLVED BEFORE SATURDAY — wall width

The two documents disagree and it changes every number:

| | Vendor template (`IMG-20261125-WA0006.jpg`) | Look book |
|---|---|---|
| Width | 28 m (2 × 14 m halves) | **26 m** |
| Master canvas | 6048 × 432 | **5616 × 432** |
| Slices | 2 × 3024 × 432, TL `0,0` and `0,432` | 2 × 2808 × 432 stacked |
| Pitch | ART 4.63, 108 px / 500 mm | same |

Built to **5616 × 432** (look book + "26×2"). To switch to 6048, change
`resolution_width` on each look node — nothing else assumes the width.
The look book already lists "confirm the output mapping with the LED tech".

## TRIAL LICENCE — blocks full-res output

`license.tier = trial`. Two separate caps:

- **Spout/NDI/display budget: 921,600 px total.** The 5616 × 432 master is
  2,426,112 px — 2.6× over. A Spout sender will be scaled down to fit.
  Half-res (2808 × 216 = 606,528 px) fits, which is what the look book
  already specifies for the soft looks.
- **Captures clamp to 1080p wide.** This is only the capture path. The
  Modules genuinely render at 5616 × 432 (`source_width` in every capture
  result confirms it).

**A licence is needed before Saturday for native-res crisp looks.**

---

## REMAINING GAPS AGAINST THE REFERENCE PACK

Every look has now been checked one by one against `2_raw_3328x256/`. What was
fixed in that pass is recorded in each module's manifest, beside the parameter
it changed. What is LEFT, hardest-hitting first:

1. **10 eclipse** - the corona is a smooth bloom where the reference is built
   from fine noisy radial streamers (18 % of its pixels sit well above local
   mean, against 2 % of mine), and the limb peaks at 0.94 against 0.64. Only
   totality has been re-checked since the disc was scaled to 1.62; the approach
   and partial phases still need capturing and `sun_gain` will probably have to
   come down.
2. **02 reeded** - right structure now, but still brighter overall than the
   reference, which is 31 % pure black.
3. **03 pixel sort** - the value ramp is in, but the field is still about 2x too
   dark and the magenta shadows read weaker than the reference's.
4. **01 frosted** - the frost still brushes horizontally where the reference has
   an isotropic mottle.
5. **06 dust** - the sun core is a clean oval and reads slightly pasted on.
6. **12 catenary** (mine) - reads more as travelling waves than as cables that
   are hanging; the sag wants to win over the wave.

## THE CLIENT PACK AND THE NEW LOOKS (27 Nov)

`~/Downloads/festival_looks_sentinel_pack.zip` arrived with `BUILD_GUIDE.md` and
reference stills for **24** looks, extending the original ten. Extracted for
reference only; nothing from it is copied into the project.

**Numbering.** The pack's looks 11 and 12 collide with this project's own
`L11_horizon` and `L12_catenary`, whose ids are referenced by expressions and by
the desk's `MACROS` table. Renaming them would break both, so pack looks are
built as **`G<pack number>_<slug>`** - `G12_water` is the pack's look 12. The
`L` nodes stay as they are.

**What the guide asks for that this project already has.** The guide specifies a
shared `FX_Lens` post Module. Do NOT build it: `fg_post` is that chain and a
more physical one, and it is already the single node every look funnels
through. Stacking a second tone map and grain behind it would double both. The
guide's per-look lens table is therefore advisory; where a look genuinely needs
its own optical trait, it belongs in that look's own last pass.

**The contract every new look follows:**

| Guide's name | Here |
|---|---|
| `energy` | `root.master_speed` (already global, already on a desk fader) |
| `react` | `root.audio_enable` x `root.audio_depth` (the existing gate) |
| `hit` | a `hit` float parameter on the Module, fired by the desk's HIT button |
| four exposed controls | a `MACROS` entry keyed by node id, which is also the MIDI CC bank |

`hit` is a MOMENTARY. The desk writes 1.0 and puts it back to 0.0 four ticks
later; each Module holds and releases the edge itself with a `_DeltaTime`
envelope. A Module that latches on `hit` would stay in its gesture for the set.

### Built from the pack

| Node | Pack look | State |
|---|---|---|
| `G12_water` | 12 Black Water | Built, measured against the reference, on air |

**How a look is accepted.** Health and frames are not enough. `docs/` keeps the
measurement script; the test is the `fg_post` output against the pack's own
still, which already carries its lens chain, on mean, median, p99, lit
fraction, black floor, chroma and the six-band row profile. `G12_water`
measured, reference first:

```
mean  0.0409 / 0.0421    median 0.0222 / 0.0209   p99 0.2813 / 0.2653
lit>0.08 0.141 / 0.149   lit>0.25 0.014 / 0.014   black 0.472 / 0.491
chroma 0.0372 / 0.0322
rows  0.064 0.047 0.041 0.038 0.029 0.026
   /  0.062 0.048 0.047 0.036 0.029 0.031
```

Two of those numbers drove real changes rather than decorating the result. The
row profile caught a Fresnel exponent that lit the near rows far too evenly
(ratio 1.7 against the reference's 2.46), and the chroma caught a lamp balance
in which the three cool whites were also the three brightest lamps, filling the
middle of the wall with grey.

## The look book

`~/Downloads/Festival LED look book 26x2 m wall (Sat 28 Nov).pdf`. It is an
IMAGE pdf - no text layer at all, just two rasters - which is why the first pass
of this project was built from second-hand briefs. Both pages are decoded into
`docs/`:

- `docs/lookbook-panels.png` - the ten looks, each rendered on the wall with the
  DJ to scale and a crowd.
- `docs/lookbook-eclipse-storyboard.png` - look 10 in four frames, with its
  timings: approach 3 s, partial slowing 8.5 s, totality 11.4 s, hold with the
  corona breathing 13.5 s.

What it changed, beyond the per-look notes further down:

- **The palette is amber and navy.** Not green, not teal, not pearly white. I
  had look 04 as a green survey plot, look 05 as a swimming pool and the
  eclipse corona as astronomically-correct white. All three were wrong, and the
  corona one is worth stating plainly: a white corona is the honest reading of
  the physics and the wrong reading of this show, because it fights the amber
  sun it belongs to.
- **Everything is grainy.** Every panel carries a visible grain, which is both
  the LED pitch and the book's own render. `fg_post` supplies it on the wall.
- **The grounds are dark and the detail is fine.** Dense contour nests, fine rib
  arrays, filamentary dust. Nothing in the book is a big soft shape, and the
  glow spills ABOVE the wall rather than filling it.
- **Looks 07 and 08 were different compositions**, not different settings. See
  their sections.

## Preview mode

`preview_wall` (`modules/fg_preview`) takes the show output and puts it back in
the room, framed the way the look book frames it: the wall at its real 26 x 2 m
with its real 4.63 mm pitch and cabinet seams, the light it spills into the
room, a crowd, and the DJ at 1.8 m against the wall's 2 m.

It exists because a 13:1 strip cannot be judged on its own. At 1920 wide the
wall is 134 px tall and every look reads as a smear; what makes the look book
legible is the context. A look that is beautiful in isolation and illegible
behind a DJ is a failed look, and this is the only way to see that before the
day.

It is a REVIEW TOOL and must never reach the wall: it hangs off `fg_post` as a
second consumer, and the show path to `FairGround_Wall` is untouched. Its
`exposure` affects the preview only. Everything in it is laid out from
`wall_m` / `wall_h_m`, so if the vendor's 28 m turns out to be right the framing
follows without retuning. Crowd off gives a bare wall, which is the right way to
judge a look's own detail.

## The show UI

Audio reactivity is **off by default**. Three parameters on the project root
(`/sentinel/pipelines/root/parameters/`) are the whole surface:

| Parameter | Default | What |
|---|---|---|
| `audio_enable` | **0** | Master gate. Every audio-driven parameter in every look multiplies through it |
| `audio_depth` | 1.0 | Overall depth, once enabled |
| `wall_level` | 1.0 | Master brightness, driving `fg_post`'s level |

All eighteen audio expressions read
`ref("root.audio_enable") * ref("root.audio_depth") * ref("fg_bands/control_outputs/<band>")`,
so nothing moves until the gate is opened. Verified both ways: with the gate at
0 the eclipse's `bass` reads 0.000000, with it at 1 the same parameter reads
0.773644 off the live track.

## Built and proven

| Node | Mux | What | State |
|---|---|---|---|
| `show_audio` | - | Audio In | Healthy, streaming |
| `fg_bands` | - | Kick/snare/hat onsets + bass/mid/treble | Proven: 2.7 hits/s vs 2.2 expected on a known 132 BPM loop |
| `L10_eclipse` | 0 | Look 10, the hero | Rebuilt twice: physical lighting, then the amber arc |
| `L01_frosted` | 1 | Look 01, colour fields behind thick frost | Proven |
| `L02_reeded` | 2 | Look 02, beams behind fluted glass | Proven |
| `L07_slit` | 3 | Look 07, a slit in a wall, fog behind it | Proven |
| `L08_lines` | 4 | Look 08, drifting rules with block glitch | Proven |
| `L09_behind` | 5 | Look 09, lamps behind a thin pane | Proven |
| `L05_caustics` | 6 | Look 05, water caustics | Proven |
| `L04_topo` | 7 | Look 04, contours plus survey sweep | Proven |
| `L03_sort` | 8 | Look 03, pixel sort | Proven |
| `L06_dust` | 9 | Look 06, three-layer dust storm | Proven |
| `look_mux` | - | Mux, **Wired** mode, all ten looks in | Switches; still to move to Groups mode |
| `fg_post` | - | 16-bit post, 2 px grain, global level | Healthy, last node before the wall |
| `preview_wall` | - | Look-book framing: wall, spill, crowd, DJ | Review tool, off the show path |

All ten looks from the look book are built, wired and audio-driven. Every look
reports `healthy: true` with frames processed; the nine off air are held by the
Mux gate, which is what `off_air` means and is correct.

Whole graph at 5616 x 432: frame busy 4.06 ms, `pipeline.cook` 1.40 ms, 60.0 fps
with look 06 on air. Detailed profiling off, two node previews open. The pixel
sort, the most expensive of them, measured the same 4.7 ms frame on air.

### Audio

Currently in **File mode** on `audio/techno_ref_132.wav` (a generated 132 BPM
reference loop, 8 bars) because no interface was connected while building.

**On the day:** set `source_mode = Device`. `device_flow` is already
`Microphone`; pick the interface input in `device`. Nothing else changes.

`fg_bands` defaults to **Adaptive** threshold mode, which is the opposite of
Cloth Lab's choice and deliberate — measured on the known loop, Fixed fired the
kick lane at 8.5 hits/s against an expected 2.2 (the band sat ~38 dB over the
reference so the local-peak test tripped on every ripple). Adaptive measured
2.7/s and is immune to input gain, which matters when the interface level is
unknown until soundcheck. Switch to Fixed once the real level is known.

Tune by looking at the node preview: spectrum with the three bands marked,
plus a trace strip per lane showing the flux and the threshold line it is
actually compared against.

### Look 10, the eclipse: what the realism rebuild changed

The first build read as a dramatic sun rather than an eclipse: an even amber
sunburst at totality and a flat red gel during the partial. Six things were
wrong, and all six were lighting rather than styling.

1. **The light left from the wrong place.** Glow and haze were centred on the
   sun's centre, so at 95 % covered the wall was being lit from a point behind
   the moon. The bloom now originates at the centroid of the uncovered lune,
   which slides out to the far limb as the moon eats the disc.
2. **The corona had no structure.** One noise field with one exponential
   falloff is a star logo. It is now an inner collar with fine filaments, long
   equatorial streamers along a tilted magnetic axis (**Magnetic Tilt**,
   default 18 deg) and short plumes at the poles, over three falloff terms
   rather than one. The sampling direction shears with height so the streamers
   lean as they climb instead of converging on the centre as hard wedges.
3. **It was amber.** The corona is scattered photospheric light, so it is
   near-white: warm at the collar, faintly cool out in the streamers. This
   answers the look book's open question. `corona_color` is now a tint, and
   setting it back to (1.00, 0.62, 0.26) restores the old graphic.
4. **No chromosphere, no prominences.** The pink H-alpha flash at second and
   third contact and three prominence loops standing off the limb are the
   detail every eclipse photograph has, and without them the moon read as a
   hole cut in a sunburst. Prominences are up from 93 % covered and held
   through the whole of totality. Baily's beads break the last of the limb into
   discrete points.
5. **Granulation was in screen space**, so the sun slid through a static noise
   field like a window moving over wallpaper. It is now sun-local at two
   scales, and fades toward the limb.
6. **The photosphere had no surface.** Per-channel limb darkening on the linear
   law (blue darkens about half again as hard as red, which is what gives a red
   sun its ember edge), three sunspot groups with umbra and penumbra, and the
   bright faculae network near the limb. The disc spends most of the run as a
   plain crescent and a featureless crescent is a gel.

**The colour arc.** The disc no longer holds one colour. It opens bright amber
with a blown white core, amber limb and a dusty forward-scattered halo, embers
toward the look book's dark red as coverage grows (`ember_shift`, 0.80), and
totality is pearly white. That is both the requested read and the honest one: a
crescent is all limb, and the limb of a star is its coolest and reddest part.
`sun_gain` is 2.10, above 1.0 on purpose, so the core clips the way an
uneclipsed sun clips anything pointed at it; `core_white` bleaches the
overexposed centre while the edge stays amber, which is an exposure effect, not
a temperature one. `dust` (0.45) softens the sun's limb about 6 px and adds the
broad halo a vacuum does not have — the sun's limb only, since the moon is a
silhouette. Set `sun_ember` equal to `sun_color` to hold the amber all the way
in, or `dust` to 0 for the astronomical read.

Dark gradients in the dust halo band in an 8-bit capture; `fg_post`'s 2 px
grain is the dither that fixes that on the wall, and these captures are taken
upstream of it.

Two bugs were introduced and fixed while rebuilding, both the same mistake:
every shell term is measured from a height clamped at zero, so inside the moon
they all paint their full edge value across the disc. The moon occludes; only
the bloom is allowed over its face. Watch for this if you add another term.

The moon's cold rim is now biased toward the sun rather than drawn evenly all
the way round. An even outline was the second graphic tell after the glow
origin, because nothing in the scene could light the far side of the moon. A
0.3 floor keeps it readable on approach, which is how the audience sees it
coming.

Proven at progress 0.40 (pre-contact), 0.75 (deep partial), 0.965 and 0.975
(diamond ring and flash) and 1.00 (totality), plus a Magnetic Tilt sweep to
-55 deg to confirm the streamer axis follows it.

### Look 02, reeded glass: beams, and why they rake

The fluted filter is two effects, not one, and only one of them was in the
shared include. `fgReedOffset` bends the image across each rib; what makes
fluted glass unmistakable is that each rib is a half-cylinder LENS, imaging a
swath wider than itself into its own width, so neighbouring ribs carry
overlapping squeezed slivers of what is behind. That is `rib_mag`, in
`reed.hlsl`. At 1.0 the look is flat glass with a wobble.

Three things were measured rather than guessed:

- **The fan rakes (`beam_tilt` 0.5).** Vertical beams behind vertical ribs give
  vertical stripes — the first build came out as colour bars. Raked, each rib
  catches the shaft at a different height and the beam breaks into the
  staircase comb that reads as glass.
- **`ribs` is 120**, a 22 cm flute at about 47 px. Measured against 64 (reads
  as a graphic comb) and 150 (real glass, but it starts eating the shafts).
  Below roughly 30 px per rib the seam speculars alias against the 4.63 mm
  pitch.
- **The lit haze floor (0.055)** exists because glass is only visible where
  there is light behind it. Six shafts on a 26 m wall left the pane invisible
  between them.

The beams pass is FULL resolution, unlike look 01's quarter-scale fields: a
beam's whole character is its edge, the ribs compress that edge further, and
half-scale beams came out of the glass as soft bands.

Audio is wired: `kick` lifts the beam cores (this look punches brightness,
which look 01 deliberately does not — a hard shaft takes it, a soft wash does
not) and `bass` lifts the reed bend so the glass flexes. Both confirmed live
through `ref("fg_bands/control_outputs/...")`.

### What the look book overhaul changed

Once the book was decoded, every look was re-read against its panel.

| Look | Was | Now |
|---|---|---|
| 02 Reeded | Raking diagonal shafts from above | Broad VERTICAL pools on a lit blue pane, sliced by the fine flutes. Vertical is also the only orientation a flute can show properly: it compresses horizontally and not at all vertically, so a diagonal shaft gets smeared into a staircase that reads as the glass's doing rather than the light's |
| 03 Pixel sort | Violet and magenta | Deep red through amber, as the book draws it |
| 04 Topo | Sparse green contours on near-black, with a scan bar | Navy ground, dense nested blue contours, AMBER index lines in their own ink, over a domain-warped 2-octave field. THE SCAN BAR IS GONE - the reference has none; it ships off (`scan_speed` 0, `sweep_gain` 0) and survives as an optional cue |
| 05 Caustics | Teal, thin hard loops | Warm gold with a scattered bloom around every fold, 65 cm cells. A fold is concentrated light sitting IN water, and water scatters - without that term it is a wire diagram |
| 06 Dust | Clumpy, brownish | Filamentary: cells 9 m by 0.8 m rather than 9 m by 2 m, saturated orange |
| 07 Slit | A hard-edged aperture wedge raking the wall | A LINE SOURCE: one bright vertical slit glowing into cloudy fog, which is what the panel actually shows |
| 08 Lines | Horizontal white rules, glitch everywhere | Thin GOLD VERTICAL lines with bloom, and the glitch confined to one fault patch that resamples a compressed span of the wall |
| 09 Behind glass | Six isolated pools | Three pools stretched 3.2:1 into one continuous amber-to-cool smear, on a heavily etched pane |
| 10 Eclipse | Pearly white corona | Amber corona, warm throughout, per the storyboard |

Two general notes carried through all of them. Brightness came DOWN where the
book is darker than my first reading (looks 02 and 09 both had their gain pulled
below 1.0), and the geometry notes in each manifest record what was measured
rather than what was chosen.

### The other seven looks, and what each one is actually doing

Each of these is one node, generator mode, 5616 x 432, with its audio wired
through `ref("fg_bands/control_outputs/...")`. What they have in common is that
the effect is built from the mechanism rather than from a texture that
resembles the result.

**07 Light Slit** (`fg_slit`) - a source behind a wall, a gap in the wall, fog
in front. The wedge is a REAL APERTURE: a pixel is lit when the ray from the
source to it passes through the gap, so the fan angle follows the standoff on
its own, raising the source swings the wedge, and the edges are straight
because they are the shadow boundaries. Two noises doing two jobs: striation
sampled on the ray DIRECTION, so each band is radial and stays nailed to the
source, and fog sampled in screen space, which does drift. Measured: a 0.78 gap
cleared the full 2 m within a metre and left a flat lit bar, so the gap is 0.16
with a 2.4 standoff; fog density 0.85 died at 60 % of the width, 0.33 carries to
about 80 %.

**08 Drifting Lines** (`fg_lines`) - the book asks for stronger digital noise,
so the glitch is quantised twice: onto a block grid in space and onto a hold
interval in time (11 Hz, about five frames a break). A pattern that re-rolls
every frame is television static; one that holds and then jumps is a dropped
packet. It displaces in Y, not X, because the rules span the full width and a
sideways shift would be invisible. First build tore EVERY block and came out a
checkerboard of boxes - `tear` (0.30) is the fix, and the intact majority is
what the tearing reads against.

**09 Light Behind Glass** (`fg_behind`) - the thin-pane counterpart to look 01,
built on the diffuser transfer function: a ballistic core that goes straight
through plus a scattered pool whose radius is set by the GAP, which is the only
length scale in the geometry. So Gap alone takes it from a hard point under the
surface to a wash with no source in it. Thinner frost than look 01 but MORE
dispersion, which is not a contradiction: a thin pane bends little, but the
image behind it is still sharp enough to show the fringe.

**05 Caustics** (`fg_caustics`) - the actual optics. A wave surface refracts a
vertical ray in proportion to its slope, so light lands at `x + k grad(h)` and
the floor's brightness is `1 / |det J|` of that map; where the map folds, det
passes through zero and leaves the bright line that IS a caustic. The wave field
is analytic sinusoids precisely so the Hessian comes out exactly - a noise
height field would need nine finite differences per pixel for the same thing
approximately. Measured: at wave scale 7 the folds came out a pixel wide and
broke into dotted lines, because fold width scales with cell size; 4.5 gives
40 cm cells and folds that hold.

**04 Topo Scan** (`fg_topo`) - contour lines whose width comes from the
TERRAIN'S gradient, so every line lands the same couple of pixels wide whether
it crosses a cliff or a plain. Thresholding `frac(h / step)` without that
division is the one thing that makes a contour plot look like a shader instead
of a map. Compute shaders have no quad derivatives - `fwidth()` does not exist
there - so the gradient is two explicit extra samples. Index contours every
fifth line, as on a real map, and a survey sweep with a decaying trail.

**03 Pixel Sort** (`fg_sort`) - this really sorts. Each pixel counts how many in
its block are darker and SCATTERS itself to that index through the UAV; ties
break on x, so the map is a strict permutation and every destination is written
exactly once. Gathering would need the k-th order statistic per destination,
which is quadratic; the rank of the pixel you already hold is linear. Blocks are
a fixed jittered grid rather than runs walked from the mask, because a walk has
to be capped and two members of a longer run disagree about where it starts and
collide. One bug worth remembering: the pass declared a 64x1 thread group while
the dispatch is sized for 8x8, so only one row in eight was covered and the wall
came out as a strip with black below it.

**06 Dust Storm** (`fg_dust`) - the book says redo the noise scale, so the
scales are in METRES OF WALL (9 m, 3.2 m, 0.85 m), derived from the room rather
than chosen as frequency numbers. Dust is an extinction medium, so colour comes
from optical depth: thin dust is deep ochre, thick dust goes pale because it is
forward-scattering rather than absorbing, and that ramp is what separates it
from brown noise. Two bugs, both found in the first capture: the stretch was
scaling X on top of the metre scale, so the 9 m layer was really 41 m and the
wall was one gradient; and raw fbm sits around 0.5, so there was dust everywhere
and the wall went uniformly opaque until the density field was centred.

---

## Still to build

The looks are done. What is left is the spine:

- **Scene Switcher** - `look_mux` is still in **Wired** mode with twelve looks
  on inputs 0 to 11. Each look needs to go into a Scene Group with one
  `groupoutput`, then the mux moves to `source_mode = Groups` with `fade_time`
  for crossfades
- **Spout sender** - `FairGround_Wall` exists as an output node; it still needs
  the sender configured at 5616 x 432 and the Resolume comp + slicing
- **Node presets** - a frame contract per look and a Draft/Live/Beauty/Hero
  quality ladder on the heavy ones (03 and 05 are the only two worth trading)
- **A licence** - see the trial section above

Per-look polish, in the order I would do it:

1. **03 Pixel sort** - the streaks read, but the sorted blocks could dominate
   more. Pull Threshold toward 0.2 and judge it at the wall.
2. **04 Topo scan** - index contours are drawn heavier but barely read at 1.6 px
   line weight. Try 2.0, which was not measured.
3. **09 Light behind glass** - six isolated pools. Fine as a row of lamps, but
   if the look book wanted a continuously lit pane, raise Gap past 0.45.
4. **10 Eclipse** - the chromosphere flash is deliberately near the edge of
   visibility. Check it on the wall at 10-20 % brightness before Saturday.

## Architecture note

The look book specifies the glass filters as shared TD TOPs that every look is
fed through. Here they are a shared **include** (`_shared/fg_glass.hlsli`)
rather than a shared node, so each look stays ONE node — which is what makes
the Scene Switcher tractable — while each look still gets its own glass
settings. They are not the same glass: 01 is a thick frost, 09 a thin one,
02 is fluted.
