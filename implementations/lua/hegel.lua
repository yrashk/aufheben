local floats = require "floats"
local projection = require "projection"
local stream = require "stream"
local recording = require "recording"
local shrink = require "shrink"
local list_shrink = require "list_shrink"
local float_shrink = require "float_shrink"
local overrun = {}
local H = {}
local Case = {}
Case.__index = Case

local function choice(tc, kind, constraints, draw, forced, dependent)
    local i = #tc.values + 1
    -- A shrink prefix has a strict slot budget, including forced markers.
    if tc.shrinking and i > #tc.saved then error(overrun, 0) end
    local x
    if forced ~= nil then
        -- A required continuation or terminal stop consumes its slot
        -- without consulting the saved value or drawing a random word.
        x = forced
    elseif tc.prefix and tc.prefix[i] ~= nil then
        x = tc.prefix[i]
        if kind == "integer" and (math.type(x) ~= "integer" or x < constraints.min_value or x > constraints.max_value) then
            x = math.min(constraints.max_value, math.max(0, constraints.min_value))
            if not dependent then
                if x < constraints.max_value then x = x+1
                elseif x > constraints.min_value then x = x-1 end
            end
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
    tc.nodes[i] = {type=kind, value=x, was_forced=forced ~= nil, constraints=constraints}
    return x
end

-- Keep each generator's distinct half-open choice ranges in invocation
-- order. Empty ranges participate in selection but cannot be copied.
function Case:_span(label, draw, ...)
    if self.saved then return draw(self, ...) end
    local group = self.labels[label]
    if not group then
        group = {seen={}}
        self.labels[label] = group
        self.groups[#self.groups+1] = group
    end
    local first = #self.nodes+1
    local value = draw(self, ...)
    local after = #self.nodes+1
    local key = first..":"..after
    if not group.seen[key] then
        group.seen[key] = true
        group[#group+1] = {first, after}
    end
    return value
end

function Case:integer(lo, hi, dependent)
    return self:_span("integer", self._integer, lo, hi, dependent)
end

function Case:_integer(lo, hi, dependent)
    return self:_span("primitive-integer", self._integer_choice, lo, hi, dependent)
end

function Case:_integer_choice(lo, hi, dependent)
    -- The random sampler and shrink ranks still require signed Lua words.
    if not self.saved or self.shrinking then
        assert(math.type(lo) == "integer" and math.type(hi) == "integer",
               "expected ordered integer bounds")
    end
    assert(projection.compare(lo,hi) <= 0, "expected ordered integer bounds")
    local x = choice(self, "integer", {min_value=lo, max_value=hi, shrink_towards=0},
        function() return stream.integer(self.rng, lo, hi) end, nil, dependent)
    assert(math.type(x) == "integer" or projection.tagged(x), "expected an integer choice")
    assert(projection.compare(lo,x) <= 0 and projection.compare(x,hi) <= 0, "invalid integer replay")
    return x
end

function Case:float(options)
    local constraints = floats.domain(options)
    local raw = choice(self, "float", constraints, function()
        return floats.sample(self.rng, options.width, constraints)
    end)
    return floats.project(raw, options.width, constraints)
end

function Case:boolean(p)
    return self:_span("boolean", self._boolean, p)
end

function Case:_boolean(p)
    return self:_span("primitive-boolean", self._boolean_choice, p)
end

function Case:_boolean_choice(p)
    if p == nil then p = 0.5 end
    assert(p >= 0 and p <= 1, "invalid probability")
    local forced
    if p == 0 or p == 1 then forced = p == 1 end
    local x = choice(self, "boolean", {p=p}, function()
        if not self.rng then return false end
        local w = stream.word(self.rng)
        if p < 0.5 then return w >= 0 and w < math.floor(p * 2^64) end
        return w >= 0 or w < math.floor((p-1) * 2^64)
    end, forced)
    assert(type(x) == "boolean", "invalid boolean replay")
    return x
end

function Case:list(minimum, maximum, element)
    assert(type(element) == "function", "expected an element callback")
    return self:_list(minimum, maximum, function(tc) return tc:_span(element, element) end)
end

function Case:_list(minimum, maximum, element)
    assert(math.type(minimum) == "integer" and math.type(maximum) == "integer"
        and minimum >= 0 and minimum <= maximum, "expected ordered nonnegative sizes")
    assert(type(element) == "function", "expected an element callback")
    local p = 1 - 1/(2 + math.min(math.max(minimum, 5), (maximum-minimum)/2))
    local threshold = math.max(1, math.min(255, math.floor(256*(1-p))))
    local function more(n)
        if minimum == maximum then return n < maximum end
        local forced
        if n < minimum then forced = true elseif n == maximum then forced = false end
        local value = choice(self, "boolean", {p=p}, function()
            return self.rng ~= nil and (stream.word(self.rng) & 255) >= threshold
        end, forced)
        assert(type(value) == "boolean", "invalid list continuation")
        return value
    end
    local first = #self.nodes == 0
    local values = {}
    while more(#values) do
        local value = element(self)
        assert(value ~= nil, "missing list element")
        values[#values+1] = value
    end
    if first then
        self.list_shape = {low=minimum, high=maximum, threshold=threshold, finish=#self.nodes}
    end
    return values
end

local function attempt(property, rng, saved, prefix, shrinking)
    local tc = setmetatable({rng=rng, saved=saved, prefix=prefix, values={}, nodes={}, groups={}, labels={}}, Case)
    local result
    if shrinking then
        tc.shrinking = true
        local ok, value = pcall(property, tc)
        if not ok then
            if value ~= overrun then error(value, 0) end
            tc.verdict, tc.draws = "interrupted", {}
            return tc
        end
        result = value
    else
        result = property(tc)
    end
    assert(type(result) == "boolean" or result == "reject", "return true, false or 'reject'")
    tc.verdict = result == "reject" and "reject" or result and "pass" or "fail"
    return tc
end

function H.replay(blob, property)
    local tc = attempt(property, nil, recording.decode(blob))
    tc.blob = recording.encode(tc.values)
    return tc
end

-- Mutate complete spans, including any markers belonging to nested lists.
local function mutate(tc, parent, seen, emit)
    local candidates = {}
    for _, group in ipairs(tc.groups) do
        if #group > 1 then
            table.sort(group, function(x,y)
                return x[1] < y[1] or (x[1] == y[1] and x[2] < y[2])
            end)
            candidates[#candidates+1] = group
        end
    end
    if #candidates == 0 then return end
    for _ = 1, 5 do
        local group = candidates[stream.index(parent, #candidates)]
        local i = stream.index(parent, #group)
        local j = stream.index(parent, #group-1)
        if j >= i then j = j+1 end
        local a,b = table.unpack(group[math.min(i,j)])
        local c,d = table.unpack(group[math.max(i,j)])
        if a == b or c == d then goto continue end
        local x, y = tc.nodes[a].constraints, tc.nodes[c].constraints
        if tc.nodes[a].type ~= tc.nodes[c].type or x.min_value ~= y.min_value
            or x.max_value ~= y.max_value or x.p ~= y.p
            or x.smallest_nonzero_magnitude ~= y.smallest_nonzero_magnitude
            or x.allow_nan ~= y.allow_nan or x.allow_infinity ~= y.allow_infinity then
            goto continue
        end
        local prefix = {}
        local function append(first, after)
            for k = first, after-1 do prefix[#prefix+1] = tc.values[k] end
        end
        if d <= b then
            append(1,c)
            append(a,#tc.values+1)
        else
            local first, after = a,b
            if stream.word(parent) >= 0 then first, after = c,d end
            append(1,a)
            append(first,after)
            append(b,c)
            append(first,after)
            append(d,#tc.values+1)
        end
        if not seen[recording.key(prefix)] then
            local result = emit(stream.spawn(parent), prefix)
            if result then return result end
        end
        ::continue::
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
        for _, node in ipairs(tc.nodes) do
            assert(node.type ~= "float" or #tc.nodes == 1, "multiple-choice float shrinking unsupported")
        end
        local function evaluate(tape)
            return attempt(property, nil, tape, nil, true)
        end
        for _ = 1, 5 do
            local check = evaluate(tc.values)
            observe(check, "unreported")
            assert(check.verdict == "fail", "unstable failure")
        end
        local best
        if #tc.nodes == 1 and tc.nodes[1].type == "integer" then
            best = {shrink.scalar(tc.nodes[1], function(value)
                local trial = evaluate({value})
                assert(#trial.nodes == 1 and trial.nodes[1].type == "integer", "changed draw shape")
                return trial
            end, observe)}
        elseif #tc.nodes == 1 and tc.nodes[1].type == "float" then
            best = float_shrink(tc.nodes[1], evaluate, observe)
        else
            best = list_shrink(tc, parent, evaluate, observe)
        end
        local final = H.replay(recording.encode(best), property)
        observe(final, "final")
        assert(final.verdict == "fail", "unstable failure")
        return final
    end
    local function emit(rng, prefix)
        index = index + 1
        local tc = attempt(property, rng, nil, prefix)
        seen[recording.key(tc.values)] = true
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
