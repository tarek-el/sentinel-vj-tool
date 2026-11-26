-- TEMPORARY TEST HARNESS. Not part of the show.
--
-- The desk's MIDI handling could not be tested because there is no controller
-- plugged in. But the part that can actually be WRONG is my handler - the CC
-- number decoding, the 0-127 to range mapping, and whether master speed is
-- handled outside the per-look macro branch. The device path itself is
-- Sentinel's MIDI In node, which is not my code.
--
-- A Script can emit the same Event records a MIDI In node emits, so wiring this
-- into fg_desk's `midi` pin exercises the handler exactly as a controller would.
-- Event type 4 is CC, payload is {number, value}.
--
-- Delete this node once the handler is proven.

local script = {}

script.manifest = {
    name = "CC Test",
    outputs = {
        { name = "events", type = "event" },
    },
    params = {
        { name = "cc_number", type = "int", default = 20, min = 0, max = 127 },
        { name = "cc_value",  type = "int", default = 64, min = 0, max = 127 },
        { name = "send",      type = "bool", default = false },
    },
}

function script.init(node)
    node.state = { armed = false }
end

function script.control_process(node, ctx)
    -- Edge, not level: a held `send` should fire once, not flood the pin.
    local want = node.params.send
    if want and not node.state.armed then
        node.outputs.events:emit({
            event_type = 4,                                    -- CC
            payload = { node.params.cc_number, node.params.cc_value },
        })
        log.info(string.format("cc_test: sent CC %d = %d",
                               node.params.cc_number, node.params.cc_value))
    end
    node.state.armed = want
end

return script
