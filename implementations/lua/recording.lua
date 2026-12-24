-- Write raw V1 choices or a shorter compressed recording.
local projection = require "projection"
local compress = require "short_deflate"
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

local function raw_bytes(values)
    local out = {string.pack("<BI4", 0, #values)}
    for _, x in ipairs(values) do
        if type(x) == "boolean" then
            out[#out+1] = string.char(1, x and 1 or 0)
        elseif math.type(x) == "float" then
            out[#out+1] = string.pack("<Bd", 2, x)
        elseif projection.tagged(x) then
            local bytes = projection.signed_bytes(x)
            out[#out+1] = string.pack("<BBI4", 0, 10, #bytes)..bytes
        else
            local n, v = 1, x < 0 and ~x or x
            while v >= 128 do n, v = n+1, v >> 8 end
            out[#out+1] = string.pack("<BBI4i"..n, 0, 10, n, x)
        end
    end
    return table.concat(out)
end

local function encode(values)
    local raw = raw_bytes(values)
    if #raw > 12 and #raw <= 8193 then
        local packed = compress(raw:sub(2))
        if #packed < #raw-1 then return base64("\1"..packed) end
    end
    return base64(raw)
end

local function decode(s)
    local data = unbase64(s)
    local tag = data:byte(1)
    assert(tag == 0 or tag == 1, "invalid envelope")
    data = tag == 1 and inflate(data:sub(2)) or data:sub(2)
    -- Unsupported draws still occupy a choice slot. They are incompatible
    -- with integer and boolean draws, but harmless in an unread suffix.
    local values, unsupported, pos = {}, {}, 1
    local function take(format)
        local value
        value, pos = string.unpack(format, data, pos)
        return value
    end
    local function skip(size)
        assert(size <= #data - pos + 1, "truncated record")
        pos = pos + size
    end
    local function integer()
        local code = take("B")
        assert(code <= 10, "unknown integer format")
        local size = code == 10 and take("<I4") or 1 << (code % 5)
        local start = pos
        skip(size)
        if size == 0 then return 0 end
        local unsigned = code >= 5 and code <= 9
        if size > 8 or (unsigned and size == 8 and data:byte(pos-1) >= 128) then
            return projection.from_bytes(data, start, pos-1, unsigned)
        end
        return (string.unpack((unsigned and "<I" or "<i") .. size, data, start))
    end
    local function read_list(depth)
        assert(depth <= 100, "clone depth exceeded")
        local count = take("<I4")
        for i = 1, count do
            local kind, value = take("B"), unsupported
            if kind == 0 then value = integer()
            elseif kind == 1 then value = take("B") ~= 0
            elseif kind == 2 then value = take("<d")
            elseif kind == 3 then skip(take("<I4"))
            elseif kind == 4 then skip(4 * take("<I4"))
            elseif kind == 5 then read_list(depth + 1)
            else error("unknown choice") end
            if depth == 0 then values[i] = value end
        end
    end
    read_list(0)
    return values
end
return {encode=encode, decode=decode, key=raw_bytes}
