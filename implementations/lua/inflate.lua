-- Read one RFC 1950 stream. V1 permits bytes after its Adler-32 checksum.
local function decoder(lengths, maxbits, allow_single)
    local counts, by_length, code = {}, {}, 0
    for _, n in ipairs(lengths) do
        if n > 0 then counts[n] = (counts[n] or 0) + 1 end
    end
    -- Assign canonical codes in symbol order, separately at each width.
    local next_code = {}
    for n = 1, maxbits do
        next_code[n], by_length[n] = code, {}
        code = code + (counts[n] or 0)
        assert(code <= 1 << n, "oversubscribed codes")
        code = code << 1
    end
    assert(code == 2 << maxbits or (allow_single and counts[1] == 1 and
           code == 1 << maxbits), "incomplete codes")
    for i, n in ipairs(lengths) do
        if n > 0 then
            by_length[n][next_code[n]] = i - 1
            next_code[n] = next_code[n] + 1
        end
    end
    return function(bits)
        local value = 0
        for n = 1, maxbits do
            value = 2 * value + bits(1)
            local symbol = by_length[n][value]
            if symbol then return symbol end
        end
        error("invalid Huffman code")
    end
end

local fixed, distances = {}, {}
for i = 0, 287 do
    fixed[i+1] = i < 144 and 8 or i < 256 and 9 or i < 280 and 7 or 8
end
for i = 1, 32 do distances[i] = 5 end
local literal, distance = decoder(fixed, 9), decoder(distances, 5)

local function dynamic(bits)
    local nl, nd, nc = bits(5)+257, bits(5)+1, bits(4)+4
    assert(nl <= 286 and nd <= 30, "reserved symbol")
    local order = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15}
    local widths = {}
    for i, k in ipairs(order) do widths[k+1] = i <= nc and bits(3) or 0 end
    local read = decoder(widths, 7)
    local sizes = {}
    while #sizes < nl+nd do
        local n, count = read(bits), 1
        if n == 16 then
            n, count = assert(sizes[#sizes], "missing previous length"), bits(2)+3
        elseif n == 17 then
            n, count = 0, bits(3)+3
        elseif n == 18 then
            n, count = 0, bits(7)+11
        end
        assert(#sizes + count <= nl+nd, "too many lengths")
        for _ = 1, count do sizes[#sizes+1] = n end
    end
    assert(sizes[257] ~= 0, "missing end of block")
    local lit = decoder({table.unpack(sizes, 1, nl)}, 15, true)
    if nd == 1 and sizes[nl+1] == 0 then
        return lit, function() error("missing distance tree") end
    end
    return lit, decoder({table.unpack(sizes, nl+1)}, 15, true)
end

local lengths = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258}
return function(data)
    local cmf, flags = data:byte(1,2)
    assert(cmf & 15 == 8 and cmf < 128 and flags & 32 == 0 and
           (cmf*256 + flags) % 31 == 0, "invalid zlib header")
    local pos, buffer, available = 3, 0, 0
    local function bits(n)
        while available < n do
            buffer = buffer | (assert(data:byte(pos), "short stream") << available)
            pos, available = pos+1, available+8
        end
        local value = buffer & ((1 << n)-1)
        buffer, available = buffer >> n, available-n
        return value
    end
    local out, a, b = {}, 1, 0
    local function put(v)
        assert(#out < 1024*1024, "recording too large")
        out[#out+1] = string.char(v)
        a = (a + v) % 65521
        b = (b + a) % 65521
    end
    repeat
        local last, kind = bits(1), bits(2)
        assert(kind ~= 3, "reserved block")
        if kind == 0 then
            bits(available)
            local n = bits(16)
            assert(n + bits(16) == 65535, "bad stored length")
            for _ = 1, n do put(bits(8)) end
        else
            local lit, dist = literal, distance
            if kind == 2 then lit, dist = dynamic(bits) end
            while true do
                local symbol = lit(bits)
                if symbol == 256 then break end
                if symbol < 256 then
                    put(symbol)
                else
                    local n = assert(lengths[symbol-256], "reserved length")
                    if symbol >= 265 and symbol < 285 then n = n + bits((symbol-261)//4) end
                    local d = dist(bits)
                    assert(d < 30, "reserved distance")
                    local extra = d//2-1
                    local back = d < 4 and d+1 or ((2 + (d & 1)) << extra) + bits(extra) + 1
                    assert(back <= #out and back <= 256 << (cmf >> 4), "invalid distance")
                    -- A match can overlap its own output.
                    for _ = 1, n do put(out[#out-back+1]:byte()) end
                end
            end
        end
    until last == 1
    assert(string.unpack(">I4", data, pos) == (b << 16 | a), "bad checksum")
    return table.concat(out)
end
