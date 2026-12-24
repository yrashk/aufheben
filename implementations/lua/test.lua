local h = require "hegel"
local codec = require "recording"
local function run(seed, cases, property)
    return h.check({seed=seed, cases=cases}, property)
end

local ok = run(19, 100, function(tc)
    local n = tc:integer(1, 50)
    local i = tc:integer(1, n)
    local j = n + 1 - i
    return j >= 1 and j <= n and n + 1 - j == i
end)
assert(ok.status == "pass")

local function broken(tc)
    local n = tc:integer(1, 50)
    local i = tc:integer(1, n)
    return n - i >= 1
end
local bad = run(19, 100, broken)
assert(bad.status == "fail" and bad.values[1] == 1 and bad.values[2] == 1)
assert(h.replay(bad.blob, broken).verdict == "fail")
local changed = h.replay(bad.blob, function(tc) return tc:integer(1,50) == 1 end)
assert(changed.verdict == "pass" and changed.blob == "AAEAAAAACgEAAAAB")
assert(not pcall(h.replay, bad.blob, function(tc) return tc:boolean() end))
assert(not pcall(h.replay, changed.blob, broken))
assert(not pcall(h.replay, "?", broken))
assert(not pcall(h.replay, changed.blob, function(tc) return tc:integer(2,50) > 1 end))

local choices = {math.mininteger, -129, -128, -1, 0, true, false, 127, 128, math.maxinteger}
local roundtrip = codec.decode(codec.encode(choices))
for i, v in ipairs(choices) do assert(roundtrip[i] == v) end

local first = run(42, 1, function(tc) return tc:integer(1,12) == 3 end)
assert(first.status == "pass")
local function reject(tc)
    tc:integer(1,1)
    return "reject"
end
assert(run(19, 5, reject).check == "filter_too_much")
assert(h.check({cases=5, suppress_filter=true}, reject).status == "unsatisfiable")
assert(run(42, 50, function(tc)
    return tc:boolean(1) and not tc:boolean(0)
end).status == "pass")
assert(not pcall(run, 42, 5, function() error("property error") end))

-- Stored, fixed and dynamic DEFLATE blocks recover the same first choice.
local row1_0 = codec.decode("AXgBAQsA9P8BAAAAAAoBAAAA/wFWAQw=")
assert(#row1_0 == 1 and row1_0[1] == -1)
local row1_6 = codec.decode("AXicY2QAAi5GIPEfAAFWAQw=")
assert(#row1_6 == 1 and row1_6[1] == -1)
local row600_6 = codec.decode("AXic7cUxAQAgDAOwjhOF+Dcy5mFvnuSdJLeGliRJkiRJWvcBjM9v6Q==")
assert(#row600_6 == 600 and row600_6[600] == -1)
assert(not pcall(codec.decode, "AXic7cUxAQAgDAOwjhOF+Dcy5mFvnuSdJLeGliRJkiRJWvcBjM9v"))
assert(not pcall(codec.decode, "AXic7cUxAQAgDAOwjhOF+Dcy5mFvnuSdJLeGliRJkiRJWvcBjM9v6A=="))
-- Moving the anchor across zero changes the draw order but preserves
-- the smallest failing distance. Rejection must precede failure.
for _, sign in ipairs{1,-1} do
    local lo, hi = math.min(sign,25*sign), math.max(sign,25*sign)
    local threshold = 2
    local function check(tc)
        local distance = sign*tc:integer(lo,hi)-1
        if distance%2 ~= 0 then return "reject" end
        return distance < threshold
    end
    local original = run(0,4,check)
    assert(original.values[1] == (sign == 1 and 17 or -9))
    local accepted, seen, confirmations, rejected = {}, {}, 0, 0
    local function observe(tc)
        local value = tc.values[1]
        if tc.phase == "unreported" then
            confirmations = confirmations + 1
            assert(value == original.values[1])
        elseif tc.phase == "shrink" then
            assert(not seen[value])
            seen[value] = true
            if tc.accepted then accepted[#accepted+1] = value end
            if tc.verdict == "reject" then rejected = rejected+1 end
        end
    end
    local result = h.check({seed=0,cases=4,shrink=true,observe=observe}, check)
    assert(result.status == "fail" and result.values[1] == 3*sign)
    assert(table.concat(accepted,",") == (sign == 1 and "9,5,3" or "-5,-3"))
    assert(confirmations == 5 and rejected > 0)
    assert(h.replay(result.blob, check).verdict == "fail")
    threshold = 3
    assert(h.replay(result.blob, check).verdict == "pass")
end
assert(not pcall(h.check, {shrink=true}, broken))
-- Both intervals are too far out for a nonempty floating CDF window.
for _, lo in ipairs{(1 << 53)+1, (1 << 60)+1} do
    local distances = {}
    local function check(tc)
        local x = tc:integer(lo, lo+24) - lo
        if x%2 ~= 0 then return "reject" end
        return x < 2
    end
    local result = h.check({seed=0, cases=4, shrink=true, observe=function(tc)
        if tc.phase == "generate" then table.insert(distances, tc.values[1]-lo) end
    end}, check)
    assert(table.concat(distances, ",") == "0,17,21,12")
    assert(result.values[1] == lo+2 and h.replay(result.blob,check).verdict == "fail")
end
-- A shorter envelope must replace the raw input even on passing replay.
local raw = "AAEAAAAACggAAAAAAAAAAAAAAQ=="
local power = 1 << 56
local compressed = h.replay(raw, function(tc) return tc:integer(power,power) == power end)
assert(compressed.verdict == "pass" and compressed.blob == "AXicY2QAAi4OBjhgBAABBwAV")
assert(codec.decode(compressed.blob)[1] == power)
assert(codec.encode({-power}) == "AXicY2QAAi4OBjj4DwACBQET")

local calls, rejects = 0, 0
local filtered = h.check({seed=0, cases=11}, function(tc)
    local xs = tc:list(1,2,function(c) return c:integer(-3,3) end)
    assert(#xs == 1 or #xs == 2)
    calls = calls+1
    if (xs[1]+(xs[2] or 0))%2 ~= 0 then
        rejects = rejects+1
        return "reject"
    end
    return true
end)
assert(filtered.status == "pass" and calls == 20 and rejects == 9)
local function below(limit, maximum)
    return function(tc)
        local xs = tc:list(1,maximum,function(c) return c:integer(-3,3) end)
        return xs[1]+(xs[2] or 0) < limit
    end
end
local repaired = h.replay(codec.encode({false,1,false}), below(1,2))
assert(repaired.verdict == "fail" and repaired.blob == codec.encode({true,1,false}))
assert(h.replay(repaired.blob, below(2,2)).verdict == "pass")
local prefix = codec.encode({true,1,true,2})
assert(h.replay(prefix, below(3,2)).blob == codec.encode({true,1,true,2,false}))
assert(not pcall(h.replay, prefix, below(3,3)))
local lengths = {}
run(0,11,function(tc)
    lengths[#lengths+1] = #tc:list(0,2,function() return 1 end)
    return true
end)
assert(lengths[10] == 2 and lengths[11] == 2)
local repeated = {}
for i=1,100 do repeated[i] = i%3 end
local packed = codec.encode(repeated)
assert(#packed < 100 and codec.encode(codec.decode(packed)) == packed)
assert(not pcall(codec.decode,packed:sub(1,-5)))
-- Widen the window around nine. Multiples of three are the only valid sums.
local function window(lower, upper)
    return function(tc)
        local xs = tc:list(2,4,function(c) return c:integer(0,7) end)
        local total = 0
        for _, x in ipairs(xs) do total = total+x end
        if total%3 ~= 0 then return "reject" end
        return total < lower or total > upper
    end
end
local function search(lower, upper)
    local rejected, interrupted = 0, 0
    local result = h.check({seed=0,cases=10,shrink=true,observe=function(tc)
        if tc.phase == "shrink" then
            if tc.verdict == "reject" then rejected = rejected+1 end
            if tc.verdict == "interrupted" then
                assert(tc.accepted == false)
                interrupted = interrupted+1
            end
        end
    end}, window(lower,upper))
    assert(result.status == "fail" and rejected == 61 and interrupted == 57)
    assert(result.blob == codec.encode({true,2,true,7,false}))
    return result.blob
end
local minimum = search(9,9)
assert(search(7,11) == minimum)
assert(h.replay(minimum, window(7,11)).verdict == "fail")
assert(h.replay(minimum, window(10,11)).verdict == "pass")
local function pair(tc)
    local xs = tc:list(2,2,function(c) return c:integer(0,7) end)
    return xs[1]+xs[2] < 9 or xs[1]+xs[2] > 12
end
assert(h.check({seed=1,cases=16,shrink=true},pair).blob == codec.encode({2,7}))
-- The same recording fails, is rejected, or passes under three predicates.
local function signed_pair(radius, filtered)
    return function(tc)
        local xs = tc:list(2,2,function(c) return c:integer(-9,9) end)
        local total = xs[1]+xs[2]
        if filtered and total%2 ~= 0 then return "reject" end
        return math.abs(total+6) > radius
    end
end
local signed = h.check({seed=0,cases=5,shrink=true}, signed_pair(1,true))
assert(signed.blob == codec.encode({0,-6}))
local relaxed = h.check({seed=0,cases=7,shrink=true}, signed_pair(1,false))
assert(relaxed.blob == codec.encode({0,-5}))
for _,test in ipairs{{1,false,"fail"},{1,true,"reject"},{0,false,"pass"}} do
    local replay = h.replay(relaxed.blob,signed_pair(test[1],test[2]))
    assert(replay.verdict == test[3] and replay.blob == relaxed.blob)
end

-- The two cases share a mismatch category but exercise different passes.
local function probe(seed,budget,bound,divisor,first,last,index,left,right,adopted)
    local calls = 0
    local function observe(tc)
        if calls == index then
            assert(tc.phase == "shrink" and tc.accepted == adopted)
            assert(tc.values[1] == left and tc.values[2] == right)
        end
        calls = calls+1
    end
    local result = h.check({seed=seed,cases=budget,suppress_filter=true,
                            shrink=true,observe=observe}, function(tc)
        local xs = tc:list(2,2,function(c) return c:integer(-bound,bound) end)
        local sum = xs[1]+xs[2]
        if sum%divisor ~= 0 then return "reject" end
        return sum < first or sum > last
    end)
    assert(calls > index and result.status == "fail")
end
probe(5868043997076835851,8,147,7,23,65,119,-62,91,false)
probe(3355328039777939958,1,10,2,1,4,13,0,2,true)

local deliberate = {}
local completed, reason = pcall(h.check,{seed=1,cases=16,shrink=true},function(tc)
    if tc.shrinking then error(deliberate) end
    return pair(tc)
end)
assert(not completed and reason == deliberate)

local function replace_first(tc)
    assert(tc:boolean(1))
    return tc:integer(1, 9) ~= 6
end
assert(h.replay(codec.encode({5, 6}), replace_first).blob == codec.encode({true, 6}))
assert(not pcall(h.replay, codec.encode({5}), replace_first))
assert(h.replay(codec.encode({5}), function(tc)
    return tc:integer(1, 9) ~= 5 or tc:boolean(0)
end).blob == codec.encode({5, false}))

local projection = require "projection"
local max = math.maxinteger
local wide = projection.map(1, 1, max)
assert(wide[1] == "integer" and wide[2] == "9223372036854775808")
assert(projection.compare(wide, max) > 0)
assert(projection.compare(math.mininteger, projection.map(-1, 2, -max)) > 0)
assert(projection.divisible(projection.map(max, max, 0), max))
assert(projection.divisible(0, wide))
assert(projection.divisible(math.mininteger, wide))
assert(projection.divisible(projection.map(wide, -19, 0), wide))
assert(not projection.divisible(projection.map(wide, -19, 1), wide))
assert(not projection.divisible(wide, projection.map(wide, 1, 2)))
assert(not pcall(projection.divisible, 0, {"integer", "-9223372036854775808"}))
assert(not projection.divisible(projection.map(max, max, 1), max))
assert(projection.map(wide, -1, wide) == 0)
assert(projection.map(wide, -1, 0) == math.mininteger)
assert(projection.map(wide, 2, {"integer", "-18446744073709551611"}) == 5)

-- One interior constant belongs to both source pools.
local first
run(45, 1, function(tc)
    first = tc:integer(2147483646, 2147483648)
    return true
end)
assert(first == 2147483646)

-- Opposite signed and unsigned endpoints share the same low eight bytes.
local legacy = "AAMAAAAAAwAAAAAAAACAAAgAAAAAAAAAgAAAAA=="
local function interval(limit)
    return function(tc)
        local a = tc:integer(math.mininteger,wide)
        local b = tc:integer(math.mininteger,wide)
        assert(a == math.mininteger and projection.compare(b,wide) == 0)
        local x = tc:integer(a,b,true)
        return projection.compare(x,limit) < 0
    end
end
local replayed = h.replay(legacy,interval(0))
assert(replayed.verdict == "fail" and replayed.blob == "AXicY2YAAi4OBjhoYODiROYxcDGCGAAU1QE0")
assert(h.replay(replayed.blob,interval(1)).verdict == "pass")
assert(not pcall(h.replay,legacy,function(tc)
    tc:integer(math.mininteger,wide)
    return tc:integer(math.mininteger,math.maxinteger) == 0
end))
local function collapsed(tc)
    local a = tc:integer(0,wide)
    local b = tc:integer(0,wide)
    return projection.compare(tc:integer(a,b,true),a) == 0
end
assert(h.replay(codec.encode({wide,wide,wide}),collapsed).verdict == "pass")
assert(not pcall(h.replay,codec.encode({wide,wide,0}),collapsed))
assert(not pcall(h.replay,codec.encode({math.mininteger,wide}),interval(1)))
assert(not pcall(run,42,1,interval(0)))
-- A full high byte needs a sign byte on output, including negative
-- powers of two immediately below a signed boundary.
for _, sign in ipairs({-1,1}) do
    local value = projection.map(sign,wide,0)
    for _ = 1,32 do
        value = projection.map(256,value,0)
        for offset = -1,1 do
            local n = projection.map(1,value,offset)
            local blob = codec.encode({n})
            assert(projection.compare(codec.decode(blob)[1],n) == 0)
            assert(h.replay(blob,function(tc)
                return projection.compare(tc:integer(n,n),n) == 0
            end).blob == blob)
        end
    end
end

-- libm round preserves integral odd values on both sides of zero.
for _, row in ipairs({
    {2^52,2^53-1,7750217655511015,5264156613385309,5591526835025817},
    {1-2^53,-2^52,-5203206093550357,-7657913506498475,-7199428719953709}
}) do
    local lo,hi = math.tointeger(row[1]),math.tointeger(row[2])
    local result = run(0,1,function(tc)
        local a,b = tc:integer(lo,hi),tc:integer(lo,hi)
        local x = tc:integer(math.min(a,b),math.max(a,b),true)
        assert(a == row[3] and b == row[4] and x == row[5])
        return x%2 == 1
    end)
    assert(result.status == "pass")
end
-- A replayed float can compare equal to the next integer but cannot replace it.
local adjacent = "AAMAAAACAQAAAAAA8D8ACgEAAAABAQE="
local function compare_slots(width, inverted)
    return h.replay(adjacent, function(tc)
        local x = tc:float{width=width}
        local n, tail = tc:integer(0, 9), tc:boolean()
        assert(tail and n == 1 and math.type(x) == "float")
        return (x == n) ~= inverted
    end)
end
assert(compare_slots(32, false).verdict == "pass")
assert(compare_slots(32, true).verdict == "fail")
assert(not pcall(h.replay, adjacent, function(tc) return tc:integer(0, 9) == 1 end))
assert(not pcall(h.replay, adjacent, function(tc)
    tc:float{width=32}
    return tc:float{width=32} == 1
end))
local wide = compare_slots(64, false)
assert(wide.verdict == "fail" and wide.blob == adjacent)
assert(compare_slots(64, true).verdict == "pass")
local replacement = h.replay(adjacent, function(tc)
    return not (tc:boolean(1) and tc:integer(0,9) == 1 and tc:boolean())
end)
assert(replacement.verdict == "fail" and replacement.nodes[1].was_forced)
local reread = h.replay(replacement.blob, function(tc)
    return tc:boolean() and tc:integer(0,9) == 1 and tc:boolean()
end)
assert(reread.verdict == "pass" and not reread.nodes[1].was_forced)

local function endpoint(blob, high, expected)
    local result = h.replay(blob, function(tc)
        local x = tc:float{width=32, hi=high}
        return string.pack("<d", x) ~= string.pack("<d", expected)
    end)
    assert(result.verdict == "fail" and result.blob == blob)
end
endpoint("AAEAAAAC/////////8c=", -0.0, -0.0)
endpoint("AAEAAAAC/////////8c=", -2^74, -2^74)
endpoint("AAEAAAAC/v///////8c=", -2^74, -2^76)

-- Self-hosted replay. A one-step change in either direction away from
-- zero survives in the raw choice and disappears at callback width 32.
assert(run(1584371, 128, function(tc)
    local n, tail = tc:integer(1, 127), tc:boolean()
    if tc:boolean() then n = -n end
    local bits = string.unpack("<i8", string.pack("<d", n)) + 1
    local x = string.unpack("<d", string.pack("<i8", bits))
    local blob = codec.encode({x, n, tail})
    local result = h.replay(blob, function(child)
        local y = child:float{width=32}
        return y == child:integer(-128,128) and child:boolean() == tail
    end)
    return result.verdict == "pass" and result.blob == blob and result.nodes[1].value == x
end).status == "pass")
-- F505. Two distinct raw values can consume two passing cases even
-- when the callback cannot distinguish them at binary32 precision.
local words = {0,0x050d2249,0x1bd2e83e,0x0266072b,0x1cf265eb,0x0366bad8,0x107dab54}
for budget = 1, 3 do
    local calls = 0
    local result = run(0, budget, function(tc)
        local x = tc:float{width=32, lo=1, hi=1+2^-23}
        local tail = tc:boolean()
        calls = calls+1
        local pos = calls + (budget == 1 and 1 or 0)
        local raw = string.unpack("<i8",string.pack("<d",tc.values[1]))
        assert(raw == 0x3ff0000000000000 + words[pos] and tail == (pos == 7))
        if x == 1 then return "reject" end
        return x == 1+2^-23
    end)
    assert(result.status == "pass" and calls == (budget == 1 and 2 or 2*budget+1))
end

local function suffix(limit)
    return function(tc)
        local x = tc:float{width=32, lo=1, hi=1+2^-23}
        local n, bit = tc:integer(0,100), tc:boolean()
        return x ~= 1 or not bit or n < limit
    end
end
local supported, message = pcall(h.check,{seed=0,cases=1,shrink=true},suffix(67))
assert(not supported and message:find("float shrinking unsupported",1,true))
local saved = run(0,1,suffix(67))
assert(saved.status == "fail" and saved.blob == "AAMAAAACSSINBQAA8D8ACgEAAABDAQE=")
assert(h.replay(saved.blob,suffix(67)).verdict == "fail")
assert(h.replay(saved.blob,suffix(68)).verdict == "pass")

-- Generate more cases with Lua itself, then recheck each actual tape.
for _, width in ipairs{32,64} do
    local function draw(tc)
        local x = tc:float{width=width,lo=-8,hi=8}
        return x, tc:boolean()
    end
    assert(run(1585491,256,function(tc)
        local x, bit = draw(tc)
        local blob = codec.encode(tc.values)
        local replay = h.replay(blob,function(child)
            local y, tail = draw(child)
            return string.pack("<d",x) == string.pack("<d",y) and bit == tail
        end)
        return x >= -8 and x <= 8 and replay.verdict == "pass" and replay.blob == blob
    end).status == "pass")
end
-- F507. A positive failure can grow in magnitude as its rank falls.
local function positive(interior)
    return function(tc)
        local x = tc:float{width=32,lo=0,hi=1}
        return x == 0 or (interior and x == 1)
    end
end
local unit = h.check({seed=0,cases=1,shrink=true},positive(false))
assert(unit.blob == "AAEAAAACAAAAAAAA8D8=")
assert(h.replay(unit.blob,positive(false)).verdict == "fail")
assert(h.replay(unit.blob,positive(true)).verdict == "pass")
local half = h.check({seed=0,cases=1,shrink=true},positive(true))
assert(half.blob == "AAEAAAACAAAAAAAA4D8=")
assert(h.replay(half.blob,positive(true)).verdict == "fail")

local function negative(signed)
    return function(tc)
        local x = tc:float{width=32,lo=-1,hi=0}
        return not (x < 0 or signed and 1/x < 0)
    end
end
local minus = h.check({seed=0,cases=2,shrink=true},negative(true))
assert(minus.blob == "AAEAAAACAAAAAAAAAIA=")
assert(h.replay(minus.blob,negative(false)).verdict == "pass")
assert(h.check({seed=0,cases=2,shrink=true},negative(false)).blob == "AAEAAAACAAAAAAAA8L8=")

-- F508. The middle failing candidate has a worse rank despite equal projection.
local trials = {}
local edge = 2^24
local collision = h.check({seed=0,cases=1,shrink=true,observe=function(tc)
    if tc.phase == "shrink" then trials[#trials+1] = tc end
end},function(tc)
    return tc:float{width=32,lo=edge,hi=edge+2} ~= edge
end)
assert(#trials == 3 and collision.blob == "AAEAAAACAAAAAAAAcEE=")
for i, trial in ipairs(trials) do
    assert(trial.values[1] == edge+i-1 and trial.accepted == (i == 1))
    assert(trial.verdict == (i == 3 and "pass" or "fail"))
end

-- Self-hosted variation of width and integer threshold with actual reduced tapes.
assert(run(1586699,64,function(tc)
    local width = tc:boolean() and 32 or 64
    local bound = tc:integer(0,64)
    local function at(limit)
        return function(child)
            return child:float{width=width,lo=bound,hi=bound+1} <= limit
        end
    end
    if bound == 0 then
        -- Seed zero draws a positive value below 1/8 on the unit interval.
        assert(h.check({seed=0,cases=1,shrink=true},at(0.125)).status == "pass")
    end
    local failure = h.check({seed=0,cases=1,shrink=true},at(bound))
    return failure.status == "fail" and failure.values[1] == bound+1
       and h.replay(failure.blob,at(bound)).verdict == "fail"
       and h.replay(failure.blob,at(bound+2)).verdict == "pass"
end).status == "pass")
local large, why = pcall(h.check,{seed=0,cases=1,shrink=true},function(tc)
    return tc:float{width=64,lo=2^53,hi=2^53} < 0
end)
assert(not large and why:find("large or nonfinite float shrinking unsupported",1,true))
print("Lua checks passed")
