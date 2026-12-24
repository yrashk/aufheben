package.path = (arg[0]:match("^.*/") or "./") .. "?.lua;" .. package.path
local json = require "dkjson"
local run = require "protocol"

local wire = require "float_wire"

for line in io.lines() do
    local ok, text = pcall(function()
        local request, pos, err = json.decode(line, 1, json.null)
        assert(request and not line:find("%S", pos), err or "invalid JSON")
        local response = run(request)
        -- dkjson's default tostring loses digits on probabilities near one.
        for _, event in ipairs(response.trace or {response.event}) do
            for _, node in ipairs(event.choice_nodes == json.null and {} or event.choice_nodes) do
                if node.type == "float" then
                    wire(node)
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
