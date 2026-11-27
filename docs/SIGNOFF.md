# Cinematic sign-off ledger

The standing goal: all looks must read as realistic, high-definition **footage**
- as if filmed, not rendered - using the full photographic toolkit (chromatic
aberration, depth of field, film grain, halation, sensor response). The look
book is reference, not a ceiling. **The advisor is the acceptance gate**, not my
own judgement, and nothing below counts as signed off until it says so.

Target: 12 existing looks reviewed + 3 new ones = 15.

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
