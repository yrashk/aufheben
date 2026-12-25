local floats = require "floats"
local h = require "hegel"
local json = require "dkjson"
local projection = require "projection"

local function label(p)
    if p.kind == "weighted" then return "boolean" end
    if p.kind == "sequence" then return "sequence("..label(p.element)..")" end
    if p.parts then
        local names = {}
        for i, part in ipairs(p.parts) do names[i] = label(part) end
        return p.kind.."("..table.concat(names,",")..")"
    end
    return p.kind
end

local draw
local function generate(tc, p)
    local k = p.kind
    if k == "float" then
        return {"f64", string.format("%016x", floats.bits(tc:float(p)))}
    end
    if k == "integer" then return tc:_integer(p.lo, p.hi) end
    if k == "boolean" then return tc:_boolean() end
    if k == "weighted" then return tc:_boolean(p.p) end
    if k == "constant" then return p.value end
    if k == "sample" then
        local i = tc:_integer(0,#p.values-1)
        return p.values[1+i]
    end
    if k == "affine" then return projection.map(p.scale, tc:integer(p.lo,p.hi), p.offset) end
    if k == "branch" then return draw(tc, p.parts[1+tc:_integer(0,#p.parts-1)]) end
    if k == "sequence" then
        return tc:_list(p.minimum, p.maximum, function(child) return draw(child, p.element) end)
    end
    if k == "tuple" then
        local xs = {}
        for i, part in ipairs(p.parts) do xs[i] = draw(tc, part) end
        return xs
    end
    error("unsupported generator")
end

draw = function(tc, p)
    return tc:_span(label(p), generate, p)
end

local function compare(a, b)
    if type(a) == "table" and a[1] == "f64" then
        a = string.unpack(">d", string.pack(">i8", tonumber(a[2], 16)))
    end
    if a ~= a then return a end
    if type(a) == "table" and not projection.tagged(a) then
        for i = 1, math.min(#a, #b) do
            local order = compare(a[i], b[i])
            if order ~= 0 then return order end
        end
        return #a - #b
    end
    if type(a) == "boolean" then a = a and 1 or 0 end
    if type(b) == "boolean" then b = b and 1 or 0 end
    if projection.tagged(a) and math.type(b) == "float" then
        -- Reuse the exact float/integer comparison without rounding the draw.
        return -compare(b, a)
    end
    if math.type(a) == "float" and projection.tagged(b) then
        -- Above the signed integer range every finite double is integral.
        -- Compare decimal digits without rounding the threshold to a double.
        if math.abs(a) < 2^63 then return b[2]:sub(1,1) == "-" and 1 or -1 end
        if math.abs(a) == math.huge then return a end
        a = {"integer", string.format("%.0f", a)}
    end
    if projection.tagged(a) or projection.tagged(b) then return projection.compare(a,b) end
    if a == b then return 0 end
    return a < b and -1 or 1
end

local function outside(x, p)
    return not (compare(x, p.fail_at) >= 0) or
        (p.fail_through ~= nil and not (compare(x, p.fail_through) <= 0))
end

local function parse_seed(seed)
    if math.type(seed) == "integer" and seed >= 0 then return seed end
    assert(type(seed) == "table" and seed[1] == "integer", "invalid seed")
    local digits, value = seed[2], 0
    assert(digits:match("^[1-9]%d*$") and (#digits < 20 or
        (#digits == 20 and digits <= "18446744073709551615")), "invalid seed")
    for digit in digits:gmatch(".") do value = 10*value + tonumber(digit) end
    assert(value < 0, "noncanonical seed")
    return value
end

-- Reconstruct the mathematical total before applying either filter.
-- Each signed overflow contributes one signed multiple of 2^64.
local function list_verdict(p, values)
    local sum, carry = 0, 0
    for _, value in ipairs(values) do
        if projection.tagged(value) or projection.tagged(sum) then
            sum = projection.map(1, value, sum)
        else
            local next_sum = sum + value
            if value > 0 and next_sum < sum then carry = carry+1 end
            if value < 0 and next_sum > sum then carry = carry-1 end
            sum = next_sum
        end
    end
    if carry ~= 0 then sum = projection.map({"integer","18446744073709551616"}, carry, sum) end
    if (p.even_only and not projection.divisible(sum, 2)) or
        (p.multiple_of and not projection.divisible(sum, p.multiple_of)) then return "reject" end
    return not p.fail_at or compare(sum, p.fail_at) < 0 or
        (p.fail_through ~= nil and compare(sum, p.fail_through) > 0)
end

local function run(request)
    local p, trace = request.program, {}
    if type(p.lo) == "table" and p.lo[1] == "integer" and p.lo[2] == "-9223372036854775808" then
        p.lo = math.mininteger
    end
    local replay = request.op == "replay"
    assert(replay or (request.op or "run") == "run", "unsupported operation")
    local function property(tc)
        local x
        if p.kind == "float" then
            x = tc:float(p)
            tc.draws = {{"f64", string.format("%016x", floats.bits(x))}}
            if not p.fail_at then return not replay end
            return outside(x, p)
        elseif p.kind == "list" then
            local values = tc:_list(p.minimum, p.maximum, function(child)
                return child:integer(p.lo, p.hi)
            end)
            tc.draws = {values}
            return list_verdict(p, values)
        elseif p.kind == "dependent" then
            local a, b = tc:integer(p.lo,p.hi), tc:integer(p.lo,p.hi)
            local lo, hi = a,b
            if compare(lo,hi) > 0 then lo,hi = hi,lo end
            x = tc:integer(lo,hi,true)
            tc.draws = {a,b,x}
        elseif p.kind == "counted" or p.kind == "counted-sum" then
            assert(0 <= p.lo and p.hi <= 10000, "unsupported count range")
            local n = tc:integer(p.lo,p.hi)
            tc.draws = {n}
            local total = 0
            for i = 1, n do
                local value = tc:integer(p.sized and 0 or p.lo,
                    p.sized and (p.hi // n) or p.hi)
                total = total + value
                tc.draws[i+1] = value
            end
            x = p.kind == "counted" and n or total
        else
            x = draw(tc,p)
            tc.draws = {x}
        end
        if replay and p.kind == "tuple" then
            if not p.fail_at then return false end
            return outside(x, p)
        end
        if p.kind == "affine" or p.kind == "dependent" or p.kind == "integer" then
            if (p.even_only and not projection.divisible(x, 2)) or
                (p.multiple_of and not projection.divisible(x, p.multiple_of)) then
                return "reject"
            end
            return not p.fail_at or compare(x, p.fail_at) < 0 or
                (p.fail_through ~= nil and not (compare(x, p.fail_through) <= 0))
        end
        if type(x) == "boolean" then x = x and 1 or 0 end
        if (p.even_only and x%2 ~= 0) or (p.multiple_of and x%p.multiple_of ~= 0) then
            return "reject"
        end
        return not (p.fail_at and x >= p.fail_at and (not p.fail_through or x <= p.fail_through))
    end
    local function event(tc)
        local nodes = {}
        for i, node in ipairs(tc.nodes) do
            nodes[i] = {type=node.type, constraints=node.constraints, value=node.value, was_forced=node.was_forced}
            if node.type == "integer" then node.constraints.weights = json.null end
        end
        return {draws=tc.draws, choice_nodes=tc.phase == "unreported" and json.null or nodes,
                verdict=tc.verdict, accepted=tc.accepted, phase=replay and "final" or tc.phase}
    end
    if replay then
        local tc = h.replay(request.blob, property)
        assert(tc.verdict == "fail" or (p.fail_at and tc.verdict == "pass")
            or (request.observe_rejection == true and tc.verdict == "reject"), "did not reproduce")
        return {event=event(tc), blob=tc.blob}
    end
    local searchable = p.kind == "float" or p.kind == "integer" or p.kind == "affine" or p.kind == "list"
    local result = h.check({
        shrink=searchable and p.shrink ~= false,
        seed=parse_seed(request.seed), cases=request.budget, suppress_filter=p.suppress_filter,
        observe=function(tc) trace[#trace+1] = event(tc) end
    }, property)
    if result.status == "fail" then
        if p.kind == "counted-sum" and p.shrink == false then
            -- Confirm the first failure on a decoded tape before the final callback.
            for i = 1, 5 do
                local tc = h.replay(result.blob, property)
                assert(tc.verdict == "fail" and tc.blob == result.blob, "unstable total")
                tc.phase = i == 5 and "final" or "unreported"
                trace[#trace+1] = event(tc)
            end
        else
            assert(searchable and p.shrink ~= false, "shrink trace unsupported")
        end
        result = {status="fail", draws=trace[#trace].draws, blob=result.blob}
    end
    return {trace=trace, result=result}
end

-- Larger magnitudes are already tagged. The signed minimum also needs a tag.
local function encode(x)
    if math.type(x) == "integer" and x == math.mininteger then return {"integer", tostring(x)} end
    if type(x) == "table" and x ~= json.null then
        for k, v in pairs(x) do x[k] = encode(v) end
    end
    return x
end

return function(request) return encode(run(request)) end
