-- One list of nonnegative integer choices. Passes follow the Kotlin and
-- Java ports. Use fresh tapes for callbacks and immutable accepted vectors.
local stream = require "stream"
local key = require("recording").key
local integer = require "shrink"

local function copy(xs, n)
    return table.move(xs, 1, n or #xs, 1, {})
end

local function smaller(xs, best)
    if #xs ~= #best then return #xs < #best end
    for i, x in ipairs(xs) do
        if x ~= best[i] then return x < best[i] end
    end
    return false
end

local function numeric(x)
    if x == true then return 1 end
    return x or 0
end

local function targets(x)
    if x <= 1 then return {0} end
    return {0, x-1}
end

local function repeat_pass(current, pass)
    return function()
        local before
        repeat
            before = current()
            pass()
        until current() == before
    end
end

return function(tc, parent, evaluate, observe)
    local shape = tc.list_shape
    assert(shape and shape.finish == #tc.nodes, "expected one list")
    local low, high = shape.low, shape.high
    local fixed = low == high
    assert(not fixed or low == 2, "fixed list search requires a pair")
    local best, hi = {}, nil
    for i, node in ipairs(tc.nodes) do
        if fixed or i%2 == 0 then
            hi = hi or node.constraints.max_value
            assert(node.type == "integer" and node.constraints.min_value == 0
                and node.constraints.max_value == hi, "expected homogeneous nonnegative integers")
            best[#best+1] = node.value
        else
            assert(node.type == "boolean" and node.value == (i < #tc.nodes), "invalid list marker")
        end
    end
    assert(hi and hi <= math.maxinteger//2, "unsupported list search distance")
    local function tape(xs)
        if fixed then return copy(xs) end
        local slots = {}
        for i, x in ipairs(xs) do slots[2*i-1], slots[2*i] = true, x end
        slots[#slots+1] = false
        return slots
    end
    local function current() return best end
    local checkpoint, changed, improvements = best, {}, 0
    local seen, paths, partials = {[key(best)]=true}, {best}, {}
    local function attempt(xs, mode)
        if improvements >= 500 or #xs < low then return false end
        local better = smaller(xs, best)
        if not better and not mode then return false end
        local eligible = better and mode ~= "inspect"
        local id = key(xs)
        if seen[id] == nil or mode == "continue" then
            if mode == "probe" then stream.spawn(parent) end
            local trial = evaluate(tape(xs))
            if seen[id] == nil then paths[#paths+1] = xs end
            seen[id] = trial.verdict == "fail"
            observe(trial, "shrink", eligible and seen[id])
        end
        if not eligible or not seen[id] then return false end
        best, improvements = xs, improvements+1
        if #best ~= #checkpoint then changed = {}
        else
            for i, v in ipairs(best) do if checkpoint[i] ~= v then changed[i] = true end end
        end
        return true
    end

    local function replace(i, x, mode)
        if best[i] == x then return true end
        if x < 0 or x > hi then return false end
        local xs = copy(best)
        xs[i] = x
        return attempt(xs, mode)
    end

    local function offset()
        local base, active, limit = best, {}, hi
        for i in pairs(changed) do
            if base[i] > 0 then
                active[#active+1] = i
                limit = math.min(limit, base[i])
            end
        end
        if #active < 2 then return end
        integer.search(function(k)
            if k > limit then return false end
            local xs = copy(base)
            for _, i in ipairs(active) do xs[i] = xs[i]-k end
            return attempt(xs)
        end)
        checkpoint, changed = best, {}
    end

    local binary = repeat_pass(current, function()
        for i=1,#best do
            integer.minimize(function() return best[i] end, function(x)
                if not replace(i, x) then return false end
                offset()
                return true
            end, function(x) return replace(i, x) end)
        end
    end)

    local function group(indices)
        local function lower(x)
            if x < 0 then return false end
            local xs = copy(best)
            for _, i in ipairs(indices) do xs[i] = x end
            return attempt(xs)
        end
        lower(0)
        local i = indices[1]
        local base = best[i]
        integer.search(function(k) return lower(base >> k) end)
        for _, step in ipairs{2,1} do
            integer.search(function(k) return k <= best[i]//step and lower(best[i]-k*step) end)
        end
    end

    local function duplicates()
        if #best < 2 then return end
        attempt({})
        local old
        repeat
            old = best
            local visited = {}
            for _, x in ipairs(old) do
                if x > 0 and not visited[x] then
                    visited[x] = true
                    local indices = {}
                    for i, v in ipairs(old) do
                        if v == x then indices[#indices+1] = i end
                    end
                    if #indices >= 2 then group(indices) end
                    if #indices >= 3 and #indices <= 8 then
                        for skip=1,#indices do
                            local same = true
                            for _, i in ipairs(indices) do if best[i] ~= x then same = false end end
                            if not same then break end
                            local rest = copy(indices)
                            table.remove(rest, skip)
                            group(rest)
                        end
                    end
                end
            end
        until old == best
    end

    local function interrupted(slots)
        observe(evaluate(slots), "shrink", false)
    end

    -- Slot deletion can move flags into integer positions. A longer cached
    -- path covers its prefixes, but an equal interruption must run again.
    local function raw(slots)
        local xs = {}
        for i, slot in ipairs(slots) do
            local x = numeric(slot)
            if i%2 == 0 then xs[#xs+1] = x
            elseif #xs >= low and x == 0 then
                attempt(xs)
                return
            end
        end
        local more = #slots%2 == 1
        local function starts(path, prefix)
            for i, x in ipairs(prefix) do if path[i] ~= x then return false end end
            return true
        end
        for _, path in ipairs(paths) do
            if (not more or #path > #xs) and starts(path, xs) then return end
        end
        local prefix = tape(xs)
        prefix[#prefix] = more or nil
        for _, path in ipairs(partials) do
            if #path > #prefix and starts(path, prefix) then return end
        end
        partials[#partials+1] = prefix
        interrupted(prefix)
    end

    local delete_spans = repeat_pass(current, function()
        local k, previous = 0, 0
        while k < 2*#best do
            local i = k//2+1
            local xs = copy(best)
            table.remove(xs, i)
            if #xs >= low then attempt(xs)
            elseif previous ~= i then
                previous = i
                raw(tape(xs))
            end
            k = k+1
        end
    end)

    local function cut(slots, i, k)
        local xs = copy(slots, i-1)
        table.move(slots, i+k, #slots, i, xs)
        raw(xs)
        return xs
    end

    local function repeat_cuts(slots)
        local function forced(i) return i%2 == 1 and (i//2 < low or i//2 == high) end
        local cuts = {}
        for width=4,1,-1 do
            local last = {}
            for i=1,#slots-width+1 do
                local id = key(table.move(slots, i, i+width-1, 1, {}))
                local prev = last[id]
                last[id] = i
                if prev and i-prev >= 2 then
                    local same = true
                    for j=0,width-1 do
                        if forced(prev+j) ~= forced(i+j) then same = false end
                    end
                    if same then
                        cuts[prev] = cuts[prev] or {}
                        cuts[prev][i] = true
                    end
                end
            end
        end
        for i=#slots,1,-1 do
            if cuts[i] then
                for j=#slots,i+2,-1 do
                    if cuts[i][j] and j <= 2*#best+2 then cut(tape(best), i, j-i) end
                end
            end
        end
    end

    local function chunks()
        local slots = tape(best)
        local n = #slots
        for k=math.min(5,n-1),1,-1 do
            for i=1,n-k+1 do cut(slots, i, k) end
        end
        for k=math.min(8,n-1),1,-1 do
            for i=n-k,1,-1 do
                local shorter = cut(slots, i, k)
                if i > 1 and numeric(slots[i-1]) > 0 then
                    shorter[i-1] = numeric(slots[i-1])-1
                    raw(shorter)
                end
            end
        end
        repeat_cuts(slots)
        slots = tape(best)
        local k = #slots
        while k > 0 do
            local i = 1
            while i+k-1 <= #slots do
                if numeric(slots[i]) == 0 then i = i+1
                else
                    local forced = i+k-1 == #slots and #best == high
                    for j=1,2*low,2 do if i <= j and j < i+k then forced = true end end
                    if not forced then
                        local xs = copy(slots)
                        for j=i,i+k-1 do xs[j] = 0 end
                        raw(xs)
                    end
                    i = i+k
                end
            end
            k = k//2
        end
    end

    local function pair(i, a, j, b)
        local xs = copy(best)
        xs[i], xs[j] = a, b
        return attempt(xs)
    end

    local function extend(xs)
        local prefix = tape(xs)
        prefix[#prefix] = true
        for _=1,3 do raw(prefix) end
    end

    local function balance(i, j)
        local total = best[i]+best[j]
        if total <= hi and pair(i, 0, j, total) then return end
        local a, b = 0, best[i]
        while b-a > 1 do
            local mid = (a+b)//2
            local other = total-mid
            if other <= hi and pair(i, mid, j, other) then b = mid else a = mid end
        end
    end

    local transfer = repeat_pass(current, function()
        for gap=1,math.min(#best-1,7) do
            for i=#best-gap,1,-1 do balance(i, i+gap) end
        end
    end)

    local function bump(i, v, next_value)
        for _, k in ipairs{1,2,4} do
            local y = next_value+k
            if y <= hi and pair(i,v,i+1,y) then return end
        end
        local k = 1
        while k <= hi and k <= 128 do
            pair(i,v,i+1,k-1)
            pair(i,v,i+1,k)
            k = k*2
        end
        pair(i,v,i+1,hi)
    end

    local function coordinated()
        local n = #best
        for i=1,n do
            for j=i+1,math.min(n,i+3) do
                local x, y = best[i], best[j]
                integer.search(function(k) return k <= math.min(x,y) and pair(i,x-k,j,y-k) end)
            end
        end
        if fixed then
            local next_value = best[2]
            if best[1] > 0 then
                for _, v in ipairs(targets(best[1])) do
                    pair(1,v,2,next_value)
                    bump(1,v,next_value)
                end
            end
            return
        end
        if n < high and attempt(copy(best,n-1)) then return end
        for i=1,n do
            if attempt(copy(best,i-1)) then return end
            if best[i] > 0 then
                for _, v in ipairs(targets(best[i])) do
                    local xs = copy(best)
                    xs[i] = v
                    attempt(xs)
                    if attempt(copy(xs,i)) and #best < n then return end
                    if i == n and n < high then extend(xs) end
                end
            end
        end
        for i=1,n-1 do
            if best[i] > 0 then
                local next_value = best[i+1]
                for _, v in ipairs(targets(best[i])) do bump(i,v,next_value) end
            end
        end
        for i=1,n-1 do
            if best[i] > 0 or i+1 == n then
                for _, v in ipairs(targets(best[i])) do
                    local xs = copy(best,i+1)
                    xs[i] = v
                    if i+1 < n then
                        if attempt(xs) then return end
                    elseif n < high then extend(xs) end
                end
            end
        end
    end

    local function lower_together()
        if #best == 0 then return end
        if #best > 1 then
            local total = 0
            for _, x in ipairs(best) do
                if fixed or x > hi-total then coordinated(); return end
                total = total+x
            end
            if #best < high then attempt(copy(best,#best-1)) end
        end
        local k = 1
        while k < #best do attempt(copy(best,k)); k = k+1 end
        for _, v in ipairs(targets(best[#best])) do
            local xs = copy(best)
            xs[#xs] = v
            attempt(xs)
            if #best < high then extend(xs) end
        end
    end

    local bisect = repeat_pass(current, function()
        for i=1,#best do
            local a, b = 0, best[i]
            while b-a > 1 do
                local mid = (a+b)//2
                if replace(i,mid) then b = mid else a = mid end
            end
        end
    end)

    local function probe()
        for i=1,#best do
            replace(i,best[i]+1,"probe")
            replace(i,hi,"probe")
        end
        if #best > 0 and #best < high then
            local child, xs = stream.spawn(parent), copy(best)
            while true do
                xs[#xs+1] = stream.integer(child,0,hi)
                if #xs == high or (stream.word(child) & 255) < shape.threshold then
                    attempt(xs,"continue")
                    break
                end
                if #xs == #best+8 then
                    local prefix = tape(xs)
                    prefix[#prefix] = true
                    interrupted(prefix)
                    break
                end
            end
        end
        for i=1,#best do
            for d=1,5 do
                replace(i,best[i]+d,"inspect")
                replace(i,best[i]-d,"inspect")
            end
        end
    end

    local function simplify()
        if low > 0 then
            local xs = {}
            for i=1,low do xs[i] = 0 end
            attempt(xs)
        end
        local old
        repeat
            old = best
            for i=1,#best do replace(i,0) end
        until fixed or old == best
    end

    local function delete_slots()
        if fixed then
            for i=1,2 do replace(i,0) end
            for _, xs in ipairs(paths) do if xs[1] == best[2] then return end end
            if improvements < 500 then
                for _=1,2 do interrupted({best[2]}) end
            end
        elseif #best > 1 then chunks() end
    end

    for i=1,#best do if best[i] <= 10 then replace(i,0,"inspect") end end
    if fixed then attempt({0,0}) end
    local function sort()
        if #best > 1 then
            local xs = copy(best)
            table.sort(xs)
            attempt(xs)
        end
    end
    local passes = {duplicates, simplify, sort, delete_slots, binary, bisect,
                    offset, transfer, lower_together, probe}
    if not fixed then table.insert(passes, 1, delete_spans) end
    while true do
        local shorter, changed_values, idle = {}, {}, {}
        for _, pass in ipairs(passes) do
            local old = best
            pass()
            table.insert(#best < #old and shorter or old ~= best and changed_values or idle, pass)
        end
        if #shorter+#changed_values == 0 then return tape(best) end
        for _, pass in ipairs(changed_values) do table.insert(shorter,pass) end
        for _, pass in ipairs(idle) do table.insert(shorter,pass) end
        passes = shorter
    end
end
