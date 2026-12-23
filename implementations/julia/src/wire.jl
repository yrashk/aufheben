include("short_deflate.jl")
canonical(n::Integer) = typemin(Int) <= n <= typemax(Int) ? Int(n) :
    typemin(Int128) <= n <= typemax(Int128) ? Int128(n) : BigInt(n)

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
            n = parse(BigInt,last(x))
            encode(n) == x || throw(ArgumentError("noncanonical integer"))
            return canonical(n)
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
        if status == 0
            return resize!(out,size[])
        end
        status == -5 && capacity < MAX_BODY || throw(ArgumentError("invalid compressed replay"))
        capacity *= 2
    end
end

function writechoices(io,xs,depth)
    depth <= 100 || throw(ArgumentError("clone depth"))
    write(io,htol(UInt32(length(xs))))
    for x in xs
        if x isa CloneRecord
            write(io,0x05)
            writechoices(io,x.children,depth+1)
        elseif x isa Bool
            write(io,0x01,UInt8(x))
        elseif x isa Integer
            width = ndigits(x < 0 ? ~x : x,base=2,pad=0) ÷ 8 + 1
            write(io,0x00,0x0a,htol(UInt32(width)))
            for i in 0:width-1
                write(io,UInt8((x >> (8*i)) & 255))
            end
        elseif x isa Float64 || (x isa AbstractVector && first(x) == "float")
            u = x isa Float64 ? bits(x) : UInt64(last(x))
            write(io,0x02,htol(u))
        elseif x isa AbstractVector && first(x) == "bytes"
            bytes = base64decode(last(x))
            write(io,0x03,htol(UInt32(length(bytes))),bytes)
        elseif x isa RawText
            write(io,0x04,htol(UInt32(length(x.data) ÷ 4)),x.data)
        elseif x isa AbstractString
            isvalid(x) || throw(ArgumentError("invalid string"))
            write(io,0x04,htol(UInt32(length(x))))
            for c in x
                write(io,htol(UInt32(c)))
            end
        else
            throw(ArgumentError("unsupported blob choice"))
        end
    end
end

function blob(xs)
    io = IOBuffer()
    write(io,0x00)
    writechoices(io,xs,0)
    data = take!(io)
    if length(data)-1 <= 8192
        block = ShortDeflate.compress(@view data[2:end])
        if block !== nothing
            return base64encode(length(block)<length(data)-1 ? vcat(0x01,block) : data)
        end
    end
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
    records(io, 0)
end

# V1 permits non-scalar u32s in unused text. This must not be a String.
struct RawText
    data::Vector{UInt8}
end

struct CloneRecord
    children::Vector{Any}
end

function records(io, depth)
    depth <= 100 || throw(ArgumentError("clone depth"))
    xs = Any[]
    for _ in 1:Int(ltoh(read(io,UInt32)))
        tag = read(io,UInt8)
        if tag == 1
            v = read(io,UInt8)
            push!(xs,!iszero(v))
        elseif tag == 0
            sub = read(io,UInt8)
            sub <= 10 || throw(ArgumentError("invalid integer"))
            width = sub == 10 ? Int(ltoh(read(io,UInt32))) : 1 << (sub % 5)
            width <= bytesavailable(io) || throw(ArgumentError("invalid width"))
            bytes = read(io,width)
            negative = width > 0 && (sub < 5 || sub == 10) && bytes[end] >= 128
            n = BigInt(negative ? -1 : 0)
            for i in width:-1:1
                n = (n << 8) + bytes[i]
            end
            push!(xs,canonical(n))
        elseif tag == 5
            push!(xs,CloneRecord(records(io,depth+1)))
        elseif tag == 2
            push!(xs,tagged(frombits(ltoh(read(io,UInt64)))))
        elseif tag == 3
            n = Int(ltoh(read(io,UInt32)))
            n <= bytesavailable(io) || throw(ArgumentError("short byte string"))
            push!(xs,["bytes",base64encode(read(io,n))])
        elseif tag == 4
            n = Int(ltoh(read(io,UInt32)))
            n <= bytesavailable(io) ÷ 4 || throw(ArgumentError("short text"))
            data = read(io,4*n)
            points = reinterpret(UInt32,data)
            if all(c -> isvalid(Char,ltoh(c)),points)
                push!(xs,join(Char(ltoh(c)) for c in points))
            else
                push!(xs,RawText(data))
            end
        else
            throw(ArgumentError("unknown choice"))
        end
    end
    xs
end
