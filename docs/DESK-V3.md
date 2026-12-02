# fg_desk v3 - a shell over a show model

2026-12-02. The brief:

> redesign the UI even more, more details, get design direction from the
> advisor on layout and prepping for future expandability. We want this to be
> able to be a full resolume replacement in the future for big, tiled stages
> and different resolutions and aspect ratios

Note **"prepping"** and **"in the future"**. This document is the design
direction and what it is waiting on - not a claim that tiling is built.

## The direction

Resolume's shape is **Composition -> Layers -> Clips -> Outputs**. This desk
had exactly one of each and hard-coded all four. The direction taken:

> Make each a list of one, and put the future in the MODEL, not in empty tabs.

## The model (`scripts/packages/desk_model.luau`)

```
show
 ├ canvas   { w, h, aspect }        read from a GENERATOR, never the filter
 ├ audio    { source, bands }       node parameters
 ├ layers[] { switch, looks, program, on_air, next, progress, cue }
 └ outputs[]                        modelled, EMPTY, and says so
```

- `program`, `audio` and `bands` are **node parameters**, replacing the
  literals `"fg_post"` / `"show_audio"` / `"fg_bands"` that appeared in about
  thirty places. A node parameter follows a rename and clears on a delete.
- The desk derives **its own id** from `state.root()`, so it can be copied or
  renamed. No literal reads remain in `scripts/`.
- **Pages take a LAYER, never a Switch.**

## The one rule that matters most

**A page declares the paths it reads.**

```lua
{ title, paths(ctx) -> {path,...}, draw(ctx) }
```

The tick subscribes exactly the active page's set and drops the previous
page's; `ctx.read` returns `UNDECLARED` - drawn in red on the desk - for
anything else.

This **ends the nil-read class structurally** instead of fixing a fifth
instance of it. `sentinel.get` returns nil for a path that is merely
unsubscribed, and nil is indistinguishable from "wrong path" and from
"genuinely unreadable"; the UI then renders a plausible fallback and nothing
at the call site looks wrong. It had already happened four times: the CANVAS
tile asking a filter for a resolution, the unsubscribed `kick`/`restart`/
`palette`, the macro loops stuck at 4 while the bank grew to 8, and
`root.audio_depth` - which got written down as the *conclusion* that scripts
cannot read root.

**It earned itself on its first run**, flagging that the deviation strip
compares the CUED clip's size against the canvas while only the ON-AIR clip's
size was subscribed.

## Layout: by glance, then touch

```
status band   LIVE, CUE, LAUNCH, HIT, fade, audio row, deviation strip
tabs          CLIPS | CLIP | COMPOSITION | SYSTEM
page body     one of four
```

The status band is drawn above the tabs so **no page can hide it** - a desk
where changing page can lose you the drop is not a desk. Page order within
CLIPS is masters -> previews -> grid -> macros; v2 put the previews last,
under the macro bank, which is where an operator looks least.

## Facts that constrain this UI, found by probing

| Finding | Consequence |
|---|---|
| A Script **cannot measure its pane width** - no geometry query in `sentinel.d.luau`, none returned by `ui.*` | Responsive layout is impossible. `density` (Compact/Standard/Wide) is a declared preference owning columns, macros per row, preview box, rows height **and tab labels** |
| Long tab labels **do not fit a narrow pane** - the four full nouns span ~410 px and SYSTEM was clipped off the right edge, so the page existed and could not be opened | Compact uses CLIPS / CLIP / COMP / SYS |
| Output **width/height read `1`** in the StateTree under a declared max of 1.0 | A Script **cannot show real output resolutions**. Only name, type and state are real |
| `fg_post/level` carries an expression from `root.wall_level` | Never put a second control on it: it would be stamped back every frame or would CLEAR the expression and kill the master |
| Luau has **no `goto`** | The path-set cache is a plain conditional |

## Where the future attaches

Nothing below is built. This is where each one plugs in, and what it waits on.

| Surface | Attaches to | Waits on |
|---|---|---|
| **LAYER strip** | `show.layers` is already a list; pages already take a layer | A second Switch in the graph |
| **OUTPUT rows** | `show.outputs` | **BUILT.** Both probes passed - see below. **Sizes are still never shown**, because the host does not populate them |
| **Slice / warp editor** | NOT `ui.*`. A Module canvas hosted by `ui.panel`, exactly as `projects/projection_mapping_lab`'s `Projector_Warp` Editor is | The user's explicit go-ahead: CLAUDE.md forbids creating output or warp nodes unasked |
| **Canvas authority** | root `canvas_w` / `canvas_h` plus a guarded APPLY writing every clip the Switch reports | **BUILT** - see the round trip below |

**Tiling is the user's call**, because it requires creating outputs, which
CLAUDE.md says is never done without an explicit ask.

## Regressions this rewrite caused, and how they were caught

Both were found by the advisor reading the diff, not by the desk erroring -
neither throws, both just render nothing:

1. **The audio cluster vanished.** AUDIO ON/OFF, GAIN, the meters and TEST
   were in no page and no band. The deviation strip could announce "AUDIO OFF"
   while the desk held no control able to turn it back on. **A readout without
   its control is worse than neither.** Restored into the status band.
2. **`rows_node` / `pv_node` were read but never written.** The hold block
   that set them lived in the render that was replaced, so the CLIP page drew
   no parameter rows and the cue preview never appeared.

The lesson for the next rewrite: **a page that draws nothing looks the same as
a page with nothing to draw.** Open every page after moving code between
callbacks.

## Verified by pointer

```
CLIPS / CLIP / COMPOSITION / SYSTEM   all four opened and screenshotted
clip pad      cue_index -> 1            (edge queue)
HIT           hits 0 -> 1               (edge queue, via `sentinel_ui click` on the path)
RST           field_gain 2.4 -> 1.0     (the manifest default)
audio pad     audio_enable toggled      (render return value)
UNDECLARED    appeared, then went quiet once the path was declared
errors 0   budget_misses 0   render_misses 0
render 113 us (p50 93, p99 236) against a 2000 us budget
tick 157 us, HALVED from 322 by caching the path set on page/cue/on-air
26 subscriptions of 256
```

## Outputs: modelled from real state

Two probes had to pass before any output tile could honestly exist, since a
tile with no live state behind it is the fake telemetry CLAUDE.md forbids.

1. **Can a Script SEE an output?** Yes - `graph.nodes` reports it as an entity
   of type `output`.
2. **Can a Script READ its state?** Yes, but the StateTree key is
   `<type>:<name>:<index>` and **cannot be derived from the graph id**. It is
   found by declaring all three candidate types per output and keeping
   whichever answers. Three paths per output against a 256 limit.

Result, live: `SPOUT  FairGround Wall  Active`, with the type correctly
resolved by probing. An output whose state cannot be read says "state
unreadable" rather than being drawn as healthy, and a non-Active output adds
**OUTPUT <name> <STATE>** plus its error text to the deviation strip - the
most serious thing that strip can say, because it means the show is running
and not reaching the wall.

**No size is printed, deliberately.** `/sentinel/outputs/<id>/width` reads 1
under a declared max of 1.0 - unset rather than clamped - so a Script cannot
know a real output resolution. Printing one would be inventing it.

Each output gets **its own row**, not a `same_line` chain: the chain ran off
the right edge of a docked pane exactly as the long tab labels did, and an
output whose state you cannot see is worse than no tile at all.

This is multi-output **modelled**, not multi-output **built**: creating
outputs, slices or warp nodes needs the user's explicit ask.

## The canvas round trip, at a genuinely different aspect

The composition size is a **write, not an expression**, and this is why: held
clips do not evaluate expressions. Proven earlier on this project - with
`root.master_speed` at 1.0 the on-air and warm clips read 1.0 while a held
clip still read 3.0. A canvas driven by `ref()` would reach each clip only
when it next cooked, i.e. mid-show, one clip at a time.

Measured, 32:9 and back:

```
APPLY 3840 x 1080
  G22_starchart (on air)  resolution_width -> 3840
  L04_topo      (HELD)    resolution_width -> 3840   <- an expression would NOT have
  Spout output            requested and delivered    -> 3840 x 1080

APPLY 1920 x 1080
  L04_topo      (HELD)    resolution_width -> 1920
  Spout output            requested and delivered    -> 1920 x 1080
```

The whole chain follows from one guarded control, including the sender, and
the held clips come with it.

A note on proof technique: **coordinate clicks on the status band did not
register** while `sentinel_ui click` on the element path did. Prefer the path
form for pads.
