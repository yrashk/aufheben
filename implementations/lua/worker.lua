package.path = (arg[0]:match("^.*/") or "./") .. "?.lua;" .. package.path
local json = require "dkjson"
local run = require "protocol"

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

for line in io.lines() do
    local ok, text = pcall(function()
        local request, pos, err = json.decode(line, 1, json.null)
        assert(request and not line:find("%S", pos), err or "invalid JSON")
        local response = run(request)
        -- dkjson's default tostring loses digits on probabilities near one.
        for _, event in ipairs(response.trace or {response.event}) do
            for _, node in ipairs(event.choice_nodes == json.null and {} or event.choice_nodes) do
                if node.type == "float" then
                    node.value = wire(node.value)
                    for _, key in ipairs({"min_value", "max_value", "smallest_nonzero_magnitude"}) do
                        node.constraints[key] = wire(node.constraints[key])
                    end
                end
                local p = node.constraints.p
                if p then
                    node.constraints.p = setmetatable({}, {
                        __tojson=function() return string.format((p == 0 or p == 1) and "%.1f" or "%.17g", p) end
                    })
                end
            end
        end
        return json.encode(response)
    end)
    print(ok and text or json.encode({error=tostring(text)}))
    io.flush()
end
