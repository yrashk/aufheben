-- Read raw or compressed V1 tapes. Write canonical raw choices.
local inflate = require "inflate"
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function base64(bytes)
    local out = {}
    for i = 1, #bytes, 3 do
        local a, b, c = bytes:byte(i, i+2)
        local x = (a << 16) | ((b or 0) << 8) | (c or 0)
        for j = 0, 3 do
            local n = 1 + ((x >> (18 - 6*j)) & 63)
            out[#out+1] = i+j-1 > #bytes and "=" or alphabet:sub(n, n)
        end
    end
    return table.concat(out)
end

local function unbase64(s)
    local out, bits, buffer = {}, 0, 0
    for i = 1, #s do
        local c = s:sub(i,i)
        if c == "=" then break end
        local v = assert(alphabet:find(c, 1, true), "invalid character")
        buffer, bits = (buffer << 6) | (v-1), bits+6
        if bits >= 8 then
            bits = bits-8
            out[#out+1] = string.char((buffer >> bits) & 255)
        end
    end
    local data = table.concat(out)
    assert(base64(data) == s, "invalid recording")
    return data
end

local function encode(values)
    local out = {string.pack("<BI4", 0, #values)}
    for _, x in ipairs(values) do
        if type(x) == "boolean" then
            out[#out+1] = string.char(1, x and 1 or 0)
        else
            local n, v = 1, x < 0 and ~x or x
            while v >= 128 do n, v = n+1, v >> 8 end
            out[#out+1] = string.pack("<BBI4i"..n, 0, 10, n, x)
        end
    end
    return base64(table.concat(out))
end

local function decode(s)
    local data = unbase64(s)
    local tag = data:byte(1)
    assert(tag == 0 or tag == 1, "invalid envelope")
    data = tag == 1 and inflate(data:sub(2)) or data:sub(2)
    local count, pos = string.unpack("<I4", data)
    local values = {}
    for i = 1, count do
        local kind, code
        kind, code, pos = string.unpack("BB", data, pos)
        if kind == 1 and code <= 1 then
            values[i] = code == 1
        elseif kind == 0 and code == 10 then
            local width
            width, pos = string.unpack("<I4", data, pos)
            assert(width >= 1 and width <= 8, "unsupported integer width")
            values[i], pos = string.unpack("<i"..width, data, pos)
        else
            error("unsupported choice")
        end
    end
    assert(pos == #data+1, "trailing bytes")
    return values
end
return {encode=encode, decode=decode}
