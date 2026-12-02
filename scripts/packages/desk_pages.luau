-- FG DESK - the pages.
--
-- EACH PAGE IS A DECLARATION, NOT A FUNCTION THAT READS WHATEVER IT LIKES:
--
--     { title, paths(ctx) -> {path,...}, draw(ctx) }
--
-- The tick subscribes exactly the active page's path list and drops the
-- previous page's, and `ctx.read` refuses anything the page did not declare.
-- That is what ends the nil-read class (see desk_model.luau) rather than
-- fixing a fifth instance of it: a page cannot quietly read an unsubscribed
-- path and render a plausible fallback, because the read returns UNDECLARED.
--
-- TAB NAMES ARE RESOLUME'S NOUNS - CLIPS, CLIP, COMPOSITION, SYSTEM - because
-- that is the vocabulary this tool is growing into. LAYER and OUTPUT slot in
-- as rows later. **The control ids, the page indices and the `looks.N` cell
-- ids are deliberately unchanged**, so saved state, the edge handler and the
-- MIDI map all survive the rename.
--
-- LAYOUT ORDER IS BY GLANCE, THEN TOUCH:
--   status (what is live, what is cued, what is off-nominal)
--   -> actions and masters
--   -> previews
--   -> the grid
--   -> the macros
-- The previous version put the previews LAST, under the macro bank, which is
-- where an operator looks least.
--
-- Packages make no host calls at their top level.

local P = {}

P.NAMES = { "CLIPS", "CLIP", "COMPOSITION", "SYSTEM" }

-- SHORT FORMS, because the long nouns do not fit a narrow pane and a tab that
-- does not fit is a tab you cannot reach. Measured, not guessed: in a docked
-- pane the four full labels span about 410 px, and SYSTEM was clipped off the
-- right edge entirely - the page existed and could not be opened.
--
-- `density` owns the choice, like every other consequence of pane width.
P.NAMES_SHORT = { "CLIPS", "CLIP", "COMP", "SYS" }

function P.names(density_name)
    if density_name == "Compact" then return P.NAMES_SHORT end
    return P.NAMES
end

local ROOT  = "/sentinel/pipelines/root/parameters/"
local ROOTC = "/sentinel/pipelines/root/control_outputs/"

-- ------------------------------------------------------------- helpers -----

-- FIT INTO A BOX, never by height alone.
--
-- `preview_h` was a single pixel HEIGHT, so the same stored 60 meant a 780 px
-- wide picture on the 13:1 wall and a 107 px thumbnail at 16:9. A box plus the
-- real aspect is the only form that behaves at every shape, which is exactly
-- what a tool aimed at tiled stages needs.
function P.fit(maxW, maxH, aspect)
    if not aspect or aspect <= 0 then aspect = 16 / 9 end
    local w = math.min(maxW, maxH * aspect)
    return math.floor(w), math.floor(w / aspect)
end

-- ROLES CARRY MEANING ONLY: go = on air, accent = cued, kill = broken,
-- warn = off-nominal, everything else neutral. The previous version coloured
-- faders, HIT and the grade decoratively, which spends attention on nothing.
local function pad_state(look, on_air, cue, idx)
    if not look.wired or not look.ready then return "empty" end
    if idx == on_air then return "active" end
    if idx == cue then return "selected" end
    return "loaded"
end

-- ---------------------------------------------------------------- status ---
--
-- Drawn by the caller ABOVE the tabs, so no page can hide it: a desk where
-- changing page can lose you the drop is not a desk.
function P.status(ctx)
    local ui, L = ctx.ui, ctx.layer
    local onAir = L.looks[(L.on_air or -1) + 1]
    local cued  = L.looks[(L.cue or -1) + 1]

    ui.value_tile("tile_live", "LIVE", onAir and onAir.name or "-", "go", 240, 52)
    ui.same_line()
    ui.value_tile("tile_cue", "CUE", cued and cued.name or "-", "accent", 240, 52)
    ui.same_line()
    -- LATCHED ON THE RISING EDGE. `ui.guarded` is LEVEL-reported: taking it as
    -- "launch now" re-fires the cued look on every tick and stamps on OSC,
    -- MIDI and MCP writes. Guarded controls post no edges, so the edge is made
    -- here from last frame's level.
    local g = ui.guarded("launch", "LAUNCH", "hold", "go", 140, 52)
    if g and not ctx.launch_held() then ctx.want_launch() end
    ctx.set_launch_held(g)
    ui.same_line()
    -- A PAD, not a button: only tracked pads feed the edge queue the control
    -- tick drains, which is the one path that works with this window closed.
    ui.pad("hit", "HIT", "momentary", "loaded", "warn", nil, nil, 100, 52)
    if L.progress and L.progress < 1.0 then
        ui.same_line()
        ui.readout("fadepct", string.format("FADE %.0f%%", L.progress * 100), 16, "link")
    end

    -- ---- THE AUDIO ROW, which v3 dropped entirely ------------------------
    --
    -- A REGRESSION WORTH NAMING: the first v3 had no AUDIO ON/OFF, no GAIN, no
    -- meters and no TEST on any page. The deviation strip could announce
    -- "AUDIO OFF" while the desk contained no control capable of turning it
    -- back on. A readout without its control is worse than neither.
    --
    -- It belongs in the STATUS band rather than on a page, for the same reason
    -- LAUNCH and HIT do: the whole show's reactivity is gated here, and the
    -- gate was once found at 0 with a WAV playing and every clip looking dead.
    local aOn = ctx.read(ROOT .. "audio_enable", 0)
    if type(aOn) ~= "number" then aOn = 0 end
    local on = aOn > 0.5
    if ui.pad("audio_on", on and "AUDIO ON" or "AUDIO OFF", "toggle",
              on and "active" or "empty", on and "go" or "kill", nil, nil, 130, 44) then
        ctx.write(ROOT .. "audio_enable", on and 0 or 1)
    end
    ui.same_line()
    -- The knob tracks the LIVE value. The old claim that scripts cannot read
    -- root was a misdiagnosis of an unsubscribed path; the path is declared
    -- now, so this reads back and a reload no longer resets it to 1.00.
    local ad = ctx.read(ROOT .. "audio_depth", 1.0)
    if type(ad) ~= "number" then ad = 1.0 end
    -- RANGE 0..1: root.audio_depth is declared max 1.0, and an earlier version
    -- gave this knob 0..2, so half its travel did nothing.
    local gc, gv = ui.knob("audio_gain", "GAIN", ad, 1.0, 0.0, 1.0, 44, "accent")
    if gc then ctx.write(ROOT .. "audio_depth", gv) end
    ui.same_line()
    -- THE METER SITS AFTER THE GATE. Bound to the analyser it reads lively
    -- with audio switched OFF, because the analyser is upstream of the gate -
    -- which proves the analyser runs and says nothing about whether a clip is
    -- receiving anything. The ON-AIR clip's own `kick` is the real test.
    -- Not every clip has one: a clip fed over DATA cables declares no gated
    -- kick at all, and for those the honest readout is that it is not gated.
    local onAirNode = onAir and onAir.node
    if onAirNode then
        local kp = "/sentinel/pipelines/" .. onAirNode .. "/parameters/kick"
        if type(ctx.read(kp, nil)) == "number" then
            ui.meter_bound("audio_kick", kp, 0.0, 1.0, "horizontal", 130, 44, "go")
        else
            ui.readout("audio_na", "NOT GATED", 13, "warn")
        end
    end
    if ctx.bands then
        for _, b in { "bass", "snare", "hat" } do
            ui.same_line()
            ui.meter_bound("m_" .. b,
                "/sentinel/pipelines/" .. ctx.bands .. "/control_outputs/" .. b,
                0.0, 1.0, "vertical", 22, 44, "link")
        end
    end

    -- THE DEVIATION STRIP. Empty when everything is nominal; otherwise it
    -- names what is off. This is the row that would have shown master_speed
    -- sitting at its maximum of 3.00, which went unnoticed for a whole session
    -- until a sweep happened to read it.
    local dev = ctx.deviations()
    if #dev > 0 then
        ui.readout("dev", "OFF NOMINAL:   " .. table.concat(dev, "    "), 15, "warn")
    end
end

-- ----------------------------------------------------------------- CLIPS ---

P.CLIPS = {
    title = "CLIPS",
    paths = function(ctx)
        local out = {
            ROOT .. "master_speed", ROOT .. "wall_level",
            ROOT .. "tube_amount",  ROOT .. "audio_enable",
        }
        local cue = ctx.cue_node
        if cue then
            for i = 1, ctx.macro_count(cue) do out[#out + 1] = ctx.macro_path(cue, i) end
            out[#out + 1] = "/sentinel/pipelines/" .. cue .. "/parameters/restart"
            out[#out + 1] = "/sentinel/pipelines/" .. cue .. "/parameters/progress"
        end
        return out
    end,
    draw = function(ctx)
        local ui, L, D = ctx.ui, ctx.layer, ctx.density

        -- 1. MASTERS, in a strip so they share the row at any pane width.
        --    Fixed pixel widths clipped the last fader off the edge.
        ui.section("masters", "MASTERS", "zap")
        ui.strip_begin("masterstrip", "horizontal", -1, 10)
        local fc, fv = ui.fader("fade", "Fade", ctx.fade_time, 1.2, 0, 10,
                                "horizontal", "neutral", nil, -1, 38)
        if fc then ctx.set_fade(fv) end
        local function master(path, id, label, dflt, lo, hi, role)
            local v = ctx.read(path, dflt)
            if type(v) ~= "number" then v = dflt end
            local c, nv = ui.fader(id, label, v, dflt, lo, hi,
                                   "horizontal", role or "neutral", nil, -1, 38)
            if c then ctx.write(path, nv) end
        end
        master(ROOT .. "master_speed", "speed", "Speed", 1.0, 0, 3)
        master(ROOT .. "wall_level",   "wall",  "Level", 1.0, 0, 1)
        -- TUBE is the one master whose default is not "off", so it is the one
        -- that earns a colour.
        master(ROOT .. "tube_amount",  "tube",  "Tube",  0.35, 0, 1, "warn")
        ui.strip_end()

        -- 2. PREVIEWS, ABOVE the grid.
        ui.section("pv", "PROGRAM")
        local pw, ph = P.fit(D.preview_w, D.preview_h, ctx.aspect)
        if L.program then ui.panel("pv_live", L.program, pw, ph) end
        if ctx.pv_node then
            ui.same_line()
            local cw, ch = P.fit(math.floor(D.preview_w * 0.5),
                                 math.floor(D.preview_h * 0.5), ctx.aspect)
            ui.panel("pv_cue", ctx.pv_node, cw, ch)
        end

        -- 3. THE GRID.
        ui.section("bank", "CLIPS  -  click to cue, double-click to launch")
        local labels, states, fades = {}, {}, {}
        local n = #L.looks
        for i = 1, n do
            labels[i] = L.looks[i].name
            states[i] = pad_state(L.looks[i], L.on_air, L.cue, i - 1)
            -- The INCOMING clip shows the transition's real progress, instead
            -- of the desk asserting a state the Switch could disagree with.
            fades[i]  = ((i - 1) == L.next) and (L.progress or 0) or 0
        end
        local rows = math.max(2, math.ceil(n / D.cols))
        ui.pad_grid("looks", D.cols, rows, -1, 38, labels, states, nil, "radio", fades)

        -- 4. THE MACROS, last: the detail, not the glance.
        P.macros(ctx)
    end,
}

function P.macros(ctx)
    local ui, D = ctx.ui, ctx.density
    local cue = ctx.cue_node
    if not cue then return end
    local m = ctx.macro_bank(cue)
    if not m then return end
    local count = #m
    local cueLook = ctx.layer.looks[(ctx.layer.cue or -1) + 1]

    ui.section("macros", "MACROS - " .. (cueLook and cueLook.name or cue))

    -- RESTART, for clips that RUN rather than loop. Offered for any clip that
    -- declares it: a one-shot with no way to re-arm is the same problem
    -- whatever it draws.
    local rsPath = "/sentinel/pipelines/" .. cue .. "/parameters/restart"
    local rs = ctx.read(rsPath, nil)
    if type(rs) == "number" then
        local prog = ctx.read("/sentinel/pipelines/" .. cue .. "/parameters/progress", nil)
        local lbl = "RESTART"
        if type(prog) == "number" then lbl = string.format("RESTART  %.0f%%", prog * 100) end
        local spent = type(prog) == "number" and prog > 0.985
        local rp = ui.pad("rs_" .. cue, lbl, "momentary",
                          spent and "empty" or "active",
                          spent and "warn" or "accent", nil, nil, 150, 48)
        if rp then
            ctx.write(rsPath, 1.0)
            ctx.write("/sentinel/pipelines/" .. cue .. "/parameters/play", 1.0)
        elseif rs > 0.5 then
            -- Cleared on the NEXT tick: the shader fires on a RISING edge, so
            -- a value left at 1.0 restarts once and then never again.
            ctx.write(rsPath, 0.0)
        end
    end

    -- Rows of `macros_per_row`, from density. TWO STRIPS per row, never a
    -- grid: grid_begin takes one cell size for every cell, and asking for a
    -- zero-height row stops the whole surface.
    local per = math.max(1, D.macros_per_row)
    for r = 0, math.ceil(count / per) - 1 do
        local first, last = r * per + 1, math.min(r * per + per, count)
        ui.strip_begin("mstrip" .. r, "horizontal", -1, 8)
        for i = first, last do
            local pth, dflt = ctx.macro_path(cue, i), ctx.macro_def(cue, i)
            local curv = ctx.read(pth, dflt)
            if type(curv) ~= "number" then curv = dflt end
            local c, v = ui.knob("mk" .. i, m[i][1], curv, dflt, m[i][3], m[i][4], 50)
            if c then ctx.write(pth, v) end
        end
        ui.strip_end()
        ui.strip_begin("mrststrip" .. r, "horizontal", -1, 8)
        for i = first, last do
            local pth, dflt = ctx.macro_path(cue, i), ctx.macro_def(cue, i)
            local curv = ctx.read(pth, dflt)
            if type(curv) ~= "number" then curv = dflt end
            -- Dim while the knob sits at its default, so the row shows at a
            -- glance what has been touched.
            local atDef = math.abs(curv - dflt) <= 1e-6
            ui.pad("mrst" .. i, "RST", "momentary",
                   atDef and "empty" or "loaded", "neutral", nil, nil, -1, 18)
        end
        ui.strip_end()
    end
end

-- ------------------------------------------------------------------ CLIP ---

P.CLIP = {
    title = "CLIP",
    paths = function(ctx)
        local cue = ctx.cue_node
        if not cue then return {} end
        local b = "/sentinel/pipelines/" .. cue .. "/parameters/"
        return { b .. "palette", b .. "resolution_width", b .. "resolution_height" }
    end,
    draw = function(ctx)
        local ui = ctx.ui
        local cue = ctx.cue_node
        if not cue then
            ui.readout("nocue", "No clip cued", 16, "warn")
            return
        end
        local cueLook = ctx.layer.looks[(ctx.layer.cue or -1) + 1]
        local b = "/sentinel/pipelines/" .. cue .. "/parameters/"

        -- THE CLIP'S OWN SIZE, which on a tiled stage is the single most
        -- useful thing to know about a clip that is about to go on air. It is
        -- flagged when it disagrees with the canvas.
        local w = ctx.read(b .. "resolution_width", nil)
        local h = ctx.read(b .. "resolution_height", nil)
        if type(w) == "number" and type(h) == "number" then
            local role = (ctx.canvas_w and w ~= ctx.canvas_w) and "warn" or "neutral"
            ui.value_tile("clip_res", "CLIP SIZE",
                          string.format("%d x %d", w, h), role, 210, 48)
            ui.same_line()
        end
        if type(ctx.read(b .. "palette", nil)) == "number" then
            ui.readout("palnote", "This clip carries a palette - see its Colour rows", 14, "link")
        end

        ui.section("cuerows", "PARAMETERS - " .. (cueLook and cueLook.name or cue))
        -- The host's OWN rows: range editing, reset, expressions, OSC and undo
        -- all intact. A hand-built copy would have to track every Module edit
        -- for ever, and the UI guidance is explicit that a desk must not.
        if ctx.rows_for then ui.rows("cuerows_r", ctx.rows_for, -1, ctx.density.rows_h) end
    end,
}

-- ----------------------------------------------------------- COMPOSITION ---

P.COMPOSITION = {
    title = "COMPOSITION",
    paths = function(ctx)
        local out = { ROOT .. "tempo", ROOTC .. "bar_phase", ROOTC .. "playing",
                      ROOT .. "canvas_w", ROOT .. "canvas_h" }
        local prog = ctx.layer.program
        if prog then
            for _, nm in { "camera", "gamma_out", "glare_gain", "vignette",
                           "grade_temp", "grade_tint", "grade_sat" } do
                out[#out + 1] = "/sentinel/pipelines/" .. prog .. "/parameters/" .. nm
            end
        end
        local src = ctx.canvas_source
        if src then
            out[#out + 1] = "/sentinel/pipelines/" .. src .. "/parameters/resolution_width"
            out[#out + 1] = "/sentinel/pipelines/" .. src .. "/parameters/resolution_height"
        end
        return out
    end,
    draw = function(ctx)
        local ui = ctx.ui

        -- CANVAS, read from a real GENERATOR. The program node is a FILTER and
        -- declares no resolution at all, which is how this tile printed a bare
        -- aspect ratio for a whole session while looking perfectly correct.
        ui.section("canvas", "CANVAS", "monitor")
        if ctx.canvas_w and ctx.canvas_h then
            ui.value_tile("tile_canvas", "RENDERING",
                          string.format("%d x %d", ctx.canvas_w, ctx.canvas_h),
                          "neutral", 220, 52)
            ui.same_line()
            ui.value_tile("tile_aspect", "ASPECT",
                          string.format("%.2f : 1", ctx.aspect), "neutral", 150, 52)
        else
            ui.readout("nocanvas", "No generator on air to read a canvas size from", 14, "warn")
        end
        ui.same_line()
        -- OUTPUTS is NAMED AND EMPTY, and says so. A tile carrying no live
        -- state would be exactly the fake telemetry the project rules forbid.
        -- Sizes in particular will never appear here until the host populates
        -- them: /sentinel/outputs/<id>/width reads 1 under a declared max of
        -- 1.0, so a Script cannot read a real output resolution at all.
        -- OUTPUTS, FROM REAL STATE. Rows rather than a tab: with one output
        -- and no readable size there are three strings to show, which does not
        -- earn a page of its own. It becomes a strip when there are several.
        local outs = ctx.outputs
        if not outs or #outs == 0 then
            ui.value_tile("tile_out", "OUTPUTS", "none in this graph", "neutral", 210, 52)
        else
            ui.value_tile("tile_out", "OUTPUTS", tostring(#outs), "neutral", 120, 52)
            -- ONE ROW PER OUTPUT, not a same_line chain. The chain ran off the
            -- right edge of a docked pane exactly as the long tab labels did,
            -- and an output whose state you cannot see is worse than no tile.
            for _, o in outs do
                local st = ctx.output_state(o)
                if st then
                    -- `go` only for a genuinely active sender; `kill` is the
                    -- one state that means the show is not reaching the wall.
                    local live = (st.state == "Active")
                    ui.value_tile("out_" .. o.id, string.upper(st.type) .. "  " .. o.label,
                                  st.state, live and "go" or "kill", 240, 52)
                else
                    -- Seen in the graph, state not readable. Said plainly
                    -- rather than shown as healthy.
                    ui.value_tile("out_" .. o.id, o.label, "state unreadable",
                                  "warn", 240, 52)
                end
            end
            -- NO SIZE IS PRINTED. /sentinel/outputs/<id>/width reads 1 under a
            -- declared max of 1.0, so a Script cannot know a real output
            -- resolution. Printing one would be inventing it.
            ui.readout("outnote",
                "Output size is not exposed to scripts; the canvas above is what the show renders.",
                13, "link")
        end

        -- ---- THE CANVAS AUTHORITY ---------------------------------------
        --
        -- Resolume's composition size, and the one piece of "different
        -- resolutions and aspect ratios" that can be built today.
        --
        -- IT IS NOT AN EXPRESSION. Held clips do not evaluate expressions -
        -- proven on this project: with root.master_speed set to 1.0, the
        -- on-air and warm clips read 1.0 while a held clip still read 3.0. A
        -- canvas driven by `ref()` would therefore reach a clip only when it
        -- next cooked, i.e. mid-show, one clip at a time. So it is an explicit
        -- WRITE to every clip the Switch reports.
        --
        -- GUARDED, because it rewrites the whole show. A stray click that
        -- re-rasterises 26 clips mid-set is not something to make easy.
        local cwv = ctx.read(ROOT .. "canvas_w", 1920)
        local chv = ctx.read(ROOT .. "canvas_h", 1080)
        if type(cwv) ~= "number" then cwv = 1920 end
        if type(chv) ~= "number" then chv = 1080 end
        ui.section("canvasset", "CANVAS SIZE")
        ui.strip_begin("canvasstrip", "horizontal", -1, 10)
        local wc, wv = ui.fader("canvas_w", "Width", cwv, 1920, 64, 7680,
                                "horizontal", "neutral", nil, -1, 38)
        if wc then ctx.write(ROOT .. "canvas_w", math.floor(wv)) end
        local hc, hv = ui.fader("canvas_h", "Height", chv, 1080, 64, 4320,
                                "horizontal", "neutral", nil, -1, 38)
        if hc then ctx.write(ROOT .. "canvas_h", math.floor(hv)) end
        ui.strip_end()

        local differs = (ctx.canvas_w and (cwv ~= ctx.canvas_w or chv ~= ctx.canvas_h))
        ui.readout("canvasnote", differs
            and string.format("APPLY will set all %d clips to %d x %d",
                              #ctx.layer.looks, math.floor(cwv), math.floor(chv))
            or "Canvas matches what the clips are rendering", 14,
            differs and "warn" or "link")
        if ui.guarded("canvas_apply", "APPLY CANVAS", "hold", "warn", 200, 44) then
            ctx.apply_canvas(math.floor(cwv), math.floor(chv))
        end

        ui.section("transport", "TRANSPORT", "zap")
        local tempo = ctx.read(ROOT .. "tempo", 150)
        if type(tempo) ~= "number" then tempo = 150 end
        ui.value_tile("tile_tempo", "TEMPO", string.format("%.1f", tempo), "accent", 150, 52)
        ui.same_line()
        local bp = ctx.read(ROOTC .. "bar_phase", 0)
        if ui.tap_tempo("tap", type(bp) == "number" and bp or 0, 100, 52) then
            ctx.invoke("/sentinel/pipelines/root/actions/tap")
        end
        ui.same_line()
        local tc, tv = ui.fader("tempofad", "BPM", tempo, 150, 20, 300,
                                "horizontal", "accent", nil, 240, 52)
        if tc then ctx.write(ROOT .. "tempo", tv) end
        ui.same_line()
        ui.lamp_bound("playing", ROOTC .. "playing", "go", "PLAYING", 24)

        local prog = ctx.layer.program
        if prog then
            local function post(name, label, dflt, lo, hi, role)
                local p = "/sentinel/pipelines/" .. prog .. "/parameters/" .. name
                local v = ctx.read(p, dflt)
                if type(v) ~= "number" then v = dflt end
                local c, nv = ui.fader("post_" .. name, label, v, dflt, lo, hi,
                                       "horizontal", role or "neutral", nil, -1, 38)
                if c then ctx.write(p, nv) end
            end
            -- NO "LEVEL" FADER HERE: that parameter carries an expression from
            -- root.wall_level, so a second control over it would either be
            -- stamped back every frame or CLEAR the expression and kill the
            -- master. One owner per value.
            ui.section("camera", "CAMERA")
            ui.strip_begin("camstrip", "horizontal", -1, 10)
            post("camera", "Camera", 1.0, 0.0, 1.5)
            post("gamma_out", "Gamma", 1.0, 0.4, 2.5)
            post("glare_gain", "Scatter", 0.38, 0.0, 2.0)
            post("vignette", "Vignette", 0.22, 0.0, 1.0)
            ui.strip_end()

            -- A grade is a CAMERA operation, which is why it lives on this one
            -- node that every clip funnels through - the mirror of the rule
            -- that keeps the CRT/tube DISPLAY stage out of it.
            ui.section("colour", "COLOUR")
            ui.strip_begin("gradestrip", "horizontal", -1, 10)
            post("grade_temp", "Temp", 0.0, -1.0, 1.0)
            post("grade_tint", "Tint", 0.0, -1.0, 1.0)
            post("grade_sat", "Saturation", 1.0, 0.0, 2.0, "accent")
            ui.strip_end()
        end
    end,
}

-- ---------------------------------------------------------------- SYSTEM ---

P.SYSTEM = {
    title = "SYSTEM",
    paths = function(ctx)
        local out = {}
        if ctx.show.audio.source then
            out[#out + 1] = "/sentinel/pipelines/" .. ctx.show.audio.source ..
                            "/control_outputs/level"
        end
        return out
    end,
    draw = function(ctx)
        local ui = ctx.ui

        -- REACHABILITY, COMPUTED. The command notes are tested BEFORE the pad
        -- range, so a launch or hit note inside the pad span eats that clip
        -- for ever. A constant cannot fix it - the next remap brings it back -
        -- so the desk works it out and says so on its face.
        ui.section("midi", "CONTROL")
        local clash = {}
        for i = 0, #ctx.layer.looks - 1 do
            local note = ctx.midi_base + i
            if note == ctx.midi_launch or note == ctx.midi_hit then
                clash[#clash + 1] = (ctx.layer.looks[i + 1] or {}).name or tostring(i)
            end
        end
        if #clash > 0 then
            ui.value_tile("tile_midi", "NOTE CLASH", table.concat(clash, " "), "kill", 300, 52)
        else
            ui.value_tile("tile_midi", "NOTES", "all clips reachable", "go", 220, 52)
        end
        ui.same_line()
        -- OBSERVED, not asserted: there is no binding that asks whether an
        -- input is connected, so this reports whether an event has arrived.
        ui.value_tile("tile_midiin", "MIDI IN",
                      ctx.midi_seen and "receiving" or "nothing seen yet",
                      ctx.midi_seen and "go" or "neutral", 190, 52)
        ui.same_line()
        ui.readout("notemap", string.format("base %d   launch %d   hit %d   cc %d",
                   ctx.midi_base, ctx.midi_launch, ctx.midi_hit, ctx.midi_cc), 14, "link")

        -- THE DESK'S OWN HEALTH. `render_budget_us` stops the WINDOW only; the
        -- control tick keeps running against its own budget, so a red "Render
        -- stopped" panel is alarming and is not a show problem. These numbers
        -- are how an operator tells those two apart.
        ui.section("health", "DESK")
        local me = "/sentinel/pipelines/" .. ctx.self_id .. "/control_outputs/"
        ui.readout_bound("tick", me .. "tick_us", "tick %.0f us", 14, "link")
        ui.same_line()
        ui.readout_bound("tickp99", me .. "tick_us_p99", "p99 %.0f us", 14, "link")
        ui.same_line()
        ui.readout_bound("misses", me .. "budget_misses", "misses %.0f", 14, "warn")
        ui.same_line()
        ui.readout_bound("heap", me .. "heap_kb", "heap %.0f kB", 14, "link")

        if ctx.show.audio.source then
            local lvl = ctx.read("/sentinel/pipelines/" .. ctx.show.audio.source ..
                                 "/control_outputs/level", 0)
            ui.section("audiosrc", string.format("AUDIO SOURCE  -  level %.3f",
                       type(lvl) == "number" and lvl or 0))
            -- The node's OWN rows, so Source Mode, the endpoint list and the
            -- WAV path all arrive correct and stay correct if it gains a
            -- control. A bespoke enum here would be a second copy of a list
            -- that changes when hardware is plugged in.
            ui.rows("audiorows", ctx.show.audio.source, -1, 300)
        end

        ui.section("deskcfg", "DESK SETTINGS")
        ui.rows("deskrows", ctx.self_id, -1, 260)
    end,
}

P.ORDER = { P.CLIPS, P.CLIP, P.COMPOSITION, P.SYSTEM }

return P
