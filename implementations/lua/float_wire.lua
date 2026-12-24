local floats = require "floats"

-- Keep JSON float tokens distinct from integer choices, including integral values.
local function wire(x)
    local bits = floats.bits(x)
    if x ~= x or math.abs(x) == math.huge or bits == math.mininteger then
        return {"float", bits < 0 and {"integer", string.format("%u", bits)} or bits}
    end
    local text = string.format("%.17g", x)
    if not text:find("[.e]") then text = text..".0" end
    return setmetatable({}, {__tojson=function() return text end})
end


return function(node)
    node.value = wire(node.value)
    for _, key in ipairs({"min_value", "max_value", "smallest_nonzero_magnitude"}) do
        node.constraints[key] = wire(node.constraints[key])
    end
end
