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

        -- THE SHOW MODEL, DECLARED RATHER THAN HARD-CODED.
        --
        -- v2 reached straight for "fg_post", "show_audio" and "fg_bands" in
        -- about thirty places. That is fine for one show and wrong for a tool:
        -- it cannot drive a second composition, survive a rename, or grow the
        -- Layers and Outputs a Resolume-class desk needs. A `node` parameter
        -- names a node on the Script's own level, follows a rename, and clears
        -- itself on a delete.
        --
        -- One layer exists today. The model is shaped as a LIST OF ONE so
        -- adding layers later is adding rows, not rewriting pages.
        { name = "program", type = "node" },   -- the look chain's output
        { name = "audio",   type = "node" },   -- the audio source
        { name = "bands",   type = "node" },   -- the band analyser

        -- DENSITY, because a Script cannot learn its own pane width.
        -- `sentinel.d.luau` exposes no geometry query and `ui.*` returns none,
        -- so the desk cannot lay itself out responsively however much it would
        -- like to. The operator picks instead, and this one parameter owns the
        -- grid columns, the macros per row and the preview box - so the whole
        -- surface changes shape from one control rather than from ten.
        { name = "density", type = "enum", values = { "Compact", "Standard", "Wide" },
          default = "Standard" },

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

-- The show model and the read guard.
local MODEL = nil
local function model_data()
    if not MODEL then MODEL = require("desk_model") end
    return MODEL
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

    -- ---- SUBSCRIPTIONS ARE DECLARED BY THE ACTIVE PAGE -------------------
    --
    -- This replaces a hand-written list that drifted out of step with the UI
    -- four separate times, each time producing a silent nil read and a
    -- plausible-looking fallback. The page says what it reads; the tick
    -- subscribes exactly that and drops the page before it.
    --
    -- Always-on paths are the ones the STATUS BAND and the deviation strip
    -- need, because those are drawn whatever page is up.
    local MODELp = model_data()
    local PAGESp = pages_data()

    -- REBUILT ONLY WHEN IT CAN HAVE CHANGED. This list is about thirty strings
    -- and the control tick runs at 240 Hz, so rebuilding it every tick was
    -- pure allocation churn - the exact thing the Script guidance warns fills
    -- a VM. Page, cue and on-air are the only inputs it has.
    local onAirId = (looks[(sw.on_air or -1) + 1] or {}).node
    local sig = tostring(node.state.page) .. "|" .. tostring(cueNode) .. "|" ..
                tostring(onAirId) .. "|" .. tostring(#looks) .. "|" ..
                tostring(node.state.outputs and #node.state.outputs or -1)
    -- NO `goto` HERE: Luau does not have it, and the first attempt failed to
    -- load with "Incomplete statement".
    local paths_stale = (node.state.path_sig ~= sig) or (node.state.declared == nil)
    node.state.path_sig = sig

    if paths_stale then
    local wanted = {
        "/sentinel/pipelines/root/parameters/wall_level",
        "/sentinel/pipelines/root/parameters/master_speed",
        "/sentinel/pipelines/root/parameters/audio_enable",
        "/sentinel/pipelines/root/parameters/audio_depth",
        "/sentinel/pipelines/root/parameters/tube_amount",
        "/sentinel/pipelines/root/control_outputs/bar_phase",
    }
    -- `ui.meter_bound` follows a StateTree path by itself and needs no
    -- subscription; `ctx.read` does, which is why only the scalar reads of the
    -- status row appear in this list.
    do
        local pg = node.state.page
        if type(pg) ~= "number" or pg < 1 or pg > #PAGESp.ORDER then pg = 1 end
        local onAirNode = (looks[(sw.on_air or -1) + 1] or {}).node
        -- A minimal context: `paths` must not need the drawing half.
        local pctx = {
            cue_node = cueNode,
            layer = { program = node.params.program or node.params.live_preview,
                      looks = looks, on_air = sw.on_air, cue = node.state.cue },
            canvas_source = onAirNode,
            show = { audio = { source = node.params.audio, bands = node.params.bands } },
            macro_count = macro_count, macro_path = macro_path,
        }
        local ok, list = pcall(PAGESp.ORDER[pg].paths, pctx)
        if ok and type(list) == "table" then
            for _, p in list do if type(p) == "string" then wanted[#wanted + 1] = p end end
        end
        if onAirNode then
            wanted[#wanted + 1] = "/sentinel/pipelines/" .. onAirNode .. "/parameters/resolution_width"
            wanted[#wanted + 1] = "/sentinel/pipelines/" .. onAirNode .. "/parameters/resolution_height"
            wanted[#wanted + 1] = "/sentinel/pipelines/" .. onAirNode .. "/parameters/kick"
        end
        -- THE CUED CLIP'S SIZE, because the deviation strip compares it with
        -- the canvas on every page. The guard caught this the moment the new
        -- desk first drew: only the ON-AIR clip's size was subscribed, so the
        -- comparison was reading an undeclared path. Under the old design that
        -- would have been a silent nil and a tile quietly claiming agreement.
        if cueNode then
            wanted[#wanted + 1] = "/sentinel/pipelines/" .. cueNode .. "/parameters/resolution_width"
            wanted[#wanted + 1] = "/sentinel/pipelines/" .. cueNode .. "/parameters/resolution_height"
        end
        -- OUTPUTS. Discovered from the graph, then their state keys declared.
        -- The key is <type>:<name>:<index> and cannot be derived from the
        -- graph id, so all three candidate types are declared per output and
        -- whichever answers is the real one. Three paths per output is
        -- nothing against a 256 limit.
        local outs = MODELp.discover_outputs(graph)
        if outs then
            node.state.outputs = outs
            for _, o in outs do
                for _, c in MODELp.output_keys(o.id) do
                    wanted[#wanted + 1] = c.base .. "/state"
                    wanted[#wanted + 1] = c.base .. "/errorMessage"
                end
            end
        end
    end

    local want = {}
    for _, p in wanted do want[p] = true end
    local prev = node.state.declared or {}
    for p in prev do
        if not want[p] then sentinel.unsubscribe(p) end
    end
    for p in want do
        if not prev[p] then sentinel.subscribe(p) end
    end
    node.state.declared = want
    end

    -- The hand-written macro subscribe/unsubscribe block that used to live
    -- here is GONE. It fought the page-declared set: on any page that does not
    -- declare the macro paths, the new code unsubscribed them and this code
    -- re-subscribed them on the very same tick, every tick. One owner.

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

-- Build the context both callbacks share. Kept in one place so `render` and
-- `control_process` can never disagree about what the show is.
local function build_ctx(node, ui)
    local PAGES = pages_data()
    local MODEL = model_data()

    local sw = host.switch(node.params.target)
    if not sw then return nil, PAGES, MODEL end
    local looks = sw:looks() or {}
    if #looks == 0 then return nil, PAGES, MODEL end

    if node.state.cue == nil or node.state.cue >= #looks then node.state.cue = 0 end

    -- THE DESK DERIVES ITS OWN ID rather than naming itself. `state.root()` is
    -- `/sentinel/pipelines/<node>/state`, so the id is the second-to-last
    -- segment. A desk that hard-codes "fg_desk" cannot be copied or renamed.
    local self_id = node.state.self_id
    if not self_id then
        local r = state.root() or ""
        self_id = string.match(r, "([^/]+)/state$") or "fg_desk"
        node.state.self_id = self_id
    end

    local show = MODEL.build(node.params, sw, looks, self_id)
    local layer = MODEL.layer(show, 1)
    layer.cue = node.state.cue

    -- CANVAS FROM A GENERATOR, never from the program filter, which declares
    -- no resolution at all.
    local src = MODEL.canvas_source(layer)
    local cw, ch
    if src then
        cw = sentinel.get("/sentinel/pipelines/" .. src .. "/parameters/resolution_width")
        ch = sentinel.get("/sentinel/pipelines/" .. src .. "/parameters/resolution_height")
    end
    if type(cw) == "number" and type(ch) == "number" and ch > 0 then
        show.canvas.w, show.canvas.h = cw, ch
        show.canvas.aspect = cw / ch
    end

    -- THE ROWS/PREVIEW HOLD. This block lived in the old render(), and
    -- replacing that render DROPPED IT: `rows_node` and `pv_node` were still
    -- read but never written again, so the CLIP page drew no parameter rows
    -- and the cue preview never appeared. Neither errors - both just render
    -- nothing, which is why the regression survived a "pages all draw" check.
    --
    -- It exists to stop the rows list being torn down and rebuilt while a cue
    -- is still settling, which cost about 10 ms on exactly the frame a launch
    -- had already made busy.
    local cueNodeNow = (looks[node.state.cue + 1] or {}).node
    if cueNodeNow then
        node.state.rows_hold = (node.state.rows_hold or 0) + 1
        if node.state.rows_node == nil or node.state.rows_node ~= cueNodeNow then
            if (node.state.rows_hold or 0) >= 6 then
                node.state.rows_hold = 0
                node.state.rows_node = cueNodeNow
            end
        else
            node.state.rows_node = cueNodeNow
        end
        if node.state.pv_node == nil or (node.state.rows_hold or 0) >= 6 then
            node.state.pv_node = cueNodeNow
        end
    end

    local declared = node.state.declared or {}
    local function warn(path) node.state.undeclared = path end
    local read = MODEL.reader(sentinel, declared, warn)

    local ctx = {
        ui = ui, show = show, layer = layer, self_id = self_id,
        density = MODEL.density(node.params.density),
        cue_node = (looks[node.state.cue + 1] or {}).node,
        pv_node = node.state.pv_node,
        rows_for = node.state.rows_node,
        canvas_source = src,
        canvas_w = show.canvas.w, canvas_h = show.canvas.h,
        aspect = show.canvas.aspect or (16 / 9),
        fade_time = node.params.fade_time,
        set_fade = function(v) node.params.fade_time = v end,
        read = read,
        write = function(p, v) sentinel.set(p, v) end,
        invoke = function(p) sentinel.invoke(p) end,
        macro_bank = macro_bank, macro_path = macro_path, macro_count = macro_count,
        macro_def = function(n, i) return looks_data().def(n, i) end,
        midi_base = node.params.midi_base_note,
        midi_launch = node.params.midi_launch_note,
        midi_hit = node.params.midi_hit_note,
        midi_cc = node.params.midi_cc_base,
        midi_seen = node.state.midi_seen == true,
        bands = node.params.bands,
        outputs = node.state.outputs,
        output_state = function(o) return MODEL.output_state(read, o) end,
        launch_held = function() return node.state.launch_held end,
        set_launch_held = function(v) node.state.launch_held = v end,
        want_launch = function() node.state.want_launch = true end,
        deviations = function()
            return MODEL.deviations(read, show, layer, node.state.outputs)
        end,
        -- APPLY THE CANVAS TO EVERY CLIP THE SWITCH REPORTS.
        --
        -- Latched so a LEVEL-reported guarded control cannot re-apply on every
        -- frame it is held - the same trap LAUNCH fell into, where taking the
        -- level as "do it now" re-fired on every tick and stamped on every
        -- other way of changing the value.
        apply_canvas = function(w, h)
            if node.state.canvas_busy then return end
            node.state.canvas_busy = true
            for i = 1, #looks do
                local nd = looks[i].node
                if nd then
                    sentinel.set("/sentinel/pipelines/" .. nd .. "/parameters/resolution_width", w)
                    sentinel.set("/sentinel/pipelines/" .. nd .. "/parameters/resolution_height", h)
                end
            end
            log.info(string.format("canvas applied: %d x %d to %d clips", w, h, #looks))
        end,
    }
    return ctx, PAGES, MODEL
end

function script.render(node, ui)
    local ctx, PAGES = build_ctx(node, ui)
    if not ctx then
        ui.section("hdr", "COMPOSITION", "monitor")
        ui.readout("none", "No Switch selected - set Target in Properties", 16, "warn")
        return
    end

    -- ---- THE STATUS BAND, above the tabs so no page can hide it ----------
    ui.section("hdr", "COMPOSITION", "monitor")
    PAGES.status(ctx)

    -- ---- THE TABS --------------------------------------------------------
    local page = node.state.page
    if type(page) ~= "number" or page < 1 or page > #PAGES.ORDER then
        page = 1; node.state.page = 1
    end
    -- `live_mask` lights the tab whose page owns something currently live.
    local picked = ui.bank_header("pages", "", page, #PAGES.ORDER, 1,
                                  PAGES.names(node.params.density))
    if type(picked) == "number" then
        local p = math.floor(picked)
        -- Accept either convention: the binding is documented as returning
        -- "the selected page" without stating its base, and guessing wrong
        -- makes either the last tab unreachable or the first one dead.
        if p >= 1 and p <= #PAGES.ORDER then node.state.page = p
        elseif p >= 0 and p < #PAGES.ORDER then node.state.page = p + 1 end
        page = node.state.page
    end

    PAGES.ORDER[page].draw(ctx)
    -- Release the APPLY latch once the guard is let go, so the next deliberate
    -- hold works and a held one cannot repeat.
    if node.state.canvas_busy then
        local held = ui.get("canvas_apply")
        if not held then node.state.canvas_busy = false end
    end

    -- A page that read a path it never declared is a BUG IN THE PAGE, and it
    -- is shown rather than absorbed - that is the whole point of the guard.
    if node.state.undeclared then
        ui.readout("undecl", "UNDECLARED READ: " .. tostring(node.state.undeclared), 14, "kill")
        node.state.undeclared = nil
    end
end

return script
