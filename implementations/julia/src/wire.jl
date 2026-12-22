const Object = Dict{String,Any}
function encode(x)
    if x isa Integer && !(typemin(Int) < x <= typemax(Int))
        return ["integer", string(x)]
    elseif x isa AbstractVector
        return Any[encode(v) for v in x]
    elseif x isa AbstractDict
        return Object(k=>encode(v) for (k,v) in x)
    end
    x
end

function decode(x)
    if x isa AbstractVector
        if length(x) == 2 && first(x) == "integer" && last(x) isa AbstractString
            n = parse(Int128,last(x))
            encode(n) == x || throw(ArgumentError("noncanonical integer"))
            return n == typemin(Int) ? typemin(Int) : n
        end
        return Any[decode(v) for v in x]
    elseif x isa AbstractDict
        return Object(k=>decode(v) for (k,v) in x)
    end
    x
end

function blob(xs)
    io = IOBuffer()
    write(io,0x00,htol(UInt32(length(xs))))
    for x in xs
        if x isa Bool
            write(io,0x01,UInt8(x))
        elseif x isa Int
            width = ndigits(x < 0 ? ~x : x,base=2,pad=0) ÷ 8 + 1
            write(io,0x00,0x0a,htol(UInt32(width)))
            for i in 0:width-1
                write(io,UInt8((x >> (8*i)) & 255))
            end
        else
            throw(ArgumentError("unsupported blob choice"))
        end
    end
    base64encode(take!(io))
end

function choices(encoded)
    io = IOBuffer(base64decode(encoded))
    read(io,UInt8) == 0 || throw(ArgumentError("expected raw blob"))
    xs = Any[]
    for _ in 1:Int(ltoh(read(io,UInt32)))
        tag = ltoh(read(io,UInt16))
        if tag == 1 || tag == 257
            push!(xs,tag == 257)
        elseif tag == 0x0a00
            width = Int(ltoh(read(io,UInt32)))
            1 <= width <= 8 || throw(ArgumentError("invalid width"))
            n = 0
            for i in 0:width-1
                n |= Int(read(io,UInt8)) << (8*i)
            end
            shift = 64-8*width
            push!(xs,(n << shift) >> shift)
        else
            throw(ArgumentError("unknown choice"))
        end
    end
    eof(io) || throw(ArgumentError("trailing bytes"))
    xs
end
