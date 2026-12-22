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

const MAX_BODY = 64 << 20

function unpack(data)
    length(data) > 1 || throw(ArgumentError("missing zlib stream"))
    capacity = 256
    while true
        out = Vector{UInt8}(undef,capacity)
        size = Ref{Culong}(capacity)
        source = Ref{Culong}(length(data)-1)
        status = ccall((:uncompress2, "libz"), Cint,
                       (Ptr{UInt8},Ref{Culong},Ptr{UInt8},Ref{Culong}),
                       out,size,view(data,2:length(data)),source)
        if status == 0 && source[] == length(data)-1
            return resize!(out,size[])
        end
        status == -5 && capacity < MAX_BODY || throw(ArgumentError("invalid compressed replay"))
        capacity *= 2
    end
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
    data = take!(io)
    if length(data)-1 <= MAX_BODY
        packed = similar(data)
        packed[1] = 0x01
        size = Ref{Culong}(length(data)-1)
        body = 2:length(data)
        status = ccall((:compress2, "libz"), Cint,
                       (Ptr{UInt8},Ref{Culong},Ptr{UInt8},Culong,Cint),
                       view(packed,body),size,view(data,body),length(body),6)
        if status == 0 && size[] < length(body)
            return base64encode(resize!(packed,1+size[]))
        end
    end
    base64encode(data)
end

function choices(encoded)
    data = base64decode(encoded)
    !isempty(data) && first(data) <= 1 || throw(ArgumentError("unknown envelope"))
    io = first(data) == 1 ? IOBuffer(unpack(data)) : seek(IOBuffer(data),1)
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
