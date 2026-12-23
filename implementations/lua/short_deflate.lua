-- Single-block V1 compression. Match order and Huffman ties follow the
-- Aufheben Python model of miniz_oxide 0.8.9. See LICENSE.miniz.
local lengths = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258}
local distances = {1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145}
local order = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15}

local function index(bases, value)
    for i = #bases, 1, -1 do
        if value >= bases[i] then return i-1 end
    end
end

local function tokens(data)
    local prior, heads, items = {}, {}, {}
    -- Offset zero is the end-of-chain sentinel.
    for i = 2, #data-2 do
        local a,b,c = data:byte(i,i+2)
        local key = ((a << 10) ~ (b << 5) ~ c) & 32767
        prior[i], heads[key] = heads[key], i
    end
    local function match(i, length)
        local limit = math.min(258, #data-i+1)
        local j, distance = i, nil
        if limit <= length then return length end
        for _ = 1, length < 32 and 43 or 11 do
            -- A matching two-byte suffix consumes the rest of a probe group.
            for _ = 1, 3 do
                j = prior[j]
                if not j then return length, distance end
                if data:sub(i+length-1,i+length) == data:sub(j+length-1,j+length) then
                    local n = 0
                    while n < limit and data:byte(i+n) == data:byte(j+n) do n = n+1 end
                    if n > length then length, distance = n, i-j end
                    if n == limit then return length, distance end
                    break
                end
            end
        end
        return length, distance
    end
    local i = 1
    while i <= #data do
        local n, d = match(i, 2)
        while d and n < 128 do
            local longer, offset = match(i+1, n)
            if not offset then break end
            items[#items+1] = {data:byte(i)}
            i, n, d = i+1, longer, offset
        end
        if d then
            items[#items+1] = {257+index(lengths,n), index(distances,d), n, d}
            i = i+n
        else
            items[#items+1] = {data:byte(i)}
            i = i+1
        end
    end
    items[#items+1] = {256}
    return items
end

local function lighter(a,b)
    return a.weight < b.weight or (a.weight == b.weight and a.id < b.id)
end

-- Merge two ordered queues, with leaves before branches on ties.
local function widths(items, field, size, limit)
    local freq, leaves, branches, result = {}, {}, {}, {}
    for _, item in ipairs(items) do
        local v = item[field]
        if v then
            freq[v] = (freq[v] or 0)+1
            size = math.max(size, v+1)
        end
    end
    for i = 0, size-1 do
        result[i+1] = 0
        if freq[i] then leaves[#leaves+1] = {id=i, weight=freq[i]} end
    end
    if #leaves == 0 then return result end
    table.sort(leaves, lighter)
    local i,j = 1,1
    local function pop()
        if leaves[i] and (not branches[j] or lighter(leaves[i], branches[j])) then
            i = i+1
            return leaves[i-1]
        end
        j = j+1
        return branches[j-1]
    end
    for k = 1, #leaves-1 do
        local a,b = pop(),pop()
        branches[k] = {id=size+k, weight=a.weight+b.weight, a=a, b=b}
    end
    local counts, slots = {}, 0
    for k = 1, limit do counts[k] = 0 end
    local function assign(node, depth)
        if node.a then
            assign(node.a, depth+1)
            assign(node.b, depth+1)
        else
            local w = math.max(1,math.min(depth,limit))
            result[node.id+1] = w
            counts[w] = counts[w]+1
            slots = slots + (1 << (limit-w))
        end
    end
    assign(pop(),0)
    if slots > 1 << limit then
        -- Rebalance an overfull last level and give frequent leaves short codes.
        for _ = 1, slots-(1 << limit) do
            local k = limit-1
            while counts[k] == 0 do k = k-1 end
            counts[limit] = counts[limit]-1
            counts[k], counts[k+1] = counts[k]-1, counts[k+1]+2
        end
        local k = #leaves
        for w = 1, limit do
            for _ = 1, counts[w] do
                result[leaves[k].id+1] = w
                k = k-1
            end
        end
    end
    return result
end

local function codes(sizes)
    local result, code = {}, 0
    for width = 1, 15 do
        for i, w in ipairs(sizes) do
            if w == width then
                local reversed = 0
                for bit = 0, w-1 do reversed = (reversed << 1) | ((code >> bit) & 1) end
                result[i-1] = {reversed,w}
                code = code+1
            end
        end
        code = code << 1
    end
    return result
end

local function dynamic(items, put)
    local lit = widths(items,1,257,15)
    local dist = widths(items,2,1,15)
    local all, runs = {table.unpack(lit)}, {}
    for _, w in ipairs(dist) do all[#all+1] = w end
    local i = 1
    while i <= #all do
        local w, start = all[i], i
        repeat i = i+1 until all[i] ~= w
        local n = i-start
        if w ~= 0 then runs[#runs+1] = {w,0,0}; n = n-1 end
        while n >= 3 do
            local k = math.min(n,w == 0 and 138 or 6)
            runs[#runs+1] = w ~= 0 and {16,k-3,2} or k <= 10 and {17,k-3,3} or {18,k-11,7}
            n = n-k
        end
        for _ = 1,n do runs[#runs+1] = {w,0,0} end
    end
    local sizes = widths(runs,1,19,7)
    local lookup, count = codes(sizes), #order
    while count > 4 and sizes[order[count]+1] == 0 do count = count-1 end
    put(5,3)
    put(#lit-257,5)
    put(#dist-1,5)
    put(count-4,4)
    for k = 1,count do put(sizes[order[k]+1],3) end
    for _, run in ipairs(runs) do
        put(table.unpack(lookup[run[1]]))
        put(run[2],run[3])
    end
    return codes(lit), codes(dist)
end

local fixed, distance = {}, {}
for i = 0,287 do fixed[i+1] = i < 144 and 8 or i < 256 and 9 or i < 280 and 7 or 8 end
for i = 1,32 do distance[i] = 5 end
local fixed_lit, fixed_dist = codes(fixed), codes(distance)

return function(data)
    assert(#data <= 8192)
    local out, buffer, used = {}, 0, 0
    local function put(x, width)
        buffer = buffer | (x << used)
        used = used + width
        while used >= 8 do
            out[#out+1] = string.char(buffer & 255)
            buffer, used = buffer >> 8, used-8
        end
    end
    local items = tokens(data)
    local lit, dist = fixed_lit, fixed_dist
    if #data < 48 then put(3,3) else lit, dist = dynamic(items, put) end
    for _, item in ipairs(items) do
        local v, j, n, d = table.unpack(item)
        put(table.unpack(lit[v]))
        if d then
            local k = v-257
            put(n-lengths[k+1], k == 28 and 0 or math.max(0,k//4-1))
            put(table.unpack(dist[j]))
            put(d-distances[j+1], math.max(0,j//2-1))
        end
    end
    if used > 0 then put(0, 8-used) end
    local a, b = 1, 0
    for j = 1, #data do
        a = (a + data:byte(j)) % 65521
        b = (b + a) % 65521
    end
    return "\x78\x9c"..table.concat(out)..string.pack(">I2I2", b, a)
end
