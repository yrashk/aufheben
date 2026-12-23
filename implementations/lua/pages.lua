local h = require "hegel"

local function pages(rows)
    return (rows + 9) // 10
end

local function fits(tc)
    -- Exclude empty reports so every case needs at least one page.
    local rows = tc:integer(1, 1000)
    local n = pages(rows)
    return 10 * (n - 1) < rows and rows <= 10 * n
end

local result = h.check({seed=42, cases=50}, fits)
print(result.status, result.blob or "")
