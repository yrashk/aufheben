-- Fixed Huffman block for one V1 signed integer (at most 18 bytes).
-- Lazy match order follows Aufheben's short_deflate.py. See LICENSE.miniz.
local function match(data, i)
    local length, distance = 2, 0
    -- Offset zero is the end-of-chain sentinel. Prefer the nearest tie.
    for j = i-1, 2, -1 do
        local n = 0
        while i+n <= #data and data:byte(i+n) == data:byte(j+n) do n = n+1 end
        if n > length then length, distance = n, i-j end
    end
    return length, distance
end

return function(data)
    assert(#data <= 18)
    local out, buffer, used = {}, 0, 0
    local function put(x, width)
        buffer = buffer | (x << used)
        used = used + width
        while used >= 8 do
            out[#out+1] = string.char(buffer & 255)
            buffer, used = buffer >> 8, used-8
        end
    end
    local function code(x, width)
        for i = width-1, 0, -1 do put((x >> i) & 1, 1) end
    end
    put(3, 3)
    local i = 1
    while i <= #data do
        local n, d = match(data, i)
        if d == 0 or match(data, i+1) > n then
            local x = data:byte(i)
            if x < 144 then code(x+48, 8) else code(x+256, 9) end
            i = i+1
        else
            -- At most three zero bytes of length followed by eight value bytes.
            assert(n <= 11)
            code(n-2, 7)
            if n == 11 then put(0, 1) end
            if d <= 4 then
                code(d-1, 5)
            else
                local extra = d <= 8 and 1 or 2
                code(2*extra + ((d-1) >> extra), 5)
                put((d-1) & ((1 << extra)-1), extra)
            end
            i = i+n
        end
    end
    code(0, 7)
    if used > 0 then put(0, 8-used) end
    local a, b = 1, 0
    for j = 1, #data do
        a = (a + data:byte(j)) % 65521
        b = (b + a) % 65521
    end
    return "\x78\x9c"..table.concat(out)..string.pack(">I2I2", b, a)
end
