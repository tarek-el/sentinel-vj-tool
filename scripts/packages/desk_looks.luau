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
    -- fg_eclipse
    ["L10_eclipse"] = { {"Run","run_seconds",2.0,240.0,90.0}, {"Prog","progress",0.0,1.0,0.0}, {"Corona","corona_gain",0.0,4.0,1.0}, {"Dust","dust",0.0,1.0,0.45}, {"Moon Off","moon_off",0.0,1.0,0.0}, {"Contact At","contact_frac",0.05,0.95,0.483}, {"Sun Height","sun_y",-0.5,0.5,0.0}, {"Moon Y","moon_y",-0.5,0.5,0.0} },
    -- fg_frosted
    ["L01_frosted"] = { {"Gain","field_gain",0.0,3.0,1.0}, {"Width","field_width",0.01,0.5,0.055}, {"Drift","drift_speed",0.0,2.0,0.7}, {"Frost","frost_amount",0.0,0.08,0.045}, {"Field","field_height",0.1,3.0,0.24}, {"Wander","wander",0.0,0.3,0.05}, {"Frost 2","frost_scale",1.0,200.0,42.0}, {"Frost 3","frost_aniso",0.05,1.0,0.55} },
    -- fg_reeded
    ["L02_reeded"] = { {"Travel","travel",-1.0,1.0,0.035}, {"Pane","pane_slide",-1.0,1.0,0.0}, {"Chase","chase_amount",0.0,3.0,0.85}, {"Breathe","breathe_amount",0.0,0.8,0.3}, {"Beams","beam_count",1.0,9.0,5.0}, {"Spread","beam_spread",0.2,1.4,1.0}, {"Beam Width","beam_width",0.02,3.0,0.55}, {"Core","beam_core",0.1,1.0,0.42} },
    -- fg_slit
    ["L07_slit"] = { {"Slit X","slit_x",0.0,1.0,0.5}, {"Reach","glow_reach",0.05,4.0,1.35}, {"Fog","fog_density",0.0,3.0,0.55}, {"Motes","motes",0.0,2.0,0.55}, {"Traverse","traverse",0.0,1.0,0.8}, {"Slit","slit_height",0.05,1.5,1.0}, {"Slit Width","slit_width",0.002,0.1,0.012}, {"Fog Scale","fog_scale",1.0,60.0,9.0} },
    -- fg_lines
    ["L08_lines"] = { {"Lines","line_count",1.0,32.0,6.0}, {"Drift","drift_speed",0.0,3.0,0.45}, {"Fault","patch_x",0.0,1.0,0.62}, {"Tear","tear",0.0,1.0,0.55}, {"Thickness","line_thickness",0.5,12.0,4.0}, {"Glow","line_glow",0.0,2.0,0.42}, {"Block X","block_x",4.0,256.0,90.0}, {"Block Y","block_y",1.0,32.0,7.0} },
    -- fg_behind
    ["L09_behind"] = { {"Pool X","pool_x",0.0,1.0,0.72}, {"Gap","gap",0.02,1.2,0.3}, {"Smear","smear_gain",0.0,2.0,0.85}, {"Grain","surface",0.0,2.5,1.25}, {"Pool Y","pool_y",-0.5,0.5,0.06}, {"Cool","cool_offset",-0.4,0.4,0.1}, {"Cool Gain","cool_gain",0.0,2.0,0.7}, {"Smear Len","smear_len",0.05,1.0,0.46} },
    -- fg_caustics
    ["L05_caustics"] = { {"Scale","wave_scale",1.0,40.0,3.3}, {"Chop","chop",0.0,0.3,0.105}, {"Speed","wave_speed",0.0,3.0,0.55}, {"Bloom","bloom",0.0,2.0,0.45}, {"Waves","wave_count",2.0,7.0,6.0}, {"Stretch","aniso",0.1,1.0,0.82}, {"Focus","focus",0.0,3.0,1.0}, {"Sharpness","sharpness",0.5,6.0,1.0} },
    -- fg_topo
    ["L04_topo"] = { {"Relief","relief",0.0,4.0,1.3}, {"Step","contour_step",0.004,0.5,0.052}, {"Warp","warp_amount",0.0,2.0,0.85}, {"Sweep","sweep_gain",0.0,2.0,0.0}, {"Terrain","terrain_scale",0.2,12.0,2.4}, {"Stretch","terrain_aniso",0.05,1.0,0.85}, {"Drift","drift",0.0,2.0,0.5}, {"Evolve","evolve",0.0,2.0,0.55} },
    -- fg_sort
    ["L03_sort"] = { {"Thresh","threshold",0.0,1.0,0.11}, {"Block","block_len",8.0,160.0,150.0}, {"Bands","band_scale",1.0,60.0,3.0}, {"Gain","field_gain",0.0,4.0,1.85}, {"Detail","field_detail",1.0,6.0,3.0}, {"Contrast","contrast",0.5,4.0,1.45}, {"Floor Cut","floor_cut",0.0,0.8,0.34}, {"Drift","drift_speed",0.0,2.0,0.75} },
    -- fg_dust
    ["L06_dust"] = { {"Density","density",0.0,4.0,1.05}, {"Wind","speed",0.0,4.0,0.85}, {"Gust","gust_depth",0.0,2.0,0.85}, {"Core","core_gain",0.0,3.0,0.85}, {"Far Cells","scale_far",1.0,30.0,9.0}, {"Mid Cells","scale_mid",0.5,12.0,3.2}, {"Near Cells","scale_near",0.1,4.0,0.45}, {"Aniso","aniso",0.02,1.0,0.09} },
    -- fg_horizon
    ["L11_horizon"] = { {"Horizon","horizon_pos",-0.15,1.15,0.46}, {"Line","horizon_gain",0.0,4.0,1.3}, {"Mirage","mirage",0.0,1.0,0.85}, {"Shimmer","shimmer",0.0,0.15,0.06}, {"Line Width","horizon_soft",0.5,16.0,3.0}, {"Sky Masses","masses",1.0,6.0,4.0}, {"Mass Width","mass_width",0.05,1.5,0.8}, {"Mirage 2","mirage_depth",0.02,1.0,0.6} },
    -- fg_catenary
    ["L12_catenary"] = { {"Sag","sag",0.02,1.2,0.42}, {"Wave","wave_amp",0.0,0.4,0.075}, {"Speed","wave_speed",0.0,4.0,0.85}, {"Cables","cable_count",1.0,10.0,6.0}, {"Sag Spread","sag_var",0.0,1.0,0.55}, {"Span Var","span_var",0.0,0.5,0.22}, {"Thickness","thickness",0.5,8.0,2.2}, {"Glow","glow",0.0,2.0,0.55} },
    -- fg_water
    ["G12_water"] = { {"Ripple","ripple",0.0,3.0,1.0}, {"Tubes","tube_gain",0.0,4.0,0.95}, {"Chase","chase",0.0,1.0,0.0}, {"Sheen","sheen",0.0,3.0,2.1}, {"Ripple 2","ripple_scale",1.0,24.0,13.0}, {"Roll Speed","ripple_speed",0.0,3.0,0.55}, {"Chop","chop",0.0,2.0,1.0}, {"Tubes 2","tube_count",1.0,16.0,10.0} },
    -- fg_flow
    ["G20_flow"] = { {"Speed","flow_speed",0.1,4.0,1.0}, {"Wake","wake_strength",0.0,2.0,0.46}, {"Lines","line_density",4.0,72.0,32.0}, {"Cyl X","cylinder_x",0.5,12.5,3.35}, {"Cyl Radius","cyl_radius",0.04,0.4,0.17}, {"Vortex","vortex_decay",0.02,1.0,0.86}, {"Line Warp","line_warp",0.0,0.9,0.42}, {"Far Field","line_dim",0.0,0.6,0.05} },
    -- fg_orbital
    ["G17_orbital"] = { {"Spin","spin",0.0,8.0,1.8}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Probe","probe_progress",0.0,1.0,0.0}, {"Tilt","tilt",-45.0,45.0,18.0}, {"Planet X","planet_x",0.5,12.5,5.2}, {"Planet R","planet_r",0.05,0.45,0.3}, {"Globe Gain","globe_gain",0.0,2.0,0.55}, {"Grat Step","grat_step",5.0,45.0,8.0} },
    -- fg_signal
    ["G19_signal"] = { {"Sweep","time_span",200.0,8000.0,2400.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Hist","history",0.0,1.0,0.34}, {"Gain","trace_gain",0.1,8.0,0.7}, {"Trace","trace_width",1.0,8.0,2.6}, {"Envelope","envelope",0.0,1.0,0.3}, {"Markers","marker_gain",0.0,2.0,1.0}, {"Inset","inset_zoom",10.0,300.0,110.0} },
    -- fg_terrain
    ["G18_terrain"] = { {"Flight","flight_speed",0.0,4.0,1.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Relief","relief",0.0,6.0,1.6}, {"Scan","scan_rate",0.5,16.0,4.0}, {"Terrain","terrain_scale",0.2,12.0,3.5}, {"Wave Drift","wave_speed",0.0,3.0,0.85}, {"Fog","fog",0.0,2.0,1.3}, {"Ridge Gain","ridge_gain",0.0,3.0,1.0} },
    -- fg_tracks
    ["G21_tracks"] = { {"Mult","multiplicity",4.0,64.0,60.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Field","field",0.0,3.0,1.0}, {"Glow","persistence",0.1,6.0,2.4}, {"Spread","spread",0.01,0.4,0.085}, {"Front","front_time",0.05,2.0,0.4}, {"Vertex X","vertex_x",0.1,6.0,1.25}, {"Track Gain","track_gain",0.0,3.0,1.5} },
    -- fg_starchart
    ["G22_starchart"] = { {"Drift","drift",0.0,0.2,0.012}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Stars","star_density",0.2,4.0,1.6}, {"Slew","slew_interval",1.0,32.0,8.0}, {"Star Gain","star_gain",0.0,3.0,0.55}, {"Min Star","min_radius",0.8,6.0,1.6}, {"Band Gain","band_gain",0.0,2.0,0.3}, {"Twinkle","twinkle",0.0,1.0,0.35} },
    -- fg_circuit
    ["G23_circuit"] = { {"Pulse","pulse_speed",0.1,8.0,1.9}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Density","density",0.1,1.0,0.62}, {"Reroute","reroute",0.0,1000.0,0.0}, {"Pulse Rate","pulse_rate",0.0,8.0,2.0}, {"Pulse Gain","pulse_gain",0.0,3.0,1.0}, {"Trace Gain","trace_gain",0.0,2.0,0.5}, {"Lanes","lane_count",8.0,39.0,39.0} },
    -- fg_artifact
    ["G24_artifact"] = { {"Spin","spin",0.0,20.0,4.0}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Core","core_gain",0.0,3.0,1.0}, {"Scan","scan_rate",1.0,32.0,8.0}, {"Radius","solid_r",0.05,0.45,0.3}, {"Solid X","solid_x",1.0,12.0,6.5}, {"Edge Gain","edge_gain",0.0,3.0,1.0}, {"Inner Gain","inner_gain",0.0,2.0,0.6} },
    -- fg_spine
    ["G25_spine"] = { {"Roll","roll_rate",0.0,1.2,0.085}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Dwell","scan_dwell",0.2,6.0,1.9}, {"Ribs","rib_sweep",0.0,1.6,0.85}, {"Column Len","column_len",2.0,16.0,9.0}, {"Roll 2","roll",-0.6,0.6,0.0}, {"Sweep","sweep",0.0,0.45,0.26}, {"Sweep Rate","sweep_rate",0.0,0.05,0.0088} },
    -- fg_plates
    ["G26_axial"] = { {"Scroll","scroll_rate",0.0,1.2,0.142}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Spin","spin_rate",0.0,1.0,0.062}, {"Pitch","pitch",0.25,1.4,0.74}, {"Helix","helix",0.0,4.0,1.0}, {"Plate","plate_thick",0.01,0.25,0.055}, {"Ribs","rib_sweep",0.0,1.6,0.92}, {"Breathe","breathe",0.0,1.0,0.8} },
    -- fg_schlieren
    ["G27_schlieren"] = { {"Flow","flow_speed",0.0,6.0,1.45}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Turb","turbulence",0.0,2.0,0.95}, {"Shed","shedding",0.0,2.0,0.5}, {"Eddy Scale","turb_scale",0.4,24.0,9.0}, {"Eddy Rate","turb_rate",0.0,1.5,0.21}, {"Bodies","bodies",0.0,7.0,5.0}, {"Body Size","body_size",0.02,0.3,0.105} },
    -- fg_arc
    ["G28_arc"] = { {"Rate","strike_rate",0.0,16.0,7.5}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Wander","wander",0.0,2.5,1.35}, {"Trail","afterglow",0.0,2.0,0.85}, {"Branches","branches",0.0,3.0,2.0}, {"Corona","corona",0.0,2.0,1.0}, {"Streamers","streamers",0.0,2.0,1.0}, {"Bank Rate","bank_rate",0.0,1.5,0.21} },
    -- fg_focal
    ["G29_focal"] = { {"Rack","focus_travel",0.0,0.6,0.4}, {"CHAOS","chaos",0.0,1.0,0.0}, {"Focus","focus_centre",0.0,1.0,0.46}, {"Stop","aperture",0.0,0.6,0.13}, {"Rack Rate","focus_rate",0.0,0.12,0.0137}, {"Sharp","filament_width",1.0,6.0,2.6}, {"Spacing","pitch_near",0.08,1.2,0.7}, {"Drift","drift",0.0,1.2,0.115} },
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
