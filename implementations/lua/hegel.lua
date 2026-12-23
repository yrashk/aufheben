local stream = require "stream"
local recording = require "recording"
local shrink = require "shrink"
local H = {}
local Case = {}
Case.__index = Case

local function choice(tc, kind, constraints, draw)
    local i = #tc.values + 1
    local x
    if tc.prefix and tc.prefix[i] ~= nil then
        x = tc.prefix[i]
        if kind == "integer" and (math.type(x) ~= "integer" or x < constraints.min_value or x > constraints.max_value) then
            x = math.min(constraints.max_value, math.max(0, constraints.min_value))
        elseif kind == "boolean" then
            x = constraints.p == 1 or (constraints.p ~= 0 and x ~= false)
        end
    elseif tc.saved then
        x = tc.saved[i]
        assert(x ~= nil, "recording exhausted")
    else
        x = draw()
    end
    tc.values[i] = x
    tc.nodes[i] = {type=kind, value=x, was_forced=false, constraints=constraints}
    return x
end

function Case:integer(lo, hi)
    assert(math.type(lo) == "integer" and math.type(hi) == "integer" and lo <= hi,
           "expected ordered integer bounds")
    local x = choice(self, "integer", {min_value=lo, max_value=hi, shrink_towards=0},
        function() return stream.integer(self.rng, lo, hi) end)
    assert(math.type(x) == "integer" and lo <= x and x <= hi, "invalid integer replay")
    return x
end

function Case:boolean(p)
    if p == nil then p = 0.5 end
    assert(p >= 0 and p <= 1, "invalid probability")
    local x = choice(self, "boolean", {p=p}, function()
        if p == 0 or p == 1 then return p == 1 end
        if not self.rng then return false end
        local w = stream.word(self.rng)
        if p < 0.5 then return w >= 0 and w < math.floor(p * 2^64) end
        return w >= 0 or w < math.floor((p-1) * 2^64)
    end)
    assert(type(x) == "boolean" and (p ~= 0 or not x) and (p ~= 1 or x), "invalid boolean replay")
    self.nodes[#self.nodes].was_forced = p == 0 or p == 1
    return x
end

local function attempt(property, rng, saved, prefix)
    local tc = setmetatable({rng=rng, saved=saved, prefix=prefix, values={}, nodes={}}, Case)
    local result = property(tc)
    assert(type(result) == "boolean" or result == "reject", "return true, false or 'reject'")
    tc.verdict = result == "reject" and "reject" or result and "pass" or "fail"
    return tc
end

function H.replay(blob, property)
    local tc = attempt(property, nil, recording.decode(blob))
    tc.blob = recording.encode(tc.values)
    return tc
end

-- Try copying a choice between equal domains. The generator can consume
-- a shorter prefix or extend it if a copied count changes the length.
local function mutate(tc, parent, seen, emit)
    local groups, labels = {}, {}
    local function add(label, i)
        if not labels[label] then
            labels[label] = {}
            groups[#groups+1] = labels[label]
        end
        table.insert(labels[label], i)
    end
    for i, node in ipairs(tc.nodes) do
        add(node.label or node.type, i)
        add("primitive-"..node.type, i)
    end
    local candidates = {}
    for _, group in ipairs(groups) do
        if #group > 1 then candidates[#candidates+1] = group end
    end
    if #candidates == 0 then return end
    for _ = 1, 5 do
        local group = candidates[stream.index(parent, #candidates)]
        local i = stream.index(parent, #group)
        local j = stream.index(parent, #group-1)
        if j >= i then j = j+1 end
        local a,b = group[math.min(i,j)], group[math.max(i,j)]
        local c,d = tc.nodes[a].constraints, tc.nodes[b].constraints
        if c.min_value == d.min_value and c.max_value == d.max_value and c.p == d.p then
            local k = stream.word(parent) < 0 and a or b
            local prefix = {table.unpack(tc.values)}
            prefix[a], prefix[b] = tc.values[k], tc.values[k]
            if not seen[recording.encode(prefix)] then
                local result = emit(stream.spawn(parent), prefix)
                if result then return result end
            end
        end
    end
end

function H.check(options, property)
    local count, parent = options.cases or 100, stream.new(options.seed or 0)
    assert(math.type(count) == "integer" and count > 0, "invalid case count")
    local passed, rejected, index, seen = 0, 0, 0, {}
    local function observe(tc, phase, accepted)
        tc.phase, tc.accepted = phase, accepted
        if options.observe then options.observe(tc) end
    end
    local function reduce(tc)
        assert(#tc.nodes == 1 and tc.nodes[1].type == "integer", "expected one integer for shrinking")
        local node = tc.nodes[1]
        local function evaluate(value)
            local trial = attempt(property, nil, {value})
            assert(#trial.nodes == 1 and trial.nodes[1].type == "integer", "changed draw shape")
            return trial
        end
        for _ = 1, 5 do
            local check = evaluate(node.value)
            observe(check, "unreported")
            assert(check.verdict == "fail", "unstable failure")
        end
        local best = shrink(node, evaluate, observe)
        local final = H.replay(recording.encode({best}), property)
        observe(final, "final")
        assert(final.verdict == "fail", "unstable failure")
        return final
    end
    local function emit(rng, prefix)
        index = index + 1
        local tc = attempt(property, rng, nil, prefix)
        seen[recording.encode(tc.values)] = true
        observe(tc, "generate")
        if tc.verdict == "fail" then
            if options.shrink then tc = reduce(tc) end
            return {status="fail", index=index, values=tc.values, blob=recording.encode(tc.values)}
        elseif tc.verdict == "reject" then
            rejected = rejected + 1
            if passed < 10 and rejected >= 50 and not options.suppress_filter then
                return {status="health_check", check="filter_too_much"}
            end
            if rejected > 458 + 100*passed then
                return {status=passed == 0 and "unsatisfiable" or "pass"}
            end
        else
            passed = passed + 1
        end
        if #tc.nodes == 0 or passed >= count then return {status="pass"} end
        if rng and not prefix and passed >= 10 and tc.verdict == "pass" then
            return mutate(tc, parent, seen, emit)
        end
    end
    local result
    if count > 1 then result = emit(nil) end
    while not result do result = emit(stream.spawn(parent)) end
    return result
end
return H
