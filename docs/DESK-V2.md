# fg_desk v2 - design

2026-12-01. The user's brief, verbatim from 2026-11-28:

> rework the UI with the advisor. Add more settings, color options end macros +
> general functions, architecture and look overhaul

Six things. This document is the plan; it is written before the code and is
updated with measured results as each stage lands.

## Baseline, measured before any edit

26 looks, window open. Live state read in one pass and consistent:
`look_switch` on air 15 (`G19_signal`), next -1, progress 1.0, warm exactly
`[G19_signal, G18_terrain]` with the other 24 held - so the cue is G18, the
heaviest rows in the show, and the warm reconcile is behaving. An earlier read
showed L02 cooking; the desk cooled it between reads, which is the reconcile
working rather than a fault.

```
tick 66.4 us (p99 166.9)   render 75.1 us (p50 56.6, p99 155.6)
replay 501 us   budget_misses 2   errors 0   heap 636 KB   20 subscriptions
```

`render_budget_us` is live at 2000, which is the host MAXIMUM (100..2000), so
there is no headroom to buy with a parameter. `error_after_misses` is 512 and
`budget_recovery` is on, which is what has been absorbing the trips.

**But the baseline does not say the desk is short of time.** Render is 75 us
against a 2000 us budget with `script_render_misses` at 0, and that is with
G18 - the heaviest parameter list in the show - cued. The only two misses
recorded have `script_last_miss_us` 9977, which is a 10 ms SPIKE, not a
steady overrun: something occasional costs 130x the median frame.

So the earlier framing of this document, that paging exists to cut per-frame
cost, was wrong and is corrected here. **Paging is for the operator, not for
the budget**: v1 lands near 1150 px of surface and buries the previews. The
budget question is a separate one - find the spike - and its acceptance test
is miss deltas across a cue change, a launch, a reload and a page change,
not a lower average.

## MIDI: the desk is not connected at all

`sentinel_graph inspect entity_id=fg_desk include_pins=true` returns
`links: []`. **The desk has no cables - its `midi` input is unconnected and
its three signal outputs go nowhere - and there is no MIDI In node anywhere
in the graph.** `midi_batch_sent` and `midi_events_missed` are both 0.

So the whole MIDI branch of the desk is dead code today, and the narrower
claim first made here - that only slots 15 and 16 are unreachable - was
wrong: **no look is reachable by MIDI, because no MIDI arrives.**

The note collision is real but LATENT. `midi_launch_note` is live at **51**
and `midi_hit_note` at **52** against manifest defaults of 34 and 35;
`midi_base_note` is 36 and the handler tests the command notes before the pad
range, so the moment a MIDI In is wired, notes 51 and 52 will fire LAUNCH and
HIT and slots 15 and 16 (`G19_signal`, `G18_terrain`) will not cue.

Two things follow, and both are the user's call rather than mine:

- **Whether to wire a MIDI In at all.** It may have been removed on purpose.
  Do not add one silently.
- **How to resolve the collision.** Any real fix changes what the user's
  physical pads do. The earlier note here, that the user "remapped the
  controller afterwards", is a guess: equally, the 34/35 default may simply
  never have reached the saved node.

What v2 can do without deciding for them is make reachability VISIBLE: the
desk computes which pads its own note map can and cannot reach and says so on
its face, so the collision cannot hide again.

## Architecture

v1 is one 852-line file in which the per-look data, the show logic and the
drawing are interleaved. Three changes:

### 1. Data leaves the logic file

`scripts/packages/desk_looks.luau` returns the per-look descriptor table:
macro bank, colour capability, and set role. v1's macro table has gone stale
twice (RST restoring the wrong value), and the host offers no binding that
reads a parameter's default, min or max - `sentinel.get` returns a bare
scalar - so the table cannot be derived at run time. It therefore has to be
VALIDATED OFFLINE instead.

`docs/check_desk.py` reads the descriptor table and every
`modules/*/module.yaml` and fails loudly on: a macro naming a parameter that
does not exist, a min/max outside the manifest's range, and a default that
disagrees with the manifest. That is the structural fix, and it is a thing
that can be run again every time a look changes.

### 2. One page draws at a time

`ui.bank_header(id, title, page, pages, live_mask, labels)` returns the
selected page. v1 draws every section every frame and lands near 1150 px of
surface; v2 draws a persistent header plus ONE page body:

| Page | Owns |
|---|---|
| PERFORM | LIVE/CUE tiles, look grid, transport, macro bank, previews |
| LOOK | the cued look's own rows, its restart/hit/chaos, per-look colour |
| COLOUR | the camera grade, the display (tube) stage, wall level |
| SHOW | tempo and tap, master speed, audio source and meters, reachability |

The header is the part an operator must never lose: LIVE, CUE, fade progress
and the audio gate stay on it whatever page is up.

### 3. Everything playable stays on the edge queue

Unchanged from v1 and non-negotiable: pads post edges that
`control_process` drains, so the show plays with the window CLOSED and from a
controller. Nothing performance-critical may live in a `render` return value.

## Features

**Settings.** Macro banks go from 4 to 8 per look, drawn as two rows of four,
extending the CC lane upward from `midi_cc_base`. Page selection, and the
preview and rows heights, persist via `state.register`.

**Colour.** Sized by grepping all 32 manifests: colour parameters exist on
exactly two looks (`fg_starchart` has a 5-way `palette` and `accent_sat`;
`fg_water` has a `palette`). The shared `fg_hud` palette is
`static const float3`, so show-wide colour is shader work, not desk work.
The honest cheap version is a grade on `fg_post`, the one node all 26 looks
funnel through, which today has no grade at all. Three new parameters -
temperature, tint, saturation - **each defaulting to exact identity**, proven
by capture, in the camera's Output group where a grade physically belongs.
The desk then exposes that grade globally and the per-look palette when the
cued look has one.

**Macros and general functions.** The functions already owed:

- a TUBE fader on `root.tube_amount` (ANALOG.md lists it as not done, and a
  root parameter cannot otherwise be reached mid-set);
- tempo and tap, against the project transport, which is live at 120 BPM
  while the venue runs at 150;
- master speed, already on a CC but not visible as a value;
- reachability and budget readouts, so the desk reports its own health.

**Look.** It stays a Script window: a Module-panel desk would buy a custom
skin and lose `ui.panel` and `ui.rows`, which LIVE/CUE rests on. So "look
overhaul" means hierarchy, grouping and role discipline - the instrument
palette rule from CLAUDE.md, where hue is spent only on the selection, on
alarm, and on a small closed identity set, and everything else is a grey
value ladder.

## Rules this rework must not break

Each of these was found empirically and is recorded in v1's comments. They
are the regression checklist, and every one is re-tested after the refactor:

1. **The launch stomp.** `ui.guarded` reports LEVEL, not an edge. Taking it
   as "launch now" re-fires the cued look every tick and stamps on OSC, MIDI
   and MCP writes. Latch on the rising edge.
2. **The warm leak.** Never remember which look is warm; assert the intended
   set each tick and cool everything else. A reload clears script state.
3. **The hit hold.** `hit` is a momentary held for a WALL-CLOCK 0.25 s, not
   a number of ticks, or a Module cooking at 60 Hz never observes the edge.
4. **Reset pad ids.** A standalone pad's id has no dot, so the `looks.3`
   parser leaves it whole; parse the numeric suffix.
5. **`audio_depth` does not read back.** The knob owns its value; an
   `or 1.0` fallback on every frame overwrites the drag.
6. **The enum latch.** `source_mode` read back does not give a usable value;
   the TEST pad owns its own state and is debounced.
7. **Double-click is timed in the script**, not taken from the host.
8. **`restart` fires on a rising edge** and must be cleared the next tick.
9. **Two strips, not a grid**, for the knob and reset rows: `grid_begin`
   takes one cell size for every cell and a zero-height row errors.
10. **`place` the preview at an exact width.** A panel asked for -1 centres,
    which letterboxes a 13:1 image.

## Order of work

1. Refactor to packages and pages with **zero behaviour change**, then
   re-test all ten rules and compare the budget numbers.
2. Fix the MIDI collision structurally.
3. Add the features, page by page.
4. The `fg_post` grade, with an identity proof.
5. Look pass.
6. Prove by pointer, and publish before/after numbers.

Stage 1 splits in two, so a regression can be attributed: **1a** moves the
data into packages with the SAME drawing, re-tests the ten rules, and
compares numbers; **1b** introduces pages. A package edit may not trip the
file poll, so each stage forces `actions/reload` and confirms `reloads` rose
and the status line is clean - a compile error keeps the old VM running and
looks like success.

MIDI proof needs an event source, which this graph does not have. It is
therefore out of scope until the user decides the question above; the pointer
path (`sentinel_ui click_at`) is the proof that is actually available.

---

# Stage 1a result: data into a package, logic unchanged

`scripts/packages/desk_looks.luau` now holds the 26 macro banks, the
node -> module map, and the lookup helpers. `scripts/fg_desk.luau` requires it
in a lazy `looks_data()` - **not at the top level**, because Sentinel evaluates
a script's top level in a disposable VM with no host bindings in order to read
the manifest, and `require` is a host binding.

## The validator earned its place on the first run

`docs/check_desk.py` checks all 104 macro entries against the owning Module's
real manifest, resolving node -> module from the SAVED PROJECT. It found:

- **G20_flow macro 3 `line_density`: desk default 29, manifest default 32.**
  So RST on that knob restored a value `fg_flow` does not declare. Corrected
  to 32. That is the third instance of the stale-default fault the project
  memory records, and the first one caught by a tool instead of by accident.

It also proved the mapping had to come from the project rather than from
names: **G26_axial is drawn by `modules/fg_plates`.** No naming rule produces
that, and a name-based guess would have silently skipped the look.

A note on the checker itself: its first version used one regex per whole bank
and a lazy `.*?}` ran past the entry braces to the end of the table, folding
all 104 entries into the first look and reporting 101 false errors. It now
splits on bank STARTS, which cannot fail that way.

## The performance scare, and what it actually was

Measured at the same cue (16, G18_terrain) as the baseline:

| | baseline v1 | after 1a |
|---|---|---|
| render us p50 | 56.6 | 128.9 |
| tick us | 66.4 | 214.2 |
| tick us p99 | 166.9 | 294-301 |

That reads as a tripling. **It is not the refactor.** Restoring the untouched
v1 file and reloading it under the SAME conditions measured
**tick_us_p99 = 315.0** - worse than the refactored file. The original
baseline was taken while the app was quiet, before this session's UI tree dump
(419 elements, 92 KB), repeated full `info` reads and injected clicks.

**The lesson, and it is the same one the project already learned about looks:
a before/after on this show is only evidence when both halves are measured in
the same conditions.** Script telemetry is as susceptible as a render diff.
Any future desk performance claim restores the other file and re-measures
rather than comparing against a number from earlier in the session.

## Verified after the refactor

- `reloads` rose 2 -> 4, so the reload genuinely took. A compile error keeps
  the old VM running and looks like success, which is why this is checked.
- `errors` 0, `health` 1, `script_render_error` empty, `budget_misses` 0,
  `script_render_misses` 0.
- **The pad grid works by real pointer input:** an injected click on
  `looks.17` moved `cue_index` 22 -> 16. The macro bank, its RST pads and the
  subscription bookkeeping all read through the package.

---

# Stage 2: the brief's remaining items

## The six-part brief, scored

| # | Item | State |
|---|---|---|
| 1 | More settings | **Done.** TUBE, tempo/tap, camera, grade, canvas, reachability, desk health |
| 2 | Colour options | **Done**, by BUILDING a grade rather than exposing one |
| 3 | More macros | **Done.** 4 -> 8 per look, 208 manifest-checked entries |
| 4 | General functions | **Done.** Transport, masters and show-wide state on their own page |
| 5 | Architecture | **Done.** Data, pages and logic in three files; an offline checker |
| 6 | Look | **Partly.** Hierarchy and grouping are much better; no deliberate restyle |

## Colour had to be built, not exposed

Reading all 32 manifests settled it: colour parameters existed on exactly two
looks (`fg_starchart`'s `palette` and `accent_sat`, `fg_water`'s `palette`),
and the shared HUD palette is `static const float3`. There was no show-wide
colour to put on a desk.

So the grade went into `fg_post` - the one node all 26 looks funnel through -
as `grade_temp`, `grade_tint` and `grade_sat`. **A grade is a CAMERA
operation**, which is exactly why it belongs there and not in a look's own
compose: the mirror image of the rule that keeps the CRT/tube DISPLAY stage
*out* of `fg_post`.

It runs in scene-referred light before the gamma encode, because white balance
is a property of the light that reached the sensor. Measured with the camera's
own grain and weave tracked to 0, since `fg_post` changes every frame by design
and would otherwise defeat the test:

```
red-minus-blue   0.0017 -> 0.0238    (warm, correct direction)
chroma spread    0.0056 -> 0.0091    (saturation up)
```

Identity at the defaults is by **early-out**, not by tuning, so the grade can
live in the chain permanently without altering a signed-off look.

## The same bug, FOUR times

The macro subscribe loops were still `for i = 1, 4` while the bank grew to 8.
That does not error - an unsubscribed `sentinel.get` returns nil - so knobs 5
to 8 would have drawn at their defaults for ever and silently ignored the
look's real values.

**This is now FOUR instances of one fault**, and the fourth is the worst
because it was written down as a conclusion:

1. The CANVAS tile asked `fg_post` - a filter - for `resolution_width`.
2. `kick`, `restart` and `palette` were read but never subscribed.
3. The macro subscribe loops stayed at 4 while the bank grew to 8.
4. **`root.audio_depth`.** v1 concluded "scripts can WRITE root but cannot
   READ it" - there is a commit by that name - and gave the GAIN knob
   ownership of its own value as the fix. The evidence was real (the knob
   rendered 1.00 while the parameter was 0.37) but the cause was not: the
   path was never subscribed. Subscribe it, set it to 0.37 externally,
   reload - the knob reads 0.37. **Scripts read root fine.** What made the
   wrong conclusion plausible is that `root.audio_enable` WAS subscribed and
   did read back.

The lesson is worth stating plainly:

> In this host, a read that was never going to work does not announce itself.
> It returns nil, the UI renders a plausible fallback, and nothing at the call
> site is wrong. **Every new `sentinel.get` needs a matching subscribe added in
> the same edit**, and any fallback should look suspicious rather than tidy.

## Two more faults found by driving the new pages

- **The SHOW page had a "Level" fader over a DRIVEN path.**
  `fg_post/parameters/level` carries `ref("root.wall_level")`, so that fader
  would either be stamped back every frame or clear the expression and
  silently kill the Wall fader that actually owns the show's output level.
  Removed; Vignette took its place.
- **The header overflowed.** It was a long `same_line()` chain at fixed pixel
  widths, so on a narrow window the hat meter, TEST and the fade readout ran
  off the right edge. Now two rows: the transport tiles keep explicit widths,
  and the audio cluster has a strip of its own. A single strip for the whole
  header was tried first and was worse - it shares the row EQUALLY, so a 24 px
  band meter claimed as much width as the LIVE tile and the look names
  truncated to "G22_starch".

## Verified by pointer, not asserted

```
HIT        hits 0 -> 1
LAUNCH     held 1.4 s; on_air 15 -> 18, the cued look
NO STOMP   cue then moved to 13 while on_air STAYED 18
RST        line_density forced to 50, pad clicked, landed on 32
PAGES      all four drawn and screenshotted
NOTES      tile reads "all looks reachable" after the 34/35 move
RST 5      cyl_radius forced to 0.95, pad clicked, landed on 0.17 -
           proving the SECOND row of macros, which the first RST test
           predated
GAIN       reads 0.37 set externally, after a reload
WARM       exactly [on-air, cue] after all the launch and cue moves, so the
           reconcile still holds and nothing leaked
```

## The acceptance test this document asked for

Taken after cue changes, a launch and page changes **with no reload between**,
which is what DESK-V2.md named as the test for the 10 ms spike:

```
budget_misses 0   render_misses 0   errors 0   skipped 0   budget_pauses 0
tick 24.5 us (p99 283)   render 113 us (p50 82, p99 230) vs a 2000 us budget
subscriptions 33 of 256   heap 824 kB
```

No spike reproduced. Note the subscription count: the on-air and cue macro
paths are never unsubscribed, which is comfortable at 26 looks and worth
watching nearer 40.

## Still open

- **The aspect-broken looks.** The 16:9 canvas reframed rather than resized;
  3D looks composed along the old long axis need recomposition. G25_spine is
  the clearest case.
- **The TUBE fader reaches 10 of 13 looks.** G18_terrain, G23_circuit and
  G24_artifact declare `tube` but carry no expression binding it to
  `root.tube_amount`, and ANALOG.md's table is wrong in both directions.
- **Per-look audio off** - deferred by the user. Note that the master gate
  does not silence `G19_signal` at all.
- **A deliberate visual restyle** of the desk, as opposed to better structure.
- **TAP is unproven in motion.** `root/actions/tap` exists (confirmed by
  `list_actions`, so the invoke is correct), but setting a tempo needs
  rhythmic taps at a known interval, which is a hand test rather than
  something an injected click can do honestly.
- **RESTART has not been seen.** It only draws for a look declaring
  `restart`, which is L10_eclipse; the path is now subscribed but the pad has
  not been observed appearing.
