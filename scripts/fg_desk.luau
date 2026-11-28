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

-- Each macro is {label, parameter, min, max, DEFAULT}. The default is the
-- value from that Module's manifest, and it exists so that the host's
-- double-click-to-reset on a knob actually resets. The first version passed
-- the knob its CURRENT value as its default, so double-clicking snapped it to
-- where it already was and the gesture looked broken.
--
-- The LOOKS LIST IS NOT DECLARED HERE. The Switch knows its own looks - their
-- order, names, nodes and whether each is held - so the desk asks it
-- (`sw:looks()`) rather than keeping a second copy that can drift from the
-- graph. What stays is the macro map, keyed by node id.
local MACROS = {
    ["L10_eclipse"]  = { {"Run","run_seconds",2,240,90}, {"Prog","progress",0,1,0},
                         {"Corona","corona_gain",0,4,1}, {"Dust","dust",0,1,0.45} },
    ["L01_frosted"]  = { {"Gain","field_gain",0,3,1}, {"Width","field_width",0.01,0.5,0.055},
                         {"Drift","drift_speed",0,2,0.7}, {"Frost","frost_amount",0,0.08,0.045} },
    ["L02_reeded"]   = { {"Travel","travel",-1,1,0.035}, {"Pane","pane_slide",-1,1,0},
                         {"Chase","chase_amount",0,3,0.85}, {"Breathe","breathe_amount",0,0.8,0.30} },
    ["L07_slit"]     = { {"Slit X","slit_x",0,1,0.50}, {"Reach","glow_reach",0.05,4,1.35},
                         {"Fog","fog_density",0,3,0.55}, {"Motes","motes",0,2,0.55} },
    ["L08_lines"]    = { {"Lines","line_count",1,32,6}, {"Drift","drift_speed",0,3,0.45},
                         {"Fault","patch_x",0,1,0.62}, {"Tear","tear",0,1,0.55} },
    ["L09_behind"]   = { {"Pool X","pool_x",0,1,0.72}, {"Gap","gap",0.02,1.2,0.30},
                         {"Smear","smear_gain",0,2,0.85}, {"Grain","surface",0,2.5,1.25} },
    ["L05_caustics"] = { {"Scale","wave_scale",1,40,3.3}, {"Chop","chop",0,0.3,0.105},
                         {"Speed","wave_speed",0,3,0.55}, {"Bloom","bloom",0,2,0.45} },
    ["L04_topo"]     = { {"Relief","relief",0,4,1.30}, {"Step","contour_step",0.004,0.5,0.052},
                         {"Warp","warp_amount",0,2,0.85}, {"Sweep","sweep_gain",0,2,0} },
    ["L03_sort"]     = { {"Thresh","threshold",0,1,0.11}, {"Block","block_len",8,160,150},
                         {"Bands","band_scale",1,60,3}, {"Gain","field_gain",0,4,1.85} },
    ["L06_dust"]     = { {"Density","density",0,4,1.05}, {"Wind","speed",0,4,0.85},
                         {"Gust","gust_depth",0,2,0.85}, {"Core","core_gain",0,3,0.85} },
    ["L11_horizon"]  = { {"Horizon","horizon_pos",-0.15,1.15,0.46}, {"Line","horizon_gain",0,4,1.30},
                         {"Mirage","mirage",0,1,0.85}, {"Shimmer","shimmer",0,0.15,0.060} },
    ["L12_catenary"] = { {"Sag","sag",0.02,1.2,0.42}, {"Wave","wave_amp",0,0.4,0.075},
                         {"Speed","wave_speed",0,4,0.85}, {"Cables","cable_count",1,10,6} },
    ["G12_water"]    = { {"Ripple","ripple",0,3,1}, {"Tubes","tube_gain",0,4,0.95},
                         {"Chase","chase",0,1,0}, {"Sheen","sheen",0,3,2.1} },
    ["G20_flow"]     = { {"Speed","flow_speed",0.1,4,1}, {"Wake","wake_strength",0,2,0.46},
                         {"Lines","line_density",4,72,29}, {"Cyl X","cylinder_x",0.5,12.5,3.35} },
    ["G17_orbital"]  = { {"Spin","spin",0,8,1.8}, {"CHAOS","chaos",0,1,0},
                         {"Probe","probe_progress",0,1,0}, {"Tilt","tilt",-45,45,18} },
    ["G19_signal"]   = { {"Sweep","time_span",200,8000,2400}, {"CHAOS","chaos",0,1,0},
                         {"Hist","history",0,1,0.34}, {"Gain","trace_gain",0.1,8,0.7} },
    ["G18_terrain"]  = { {"Flight","flight_speed",0,4,1}, {"CHAOS","chaos",0,1,0},
                         {"Relief","relief",0,6,1.6}, {"Scan","scan_rate",0.5,16,4} },
    ["G21_tracks"]   = { {"Mult","multiplicity",4,64,60}, {"CHAOS","chaos",0,1,0},
                         {"Field","field",0,3,1}, {"Glow","persistence",0.1,6,2.4} },
    ["G22_starchart"]= { {"Drift","drift",0,0.2,0.012}, {"CHAOS","chaos",0,1,0},
                         {"Stars","star_density",0.2,4,1.6}, {"Slew","slew_interval",1,32,8} },
    ["G23_circuit"]  = { {"Pulse","pulse_speed",0.1,8,1.9}, {"CHAOS","chaos",0,1,0},
                         {"Density","density",0.1,1,0.62}, {"Reroute","reroute",0,1000,0} },
    ["G24_artifact"] = { {"Spin","spin",0,20,4}, {"CHAOS","chaos",0,1,0},
                         {"Core","core_gain",0,3,1}, {"Scan","scan_rate",1,32,8} },
    -- The five added for the 2026-11-29 set. macro_path() already returns nil
    -- for an unlisted look, so their absence would not have errored the desk -
    -- it would just have left five of the twenty-six looks with no knobs,
    -- which is worse on the night than a crash would be in rehearsal.
    ["G25_spine"]    = { {"Roll","roll_rate",0,1.2,0.085}, {"CHAOS","chaos",0,1,0},
                         {"Dwell","scan_dwell",0.2,6,1.9}, {"Ribs","rib_sweep",0,1.6,0.85} },
    ["G26_axial"]    = { {"Scroll","scroll_rate",0,1.2,0.142}, {"CHAOS","chaos",0,1,0},
                         {"Spin","spin_rate",0,1,0.062}, {"Pitch","pitch",0.25,1.4,0.74} },
    ["G27_schlieren"]= { {"Flow","flow_speed",0,6,1.45}, {"CHAOS","chaos",0,1,0},
                         {"Turb","turbulence",0,2,0.95}, {"Shed","shedding",0,2,0.50} },
    ["G28_arc"]      = { {"Rate","strike_rate",0,16,7.5}, {"CHAOS","chaos",0,1,0},
                         {"Wander","wander",0,2.5,1.35}, {"Trail","afterglow",0,2,0.85} },
    ["G29_focal"]    = { {"Rack","focus_travel",0,0.6,0.40}, {"CHAOS","chaos",0,1,0},
                         {"Focus","focus_centre",0,1,0.46}, {"Stop","aperture",0,0.6,0.13} },
}

local function macro_path(nodeId, i)
    local m = MACROS[nodeId]
    if not m or not m[i] then return nil end
    return "/sentinel/pipelines/" .. nodeId .. "/parameters/" .. m[i][2]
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

function script.serialize(node)
    return { version = 3, cue = node.state.cue }
end

function script.deserialize(node, saved)
    if saved then
        node.state = node.state or {}
        node.state.cue = saved.cue or saved.sel or 0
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

    if cueNode ~= node.state.subbed then
        local prev = node.state.subbed
        if prev then
            for i = 1, 4 do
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
        for i = 1, 4 do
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
            local mm = MACROS[cueNode]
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
                local m = MACROS[cueNode]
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

    local looks = sw:looks() or {}
    local n = #looks
    local onAir = looks[(sw.on_air or -1) + 1]
    local cued  = looks[node.state.cue + 1]

    -- LAID OUT FOR ONE 1920x1080 MONITOR.
    --
    -- The desk used to stack six full-width sections and ran well past 1200 px
    -- tall, so on a 1080 screen the previews - the part an operator actually
    -- watches - were below the fold. Everything that can share a line now does:
    -- the two status tiles, and the whole transport row of LAUNCH, HIT and the
    -- three masters. The budget is roughly 900 px of usable pane height, and
    -- the sections below come to about 780, which leaves room for the window
    -- chrome and a docked tab bar.
    --
    -- The 13:1 wall helps here: a full-width program preview is only about
    -- 110 px tall, so both previews cost less than one square panel would.

    ui.section("hdr", "FAIRGROUND WALL", "monitor")
    ui.value_tile("tile_live", "LIVE", onAir and onAir.name or "-", "go", 300, 56)
    ui.same_line()
    ui.value_tile("tile_cue", "CUE", cued and cued.name or "-", "accent", 300, 56)
    ui.same_line()
    -- AUDIO, with its own controls on the header where they cannot be missed.
    --
    -- The whole show's reactivity is gated by root.audio_enable, and it was
    -- sitting at 0 with a WAV loaded and fg_bands publishing a live kick -
    -- so every look looked dead and there was nothing on the desk to say
    -- why. A lamp that only reports state is not enough for something that
    -- can silently switch the entire show off: it needs a button, a gain,
    -- and a meter that proves signal is arriving.
    local aOn = sentinel.get("/sentinel/pipelines/root/parameters/audio_enable") or 0
    local pr, pa = ui.pad("audio_on", aOn > 0.5 and "AUDIO ON" or "AUDIO OFF",
                          "toggle", aOn > 0.5 and "active" or "empty",
                          aOn > 0.5 and "go" or "kill", nil, nil, 150, 56)
    if pr then
        sentinel.set("/sentinel/pipelines/root/parameters/audio_enable",
                     aOn > 0.5 and 0 or 1)
    end
    ui.same_line()
    -- THE KNOB OWNS THE VALUE, because reading it back does not work.
    --
    -- This used to be `sentinel.get(root/audio_depth) or 1`, and the knob
    -- could not be moved: every drag snapped straight back to 1.00. The
    -- reason took a probe to establish rather than a guess. Writing to a
    -- root parameter from a Script WORKS - the probe set audio_depth and
    -- the value changed - but READING the same path returns nil, so the
    -- `or 1` fired on every single frame and overwrote whatever the drag
    -- had just produced. The knob was redrawing at its fallback 60 times a
    -- second.
    --
    -- Proof, for whoever meets this next: with audio_depth genuinely at
    -- 0.37 and no expression on it, the knob still rendered 1.00; a probe
    -- that encoded the read's type into the value came back 0.99, the code
    -- for nil. Note that root.audio_enable DOES read back, so this is not
    -- "scripts cannot read root" - it is specific, and worth testing per
    -- path rather than assuming either way.
    --
    -- So the knob keeps its own value and pushes it to root. The one thing
    -- lost is that changing Audio Depth from somewhere else will not move
    -- this knob; nothing else writes it.
    local ad = node.state.gain
    if type(ad) ~= "number" then ad = 1.0; node.state.gain = ad end
    local ch, av = ui.knob("audio_gain", "GAIN", ad, 1.0, 0.0, 2.0, 52, "accent")
    if ch then
        node.state.gain = av
        sentinel.set("/sentinel/pipelines/root/parameters/audio_depth", av)
    end
    ui.same_line()
    -- THE METER HAS TO SIT AFTER THE GATE.
    --
    -- Bound to fg_bands it read 0.44 with audio switched OFF, because
    -- fg_bands is upstream of root.audio_enable - so it proved the analyser
    -- was running, which was never in doubt, and said nothing about whether
    -- a single look was receiving anything. Reading the ON-AIR look's own
    -- `kick` parameter is the real test: it is the value the shader uses,
    -- gate and gain already applied.
    local kpath = onAir and ("/sentinel/pipelines/" .. onAir.node .. "/parameters/kick")
    if kpath and sentinel.get(kpath) ~= nil then
        ui.meter_bound("audio_kick", kpath, 0.0, 1.0, "horizontal", 150, 56, "go")
    else
        ui.readout("audio_na", "NO KICK IN", 14, "warn")
    end
    ui.same_line()
    -- Per-band meters, so a missing band is visible rather than inferred.
    ui.meter_bound("m_bass", "/sentinel/pipelines/fg_bands/control_outputs/bass",
                   0.0, 1.0, "vertical", 26, 56, "link")
    ui.same_line()
    ui.meter_bound("m_snare", "/sentinel/pipelines/fg_bands/control_outputs/snare",
                   0.0, 1.0, "vertical", 26, 56, "link")
    ui.same_line()
    ui.meter_bound("m_hat", "/sentinel/pipelines/fg_bands/control_outputs/hat",
                   0.0, 1.0, "vertical", 26, 56, "link")
    ui.same_line()
    -- TEST AUDIO. A TOGGLE, and it plays the reference track.
    --
    -- This was a momentary pad writing `hit` on the on-air look, and it did
    -- not do what its label implied. `hit` is a one-frame flash in a single
    -- look - it proves nothing about whether audio is reaching the show, it
    -- dies the instant you let go, and on a look with no `hit` parameter it
    -- did nothing at all. What the operator needs when the wall looks dead
    -- is a way to put REAL audio through the whole chain and watch the
    -- meters, hands-free, while they look at the wall rather than the desk.
    --
    -- So it switches `show_audio` between the live endpoint and the bundled
    -- reference WAV, and it latches. On means the file is playing and every
    -- look is reacting to it; off returns to whatever device was selected,
    -- which is remembered by show_audio itself rather than by this script.
    -- THE LATCH LIVES IN SCRIPT STATE, NOT IN A READ-BACK.
    --
    -- Two attempts failed before this one and both failed the same way.
    -- source_mode is an ENUM, and reading it back to derive the pad's state
    -- does not give a usable value here: with the source genuinely set to
    -- File and the band meters moving, the pad still rendered "TEST", so
    -- `testOn` was false. First I compared it as a number, then I accepted
    -- a number or either spelling of the string, and neither latched. The
    -- symptom the operator saw - "works but isn't a toggle" - is exactly
    -- what a permanently-false state produces: every press writes File, and
    -- nothing ever writes it back.
    --
    -- So the pad owns its own state. It cannot be wrong about what it last
    -- did, and it does not care what type the host hands back for an enum.
    -- The only cost is that changing Source Mode from the rows below will
    -- not update this label, which is a fair trade for a control that
    -- actually latches.
    local testOn = node.state.test_on == true
    local tp = ui.pad("test_audio", testOn and "TEST ON" or "TEST",
                      "toggle", testOn and "active" or "empty",
                      testOn and "go" or "warn", nil, nil, 70, 56)
    -- DEBOUNCED, because I cannot click this pad to find out which of two
    -- faults produced "works but isn't a toggle". A permanently-false state
    -- does it - every press writes File and nothing writes it back - and so
    -- does a pad that reports true on both press AND release, which flips
    -- twice and lands back where it started. The state fix above cures the
    -- first; this cures the second. Eight frames is about 0.14 s at the
    -- rate this desk runs, far shorter than any real second click and far
    -- longer than one click's worth of frames.
    node.state.tick = (node.state.tick or 0) + 1
    local sinceTest = node.state.tick - (node.state.test_tick or -999)
    if tp and sinceTest > 8 then
        node.state.test_tick = node.state.tick
        local turningOn = not testOn
        node.state.test_on = turningOn
        sentinel.set("/sentinel/pipelines/show_audio/parameters/source_mode",
                     turningOn and 1 or 0)
        if turningOn then
            -- Opening the gate too: leaving TEST lit with the master shut is
            -- a dead wall and a confusing one, because the file IS playing.
            sentinel.set("/sentinel/pipelines/root/parameters/audio_enable", 1)
        end
    end
    if sw.progress and sw.progress < 1.0 then
        ui.same_line()
        ui.readout("fadepct", string.format("FADE %.0f%%", sw.progress * 100), 16, "link")
    end

    ui.section("bank", "LOOKS  -  click to cue, double-click to launch")
    local labels, states = {}, {}
    for i = 1, n do
        labels[i] = looks[i].name
        if (i - 1) == sw.on_air then
            states[i] = "active"
        elseif (i - 1) == sw.next then
            states[i] = "fading"
        elseif (i - 1) == node.state.cue then
            states[i] = "selected"
        else
            states[i] = "loaded"
        end
    end
    -- ROWS FROM THE LOOK COUNT, never a constant. The pack adds looks as the
    -- show is built, and a fixed grid silently stops at its last cell - the
    -- newest looks would be in the Switch, on the wall, and unreachable here.
    -- Seven columns keeps fourteen looks on two rows.
    local cols = 7
    local rows = math.max(2, math.ceil(n / cols))
    ui.pad_grid("looks", cols, rows, -1, 40, labels, states, nil, "radio")

    -- One transport line. LAUNCH stays guarded because it cuts the wall; HIT
    -- is bare because it is played on the beat.
    ui.section("go", "TRANSPORT", "zap")
    -- LATCHED ON THE RISING EDGE. `ui.guarded` is LEVEL-reported: it returns
    -- true on every frame its hold is satisfied, not once when it completes.
    -- Taking that as "launch now" re-fired the cued look on every control tick
    -- for as long as this window was open, which also meant any other way of
    -- changing looks - OSC, MIDI, the Properties panel, an MCP write - was
    -- silently stamped back within a frame. Closing the window "fixed"
    -- switching, which is how it was found.
    --
    -- It cannot be drained from the edge queue like the pads: guarded controls
    -- do not post edges, which was tried and fired nothing at all. So the edge
    -- is made here, by remembering last frame's level.
    local g = ui.guarded("launch", "LAUNCH", "hold", "go", 150, 40)
    if g and not node.state.launch_held then node.state.want_launch = true end
    node.state.launch_held = g
    ui.same_line()
    -- A PAD, not a button: only the tracked pad controls feed the edge queue
    -- that control_process drains, and that queue is the only path that works
    -- with this window closed - which is the point, because the drop is played
    -- from a controller.
    ui.pad("hit", "HIT", "momentary", "loaded", "warn", nil, nil, 90, 40)
    ui.same_line()
    local fchg, fv = ui.fader("fade", "Fade", node.params.fade_time, 1.2, 0, 10,
                              "horizontal", "link", nil, 240, 40)
    if fchg then node.params.fade_time = fv end
    ui.same_line()
    local spd = sentinel.get("/sentinel/pipelines/root/parameters/master_speed")
    if type(spd) ~= "number" then spd = 1 end
    local schg, sv = ui.fader("speed", "Speed", spd, 1, 0, 3,
                              "horizontal", "accent", nil, 240, 40)
    if schg then sentinel.set("/sentinel/pipelines/root/parameters/master_speed", sv) end
    ui.same_line()
    local wall = sentinel.get("/sentinel/pipelines/root/parameters/wall_level") or 1
    local lchg, lv = ui.fader("wall", "Wall", wall, 1, 0, 1,
                              "horizontal", "accent", nil, 240, 40)
    if lchg then sentinel.set("/sentinel/pipelines/root/parameters/wall_level", lv) end

    if cued then
        local m = MACROS[cued.node]
        if m then
            -- MACROS, each with its own reset.
            --
            -- The host knob takes a `default` and the desk docs say a
            -- double-click resets to it, but that gesture does not reach a
            -- script-drawn knob - tested by driving a real double-click onto
            -- one and watching the parameter refuse to move. The bare wheel
            -- does not reach it either; that is reserved for scrolling this
            -- pane. So the reset is its own control: a narrow pad under each
            -- knob, on the pad edge queue, which is the one input path that is
            -- known to work. One click, not two, and it works with a
            -- controller as well as a mouse.
            ui.section("macros", "MACROS - " .. cued.name .. "   (drag knob, ALT for fine, RST to default)")

            -- RESTART, for the looks that RUN rather than loop.
            --
            -- Eclipse is a 90 s transit: once totality has passed there is
            -- nothing to see until it is retriggered, and on the night the
            -- operator needs that on one button rather than by finding the
            -- node and hunting for a parameter. The macro bank is knobs and
            -- a trigger is not a knob, so it gets its own pad.
            --
            -- Offered for ANY cued look that declares `restart`, not just
            -- eclipse, because a one-shot look with no way to re-arm it is
            -- the same problem whatever it draws. Looks without one simply
            -- do not show the pad.
            local rsPath = "/sentinel/pipelines/" .. cued.node .. "/parameters/restart"
            if sentinel.get(rsPath) ~= nil then
                local prog = sentinel.get("/sentinel/pipelines/" .. cued.node ..
                                          "/parameters/progress")
                local lbl = "RESTART"
                if type(prog) == "number" then
                    lbl = string.format("RESTART  %.0f%%", prog * 100)
                end
                -- Amber while it still has somewhere to go, warn once it has
                -- run out, so a spent look is visible before it is launched.
                local spent = type(prog) == "number" and prog > 0.985
                local rp = ui.pad("rs_" .. cued.node, lbl, "momentary",
                                  spent and "empty" or "active",
                                  spent and "warn" or "accent", nil, nil, 150, 56)
                if rp then
                    sentinel.set(rsPath, 1.0)
                    sentinel.set("/sentinel/pipelines/" .. cued.node ..
                                 "/parameters/play", 1.0)
                elseif (sentinel.get(rsPath) or 0) > 0.5 then
                    -- CLEAR IT ON THE NEXT TICK, because the shader fires on a
                    -- RISING edge - `restart > 0.5 && prevReset <= 0.5` - so a
                    -- value left at 1.0 restarts once and then never again.
                    -- Writing 1.0 on press alone looked right and was broken
                    -- from the second press onward.
                    sentinel.set(rsPath, 0.0)
                end
            end
            -- TWO STRIPS, not a grid: the knob row and the reset row want
            -- different heights, and ui.grid_begin takes one cell size for
            -- every cell. Asking for a zero-height row stops the whole
            -- surface with "UI grid cell size must be positive".
            ui.strip_begin("mstrip", "horizontal", -1, 8)
            for i = 1, 4 do
                if m[i] then
                    local pth  = macro_path(cued.node, i)
                    local dflt = m[i][5]
                    if type(dflt) ~= "number" then dflt = m[i][3] end
                    local curv = sentinel.get(pth)
                    if type(curv) ~= "number" then curv = dflt end
                    local c, v = ui.knob("mk" .. i, m[i][1], curv, dflt,
                                         m[i][3], m[i][4], 52)
                    if c then sentinel.set(pth, v) end
                end
            end
            ui.strip_end()

            ui.strip_begin("mrststrip", "horizontal", -1, 8)
            for i = 1, 4 do
                if m[i] then
                    local pth  = macro_path(cued.node, i)
                    local dflt = m[i][5]
                    if type(dflt) ~= "number" then dflt = m[i][3] end
                    local curv = sentinel.get(pth)
                    if type(curv) ~= "number" then curv = dflt end
                    -- Dim while the knob already sits at its default, so the
                    -- row shows at a glance what has been touched.
                    local atDef = math.abs(curv - dflt) <= 1e-6
                    ui.pad("mrst" .. i, "RST", "momentary",
                           atDef and "empty" or "loaded", "link", nil, nil, -1, 20)
                end
            end
            ui.strip_end()
        end
    end

    -- LIVE IS THE PROGRAM, not the stage render. `preview_wall` puts the wall
    -- back in its room with the crowd and the DJ, which is the right tool for
    -- judging whether a look reads at 26 m - and the wrong thing to stare at
    -- while operating, because it shrinks the actual image to a third of the
    -- pane and buries it in scenery. It is still a node and still on the
    -- graph; point `live_preview` back at it to review.
    -- ONE COLUMN, STACKED. Previews on top, cue parameters under them.
    --
    -- This replaced a 2x1 grid, and the grid had a real bug rather than just
    -- a cramped look. `grid_begin` takes ONE cell size for every cell, so
    -- both columns were `rows_h` tall - 170 by default. The left cell drew
    -- two panels into that: the live preview at `preview_h` (112) and the cue
    -- preview at 0.8 of it (89), which is 201. The previews overflowed their
    -- cell and the parameter list drew on top of them, so the preview sat
    -- BEHIND the parameters. Any pairing of preview_h and rows_h where
    -- 1.8 * preview_h > rows_h did it, which is most of the usable range.
    --
    -- Stacking cannot have that failure: each widget gets its own line and
    -- its own height, and nothing shares a cell with anything.
    --
    -- The old comment here argued for columns on the grounds that stacking
    -- put the parameters below the fold on a 1080 screen. That was written
    -- when the desk stacked six full-width sections; the sections above now
    -- come to about 780, and this block adds roughly 370, so the desk lands
    -- near 1150 and the parameter list is reachable by scrolling only the
    -- last of it. A preview you cannot see at all is the worse trade.
    ui.section("pv", "PREVIEW  /  CUE PARAMETERS")

    local ch = node.params.rows_h
    if type(ch) ~= "number" or ch < 80 then ch = 260 end

    -- The node whose rows we show. Holding it for a few frames stops the
    -- list being torn down and rebuilt while a cue is still settling, which
    -- cost about 10 ms on exactly the frame a launch already made busy.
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
    end

    -- Panel height follows Preview_h. The wall is 13:1, so a FULL-width pane
    -- of about 1260 px wants roughly a 97 px panel; anything taller
    -- letterboxes, which is the grey band above and below the image, and
    -- anything shorter crops nothing but wastes the width. Now that these are
    -- full width rather than half, the matching value is about twice what it
    -- was under the two-column layout - the default of 112 is close and is
    -- the knob to turn if a grey band appears. Floor is the host minimum, 40.
    local lph = node.params.preview_h
    if type(lph) ~= "number" or lph < 40 then lph = 97 end

    -- LEFT ALIGNED, BY GIVING AN EXACT WIDTH. A panel asked for -1 takes the
    -- full pane, fits the image inside it and CENTRES the result, so a 13:1
    -- wall in a 1660 px pane sat in the middle with grey bands either side.
    -- The wall's aspect is fixed and known, so the width that exactly fits a
    -- given height is height * 13 - pass that and there is no spare room to
    -- centre within, no letterbox, and the preview starts hard against the
    -- left edge in line with everything above it.
    --
    -- That makes Preview_h the ONE control for preview size: raise it for a
    -- bigger image, lower it if the right-hand end runs past the pane. 97 is
    -- about 1260 px wide, 112 about 1456.
    local WALL_ASPECT = 5616.0 / 432.0
    local pw = math.floor(lph * WALL_ASPECT)

    ui.panel("pv_live", node.params.live_preview, pw, lph)

    if cued then
        if node.state.pv_node == nil or (node.state.rows_hold or 0) >= 6 then
            node.state.pv_node = cued.node
        end
        -- The cue preview is deliberately smaller than the live one: they are
        -- stacked now, so size is the only thing left distinguishing what is
        -- ON AIR from what is merely next.
        local cph = math.max(40, math.floor(lph * 0.72))
        ui.panel("pv_cue", node.state.pv_node, math.floor(cph * WALL_ASPECT), cph)
    end

    if cued and rowsFor then
        ui.rows("cuerows", rowsFor, -1, ch)
    end

    node.state.rows_node = rowsFor

    -- ---- SETUP, LAST ON PURPOSE -------------------------------------
    --
    -- This block used to sit directly under the header, 430 px of it,
    -- which pushed the looks grid, the transport, the macros AND the cued
    -- look's own parameter rows below the fold. The operator had to scroll
    -- past the audio endpoint picker to reach the controls they actually
    -- play, every single time.
    --
    -- Nothing here is touched during a set: the source and the endpoint are
    -- chosen once at soundcheck. So it goes to the bottom, where scrolling
    -- to it is the rare case rather than the constant one.
    -- THE AUDIO SOURCE ITSELF, because on the night the question is never
    -- "is the gate open" but "is the right box plugged in". The desk had a
    -- gate, a gain and three meters and no way to pick an input - so when
    -- the feed was wrong there was nothing to do about it without leaving
    -- the desk and hunting for the node.
    --
    -- `ui.rows` bound to show_audio draws the node's OWN parameter rows with
    -- the host's own widgets, so Source Mode, the endpoint list, the WAV
    -- path and Loop all arrive correct and stay correct if the node ever
    -- gains a control. Writing a bespoke enum here would have been a second
    -- copy of a list that changes when hardware is plugged in.
    local aSt = sentinel.get("/sentinel/pipelines/show_audio/control_outputs/level") or 0
    ui.section("audiosrc", string.format("AUDIO SOURCE  -  level %.3f", aSt))
    -- 150 px clipped the list to its middle - Advanced and Analysis showed
    -- while Source Mode and the endpoint selector, the only two anyone
    -- needs on the night, were scrolled off the top. 330 fits the Source
    -- group whole with room to scroll to the rest.
    ui.rows("audiorows", "show_audio", -1, 430)
end

return script
