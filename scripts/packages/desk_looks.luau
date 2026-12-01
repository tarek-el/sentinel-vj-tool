-- FG DESK - the per-look descriptor table.
--
-- WHY THIS IS ITS OWN FILE.
--
-- v1 kept this table in the middle of the desk's logic, and its defaults went
-- stale twice: RST would restore a value the Module no longer declared, which
-- is a silent fault - the knob moves, the look changes, and nothing says the
-- number was wrong. Separating the DATA from the LOGIC is what makes the table
-- checkable, and `docs/check_desk.py` now checks every row of it against the
-- owning Module's real manifest and can rewrite the defaults from it.
--
-- It caught one on the first run: G20_flow's Lines knob restored 29 where
-- fg_flow declares 32. That is corrected below and is the only value this
-- refactor changes.
--
-- THE HOST CANNOT TELL US ANY OF THIS AT RUN TIME. There is no binding that
-- reads a parameter's default, min or max - `sentinel.get` returns a bare
-- scalar - so the table cannot be derived live and has to be data that is
-- verified offline. That is the whole reason it is allowed to exist.
--
-- Each macro is {label, parameter, min, max, DEFAULT}. The default is the
-- value from that Module's manifest, and it exists so the RST pad under each
-- knob restores what the look was authored with.
--
-- Packages are evaluated once per VM and must make no host calls at their top
-- level, so this file is pure data and pure functions.

local M = {}

-- The LOOK ORDER IS NOT DECLARED HERE. The Switch knows its own looks - their
-- order, names, nodes and whether each is held - so the desk asks it
-- (`sw:looks()`). What lives here is keyed by node id and nothing else.
M.macros = {
    ["L10_eclipse"] = { {"Run","run_seconds",2.0,240.0,90.0}, {"Prog","progress",0.0,1.0,0.0}, {"Corona","corona_gain",0.0,4.0,1.0}, {"Dust","dust",0.0,1.0,0.45} },
    ["L01_frosted"] = { {"Gain","field_gain",0.0,3.0,1.0}, {"Width","field_width",0.01,0.5,0.055}, {"Drift","drift_speed",0.0,2.0,0.7}, {"Frost","frost_amount",0.0,0.08,0.045} },
    ["L02_reeded"] = { {"Travel","travel",-1.0,1.0,0.035}, {"Pane","pane_slide",-1.0,1.0,0.0}, {"Chase","chase_amount",0.0,3.0,0.85}, {"Breathe","breathe_amount",0.0,0.8,0.30} },
    ["L07_slit"] = { {"Slit X","slit_x",0.0,1.0,0.50}, {"Reach","glow_reach",0.05,4.0,1.35}, {"Fog","fog_density",0.0,3.0,0.55}, {"Motes","motes",0.0,2.0,0.55} },
    ["L08_lines"] = { {"Lines","line_count",1.0,32.0,6.0}, {"Drift","drift_speed",0.0,3.0,0.45}, {"Fault","patch_x",0.0,1.0,0.62}, {"Tear","tear",0.0,1.0,0.55} },
    ["L09_behind"] = { {"Pool X","pool_x",0.0,1.0,0.72}, {"Gap","gap",0.02,1.2,0.30}, {"Smear","smear_gain",0.0,2.0,0.85}, {"Grain","surface",0.0,2.5,1.25} },
    ["L05_caustics"] = { {"Scale","wave_scale",1.0,40.0,3.3}, {"Chop","chop",0.0,0.3,0.105}, {"Speed","wave_speed",0.0,3.0,0.55}, {"Bloom","bloom",0.0,2.0,0.45} },
    ["L04_topo"] = { {"Relief","relief",0.0,4.0,1.30}, {"Step","contour_step",0.004,0.5,0.052}, {"Warp","warp_amount",0.0,2.0,0.85}, {"Sweep","sweep_gain",0.0,2.0,0.0} },
    ["L03_sort"] = { {"Thresh","threshold",0.0,1.0,0.11}, {"Block","block_len",8.0,160.0,150.0}, {"Bands","band_scale",1.0,60.0,3.0}, {"Gain","field_gain",0.0,4.0,1.85} },
    ["L06_dust"] = { {"Density","density",0.0,4.0,1.05}, {"Wind","speed",0.0,4.0,0.85}, {"Gust","gust_depth",0.0,2.0,0.85}, {"Core","core_gain",0.0,3.0,0.85} },
    ["L11_horizon"] = { {"Horizon","horizon_pos",-0.15,1.15,0.46}, {"Line","horizon_gain",0.0,4.0,1.30}, {"Mirage","mirage",0.0,1.0,0.85}, {"Shimmer","shimmer",0.0,0.15,0.060} },
    ["L12_catenary"] = { {"Sag","sag",0.02,1.2,0.42}, {"Wave","wave_amp",0.0,0.4,0.075}, {"Speed","wave_speed",0.0,4.0,0.85}, {"Cables","cable_count",1.0,10.0,6.0} },
    ["G12_water"] = { {"Ripple","ripple",0.0,3.0,1.0}, {"Tubes","tube_gain",0.0,4.0,0.95}, {"Chase","chase",0.0,1.0,0.0}, {"Sheen","sheen",0.0,3.0,2.1} },
    ["G20_flow"] = { {"Speed","flow_speed",0.1,4.0,1.0}, {"Wake","wake_strength",0.0,2.0,0.46}, {"Lines","line_density",4.0,72.0,32.0}, {"Cyl X","cylinder_x",0.5,12.5,3.35} },
    ["G17_orbital"] = { {"Spin","spin",0.0,8.0,1.8}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Probe","probe_progress",0.0,1.0,0.0}, {"Tilt","tilt",-45.0,45.0,18.0} },
    ["G19_signal"] = { {"Sweep","time_span",200.0,8000.0,2400.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Hist","history",0.0,1.0,0.34}, {"Gain","trace_gain",0.1,8.0,0.7} },
    ["G18_terrain"] = { {"Flight","flight_speed",0.0,4.0,1.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Relief","relief",0.0,6.0,1.6}, {"Scan","scan_rate",0.5,16.0,4.0} },
    ["G21_tracks"] = { {"Mult","multiplicity",4.0,64.0,60.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Field","field",0.0,3.0,1.0}, {"Glow","persistence",0.1,6.0,2.4} },
    ["G22_starchart"] = { {"Drift","drift",0.0,0.2,0.012}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Stars","star_density",0.2,4.0,1.6}, {"Slew","slew_interval",1.0,32.0,8.0} },
    ["G23_circuit"] = { {"Pulse","pulse_speed",0.1,8.0,1.9}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Density","density",0.1,1.0,0.62}, {"Reroute","reroute",0.0,1000.0,0.0} },
    ["G24_artifact"] = { {"Spin","spin",0.0,20.0,4.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Core","core_gain",0.0,3.0,1.0}, {"Scan","scan_rate",1.0,32.0,8.0} },
    ["G25_spine"] = { {"Roll","roll_rate",0.0,1.2,0.085}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Dwell","scan_dwell",0.2,6.0,1.9}, {"Ribs","rib_sweep",0.0,1.6,0.85} },
    ["G26_axial"] = { {"Scroll","scroll_rate",0.0,1.2,0.142}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Spin","spin_rate",0.0,1.0,0.062}, {"Pitch","pitch",0.25,1.4,0.74} },
    ["G27_schlieren"] = { {"Flow","flow_speed",0.0,6.0,1.45}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Turb","turbulence",0.0,2.0,0.95}, {"Shed","shedding",0.0,2.0,0.50} },
    ["G28_arc"] = { {"Rate","strike_rate",0.0,16.0,7.5}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Wander","wander",0.0,2.5,1.35}, {"Trail","afterglow",0.0,2.0,0.85} },
    ["G29_focal"] = { {"Rack","focus_travel",0.0,0.6,0.40}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Focus","focus_centre",0.0,1.0,0.46}, {"Stop","aperture",0.0,0.6,0.13} },
}

-- Which Module folder draws each look, taken from the SAVED PROJECT rather
-- than guessed from the node name. It is here so the offline checker and the
-- desk agree on one source, and because the obvious guess is wrong:
-- G26_axial is drawn by modules/fg_plates. No naming rule produces that.
M.module_of = {
    ["L10_eclipse"] = "fg_eclipse",
    ["L01_frosted"] = "fg_frosted",
    ["L02_reeded"] = "fg_reeded",
    ["L07_slit"] = "fg_slit",
    ["L08_lines"] = "fg_lines",
    ["L09_behind"] = "fg_behind",
    ["L05_caustics"] = "fg_caustics",
    ["L04_topo"] = "fg_topo",
    ["L03_sort"] = "fg_sort",
    ["L06_dust"] = "fg_dust",
    ["L11_horizon"] = "fg_horizon",
    ["L12_catenary"] = "fg_catenary",
    ["G12_water"] = "fg_water",
    ["G20_flow"] = "fg_flow",
    ["G17_orbital"] = "fg_orbital",
    ["G19_signal"] = "fg_signal",
    ["G18_terrain"] = "fg_terrain",
    ["G21_tracks"] = "fg_tracks",
    ["G22_starchart"] = "fg_starchart",
    ["G23_circuit"] = "fg_circuit",
    ["G24_artifact"] = "fg_artifact",
    ["G25_spine"] = "fg_spine",
    ["G26_axial"] = "fg_plates",
    ["G27_schlieren"] = "fg_schlieren",
    ["G28_arc"] = "fg_arc",
    ["G29_focal"] = "fg_focal",
}

function M.bank(nodeId)
    return nodeId and M.macros[nodeId] or nil
end

function M.def(nodeId, i)
    local m = M.macros[nodeId]
    local e = m and m[i]
    if not e then return nil end
    -- Fall back to the MINIMUM, never to the current value: v1 passed the
    -- knob its current value as its default, so a reset snapped it to where
    -- it already was and the gesture looked broken.
    local d = e[5]
    if type(d) ~= "number" then d = e[3] end
    return d
end

function M.path(nodeId, i)
    local m = M.macros[nodeId]
    if not m or not m[i] then return nil end
    return "/sentinel/pipelines/" .. nodeId .. "/parameters/" .. m[i][2]
end

-- How many macros this look actually declares. The bank is drawn from this
-- rather than from a constant 4, so a look with fewer knobs draws fewer and a
-- look with more draws more.
function M.count(nodeId)
    local m = M.macros[nodeId]
    return m and #m or 0
end

return M
