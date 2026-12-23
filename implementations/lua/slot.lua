local h = require "hegel"

local result = h.check({seed=42, cases=50}, function(tc)
    -- This report numbers its first position one.
    local position = tc:integer(1, 200)
    local slot = (position - 1) % 10 + 1
    return slot >= 1 and slot <= 10
end)

print(result.status, result.values and result.values[1] or "")
