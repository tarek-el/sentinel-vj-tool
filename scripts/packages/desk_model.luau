-- FG DESK - the show model, and the read guard.
--
-- WHY A MODEL AT ALL.
--
-- Resolume's shape is Composition -> Layers -> Clips -> Outputs. This desk has
-- exactly one of each and used to hard-code all four: "fg_post", "show_audio",
-- "fg_bands" appeared in about thirty places, and "the Switch" was passed to
-- every page as a bare handle.
--
-- That is fine for one show and wrong for a tool. It cannot drive a second
-- composition, it does not survive a rename, and every future surface - a
-- layer strip, an output matrix, a slice editor - would have to be threaded
-- through by hand.
--
-- So the model is shaped as a LIST OF ONE. `layers` has a single row today;
-- adding a second is adding a row, not rewriting the pages. Pages take a
-- LAYER, never a Switch.
--
-- Packages make no host calls at their top level, so every binding is passed
-- in by the caller.

local M = {}

-- ---------------------------------------------------------------- the read --
--
-- THE NIL-READ CLASS, ENDED STRUCTURALLY RATHER THAN FIXED A FIFTH TIME.
--
-- `sentinel.get` returns nil for a path that is merely UNSUBSCRIBED, and nil
-- is indistinguishable from "wrong path" and from "genuinely unreadable". The
-- UI then renders a plausible fallback and nothing at the call site looks
-- wrong. In this project that happened four separate times:
--
--   1. the CANVAS tile asked a FILTER for a resolution it does not declare;
--   2. `kick`, `restart` and `palette` were read but never subscribed;
--   3. the macro subscribe loops stayed at 4 while the bank grew to 8;
--   4. `root.audio_depth` - which was written down as the CONCLUSION that
--      "scripts cannot read root", and was simply an unsubscribed path.
--
-- The cure is not more care. It is that a page DECLARES the paths it reads,
-- the tick subscribes exactly that set, and a read of anything else returns a
-- loud marker instead of a plausible nil.
function M.reader(sentinel, declared, onUndeclared)
    return function(path, fallback)
        if path == nil then return fallback end
        if declared and not declared[path] then
            -- Not a silent fallback: the caller asked for something the page
            -- never declared, so the page is wrong and should look wrong.
            if onUndeclared then onUndeclared(path) end
            return fallback, "UNDECLARED"
        end
        local v = sentinel.get(path)
        if v == nil then return fallback, "NIL" end
        return v, nil
    end
end

-- ------------------------------------------------------------- the model ----

local function node_or(v, fallback)
    if type(v) == "string" and v ~= "" then return v end
    return fallback
end

-- Build the show from the Script's own parameters and the Switch it drives.
-- `self_id` comes from state.root() so the desk does not hard-code its own
-- name either.
function M.build(params, sw, looks, self_id)
    local program = node_or(params.program, node_or(params.live_preview, nil))

    local show = {
        self_id = self_id,
        -- COMPOSITION. One canvas today; it is read from a real generator,
        -- never from the program filter, which declares no resolution.
        canvas = { w = nil, h = nil, aspect = nil },
        audio  = { source = node_or(params.audio, nil),
                   bands  = node_or(params.bands, nil) },
        layers = {},
        outputs = {},        -- deliberately empty: nothing live to show yet
    }

    -- ONE LAYER, AS A LIST OF ONE.
    show.layers[1] = {
        name    = "LAYER 1",
        switch  = sw,
        looks   = looks or {},
        program = program,
        on_air  = sw and sw.on_air or nil,
        next    = sw and sw.next or nil,
        progress = sw and sw.progress or nil,
    }

    return show
end

-- The layer a page acts on. One today; this is the seam for a layer strip.
function M.layer(show, i)
    return show.layers[i or 1]
end

function M.canvas_source(layer)
    -- A GENERATOR, never the program filter. A filter inherits its size from
    -- its input and declares no resolution parameters at all, which is how the
    -- CANVAS tile silently printed a bare aspect ratio for a whole session.
    local l = layer
    if not l then return nil end
    local on = l.looks[(l.on_air or -1) + 1]
    if on then return on.node end
    return nil
end

-- ------------------------------------------------------------- density -----
--
-- A Script cannot learn its pane width: `sentinel.d.luau` exposes no geometry
-- query and no `ui.*` call returns one. So the shape of the surface is a
-- DECLARED preference rather than a measurement, and one parameter owns every
-- consequence of it.
local DENSITY = {
    Compact  = { cols = 4, macros_per_row = 2, preview_w = 360,  preview_h = 200, rows_h = 220 },
    Standard = { cols = 7, macros_per_row = 4, preview_w = 640,  preview_h = 360, rows_h = 300 },
    Wide     = { cols = 9, macros_per_row = 8, preview_w = 1000, preview_h = 560, rows_h = 420 },
}

function M.density(name)
    return DENSITY[name] or DENSITY.Standard
end

-- ---------------------------------------------------------- bank arithmetic -
--
-- ONE PLACE, so slot <-> bank <-> cell can never disagree between the pad
-- grid, the edge handler and the MIDI map. At 26 looks and 7 columns this is
-- one bank of 28 cells and the header draws nothing.
function M.banks(look_count, cols, rows_per_bank)
    local per = math.max(1, cols * (rows_per_bank or 4))
    local n = math.max(1, math.ceil(look_count / per))
    return { per = per, count = n }
end

function M.bank_of(slot, bank)   return math.floor(slot / bank.per) + 1 end
function M.cell_of(slot, bank)   return (slot % bank.per) + 1 end
function M.slot_of(bank_i, cell, bank)
    return (bank_i - 1) * bank.per + (cell - 1)
end

-- ------------------------------------------------------------ deviations ---
--
-- REAL STATE THE DESK ALREADY HOLDS AND NEVER DREW.
--
-- Empty when everything is nominal; otherwise it names what is off. This is
-- the readout that would have shown `master_speed` sitting at 3.00 - its
-- maximum - which went unnoticed until a parameter sweep happened to read it.
--
-- Every row is derived from a live value. Nothing here is decorative, and a
-- condition that cannot be read is simply absent rather than guessed.
function M.deviations(read, show, layer)
    local out = {}
    local function add(t) out[#out + 1] = t end

    local spd = read("/sentinel/pipelines/root/parameters/master_speed", nil)
    if type(spd) == "number" and math.abs(spd - 1.0) > 0.01 then
        add(string.format("SPEED %.2f", spd))
    end
    local wall = read("/sentinel/pipelines/root/parameters/wall_level", nil)
    if type(wall) == "number" and wall < 0.999 then
        add(string.format("WALL %.2f", wall))
    end
    local aOn = read("/sentinel/pipelines/root/parameters/audio_enable", nil)
    if type(aOn) == "number" and aOn <= 0.5 then add("AUDIO OFF") end
    local tube = read("/sentinel/pipelines/root/parameters/tube_amount", nil)
    if type(tube) == "number" and tube <= 0.0001 then add("TUBE 0") end

    -- The cued look rendering at a different size from the one on air is a
    -- real fault on a tiled stage, and invisible without a readout.
    if show and show.canvas and show.canvas.w and layer then
        local cue = layer.looks[(layer.cue or -1) + 1]
        if cue then
            local cw = read("/sentinel/pipelines/" .. cue.node .. "/parameters/resolution_width", nil)
            if type(cw) == "number" and show.canvas.w and cw ~= show.canvas.w then
                add(string.format("CUE %dpx != CANVAS %dpx", cw, show.canvas.w))
            end
        end
    end
    return out
end

return M
