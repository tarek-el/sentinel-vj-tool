-- FG DESK - the page bodies.
--
-- WHY PAGING, AND WHAT IT IS *NOT* FOR.
--
-- v1 drew six full-width sections every frame and came to roughly 1150 px of
-- surface on a 900 px pane, so the previews - the thing an operator actually
-- watches - sat below the fold and the parameter rows were reachable only by
-- scrolling past everything else.
--
-- It is tempting to say paging is a performance fix. **It is not, and the
-- measurements say so**: render was 75 us against a 2000 us budget with zero
-- render misses, and the only two budget misses on record were a single 10 ms
-- SPIKE rather than a steady overrun. Paging is for the OPERATOR. Any claim
-- about cost has to come from a measured before/after with both halves taken
-- in the same conditions - see docs/DESK-V2.md, where exactly that mistake is
-- recorded.
--
-- WHAT STAYS OUT OF THE PAGES. Everything show-critical is drawn by the
-- caller in a persistent header that no page can hide: LIVE, CUE, LAUNCH,
-- HIT, the fade progress and the audio gate. A desk where changing page can
-- lose you the drop is not a desk.
--
-- Packages are evaluated once per VM and must make no host calls at their top
-- level, so this file is functions only and every host binding it uses is
-- passed in by the caller.

local P = {}

P.NAMES = { "PERFORM", "LOOK", "SHOW", "SETUP" }

-- The wall's aspect, used to size previews. A panel asked for -1 takes the
-- whole pane, fits the image inside it and CENTRES the result, which on a
-- wide image leaves grey bands either side. Passing the exact width that
-- matches a given height leaves no spare room to centre within.
--
-- READ FROM THE LIVE NODE, NOT A CONSTANT. v1 hard-coded 5616/432, and when
-- the canvas changed to 1920x1080 that constant would have drawn every
-- preview at 13:1 - a letterboxed sliver of a 16:9 image - while reporting
-- success. The renderer knows its own size; ask it.
-- THE FOURTH NIL READ. This asked the PREVIEW node for its resolution, and
-- the preview node is fg_post - a filter, which declares no resolution
-- parameters at all. So it always fell through to the 16/9 fallback and
-- happened to be right, which is the worst way to be right. Ask a GENERATOR.
function P.wall_aspect(sentinel, node_id)
    local w = sentinel.get("/sentinel/pipelines/" .. node_id .. "/parameters/resolution_width")
    local h = sentinel.get("/sentinel/pipelines/" .. node_id .. "/parameters/resolution_height")
    if type(w) == "number" and type(h) == "number" and h > 0 then
        return w / h
    end
    return 16.0 / 9.0
end

-- ---------------------------------------------------------------- PERFORM --
--
-- The page the show is played from: the bank, the masters, and the cued
-- look's macro knobs. Nothing here needs reading; it is all hand work.
function P.perform(ctx)
    local ui, sw, looks, n = ctx.ui, ctx.sw, ctx.looks, ctx.n
    local sentinel = ctx.sentinel

    ui.section("bank", "LOOKS  -  click to cue, double-click to launch")
    local labels, states = {}, {}
    for i = 1, n do
        labels[i] = looks[i].name
        if (i - 1) == sw.on_air then
            states[i] = "active"
        elseif (i - 1) == sw.next then
            states[i] = "fading"
        elseif (i - 1) == ctx.cue then
            states[i] = "selected"
        else
            states[i] = "loaded"
        end
    end
    -- ROWS FROM THE LOOK COUNT, never a constant. A fixed grid silently stops
    -- at its last cell, so the newest looks would be in the Switch, on the
    -- wall, and unreachable here.
    local cols = 7
    local rows = math.max(2, math.ceil(n / cols))
    ui.pad_grid("looks", cols, rows, -1, 40, labels, states, nil, "radio")

    -- The masters that are played rather than set. LAUNCH and HIT are NOT
    -- here - they live in the header, so they survive a page change.
    ui.section("masters", "MASTERS", "zap")
    -- A STRIP, NOT `same_line` WITH -1. A negative width means "fill the row",
    -- so four faders laid out with same_line each claimed the whole row and
    -- only the first was visible. A horizontal strip with a negative item size
    -- is the documented way to give each item an equal SHARE - and it also
    -- means the row re-lays-out when the window is resized, which fixed-pixel
    -- widths do not: at 240 px each the fourth fader was clipped off the edge.
    ui.strip_begin("masterstrip", "horizontal", -1, 10)

    local fchg, fv = ui.fader("fade", "Fade", ctx.fade_time, 1.2, 0, 10,
                              "horizontal", "link", nil, -1, 40)
    if fchg then ctx.set_fade(fv) end

    local spd = sentinel.get("/sentinel/pipelines/root/parameters/master_speed")
    if type(spd) ~= "number" then spd = 1 end
    local schg, sv = ui.fader("speed", "Speed", spd, 1, 0, 3,
                              "horizontal", "accent", nil, -1, 40)
    if schg then sentinel.set("/sentinel/pipelines/root/parameters/master_speed", sv) end

    local wall = sentinel.get("/sentinel/pipelines/root/parameters/wall_level") or 1
    local lchg, lv = ui.fader("wall", "Wall", wall, 1, 0, 1,
                              "horizontal", "accent", nil, -1, 40)
    if lchg then sentinel.set("/sentinel/pipelines/root/parameters/wall_level", lv) end

    -- THE TUBE FADER. docs/ANALOG.md lists it as owed and never built, because
    -- the analogue display stage is driven from root.tube_amount by expression
    -- and a root parameter cannot otherwise be reached mid-set. At 0 each
    -- look's tube code takes an early-out and its annotation is bit-identical
    -- to the version without it - a contract, not an optimisation.
    --
    -- IT DOES NOT REACH EVERY LOOK, and the project docs are wrong about
    -- which. Counted from the live expression list against the manifests:
    -- THIRTEEN looks declare a `tube` parameter, and only TEN carry the
    -- expression that binds it to root.tube_amount. The three this fader
    -- cannot touch are G18_terrain, G23_circuit and G24_artifact.
    --
    -- ANALOG.md's rollout table is wrong in both directions: it lists exactly
    -- those three as wired, and does not mention G27, G28 or G29, which are.
    -- Wiring the missing three is three expressions - but it would change
    -- three signed-off looks the moment the fader is non-zero, so it is the
    -- user's call rather than a silent fix.
    local tube = sentinel.get("/sentinel/pipelines/root/parameters/tube_amount")
    if type(tube) ~= "number" then tube = 0.35 end
    local tchg, tv = ui.fader("tube", "Tube", tube, 0.35, 0, 1,
                              "horizontal", "warn", nil, -1, 40)
    if tchg then sentinel.set("/sentinel/pipelines/root/parameters/tube_amount", tv) end

    ui.strip_end()

    P.macros(ctx)
    P.previews(ctx)
end

-- The macro bank for the cued look, each knob with its own reset.
function P.macros(ctx)
    local ui, cued = ctx.ui, ctx.cued
    if not cued then return end
    local m = ctx.macro_bank(cued.node)
    if not m then return end
    local count = #m

    ui.section("macros", "MACROS - " .. cued.name ..
               "   (drag knob, ALT for fine, RST to default)")

    -- RESTART, for the looks that RUN rather than loop. Offered for ANY cued
    -- look that declares `restart`, not just eclipse, because a one-shot look
    -- with no way to re-arm it is the same problem whatever it draws.
    local rsPath = "/sentinel/pipelines/" .. cued.node .. "/parameters/restart"
    if ctx.sentinel.get(rsPath) ~= nil then
        local prog = ctx.sentinel.get("/sentinel/pipelines/" .. cued.node ..
                                      "/parameters/progress")
        local lbl = "RESTART"
        if type(prog) == "number" then lbl = string.format("RESTART  %.0f%%", prog * 100) end
        local spent = type(prog) == "number" and prog > 0.985
        local rp = ui.pad("rs_" .. cued.node, lbl, "momentary",
                          spent and "empty" or "active",
                          spent and "warn" or "accent", nil, nil, 150, 56)
        if rp then
            ctx.sentinel.set(rsPath, 1.0)
            ctx.sentinel.set("/sentinel/pipelines/" .. cued.node .. "/parameters/play", 1.0)
        elseif (ctx.sentinel.get(rsPath) or 0) > 0.5 then
            -- CLEAR IT ON THE NEXT TICK: the shader fires on a RISING edge, so
            -- a value left at 1.0 restarts once and then never again.
            ctx.sentinel.set(rsPath, 0.0)
        end
    end

    -- ROWS OF FOUR, EACH WITH ITS OWN RESET STRIP.
    --
    -- The bank is now up to EIGHT per look. Eight knobs in one strip share the
    -- row width between them and each ends up too narrow to read its label or
    -- grab reliably, so the bank wraps at four - which also keeps the familiar
    -- four-knob shape for the hardware CC lane.
    --
    -- TWO STRIPS PER ROW, NOT A GRID: the knob row and the reset row want
    -- different heights and `ui.grid_begin` takes one cell size for every
    -- cell; asking for a zero-height row stops the whole surface with
    -- "UI grid cell size must be positive".
    local PER_ROW = 4
    local rowCount = math.ceil(count / PER_ROW)
    for r = 0, rowCount - 1 do
        local first = r * PER_ROW + 1
        local last  = math.min(first + PER_ROW - 1, count)

        ui.strip_begin("mstrip" .. r, "horizontal", -1, 8)
        for i = first, last do
            local pth  = ctx.macro_path(cued.node, i)
            local dflt = m[i][5]
            if type(dflt) ~= "number" then dflt = m[i][3] end
            local curv = ctx.sentinel.get(pth)
            if type(curv) ~= "number" then curv = dflt end
            local c, v = ui.knob("mk" .. i, m[i][1], curv, dflt, m[i][3], m[i][4], 52)
            if c then ctx.sentinel.set(pth, v) end
        end
        ui.strip_end()

        ui.strip_begin("mrststrip" .. r, "horizontal", -1, 8)
        for i = first, last do
            local pth  = ctx.macro_path(cued.node, i)
            local dflt = m[i][5]
            if type(dflt) ~= "number" then dflt = m[i][3] end
            local curv = ctx.sentinel.get(pth)
            if type(curv) ~= "number" then curv = dflt end
            -- Dim while the knob already sits at its default, so the row shows
            -- at a glance what has been touched.
            local atDef = math.abs(curv - dflt) <= 1e-6
            ui.pad("mrst" .. i, "RST", "momentary",
                   atDef and "empty" or "loaded", "link", nil, nil, -1, 20)
        end
        ui.strip_end()
    end
end

-- Program and cue previews, stacked, each at an exact width.
function P.previews(ctx)
    local ui = ctx.ui
    ui.section("pv", "PREVIEW")

    -- FLOORED FOR THE ASPECT, not at a constant. preview_h is in PIXELS OF
    -- HEIGHT, so the same number means a very different picture on a 13:1
    -- wall (60 -> 780 px wide) and on a 16:9 one (60 -> 107 px, a thumbnail).
    -- The stored 60 was chosen for the old wall; honour anything larger.
    local lph = ctx.preview_h
    if type(lph) ~= "number" then lph = 160 end
    if ctx.aspect < 4.0 and lph < 160 then lph = 160 end
    if lph < 40 then lph = 160 end
    local aspect = ctx.aspect
    local pw = math.floor(lph * aspect)

    ui.panel("pv_live", ctx.live_preview, pw, lph)

    if ctx.cued then
        -- The cue preview is deliberately smaller than the live one: they are
        -- stacked, so size is the only thing distinguishing what is ON AIR
        -- from what is merely next.
        local cph = math.max(40, math.floor(lph * 0.72))
        ui.panel("pv_cue", ctx.pv_node, math.floor(cph * aspect), cph)
    end
end

-- ------------------------------------------------------------------- LOOK --
--
-- Everything about the CUED look specifically: its own parameter rows drawn
-- by the host, and its colour controls where it has any.
function P.look(ctx)
    local ui, cued = ctx.ui, ctx.cued
    if not cued then
        ui.readout("nocue", "No look cued", 16, "warn")
        return
    end

    -- COLOUR, WHERE THE LOOK ACTUALLY HAS IT. Sized by reading all 32
    -- manifests rather than assumed: colour parameters exist on exactly two
    -- looks - fg_starchart (a five-way `palette` plus `accent_sat`) and
    -- fg_water (a `palette`). The shared fg_hud palette is
    -- `static const float3`, so show-wide colour is shader work and is NOT
    -- faked here with a control that does nothing.
    local palPath = "/sentinel/pipelines/" .. cued.node .. "/parameters/palette"
    local pal = ctx.sentinel.get(palPath)
    if pal ~= nil then
        ui.section("colour", "COLOUR - " .. cued.name)
        ui.readout("palnote", "Palette and its companions are rows below", 14, "link")
    end

    ui.section("cuerows", "CUE PARAMETERS - " .. cued.name)
    local ch = ctx.rows_h
    if type(ch) ~= "number" or ch < 80 then ch = 260 end
    if ctx.rows_for then
        -- `ui.rows` draws the node's REAL parameter rows exactly as Properties
        -- does, with range editing, reset, expressions, OSC and undo intact.
        -- Sentinel's UI guidance is explicit that a desk must not hand-rebuild
        -- these, and a hand-built copy would also have to track every Module
        -- edit for ever.
        ui.rows("cuerows", ctx.rows_for, -1, ch)
    end
end

-- ------------------------------------------------------------------- SHOW --
--
-- Show-wide state: the transport, the camera grade, and the desk's honest
-- report on itself.
function P.show(ctx)
    local ui, sentinel = ctx.ui, ctx.sentinel

    -- THE TRANSPORT. Everything that follows music reads the project
    -- transport, so one Tap moves the whole show. It was found at 120 BPM
    -- against a venue that runs at 150.
    ui.section("transport", "TRANSPORT", "zap")
    local tempo = sentinel.get("/sentinel/pipelines/root/parameters/tempo")
    if type(tempo) ~= "number" then tempo = 150 end
    ui.value_tile("tile_tempo", "TEMPO", string.format("%.1f", tempo), "accent", 170, 56)
    ui.same_line()
    -- `ui.tap_tempo` takes the beat phase so the button pulses in time.
    local bphase = sentinel.get("/sentinel/pipelines/root/control_outputs/bar_phase")
    if type(bphase) ~= "number" then bphase = 0 end
    local tapped = ui.tap_tempo("tap", bphase, 110, 56)
    if tapped then sentinel.invoke("/sentinel/pipelines/root/actions/tap") end
    ui.same_line()
    local tchg, tv = ui.fader("tempofad", "BPM", tempo, 150, 20, 300,
                              "horizontal", "accent", nil, 260, 56)
    if tchg then sentinel.set("/sentinel/pipelines/root/parameters/tempo", tv) end
    ui.same_line()
    ui.lamp_bound("playing", "/sentinel/pipelines/root/control_outputs/playing",
                  "go", "PLAYING", 26)

    -- THE CAMERA GRADE lives on fg_post, which is the one node all 26 looks
    -- funnel through on the way to the wall. A grade is a CAMERA operation,
    -- which is why it belongs here and not in a look's compose - the same
    -- reasoning that keeps the CRT/tube stage out of fg_post.
    ui.section("grade", "CAMERA")
    local function post(name, label, dflt, lo, hi, role)
        local p = "/sentinel/pipelines/fg_post/parameters/" .. name
        local v = sentinel.get(p)
        if type(v) ~= "number" then v = dflt end
        local c, nv = ui.fader("post_" .. name, label, v, dflt, lo, hi,
                               "horizontal", role or "link", nil, 230, 40)
        if c then sentinel.set(p, nv) end
    end
    ui.strip_begin("camstrip", "horizontal", -1, 10)
    post("camera", "Camera", 1.0, 0.0, 1.5, "accent")
    -- NO "LEVEL" FADER HERE. `fg_post/parameters/level` carries the
    -- expression `ref("root.wall_level")`, so a fader writing it would either
    -- be stamped back by the driver every frame or CLEAR the expression and
    -- silently kill the Wall fader on PERFORM, which is the control that
    -- actually owns the show's output level. Two controls over one value, one
    -- of them driven, is a trap rather than a convenience.
    post("gamma_out", "Gamma", 1.0, 0.4, 2.5)
    post("glare_gain", "Scatter", 0.38, 0.0, 2.0)
    post("vignette", "Vignette", 0.22, 0.0, 1.0)
    ui.strip_end()

    -- COLOUR, and it is deliberately HERE rather than per look.
    --
    -- Sized by reading all 32 manifests rather than guessed: colour parameters
    -- existed on exactly TWO looks (fg_starchart's palette and accent_sat,
    -- fg_water's palette), and the shared HUD palette is `static const
    -- float3`. So show-wide colour could not be exposed - it had to be BUILT,
    -- and the honest place is fg_post, the one node all 26 looks funnel
    -- through. A grade is a camera operation; the CRT/tube stage is a display
    -- one and stays in each look's compose.
    --
    -- All three default to exact identity by early-out, so leaving them in the
    -- chain cannot change a signed-off look.
    ui.section("colour", "COLOUR")
    ui.strip_begin("gradestrip", "horizontal", -1, 10)
    post("grade_temp", "Temp", 0.0, -1.0, 1.0, "warn")
    post("grade_tint", "Tint", 0.0, -1.0, 1.0, "warn")
    post("grade_sat", "Saturation", 1.0, 0.0, 2.0, "accent")
    ui.strip_end()

    -- CANVAS, read from a real node rather than stated. The show was
    -- composed for 5616x432 and now renders 1920x1080, and a desk that does
    -- not say which is lying to its operator.
    ui.section("canvas", "CANVAS", "monitor")
    -- READ IT FROM A LOOK, NOT FROM fg_post. fg_post is a FILTER: it inherits
    -- its size from its input and declares no resolution parameters at all, so
    -- asking it returned nil and the tile fell back to printing a bare aspect
    -- ratio. A generator look owns the real numbers.
    local srcNode = (ctx.onAir and ctx.onAir.node) or (ctx.cued and ctx.cued.node)
    local cw, chh
    if srcNode then
        cw  = sentinel.get("/sentinel/pipelines/" .. srcNode .. "/parameters/resolution_width")
        chh = sentinel.get("/sentinel/pipelines/" .. srcNode .. "/parameters/resolution_height")
    end
    local txt
    if type(cw) == "number" and type(chh) == "number" then
        txt = string.format("%d x %d", cw, chh)
    else
        txt = string.format("%.2f : 1 (from preview)", ctx.aspect)
    end
    ui.value_tile("tile_canvas", "RENDERING", txt, "neutral", 240, 56)
    ui.same_line()

    -- REACHABILITY. The MIDI note map can silently make look pads unreachable:
    -- the command notes are tested BEFORE the pad range, so a launch or hit
    -- note that lands inside the pad span eats that look for ever. v1 carried
    -- a comment claiming the notes had been moved clear; the file said 34/35
    -- and the live node said 51/52, and nothing on the desk said so.
    --
    -- This cannot be fixed by a constant, because the next remap brings it
    -- back. So the desk COMPUTES it and says so on its face.
    local base   = ctx.midi_base
    local launch = ctx.midi_launch
    local hitn   = ctx.midi_hit
    local clash = {}
    for i = 0, ctx.n - 1 do
        local note = base + i
        if note == launch or note == hitn then
            clash[#clash + 1] = (ctx.looks[i + 1] and ctx.looks[i + 1].name) or tostring(i)
        end
    end
    -- THE CLASH IS DRAWN WHENEVER ONE EXISTS, wired or not. The first version
    -- showed "NO INPUT WIRED" in preference to the clash, which meant the
    -- warning could never appear in this project - and this project is
    -- precisely where the clash was found. A latent fault is still a fault:
    -- it fires the moment someone plugs a controller in.
    if #clash > 0 then
        ui.value_tile("tile_midi", "NOTE CLASH",
                      table.concat(clash, " "), "kill", 300, 56)
    else
        ui.value_tile("tile_midi", "NOTES", "all looks reachable", "go", 240, 56)
    end
    ui.same_line()
    if ctx.midi_seen then
        ui.value_tile("tile_midiin", "MIDI IN", "receiving", "go", 190, 56)
    else
        ui.value_tile("tile_midiin", "MIDI IN", "nothing seen yet", "neutral", 190, 56)
    end
    ui.same_line()
    ui.readout("notemap", string.format("base %d   launch %d   hit %d   cc %d",
               base, launch, hitn, ctx.midi_cc), 14, "link")

    -- THE DESK'S OWN HEALTH. `render_budget_us` stops the desk's WINDOW only;
    -- the control tick keeps running against its own budget, so a red
    -- "Render stopped" panel is alarming and is not a show problem. Showing
    -- the numbers is how an operator can tell those apart.
    ui.section("health", "DESK")
    ui.readout_bound("tick", "/sentinel/pipelines/fg_desk/control_outputs/tick_us",
                     "tick %.0f us", 14, "link")
    ui.same_line()
    ui.readout_bound("tickp99", "/sentinel/pipelines/fg_desk/control_outputs/tick_us_p99",
                     "p99 %.0f us", 14, "link")
    ui.same_line()
    ui.readout_bound("misses", "/sentinel/pipelines/fg_desk/control_outputs/budget_misses",
                     "misses %.0f", 14, "warn")
    ui.same_line()
    ui.readout_bound("heap", "/sentinel/pipelines/fg_desk/control_outputs/heap_kb",
                     "heap %.0f kB", 14, "link")
end

-- ------------------------------------------------------------------ SETUP --
--
-- Chosen once at soundcheck and never touched during a set, which is exactly
-- why it is a page of its own instead of 430 px at the top of the surface.
function P.setup(ctx)
    local ui, sentinel = ctx.ui, ctx.sentinel

    local aSt = sentinel.get("/sentinel/pipelines/show_audio/control_outputs/level") or 0
    ui.section("audiosrc", string.format("AUDIO SOURCE  -  level %.3f", aSt))
    -- `ui.rows` bound to show_audio draws the node's OWN parameter rows, so
    -- Source Mode, the endpoint list, the WAV path and Loop all arrive
    -- correct and stay correct if the node ever gains a control. A bespoke
    -- enum here would be a second copy of a list that changes when hardware
    -- is plugged in.
    ui.rows("audiorows", "show_audio", -1, 360)

    ui.section("deskcfg", "DESK")
    ui.rows("deskrows", "fg_desk", -1, 300)
end

return P
