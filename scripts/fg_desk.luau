-- FG DESK - the operator surface for the FairGround wall.
--
-- Built on Sentinel's show-desk vocabulary (knowledge/show-control-desk.md) and
-- driving a Switch (knowledge/switch.md) rather than a pair of Muxes.
--
-- ---- THE ONE IDEA ---------------------------------------------------------
--
-- The look you are EDITING is not the look on the wall. A desk that edits only
-- what is live can never prepare anything; one that edits only what is cued can
-- never fix what the room is looking at. So:
--
--   LIVE  what the audience sees  -> the Switch -> fg_post -> wall
--   CUE   what you are working on -> kept WARM by the Switch, shown in the desk
--
-- The earlier version held a second Mux fed from all twelve looks purely to keep
-- the cued one cooking. The Switch does that properly with `warm`: one look
-- cooks off air for editing and everything else stays held, which is what lets a
-- show carry a dozen looks without paying for them. The second Mux is gone.
--
-- ---- WHY THESE WIDGETS ----------------------------------------------------
--
-- `ui.pad_grid`   one command for the whole bank, in radio mode, with pad states
--                 taken straight from the Switch, so the pads cannot disagree
--                 with what is actually on air.
-- `ui.guarded`    launching is show-critical, so it wants a hold, not a click
--                 you can brush past.
-- `ui.panel`      draws another node's own window INSIDE the desk, with drags
--                 and clicks reaching it. That is the dual preview, natively.
-- `ui.rows`       draws the cued look's real parameter rows exactly as
--                 Properties does, with range editing, reset, expressions, OSC
--                 and undo intact. Sentinel's UI guidance is explicit that a
--                 desk must not hand-rebuild these.
-- `*_bound`       readouts and lamps that follow a StateTree path with no script
--                 work at all.
--
-- Macro knobs stay, because a hardware encoder cannot address a Properties row:
-- four per look for the CC lane. They are the performance surface; the rows
-- underneath are the detail.

local script = {}

script.manifest = {
    name = "FG Desk",
    inputs = {
        { name = "midi", type = "event" },
    },
    outputs = {
        { name = "live_index", type = "signal" },
        { name = "cue_index",  type = "signal" },
        -- Monotonic count of hits fired. A momentary cannot be observed after
        -- the fact; a counter can, which is what makes the HIT path testable
        -- at all.
        { name = "hits",       type = "signal" },
    },
    params = {
        -- The Switch this desk drives. A `node` parameter names a node on the
        -- Script's own level: a copy names its own, a rename follows it, and a
        -- delete clears it. Better than a hard-coded StateTree path.
        { name = "target", type = "node", accepts = "switch" },
        { name = "live_preview", type = "string", default = "fg_post" },
        { name = "fade_time", type = "float", default = 1.2, min = 0.0, max = 10.0 },
        { name = "preview_h", type = "int", default = 112, min = 60, max = 600 },
        { name = "rows_h",    type = "int", default = 170, min = 80, max = 900 },
        { name = "midi_base_note",   type = "int", default = 36, min = 0, max = 100 },
        { name = "midi_launch_note", type = "int", default = 34, min = 0, max = 127 },
        { name = "midi_hit_note",    type = "int", default = 35, min = 0, max = 127 },
        { name = "midi_cc_base",     type = "int", default = 21, min = 0, max = 110 },
        { name = "midi_speed_cc",    type = "int", default = 20, min = 0, max = 127 },
    },
}

-- THE PER-LOOK DESCRIPTOR TABLE LIVES IN `scripts/packages/desk_looks.luau`.
--
-- It used to be 60 lines of data in the middle of this logic, and its defaults
-- went stale twice - RST restoring a value the Module no longer declared,
-- which is silent: the knob moves, the look changes, and nothing says the
-- number was wrong. Moving the data out is what made it checkable, and
-- `docs/check_desk.py` now verifies every row against the owning Module's real
-- manifest. On its first run it found one more: G20_flow's Lines knob restored
-- 29 where fg_flow declares 32.
--
-- The host cannot supply any of this at run time - there is no binding that
-- reads a parameter's default, min or max - so a verified data file is the
-- only honest option.
--
-- LOADED IN `init`, NOT AT THE TOP LEVEL. Sentinel evaluates a script's top
-- level in a disposable VM with no host bindings in order to read the
-- manifest, and `require` is a host binding, so a top-level require fails the
-- manifest evaluation outright.
local LOOKS = nil

local function looks_data()
    -- Required lazily and cached by the VM, so this is cheap to call from
    -- either callback and cannot depend on init having run first.
    if not LOOKS then LOOKS = require("desk_looks") end
    return LOOKS
end

local function macro_path(nodeId, i)
    return looks_data().path(nodeId, i)
end

local function macro_bank(nodeId)
    return nodeId and looks_data().bank(nodeId) or nil
end

local function macro_count(nodeId)
    return nodeId and looks_data().count(nodeId) or 0
end


-- The page bodies live in `scripts/packages/desk_pages.luau`. Required lazily
-- for the same reason as the descriptor table: Sentinel evaluates this file's
-- top level in a disposable VM with no host bindings in order to read the
-- manifest, and `require` is a host binding.
local PAGES = nil

local function pages_data()
    if not PAGES then PAGES = require("desk_pages") end
    return PAGES
end

function script.init(node)
    node.state = node.state or {}
    node.state.cue = node.state.cue or 0
    node.state.warm = nil
    node.state.want_launch = false
    -- ASSUME HELD UNTIL PROVEN OTHERWISE. The latch below only fires on a
    -- false -> true transition, so seeding it true means the FIRST level we
    -- ever see cannot be mistaken for a press. Without this, every reload and
    -- every time this pane became visible again counted as a rising edge and
    -- silently launched the cued look - which is how looks kept changing on
    -- their own between measurements, each time wasting a capture.
    node.state.launch_held = true
end

-- VERSION 4 ADDS THE PAGE. The packet is versioned and `deserialize` upgrades
-- older shapes rather than rejecting them: a v3 packet carries no page, and a
-- desk that came back on a page that no longer exists would be a reload that
-- loses the operator's place for no reason.
function script.serialize(node)
    return { version = 4, cue = node.state.cue, page = node.state.page,
             gain = node.state.gain, test_on = node.state.test_on }
end

function script.deserialize(node, saved)
    if saved then
        node.state = node.state or {}
        node.state.cue = saved.cue or saved.sel or 0
        -- v3 and earlier have no page; PERFORM is the right place to land.
        local p = tonumber(saved.page)
        if type(p) ~= "number" or p < 1 or p > 4 then p = 1 end
        node.state.page = p
        if type(saved.gain) == "number" then node.state.gain = saved.gain end
        node.state.test_on = saved.test_on == true
        node.state.launch_held = true
    end
end

-- KEEP THE CUED LOOK COOKING. A held look publishes its last frame with no cook,
-- so its preview would be frozen and its parameters would appear dead. `warm`
-- keeps exactly one off-air look running, and the previous one is cooled again -
-- never the look on air, which the Switch runs anyway.
-- RECONCILE, don't remember. The first version tracked the warmed slot in
-- node.state and cooled the previous one. That is wrong for two reasons, and
-- both bit: a reload clears node.state, so every reload orphaned a warm look
-- that could then never be cooled; and the cool was skipped when the previous
-- cue happened to be on air, so that look stayed warm once the cue moved on.
-- Five looks had accumulated in `warm` against a design of one - six nodes
-- cooking instead of two, which is exactly the cost the Switch was adopted to
-- avoid.
--
-- The fix is to stop keeping a second copy of the truth. The Switch already
-- knows which looks are cooking - a look that is not `held` and not on air IS
-- warm - so each tick simply asserts the intended set and cools everything else.
-- Self-healing, reload-proof, and it cannot drift because it never remembers.
local function set_warm(node, sw, looks, slot)
    local onAir = sw.on_air
    for i = 1, #looks do
        local idx = i - 1
        local l = looks[i]
        if not l.held and idx ~= onAir and idx ~= slot then
            sw:cool(idx)                      -- cooking but shouldn't be
        end
    end
    if slot and slot ~= onAir then
        local l = looks[slot + 1]
        if l and l.held then sw:warm(slot) end
    end
end

function script.control_process(node, ctx)
    local sw = host.switch(node.params.target)
    if not sw then
        node.outputs.live_index:set(-1)
        node.outputs.cue_index:set(-1)
        return
    end

    local looks = sw:looks() or {}
    local n = #looks
    if n == 0 then return end
    if node.state.cue >= n then node.state.cue = 0 end

    local cueLook = looks[node.state.cue + 1]
    local cueNode = cueLook and cueLook.node or nil

    set_warm(node, sw, looks, node.state.cue)

    sentinel.subscribe("/sentinel/pipelines/root/parameters/wall_level")
    sentinel.subscribe("/sentinel/pipelines/root/parameters/master_speed")
    sentinel.subscribe("/sentinel/pipelines/root/parameters/audio_enable")
    -- PROBED 2026-12-02. v1 recorded "scripts can WRITE root but cannot READ
    -- it" and had the GAIN knob own its value because of it. That diagnosis
    -- never accounted for the fact that `sentinel.get` reads only SUBSCRIBED
    -- paths - and this path was never subscribed. Subscribing it is the test.
    sentinel.subscribe("/sentinel/pipelines/root/parameters/audio_depth")
    -- SHOW page reads these. `sentinel.get` only reads SUBSCRIBED paths and
    -- returns nil otherwise, which is how the CANVAS tile silently fell back
    -- to printing a bare aspect ratio - the read was never going to work, and
    -- nothing says so at the call site.
    sentinel.subscribe("/sentinel/pipelines/root/parameters/tube_amount")
    sentinel.subscribe("/sentinel/pipelines/root/parameters/tempo")
    sentinel.subscribe("/sentinel/pipelines/root/control_outputs/bar_phase")
    for _, nm in { "camera", "level", "gamma_out", "glare_gain",
                   "grade_temp", "grade_tint", "grade_sat" } do
        sentinel.subscribe("/sentinel/pipelines/fg_post/parameters/" .. nm)
    end
    -- The canvas size has to come from a GENERATOR: fg_post is a filter and
    -- declares no resolution parameters at all.
    local liveNodeForRes = (looks[(sw.on_air or -1) + 1] or {}).node
    if liveNodeForRes then
        sentinel.subscribe("/sentinel/pipelines/" .. liveNodeForRes .. "/parameters/resolution_width")
        sentinel.subscribe("/sentinel/pipelines/" .. liveNodeForRes .. "/parameters/resolution_height")
        -- The header's audio meter reads the ON-AIR look's own gated `kick`.
        -- An unsubscribed read returns nil, which this desk renders as
        -- "NOT GATED" - so without this the meter would claim every look is
        -- ungated, which is exactly the CANVAS fault in another costume.
        sentinel.subscribe("/sentinel/pipelines/" .. liveNodeForRes .. "/parameters/kick")
    end
    -- The LOOK page offers RESTART only for a look that declares it, and the
    -- MACROS bank the same. Both decide by reading the path, so both need it
    -- subscribed or the control silently never appears.
    if cueNode then
        sentinel.subscribe("/sentinel/pipelines/" .. cueNode .. "/parameters/restart")
        sentinel.subscribe("/sentinel/pipelines/" .. cueNode .. "/parameters/progress")
        sentinel.subscribe("/sentinel/pipelines/" .. cueNode .. "/parameters/palette")
    end

    -- MACRO SUBSCRIPTIONS FOLLOW THE BANK'S REAL LENGTH, never a constant.
    -- These loops were hard-coded to 4 while the bank grew to 8, which does
    -- not error: `sentinel.get` on an unsubscribed path simply returns nil, so
    -- knobs 5 to 8 would have drawn at their defaults for ever and silently
    -- ignored the look's actual values. The same class of fault as the CANVAS
    -- tile, and just as quiet.
    if cueNode ~= node.state.subbed then
        local prev = node.state.subbed
        if prev then
            for i = 1, macro_count(prev) do
                local pth = macro_path(prev, i)
                -- Keep the live look's paths: the macros still read them.
                if pth and prev ~= (looks[(sw.on_air or -1) + 1] or {}).node then
                    sentinel.unsubscribe(pth)
                end
            end
        end
        node.state.subbed = cueNode
    end
    if cueNode then
        for i = 1, macro_count(cueNode) do
            local pth = macro_path(cueNode, i)
            if pth then sentinel.subscribe(pth) end
        end
    end

    -- Asking the Switch, rather than writing `selected`, leaves the transition,
    -- the wait for fresh content and the hold bookkeeping where they belong.
    local function fire(slot)
        if node.params.fade_time <= 0.001 then
            sw:cut(slot)
        else
            sw:fade(slot, node.params.fade_time)
        end
    end

    -- Edges are drained on the control tick, so the pads work with the window
    -- closed and a controller can drive the desk headless.
    while true do
        local id, kind = ui.next_edge()
        if not id then break end
        local dot = string.find(id, ".", 1, true)
        local which = dot and string.sub(id, 1, dot - 1) or id
        local idx = dot and tonumber(string.sub(id, dot + 1)) or nil
        -- HIT is drained here with the pads, for the reason stated above: a
        -- return value read inside render() only exists while the window is
        -- open and focused, and the drop has to be playable from a controller
        -- with the desk window closed. Setting state from render() also did
        -- not survive - the first version did exactly that and the counter
        -- never moved.
        if which == "hit" and kind == "press" then
            node.state.want_hit = true
        end
        -- A macro reset. The cued look owns the macro bank, so the reset
        -- applies to it, not to whatever happens to be on air.
        -- The reset pads are standalone, so their ids are "mrst1".."mrst4"
        -- with NO dot - unlike a pad_grid cell, which is "looks.3". The dot
        -- parser above therefore leaves `which` as the whole id and `idx` nil,
        -- and a check for which == "mrst" can never fire. Parse the suffix.
        if kind == "press" and cueNode and string.sub(id, 1, 4) == "mrst" then
            local mi = tonumber(string.sub(id, 5))
            local mm = macro_bank(cueNode)
            if mi and mm and mm[mi] then
                local d = mm[mi][5]
                if type(d) ~= "number" then d = mm[mi][3] end
                sentinel.set(macro_path(cueNode, mi), d)
            end
        end

        if which == "looks" and idx then
            local slot = idx - 1
            if slot >= 0 and slot < n then
                if kind == "press" then
                    -- DOUBLE-CLICK IS TIMED HERE, not taken from the host.
                    -- The "double" edge below was always in this script and
                    -- the gesture appeared to work, but it was the launch
                    -- stomp firing the cue every tick that made it look that
                    -- way; with that bug fixed, double-clicking a pad did
                    -- nothing. Two presses on the SAME pad inside 400 ms
                    -- launch it. The timestamp is consumed on fire so a third
                    -- click cannot re-trigger, and a press on a different pad
                    -- always just cues.
                    local now = time.now()
                    if node.state.last_pad == slot
                       and (now - (node.state.last_t or -9.0)) < 0.40 then
                        node.state.last_t = -9.0
                        fire(slot)
                    else
                        node.state.cue = slot
                        node.state.last_pad = slot
                        node.state.last_t = now
                    end
                elseif kind == "double" then
                    -- Kept in case the host does post one: firing a look that
                    -- is already going there costs nothing.
                    fire(slot)
                elseif kind == "triple" then
                    local l = looks[slot + 1]
                    if l then host.show_in_graph(l.node) end
                end
            end
        end
    end

    if node.state.want_launch then
        node.state.want_launch = false
        fire(node.state.cue)
    end

    -- THE HIT. Every look from the client pack carries one `hit` parameter:
    -- its single big gesture, for a drop. It is a MOMENTARY, so the desk has to
    -- put it back down - each Module holds and releases the edge itself with a
    -- _DeltaTime envelope, and a latched 1.0 would leave the look stuck in its
    -- gesture for the rest of the set.
    --
    -- It is deliberately generic rather than a per-look macro: the operator
    -- should be able to hit the drop without knowing which look is up, and a
    -- look that has no `hit` parameter simply ignores the write.
    -- HELD FOR A WALL-CLOCK DURATION, not for a number of ticks. The control
    -- tick and a Module's cook run on different clocks, and the tick is much
    -- the faster of the two: a four-tick release can be a handful of
    -- milliseconds, inside which a Module cooking at 60 Hz may never once
    -- observe hit = 1, so the drop would simply not happen. A quarter of a
    -- second is long enough for any consumer to see the edge and far shorter
    -- than the gesture it starts. time.now() is in SECONDS - measured, not
    -- assumed: 0.983 units per second against the wall clock. In milliseconds
    -- this hold would have been a quarter of a millisecond and the edge would
    -- have been missed by everything.
    local liveNode = (looks[(sw.on_air or -1) + 1] or {}).node
    if node.state.want_hit and liveNode then
        node.state.want_hit = false
        sentinel.set("/sentinel/pipelines/" .. liveNode .. "/parameters/hit", 1.0)
        node.state.hit_release = { node = liveNode, until_t = time.now() + 0.25 }
        node.state.hits = (node.state.hits or 0) + 1
    elseif node.state.hit_release then
        local hr = node.state.hit_release
        if time.now() >= hr.until_t then
            sentinel.set("/sentinel/pipelines/" .. hr.node .. "/parameters/hit", 0.0)
            node.state.hit_release = nil
        end
    end
    node.outputs.hits:set(node.state.hits or 0)

    local evs = node.inputs.midi:read_events()
    if evs and #evs > 0 then
        -- OBSERVED, NOT ASSERTED. There is no binding that asks whether an
        -- input is connected, and v2 first hard-coded `midi_wired = false`,
        -- which made the clash warning unreachable - a tile that can never
        -- fire is worse than no tile. Seeing one event is proof; seeing none
        -- is not proof of absence, and the label says so.
        node.state.midi_seen = true
    end
    if evs then
        for _, e in evs do
            if e.event_type == 2 and e.payload then
                local note = e.payload[1]
                if note == node.params.midi_launch_note then
                    fire(node.state.cue)
                elseif note == node.params.midi_hit_note then
                    node.state.want_hit = true
                else
                    -- Reachability: the two command notes are tested first,
                    -- so any look pad landing on one of them would be dead.
                    -- They are therefore placed BELOW midi_base_note (34 and
                    -- 35 against a base of 36), where no look pad can ever
                    -- reach them however many looks the show grows to. They
                    -- were at 51 and 52, which the 16th and 17th looks would
                    -- have claimed.
                    local slot = note - node.params.midi_base_note
                    if slot >= 0 and slot < n then node.state.cue = slot end
                end
            elseif e.event_type == 4 and e.payload
                   and e.payload[1] == node.params.midi_speed_cc then
                -- Master speed rides its own CC, outside the macro bank, so the
                -- same encoder means the same thing in every look.
                sentinel.set("/sentinel/pipelines/root/parameters/master_speed",
                             (e.payload[2] or 0) / 127.0 * 3.0)
            elseif e.event_type == 4 and e.payload and cueNode then
                local i = e.payload[1] - node.params.midi_cc_base + 1
                local m = macro_bank(cueNode)
                if m and m[i] then
                    local v = (e.payload[2] or 0) / 127.0
                    sentinel.set(macro_path(cueNode, i), m[i][3] + v * (m[i][4] - m[i][3]))
                end
            end
        end
    end

    node.outputs.live_index:set(sw.on_air or -1)
    node.outputs.cue_index:set(node.state.cue)
end

function script.looks_changed(node, switch)
    -- The look set moved, so the cue index may no longer mean what it did and
    -- the warm bookkeeping is stale.
    node.state.warm = nil
end

function script.render(node, ui)
    local sw = host.switch(node.params.target)
    if not sw then
        ui.section("hdr", "FAIRGROUND WALL", "monitor")
        ui.readout("none", "No Switch selected - set Target in Properties", 16, "warn")
        return
    end

    local PAGES = pages_data()
    local looks = sw:looks() or {}
    local n = #looks
    if n == 0 then
        ui.section("hdr", "FAIRGROUND WALL", "monitor")
        ui.readout("nolooks", "The Switch has no looks", 16, "warn")
        return
    end
    local onAir = looks[(sw.on_air or -1) + 1]
    local cued  = looks[node.state.cue + 1]

    -- ---- THE PERSISTENT HEADER ------------------------------------------
    --
    -- Everything here survives a page change, because a desk where changing
    -- page can lose you the drop is not a desk. That is: what is on air, what
    -- is cued, LAUNCH, HIT, the fade progress, and the audio gate with its
    -- meters.
    ui.section("hdr", "FAIRGROUND WALL", "monitor")
    -- A STRIP, for the reason the masters row needed one: this is a long
    -- same_line() chain of fixed pixel widths, and on a narrow window the
    -- right-hand end of it - the hat meter, TEST and the fade readout - ran
    -- off the edge where nobody could reach them. A strip shares the row.
    -- TWO ROWS, NOT ONE STRIP. A single strip shares its row EQUALLY, so a
    -- 24 px band meter claimed as much width as the LIVE tile and the look
    -- names truncated to "G22_starch". The transport tiles keep explicit
    -- widths on their own row; the audio cluster gets a strip of its own,
    -- which is the part that was overflowing in the first place.
    ui.value_tile("tile_live", "LIVE", onAir and onAir.name or "-", "go", 260, 56)
    ui.same_line()
    ui.value_tile("tile_cue", "CUE", cued and cued.name or "-", "accent", 260, 56)
    ui.same_line()
    -- LAUNCH stays guarded because it cuts the wall; HIT is bare because it
    -- is played on the beat.
    --
    -- LATCHED ON THE RISING EDGE. `ui.guarded` is LEVEL-reported: it returns
    -- true on every frame its hold is satisfied, not once when it completes.
    -- Taking that as "launch now" re-fired the cued look on every control
    -- tick for as long as this window was open, which also meant any other
    -- way of changing looks - OSC, MIDI, Properties, an MCP write - was
    -- silently stamped back within a frame. Closing the window "fixed"
    -- switching, which is how it was found. Guarded controls post no edges,
    -- so the edge is made here from last frame's level.
    local g = ui.guarded("launch", "LAUNCH", "hold", "go", 150, 56)
    if g and not node.state.launch_held then node.state.want_launch = true end
    node.state.launch_held = g
    ui.same_line()
    -- A PAD, not a button: only the tracked pad controls feed the edge queue
    -- that control_process drains, and that queue is the only path that works
    -- with this window closed - which is the point, because the drop is
    -- played from a controller.
    ui.pad("hit", "HIT", "momentary", "loaded", "warn", nil, nil, 110, 56)
    if sw.progress and sw.progress < 1.0 then
        ui.same_line()
        ui.readout("fadepct", string.format("FADE %.0f%%", sw.progress * 100), 16, "link")
    end

    -- Row two: the audio cluster, in a strip of its own.
    ui.strip_begin("audiostrip", "horizontal", -1, 6)

    -- AUDIO, with its own controls where they cannot be missed. The whole
    -- show's reactivity is gated by root.audio_enable, and it was once found
    -- at 0 with a WAV loaded and fg_bands publishing a live kick - so every
    -- look looked dead and nothing on the desk said why.
    local aOn = sentinel.get("/sentinel/pipelines/root/parameters/audio_enable") or 0
    local pr = ui.pad("audio_on", aOn > 0.5 and "AUDIO ON" or "AUDIO OFF",
                      "toggle", aOn > 0.5 and "active" or "empty",
                      aOn > 0.5 and "go" or "kill", nil, nil, 140, 56)
    if pr then
        sentinel.set("/sentinel/pipelines/root/parameters/audio_enable",
                     aOn > 0.5 and 0 or 1)
    end
    -- THE OLD DIAGNOSIS HERE WAS WRONG, and it is worth keeping the
    -- correction because it misled two sessions.
    --
    -- v1 concluded "scripts can WRITE root but cannot READ it" - there is even
    -- a commit by that name - and gave this knob ownership of its own value as
    -- the fix. The evidence was real (with audio_depth genuinely at 0.37 the
    -- knob still rendered 1.00) but the cause was not: **`sentinel.get` reads
    -- only SUBSCRIBED paths and returns nil otherwise, and this path was never
    -- subscribed.** Note that root.audio_enable WAS subscribed and did read
    -- back, which is what made "root is unreadable" look plausible.
    --
    -- Probed 2026-12-02: subscribe it, set it to 0.37 from outside, reload -
    -- the knob reads 0.37. Scripts read root fine.
    --
    -- RANGE ALSO CORRECTED, to 0..1. v1 gave this knob 0..2 while
    -- root.audio_depth is declared max 1.0, so half its travel did nothing.
    -- PREFER THE LIVE VALUE, fall back to the knob's own. If the subscribed
    -- read works, the knob now tracks the parameter - so changing Audio Depth
    -- from anywhere else moves it, and a reload no longer resets it to 1.00.
    -- If the read really does return nil, this is exactly v1's behaviour and
    -- nothing is lost.
    local live = sentinel.get("/sentinel/pipelines/root/parameters/audio_depth")
    local ad
    if type(live) == "number" then
        ad = live
        node.state.gain = live
    else
        ad = node.state.gain
        if type(ad) ~= "number" then ad = 1.0; node.state.gain = ad end
    end
    local ch, av = ui.knob("audio_gain", "GAIN", ad, 1.0, 0.0, 1.0, 52, "accent")
    if ch then
        node.state.gain = av
        sentinel.set("/sentinel/pipelines/root/parameters/audio_depth", av)
    end
    -- THE METER HAS TO SIT AFTER THE GATE. Bound to fg_bands it read 0.44
    -- with audio switched OFF, because fg_bands is upstream of
    -- root.audio_enable - proving the analyser runs, which was never in
    -- doubt. Reading the ON-AIR look's own `kick` is the real test: it is the
    -- value the shader uses, gate and gain already applied.
    --
    -- NOT EVERY LOOK HAS ONE. G19_signal takes audio over DATA cables and
    -- declares no gated `kick` at all, so for that look the honest readout is
    -- that it cannot be gated - verified live, its kick_count kept climbing
    -- with root.audio_enable at 0.
    local kpath = onAir and ("/sentinel/pipelines/" .. onAir.node .. "/parameters/kick")
    if kpath and sentinel.get(kpath) ~= nil then
        ui.meter_bound("audio_kick", kpath, 0.0, 1.0, "horizontal", 140, 56, "go")
    else
        ui.readout("audio_na", "NOT GATED", 14, "warn")
    end
    -- Per-band meters, so a missing band is visible rather than inferred.
    ui.meter_bound("m_bass", "/sentinel/pipelines/fg_bands/control_outputs/bass",
                   0.0, 1.0, "vertical", 24, 56, "link")
    ui.meter_bound("m_snare", "/sentinel/pipelines/fg_bands/control_outputs/snare",
                   0.0, 1.0, "vertical", 24, 56, "link")
    ui.meter_bound("m_hat", "/sentinel/pipelines/fg_bands/control_outputs/hat",
                   0.0, 1.0, "vertical", 24, 56, "link")
    -- TEST AUDIO. A TOGGLE that plays the reference track through the whole
    -- chain, hands-free, so the operator can watch the wall rather than the
    -- desk. THE LATCH LIVES IN SCRIPT STATE, NOT IN A READ-BACK: source_mode
    -- is an enum and reading it back does not give a usable value here, which
    -- produced a pad that "works but isn't a toggle" twice.
    local testOn = node.state.test_on == true
    local tp = ui.pad("test_audio", testOn and "TEST ON" or "TEST",
                      "toggle", testOn and "active" or "empty",
                      testOn and "go" or "warn", nil, nil, 80, 56)
    -- DEBOUNCED, because a pad that reports true on both press AND release
    -- flips twice and lands back where it started. Eight frames is far
    -- shorter than any real second click and far longer than one click.
    node.state.tick = (node.state.tick or 0) + 1
    local sinceTest = node.state.tick - (node.state.test_tick or -999)
    if tp and sinceTest > 8 then
        node.state.test_tick = node.state.tick
        local turningOn = not testOn
        node.state.test_on = turningOn
        sentinel.set("/sentinel/pipelines/show_audio/parameters/source_mode",
                     turningOn and 1 or 0)
        if turningOn then
            -- Opening the gate too: leaving TEST lit with the master shut is a
            -- dead wall and a confusing one, because the file IS playing.
            sentinel.set("/sentinel/pipelines/root/parameters/audio_enable", 1)
        end
    end
    ui.strip_end()

    -- ---- THE PAGE TABS --------------------------------------------------
    --
    -- `ui.bank_header` returns the page the operator selected, or nil when
    -- nothing changed. It is treated as ADVISORY and clamped: a page index
    -- outside the set would otherwise draw nothing at all and look like a
    -- dead desk.
    local page = node.state.page
    if type(page) ~= "number" or page < 1 or page > #PAGES.NAMES then
        page = 1
        node.state.page = 1
    end
    local picked = ui.bank_header("pages", "", page, #PAGES.NAMES, 0, PAGES.NAMES)
    if type(picked) == "number" then
        local p = math.floor(picked)
        -- Accept either convention. The binding is documented as returning
        -- "the selected page" without stating its base, and guessing wrong
        -- would make the last tab unreachable or the first one dead.
        if p >= 1 and p <= #PAGES.NAMES then
            node.state.page = p
        elseif p >= 0 and p < #PAGES.NAMES then
            node.state.page = p + 1
        end
        page = node.state.page
    end

    -- Hold the rows node for a few frames so the list is not torn down and
    -- rebuilt while a cue is still settling, which cost about 10 ms on
    -- exactly the frame a launch already made busy.
    local rowsFor = nil
    if cued then
        node.state.rows_hold = (node.state.rows_hold or 0) + 1
        if node.state.rows_node == nil or node.state.rows_node ~= cued.node then
            if (node.state.rows_hold or 0) >= 6 then
                node.state.rows_hold = 0
                rowsFor = cued.node
            else
                rowsFor = node.state.rows_node
            end
        else
            rowsFor = cued.node
        end
        if node.state.pv_node == nil or (node.state.rows_hold or 0) >= 6 then
            node.state.pv_node = cued.node
        end
    end
    node.state.rows_node = rowsFor

    local ctx = {
        ui = ui, sentinel = sentinel, sw = sw, looks = looks, n = n,
        cue = node.state.cue, cued = cued, onAir = onAir,
        rows_for = rowsFor, pv_node = node.state.pv_node,
        live_preview = node.params.live_preview,
        preview_h = node.params.preview_h, rows_h = node.params.rows_h,
        fade_time = node.params.fade_time,
        set_fade = function(v) node.params.fade_time = v end,
        macro_bank = macro_bank, macro_path = macro_path,
        midi_base = node.params.midi_base_note,
        midi_launch = node.params.midi_launch_note,
        midi_hit = node.params.midi_hit_note,
        midi_cc = node.params.midi_cc_base,
        -- Whether any MIDI has ACTUALLY arrived. In this project the desk
        -- has no cables at all and there is no MIDI In node, so this stays
        -- false - but it is observed rather than asserted.
        midi_seen = node.state.midi_seen == true,
        -- ASK THE RENDERER ITS OWN SIZE. v1 hard-coded the 13:1 wall, and the
        -- canvas is now 16:9; a constant here would letterbox every preview
        -- while reporting success.
        -- Taken from the on-air LOOK, which is a generator and owns real
        -- resolution numbers. Passing `live_preview` here asked fg_post, a
        -- filter that declares none, so this always silently fell through to
        -- the 16/9 fallback.
        aspect = PAGES.wall_aspect(sentinel,
                 (onAir and onAir.node) or (cued and cued.node) or node.params.live_preview),
    }

    if page == 1 then
        PAGES.perform(ctx)
    elseif page == 2 then
        PAGES.look(ctx)
    elseif page == 3 then
        PAGES.show(ctx)
    else
        PAGES.setup(ctx)
    end
end

return script
