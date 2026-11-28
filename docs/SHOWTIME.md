# Showtime card - 2026-11-28

Swept all 26 wired looks: four frames each, half a second apart, measured
for coverage and frame-to-frame motion. **All 26 render.** Two need a word.

## Run these - most alive, measured

| look | motion | fills wall | why |
|---|---|---|---|
| **L05 caustics** | 0.140 | yes | the most alive look in the show by a factor of two |
| **L12 catenary** | 0.070 | yes | bright, broad, constant movement |
| **G22 starchart** | 0.069 | yes | bright and busy across the full 26 m |
| **G20 flow** | 0.065 | yes | the von Karman street, fixed today: rolled-up cores now survive the whole wall |
| **L02 reeded** | 0.060 | yes | strong chase, no loop at any lag now |
| **G18 terrain** | 0.057 | yes | scanning relief, wandering sweep rate |
| **L08 lines** | 0.052 | yes | fast and clean |

## The signature pieces

**G25 spine** and **G26 axial** - the wet black lacquer bone looks, the
newest and most distinctive work in the set. Lower measured motion (0.007
and 0.013) because they are slow and deliberate, not because they are
asleep. G25's camera had drifted off the subject and was rendering a blank
wall; it is restored and its slow roll is back on.

**If anyone flies G25's camera, recall its "Frame: composed wall" preset.**
Nothing in the health readouts can tell you the camera is pointed at empty
space - the node reports healthy, 57 fps, frames climbing, and draws
nothing.

## Two caveats

**G21 tracks is waiting for audio, not broken.** Measured motion 0.00009,
which is nothing - but it is event-driven and no kicks are arriving. Driven
with a synthetic 150 BPM kick train it measures novelty 0.025, churn 0.42,
41 % active, which is healthy. It will come alive the moment the feed does.

**L09 behind - FIXED before doors.** The sweep caught it at motion 0.0002,
indistinguishable from a still, with its Drift sitting at the design
default of 0.18 - so nothing had drifted, the look was simply authored too
slow. Measured at Drift 0.75 it moves 0.00136, six times as much, with the
frame mean unchanged at 0.062: the lamps move and the look keeps its
character. Baked as the new default. It is still a slow atmospheric piece
and is meant to be - a breather between energetic looks.

## Audio

Capturing from **CABLE Output (VB-Audio Virtual Cable)**, endpoint open and
healthy, waiting for signal. **Set the DJ output to CABLE Input.**

`root.audio_enable` was 0 and `audio_depth` was 0.06 - the whole show's
reactivity was switched off at the root. Both restored to 1.0.

**AUDIO REACTIVITY IS PROVEN END TO END.** Playing the reference WAV with
a kick-driven look on air, that look's own `kick` parameter - the value the
shader actually uses, after the gate and the depth - was sampled five times
in a row:

    0.052   1.000   0.616   0.089   0.298

A full-range musical envelope. The chain works: source -> fg_bands ->
root.audio_enable * root.audio_depth -> look.

**I was wrong twice about this earlier and both corrections matter.**

The zeros I reported were read while `root.audio_enable` was still 0, or
off a held off-air look. They were not evidence of a broken analyser.

And the "fires 7.25 times a second" over-trigger claim is withdrawn. It was
timed with `sleep`, not a clock. Re-measured, 166 kicks arrived in a window
of about 24 s, but `kick_min_gap_ms` is 250 which caps detection at 4/s -
166 would need 41 s. **The minimum gap is not limiting `kick_count`**, so
that counter is not a reliable per-hit edge and no rate derived from it
means anything. Nothing in the show rides on it except G21.

One thing worth knowing before you touch the analyser: `adapt_mode` is
**Adaptive**, which measures each threshold against the band's own rolling
level. Input Gain therefore does NOT change sensitivity - the threshold
moves with it and they cancel. That is why +14 dB did nothing when I tried
it. If the DJ feed is too hot or too cold, leave Input Gain alone and move
Kick Threshold, or switch to Fixed and set Fixed Reference.

Current settings: Kick Threshold 14 dB (default), Kick Min Gap 250 ms,
Input Gain 0 dB, Adaptive.

## Desk

- **RESTART** pad under MACROS for any cued look that has a run, with live
  progress. Eclipse is a 90 s transit and needs it.
- **AUDIO SOURCE** section with the real endpoint list.
- "Render stopped" was a garbage-collection stall, not load: render p50 is
  168 us against a 2000 us budget and one frame hit 13337 us while GC
  peaked at 23 ms. `error_after_misses` is now 512 so one pause cannot kill
  the window mid-set.
- The GAIN knob is click-to-position. It is not broken; it was reading
  `audio_depth` at 0.06 on a 0-2 range.

## The TUBE master fader - checked, and it had a hole

`root.tube_amount` drives every look's analogue stage. Verified by driving
it to 0 and reading a look back on air: `G23_circuit/parameters/tube` goes
to 0.000. It works.

**It did not reach three looks.** G27 schlieren, G28 arc and G29 focal -
the three newest - had no `tube` parameter at all, so they had no analogue
stage and sat beside seven looks that did. They now carry the DISPLAY terms
(uneven drawing, chroma lag, spot growth) and are bound to the master.
Verified: each compiles, is healthy, and renders unchanged in substance -
arc still draws its electrode stars and discharges, schlieren its wakes,
focal its depth field.

Per-element faults were deliberately NOT added to those three. They need
element ids plumbed through the draw pass, and inventing that an hour
before doors is how a look breaks on stage. So: ten looks have the display
stage, seven have per-element faults.

**Note on off-air looks:** an expression only re-evaluates when its node
cooks, and off-air looks are held. So after moving TUBE, a look that was
off air catches up the moment it comes on. Harmless, but do not read an
off-air look's value and think the fader is broken.

## Known cosmetic fault, not a chain fault

The desk's kick meter reads **NO KICK IN** even when the on-air look has a
working `kick` parameter - G26_axial was live, reading 0.000000 because the
cable had no signal, and the meter still showed the "parameter missing"
label rather than an empty meter. The lookup is wrong somewhere; the audio
chain is not.

**Not fixed, deliberately.** It was found twelve minutes before doors and
editing the desk script then is a worse risk than a misleading label. Trust
the three band meters beside it and the look's own reactivity instead.

## Staged for the set

Opener **L05 caustics** on air, `live_index` 6 confirmed, desk
`budget_misses` 0 with the taller audio section drawing.

