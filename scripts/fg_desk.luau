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
    },
    params = {
        -- The Switch this desk drives. A `node` parameter names a node on the
        -- Script's own level: a copy names its own, a rename follows it, and a
        -- delete clears it. Better than a hard-coded StateTree path.
        { name = "target", type = "node", accepts = "switch" },
        { name = "live_preview", type = "string", default = "preview_wall" },
        { name = "fade_time", type = "float", default = 1.2, min = 0.0, max = 10.0 },
        { name = "preview_h", type = "int", default = 190, min = 60, max = 600 },
        { name = "rows_h",    type = "int", default = 280, min = 80, max = 900 },
        { name = "midi_base_note",   type = "int", default = 36, min = 0, max = 100 },
        { name = "midi_launch_note", type = "int", default = 51, min = 0, max = 127 },
        { name = "midi_cc_base",     type = "int", default = 21, min = 0, max = 110 },
        { name = "midi_speed_cc",    type = "int", default = 20, min = 0, max = 127 },
    },
}

-- The LOOKS LIST IS NOT DECLARED HERE. The Switch knows its own looks - their
-- order, names, nodes and whether each is held - so the desk asks it
-- (`sw:looks()`) rather than keeping a second copy that can drift from the
-- graph. What stays is the macro map, keyed by node id.
local MACROS = {
    ["L10_eclipse"]  = { {"Run","run_seconds",2,240}, {"Prog","progress",0,1},
                         {"Corona","corona_gain",0,4}, {"Dust","dust",0,1} },
    ["L01_frosted"]  = { {"Gain","field_gain",0,3}, {"Width","field_width",0.01,0.5},
                         {"Drift","drift_speed",0,2}, {"Frost","frost_amount",0,0.08} },
    ["L02_reeded"]   = { {"Travel","travel",-1,1}, {"Pane","pane_slide",-1,1},
                         {"Chase","chase_amount",0,3}, {"Breathe","breathe_amount",0,0.8} },
    ["L07_slit"]     = { {"Slit X","slit_x",0,1}, {"Reach","glow_reach",0.05,4},
                         {"Fog","fog_density",0,3}, {"Motes","motes",0,2} },
    ["L08_lines"]    = { {"Lines","line_count",1,32}, {"Drift","drift_speed",0,3},
                         {"Fault","patch_x",0,1}, {"Tear","tear",0,1} },
    ["L09_behind"]   = { {"Pool X","pool_x",0,1}, {"Gap","gap",0.02,1.2},
                         {"Smear","smear_gain",0,2}, {"Grain","surface",0,2.5} },
    ["L05_caustics"] = { {"Scale","wave_scale",1,40}, {"Chop","chop",0,0.3},
                         {"Speed","wave_speed",0,3}, {"Bloom","bloom",0,2} },
    ["L04_topo"]     = { {"Relief","relief",0,4}, {"Step","contour_step",0.004,0.5},
                         {"Warp","warp_amount",0,2}, {"Sweep","sweep_gain",0,2} },
    ["L03_sort"]     = { {"Thresh","threshold",0,1}, {"Block","block_len",8,160},
                         {"Bands","band_scale",1,60}, {"Gain","field_gain",0,4} },
    ["L06_dust"]     = { {"Density","density",0,4}, {"Wind","speed",0,4},
                         {"Gust","gust_depth",0,2}, {"Core","core_gain",0,3} },
    ["L11_horizon"]  = { {"Horizon","horizon_pos",-0.15,1.15}, {"Line","horizon_gain",0,4},
                         {"Mirage","mirage",0,1}, {"Shimmer","shimmer",0,0.15} },
    ["L12_catenary"] = { {"Sag","sag",0.02,1.2}, {"Wave","wave_amp",0,0.4},
                         {"Speed","wave_speed",0,4}, {"Cables","cable_count",1,10} },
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
end

function script.serialize(node)
    return { version = 3, cue = node.state.cue }
end

function script.deserialize(node, saved)
    if saved then
        node.state = node.state or {}
        node.state.cue = saved.cue or saved.sel or 0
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
        if which == "looks" and idx then
            local slot = idx - 1
            if slot >= 0 and slot < n then
                if kind == "press" then
                    node.state.cue = slot
                elseif kind == "double" then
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

    local evs = node.inputs.midi:read_events()
    if evs then
        for _, e in evs do
            if e.event_type == 2 and e.payload then
                local note = e.payload[1]
                if note == node.params.midi_launch_note then
                    fire(node.state.cue)
                else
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

    ui.section("hdr", "FAIRGROUND WALL", "monitor")
    ui.value_tile("tile_live", "LIVE", onAir and onAir.name or "-", "go")
    ui.same_line()
    ui.value_tile("tile_cue", "CUE", cued and cued.name or "-", "accent")
    ui.same_line()
    ui.lamp_bound("audio", "/sentinel/pipelines/root/parameters/audio_enable",
                  "warn", "AUDIO")
    if sw.progress and sw.progress < 1.0 then
        ui.same_line()
        ui.readout("fadepct", string.format("FADE %.0f%%", sw.progress * 100), 16, "link")
    end

    ui.section("bank", "LOOKS")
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
    ui.pad_grid("looks", 6, 2, -1, 46, labels, states, nil, "radio")

    ui.section("go", "GO", "zap")
    if ui.guarded("launch", "LAUNCH CUE", "hold", "go") then
        node.state.want_launch = true
    end
    local fchg, fv = ui.fader("fade", "Fade", node.params.fade_time, 1.2, 0, 10,
                              "horizontal", "link")
    if fchg then node.params.fade_time = fv end
    local spd = sentinel.get("/sentinel/pipelines/root/parameters/master_speed")
    if type(spd) ~= "number" then spd = 1 end
    local schg, sv = ui.fader("speed", "Master Speed", spd, 1, 0, 3, "horizontal", "accent")
    if schg then sentinel.set("/sentinel/pipelines/root/parameters/master_speed", sv) end

    local wall = sentinel.get("/sentinel/pipelines/root/parameters/wall_level") or 1
    local lchg, lv = ui.fader("wall", "Wall Level", wall, 1, 0, 1, "horizontal", "accent")
    if lchg then sentinel.set("/sentinel/pipelines/root/parameters/wall_level", lv) end

    if cued then
        local m = MACROS[cued.node]
        if m then
            ui.section("macros", "MACROS - " .. cued.name)
            ui.strip_begin("mstrip", "horizontal", -1, 8)
            for i = 1, 4 do
                if m[i] then
                    local pth = macro_path(cued.node, i)
                    local curv = sentinel.get(pth)
                    if type(curv) ~= "number" then curv = m[i][3] end
                    local c, v = ui.knob("mk" .. i, m[i][1], curv, curv, m[i][3], m[i][4])
                    if c then sentinel.set(pth, v) end
                end
            end
            ui.strip_end()
        end
    end

    -- Live is the wall with its room and crowd. Cue is the cued look's own
    -- window - which is why it has to be warmed, since a held look would show
    -- the frame the Switch is holding rather than a live picture.
    ui.section("pv", "PREVIEW")
    ui.row("LIVE")
    ui.panel("pv_live", node.params.live_preview, -1, node.params.preview_h)
    if cued then
        ui.row("CUE - " .. cued.name)
        if node.state.pv_node == nil or (node.state.rows_hold or 0) >= 6 then
            node.state.pv_node = cued.node
        end
        ui.panel("pv_cue", node.state.pv_node, -1, math.floor(node.params.preview_h * 0.6))

        -- Rebuilding this for a new node costs ~10 ms, and a launch changes the
        -- cued node on one frame, so the rebuild landed exactly on the busiest
        -- frame in the show and blew the render budget. Defer it: during a fade
        -- the rows keep the node they already hold, and the swap happens on the
        -- next settled frame, which costs nothing anyone can see.
        if node.state.rows_want ~= cued.node then
            node.state.rows_want = cued.node
            node.state.rows_hold = 0
        else
            node.state.rows_hold = (node.state.rows_hold or 0) + 1
        end
        local rowsFor = node.state.rows_node
        if rowsFor == nil or (node.state.rows_hold or 0) >= 6 then
            rowsFor = cued.node
        end
        node.state.rows_node = rowsFor
        if rowsFor then
            ui.section("rows", "CUE PARAMETERS")
            ui.rows("cuerows", rowsFor, -1, node.params.rows_h)
        end
    end
end

return script
