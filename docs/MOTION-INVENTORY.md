# Motion inventory and live-drift audit

Built 2026-11-28, read-only, against the running app. This is step 1 and 2 of the
plan in `SIGNOFF.md`: what moves in each look, what drives it, and how far the
LIVE value has drifted from the manifest default.

> **STATUS: PREDICTIONS, NOT FINDINGS.** The action counts and the loop periods
> below were derived from the phase accumulators, the manifests and a
> name-pattern scan. **No render consumer has been read, and nothing here has
> been seen in motion.** A look driven by one accumulator can still present
> several distinct motions on screen - `fg_caustics` feeds one clock into
> `wave_count` 6 interfering waves, which may well read as several actions. The
> goal is about what the eye sees, not about how many faders exist. Treat every
> "FAILS" below as a candidate to go and look at, and confirm against the
> consumers and a time-lapse before reporting any of it as fact.

Measured against the goal:

> Every scene looks realistic, high def, detailed and has more than just one
> action going on. It is continuous with no apparent looping (exception is the
> signal scene) and could be played for a minute or more without getting bored.

## How motion is built in this project

Every look integrates `_DeltaTime` into a state buffer (`St[]`) rather than
reading `_Time * rate`, so moving a fader bends the motion from where it is
instead of teleporting it. That is the correct pattern and it is used
consistently. No look reads `_Time` as its primary clock.

Show-wide state is clean: `root.master_speed` 1.0, `audio_enable` 1.0,
`audio_depth` 1.0, `wall_level` 1.0, transport playing at 120 BPM.
(`root.master_speed_unused` is vestigial cruft at 0.0 and reads nowhere.)

## Action count per look

"Actions" counts INDEPENDENTLY DRIVEN motions. Two fields moving at `rate` and
`rate * 0.41` are one action with a second harmonic, not two actions: one fader
stops both.

| # | Look | Independent actions | Drivers | Verdict vs "more than one action" |
|---|------|--------------------|---------|-----------------------------------|
| L10 | eclipse | 3 | sequence clock, corona breathe 0.45, texture clock | pass (timed sequence) |
| L01 | frosted | 2 | `drift_speed` 0.70 (+0.41x harmonic), `wander` 0.05 | thin - the harmonic is not a second action |
| L02 | reeded | **6** | swing 0.22, travel 0.035, pane_slide, chase 0.65, breathe 0.18, ripple 0.4 | **pass, richest in the show** |
| L07 | slit | **1** | `fog_drift` 0.30 (+0.43x harmonic) | **FAILS** |
| L04 | topo | 2 (+1 off) | drift 0.50, evolve 0.55; scan ships OFF | pass |
| L08 | lines | 2 | `drift_speed` 0.45, sample-and-hold at `hold_hz` 11 | pass |
| L05 | caustics | **1** | `wave_speed` 0.55 | **FAILS** |
| L06 | dust | 2 | wind 0.85, gust front 0.22 | pass |
| L03 | sort | **1** | `drift_speed` 0.75 | **FAILS** |
| L09 | behind | 2 | `drift_speed` 0.18 (+0.41x), `wander` 0.085 | thin |
| L11 | horizon | 2 | mass drift 0.06, shimmer rise 0.85 | pass |
| L12 | catenary | 2 | wave travel 0.85, rig sway (hardcoded 0.5) | pass, but sway is not exposed |
| G12 | water | 2 | ripple 0.55, `_BarPhase`; chase ships off | pass |
| G20 | flow | 2 | flow 1.0, pulse 2.1, `_Beat` | pass |
| G17 | orbital | 2 | spin 1.8, `_Beat` | thin (ledger: right half) |
| G19 | signal | live audio | PCM + Spectrum | **exempt by the goal** |
| G18 | terrain | 4 | flight 1.0, wave drift 0.85, scan 4 bars, snare profile step | pass by design, **frozen live** |
| G21 | tracks | **1** | no rate parameter exists except `speed_mul` | **FAILS** |
| G22 | starchart | 2 | drift 0.012, reticle slew every 8 s | pass |
| G23 | circuit | 2 | pulse_rate 2.0, pulse_speed 1.9 | thin (ledger: no scroll term) |
| G24 | artifact | 2 | spin 4.0, scan 8 | thin |

**Single-accumulator looks: L03 sort, L05 caustics, L07 slit, G21 tracks.**
One fader stops all motion in them. That is a reason to go and LOOK at them,
not a verdict: what the clock drives may still present as several motions. The
ledger had already flagged G21 from observation; L03, L05 and L07 are
predictions from the accumulator count alone and are unconfirmed.

Thin (two actions but one dominates, or the second is a harmonic): L01, L09,
G17, G23, G24.

## Looping periods

Two kinds of wrap exist.

**Intentional wrap at 1.0** - a position in wall widths, so it genuinely repeats:

| Look | element | rate | period |
|---|---|---|---|
| L04 topo | scan sweep | `scan_speed` **0.623 live** | **1.6 s - blatant loop** |
| L06 dust | gust front | `gust_rate` 0.22 | 4.5 s |

L04's manifest ships `scan_speed` at 0.0 because "the client's reference panel
has no scan bar". Live it is 0.623 with `sweep_gain` 1.6 and `scan_width`
narrowed to 0.007, so a bar crosses the 26 m wall every 1.6 seconds.

**Three coordinated values is tuning, not drift** - somebody deliberately turned
the scan on and shaped it. Ask before changing it. The 1.6 s period is still the
fastest repeat in the show and worth questioning against "no apparent looping".

**Precision wrap at 1000 units** - `s.x = frac(s.x / 1000.0) * 1000.0` in ten
looks. IF the consumer feeds the phase into a noise field, a 1000-unit jump
lands on a different field and the wrap is a visible SNAP rather than a seam -
the same bug class as the artifact spin reset the ledger already fixed. **Not
verified: the consumers have not been read.** A consumer that uses the phase
only inside a trig function of matching period wraps cleanly and has no bug.
The table below is therefore worst-case timing, not a defect list.

| Look | rate | snap every |
|---|---|---|
| L03 sort | 0.75 | 22 min |
| L01 frosted | 0.70 | 24 min |
| L05 caustics | 0.55 | 30 min |
| L08 lines | 0.45 | 37 min |
| L07 slit | 0.30 | 56 min |
| L09 behind | 0.18 | 93 min |

Beyond a single look's screen time, but inside a set's. Low priority against the
goal, worth fixing where the consumer is a noise field.

## Live drift from manifest defaults

Confirmed against the running app, not the saved file.

### G18 terrain - ON AIR NOW, and far from its manifest

**Whose values these are is an open question - ASK BEFORE CHANGING ANY OF IT.**
The evidence points away from my first guess that these are my own leftover
measurement overrides:

- the override the ledger prescribes comes in a pair, and the other half,
  `audio_depth`, reads 1.0, not 0;
- `relief` is 0.93, but the ledger baked 1.6, set it live and read it back, so
  something moved it AFTERWARDS;
- all four desk macros are off default and two sit at a range end;
- the macros are CC-mapped, the user has remapped the launch and hit notes
  (51/52 against defaults 34/35), and Native Instruments Controller Editor is
  open on the desktop;
- several values carry float-quantisation tells of a knob or CC write rather
  than a typed number - G17's `spin` is **2.600001** and its `tilt`
  **-13.949995**.

Hardware knob positions or the user's own hands fit this better than a stale
override.

| parameter | manifest | LIVE | effect |
|---|---|---|---|
| `flight_speed` | 1.0 | **0.000** | **the camera no longer flies forward** |
| `relief` | 1.60 | 0.930 | the value the ledger swept and settled on, undone |
| `scan_rate` | 4.0 | 16.000 | scan 4x slower, nearly invisible |
| `label_size` | 14.0 | 29.091 | labels at double size (drag artefact) |
| `hud_gain` | 1.0 | 0.501 | instrument layer at half |
| `fog` | 1.30 | 2.000 | pinned at max |
| `glow` | 1.0 | 2.000 | pinned at max |
| `ghost` | 0.06 | 0.300 | pinned at max |
| `flicker` | 0.13 | 0.500 | pinned at max |
| `peak_gain` | 1.0 | 2.000 | pinned at max |
| `chaos` | 0.0 | 0.065 | chaos slightly on |
| `terrain_scale` | 3.50 | 3.185 | drag artefact |
| `wave_speed` | 0.85 | 1.061 | drag artefact |
| `profile_gain` | 1.0 | 1.972 | drag artefact |
| `output_gain` | 1.0 | 0.906 | drag artefact |

"Frozen" overstates it: with `flight_speed` 0 the camera stops advancing, but
wave drift (1.061), the scan line, the snare-stepped profile row and the
flicker all still run. The look is slower and more static than designed, not
dead. Its own parameter description calls 0 "a usable hold but not a look to
leave running" - which is exactly why it needs asking about rather than
assuming.

Five parameters sitting exactly at their maximum is consistent with sliders or
hardware knobs pushed to the end.

### Other looks, from the saved project

| look | parameter | manifest | live | note |
|---|---|---|---|---|
| L04 topo | `scan_speed` | 0.0 | 0.623 | scan shipped OFF, now on - the 1.6 s loop |
| L04 topo | `sweep_gain` | 0.0 | 1.600 | same |
| L04 topo | `drift` | 0.50 | 0.727 | |
| L02 reeded | `travel` | 0.035 | **0.000** | one of its six actions switched off |
| L02 reeded | `chase_amount` | 0.85 | 1.660 | |
| L02 reeded | `chase_tail` | 0.12 | 0.010 | |
| G22 starchart | `drift` | 0.012 | 0.117 | 10x - the ledger tuned this to be barely-there |
| G17 orbital | `spin` | 1.80 | 2.600 | |
| G20 flow | `flow_speed` | 1.0 | 0.568 | the stray-click value the ledger warned about, still there |
| G24 artifact | `scan_rate` | 8.0 | 11.891 | |
| L10 eclipse | `corona_life` | 3.0 | 5.818 | |
| L11 horizon | `shimmer_scale` | 22.0 | 43.716 | |
| G12 water | `ripple_scale` | 13.0 | 7.000 | |

`speed_mul` reads 0.4352 in the saved file on L05, L08 and L09. It is
expression-driven from `root.master_speed` (1.0 live) and overwritten every
frame, so this is a stale stored value rather than a live fault.

## What this means for the goal

The goal has three time criteria. Against them:

1. **More than one action** - four candidates to inspect (L03, L05, L07, G21)
   and five thin ones. If confirmed, this needs authoring, not tuning.
2. **No apparent looping** - one fast repeat to question (L04's 1.6 s sweep) and
   a possible class of 22-90 minute snaps, unverified.
3. **Holds for a minute** - wholly untested. There is no time-lapse in this
   project yet, and that is the one measurement the goal actually requires.

Next, in order: read the render consumers for the four candidates (read-only,
settles point 1 and the snap question), then time-lapse one look at a time,
then fix. Nothing should be written to a live wall before the user confirms
whose the current values are.

## Desk incident, 2026-11-28 - CAUSE UNCONFIRMED

The desk showed "Render stopped / script budget exceeded" and its window went
blank. Setting `reload` restored it (`reloads` 2 -> 3, `budget_misses` back to
0, status `ok fg_desk.luau 266 us`). The tick never stopped, so the show was
never affected - only the operator UI.

What the counters said at the time:

| counter | value |
|---|---|
| `script_render_us` | 2547.3 (budget 2000, already raised to max) |
| `script_render_us_p50` / `p99` | 154.8 / 324.8 |
| `script_render_misses` | 1 |
| `budget_misses` | 8, with `error_after_misses` 8 |
| `script_last_miss_us` | 954.0 (tick budget 900) |
| `script_gc_peak_largest_node_us` | 847.6 |
| `script_gc_over_100_ticks` | 83 |

**My first explanation - a GC pause inside one heavy render - does not survive
its own evidence.** `script_gc_peak_tick` is 69, while `script_first_miss_tick`
is 130533; the GC peak happened at startup, nowhere near the failure. And
`budget_misses` reaching exactly `error_after_misses` with a last miss of 954 µs
against a 900 µs TICK budget points at the tick threshold tripping, not at a
single render spike.

Tested and ruled out: MCP reads are not the trigger. `budget_misses` was 0
before a full `sentinel_pipeline info` and still 0 after. This does NOT clear
heavier work - a capture or time-lapse is far more expensive than an `info`, so
re-check this counter before and after the first capture.

If it recurs, the cheap mitigations are raising `tick_budget_us` from 900, and
narrowing the right-hand cue parameter list, which redraws every row of the
cued node.

## Trap confirmed again

The ledger's rule stands and this audit is the third instance: **a manifest edit
changes nothing in a running show, and a measurement override left in place
looks exactly like a design decision later.** Bake AND set live, read the value
back, and restore overrides in the same breath as applying them.
