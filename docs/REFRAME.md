# Reframing the 26 looks for arbitrary aspect

2026-12-02. The canvas moved from **5616x432 (13:1)** to **1920x1080 (16:9)**,
and the goal now promises "big, tiled stages and different resolutions and
aspect ratios". So this is not a re-tune to 1920x1080. **A look that is
hand-fixed for 16:9 and breaks again at 32:9 has not been fixed.**

Evidence: `docs/reframe/survey-1920x1080.png`, all 26 looks rendered at
1920x1080 from one `render_sequence` per batch at `start_time` 40.

## Triage

### Broken — the subject is lost

| Look | Module | What you see at 16:9 |
|---|---|---|
| G25_spine | fg_spine | Three enormous vertebrae; the column does not read as a spine |
| G26_axial | fg_plates | Two enormous plates filling the frame |
| G24_artifact | fg_artifact | A small wireframe solid in a vast black field |
| L04_topo | fg_topo | Nearly empty: a few faint contours at the right edge |
| G20_flow | fg_flow | Sparse faint lines, mostly black |
| G21_tracks | fg_tracks | One beam cluster at the right, empty left |
| G29_focal | fg_focal | Very dark, almost nothing reads |

### Degraded — reads, but the composition changed

`L01_frosted` (blooms stretched into vertical columns), `L10_eclipse` (the
disc is now huge and cropped), `L07_slit`, `G17_orbital`.

### Survived

`L02_reeded`, `L03_sort`, `L05_caustics`, `L06_dust`, `L08_lines`,
`L09_behind`, `L11_horizon`, `L12_catenary`, `G12_water`, `G18_terrain`,
`G19_signal`, `G22_starchart`, `G23_circuit`, `G27_schlieren`, `G28_arc`.

The survivors are mostly HUD looks that anchor fractionally and by corner, and
field looks whose content is scale-free.

## The mechanism, READ rather than inferred

An earlier draft of this document asserted a single mechanism
(`p = (uv - 0.5) * float2(aspect, 1.0)`) that had not been read in any shader,
and used it to explain every row. **That was wrong and is corrected here.**
L01's blooms stretch VERTICALLY, which a height-normalised mapping cannot do,
so "one mechanism" was already contradicted by the survey it claimed to
explain.

### Confirmed in fg_flow, by reading `draw.hlsl:123-126`

```hlsl
float  Hf = (float)H;
float2 p  = ppx / Hf;        // world measured in SCREEN HEIGHTS
float  aspect = (float)W / Hf;   // so p.x runs 0 .. aspect
```

The world is measured in screen heights, so the visible horizontal extent IS
the aspect ratio:

| Canvas | p.x spans |
|---|---|
| 5616x432 (13:1) | 0 .. **13.0** |
| 1920x1080 (16:9) | 0 .. **1.78** |

`cylinder_x` defaults to **3.35** in those units, and its range is 0.5 .. 12.5.
At 16:9 the frame ends at 1.78, so **the cylinder and its entire wake are off
the right-hand edge.** G20 is not "sparse" - its subject has fallen out of the
frame. The surviving image is the flat upstream flow plus HUD furniture.

### Two independent faults, not one

The side-by-side (`docs/reframe/G20-13to1-vs-16to9.png`) shows both at once:

1. **SUBJECT OFF-FRAME.** Any parameter expressed in screen-height units with
   a value above the new aspect is now outside the picture. Candidates to
   check per look, not assume: `cylinder_x` (G20), `vertex_x` (G21),
   `solid_x` (G24), `planet_x` (G17).
2. **PIXEL-SIZED FURNITURE.** `label_size`, `line_width` and `FG_MIN_STROKE`
   are in PIXELS, so a glyph of a given size takes **2.9x more of a 1920-wide
   frame than of a 5616-wide one**. This is a decision about the TYPE UNIT for
   every look built on `fg_hud`, not a per-look fix.

   **A correction:** an earlier version of this document called G20's readout
   "enormous" at 16:9 and offered it as evidence. That was an artefact of the
   comparison image, which scaled the 13:1 strip to 0.25 and the 16:9 frame to
   0.73 - the type is the same PIXEL size in both. The real effect is the
   fraction-of-frame one above.

The 3D looks (`fg_spine`, `fg_plates`) fail through a third door, not yet
read: a vertical `camera_fov` of 14 degrees with horizontal following the
aspect. **That remains to be confirmed by reading their shaders before any
fix.**

One genuine baked constant exists: `fg_focal/image.hlsl:22`,
`#define ASPECT 13.0`. Note that the other `13.0`s in that file are NOT
obviously aspect - line 158 is a hash key - so only line 22 is established.

## Harness

`capture_at` honours `resolution_width` / `resolution_height` as overrides and
restores them afterwards (`paths_restored: 2`), so **any aspect can be tested
without touching the project canvas.** Use a long `settle_frames` (90+): four
of the broken looks had `framesProcessed` 0 before the resize, and a cold
persistent buffer also looks "sparse" and "dark".

## Result on the pilot, G20_flow

Two candidates were tried. **Position scaling alone was not enough**: it
restored 16:9 but still failed at 9:16, because "screen heights" is the LONG
axis in portrait, so the cylinder was clipped by the left edge and spanned 60%
of the width.

**Adopted: one pixel-world pair.**

```hlsl
#define FG_MIN_WORLD_W 2.0                       // least world width that reads
float fxUnit(float W, float H) { return min(H, W / FG_MIN_WORLD_W); }
```

- On a WIDE frame `W / Xmin` is large, so `u == H` and the unit is exactly the
  original screen height.
- On a NARROW or TALL frame the unit shrinks so at least `Xmin` world units
  are always across the frame.
- X positions additionally keep their fraction of the authored width:
  `x * (worldW / 13.0)`.

**The reference frame is bit-exact, proven algebraically** rather than by
diffing two renders (this look carries a persistent sim, so two renders are
never at the same phase): 432 x 13 = 5616 exactly, so at 5616x432
`W / Xmin = 2808 > H`, giving `u == H`, and every authored value means what it
always meant.

Proof at three aspects: `docs/reframe/G20-world-three-aspects.png`.

## What a correct fix looks like

Not a new magic number. The options, in order of preference:

1. **NOT contain-fit.** Fitting the 13:1 composition inside a 16:9 frame puts
   it in a 148 px band with black above and below. That is the opposite
   failure and is rejected.
2. **Solve the camera from the aspect** for the 3D looks: keep the HORIZONTAL
   field of view constant rather than the vertical, so the subject's width on
   screen does not depend on the frame's shape.
3. **Scale feature density by visible area**, for the field looks, so the
   number of features per screen stays roughly constant instead of per world
   unit.

Classify each look by what carries its identity, and apply the matching rule:

| Kind | Rule |
|---|---|
| **Field** (topo, schlieren) | feature size from the SHORT axis |
| **Row** (lines, catenary) | element size from the short axis, COUNT from the long axis |
| **Object** (spine, artifact, flow's cylinder) | fills a target fraction of the LIMITING axis |
| **Instrument** (the HUD looks) | fractional anchors, plus a type scale tied to the short axis |

**The regression gate:** one shared include, each look carrying its reference
frame of 5616x432. At that size the output must still match the pre-change
shader with geometry frozen, which preserves every earlier sign-off.

Each fix is checked at **three aspects**: 16:9, the old 13:1, and something
tall such as 9:16, since tiled stages will produce all of them. Surviving 16:9
says nothing about 9:16, so the SURVIVORS get the three-aspect strip too.


---

# Where the aspect-to-distance solve belongs

For the 2D looks the fix lives in the shader, because the shader owns the
mapping. **For the camera looks it cannot**: `knowledge/internal-camera-template.md`
requires every camera-dependent pass to use the host's injected matrices and
forbids a parallel projection computed from the look's own parameters. So the
framing of a 3D look is a CAMERA PARAMETER, and something outside the shader
has to set it.

**It belongs in the canvas authority**, next to the resolution write, for
exactly the reason the resolution write lives there: held clips do not
evaluate expressions, so an expression would reach each look only when it next
cooked. APPLY CANVAS should therefore write, for each camera look, both the
resolution AND the derived camera distance - one authority that reframes the
whole show.

The rule, derived on G25 and matching the value found empirically:

```
d = (subject_extent / target_fill) / (2 * tan(fov / 2))
```

For G25: a column about 1.2 world units tall, filling 0.6 of the frame height,
at a 14-degree vertical FOV, gives **d = 8.14** - which is the distance that
was found by eye before the formula was written down.

**Not yet wired into APPLY**, and the per-look `subject_extent` / `target_fill`
have to be recorded in the descriptor table before it can be. G25's
`camera_pos_z` is set to -8.14 ON THE NODE for the current 1920x1080 canvas.

## Still open on G25

`scan_span` lets the scanner roam 0.78 of a 9-unit column while only about 3.5
units are visible at this framing, so the amber accent - the only hue in the
frame - is off-screen much of the time. Scan span has to follow the VISIBLE
extent, not the column's length.
