# Single DEFLATE block for short V1 tapes, following miniz_oxide 0.8.9.
# See LICENSE.miniz and RFC 1951 §3.2. Symbols are zero-based.
module ShortDeflate

const LENGTHS = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]
const DISTANCES = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145]
const ORDER = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]

function widths(symbols, minimum, limit=15)
    counts = zeros(Int, max(minimum, maximum(symbols; init=-1)+1))
    for v in symbols
        counts[v+1] += 1
    end
    # Equal weights use symbol order, then creation order.
    queue = [(w,i,[i]) for (i,w) in enumerate(counts) if w>0]
    sizes = zeros(Int,length(counts))
    length(queue)==1 && (sizes[queue[1][2]]=1)
    serial = length(counts)
    while length(queue)>1
        sort!(queue; by=x->(x[1],x[2]))
        a,_,left = popfirst!(queue)
        b,_,right = popfirst!(queue)
        group = vcat(left,right)
        sizes[group] .+= 1
        serial += 1
        push!(queue,(a+b,serial,group))
    end
    maximum(sizes) <= limit && return sizes

    # Count occupied slots at the deepest allowed level. Each split
    # lets us remove one excess slot while keeping the same leaf count.
    depths = zeros(Int, limit)
    ranked = findall(>(0), counts)
    for i in ranked
        depths[min(sizes[i], limit)] += 1
    end
    occupied = sum(depths[w] << (limit-w) for w in 1:limit)
    for _ in 1:(occupied - (1 << limit))
        depths[limit] -= 1
        w = findprev(>(0), depths, limit-1)
        depths[w] -= 1
        depths[w+1] += 2
    end
    sort!(ranked; by=i->(counts[i],i))
    for w in 1:limit, _ in 1:depths[w]
        sizes[pop!(ranked)] = w
    end
    sizes
end

function codes(sizes)
    table = fill((0,0),length(sizes))
    code = prev = 0
    for i in sortperm(sizes)
        w = sizes[i]
        w==0 && continue
        code <<= w-prev
        table[i] = (bitreverse(code) >>> (8*sizeof(Int)-w), w)
        code += 1
        prev = w
    end
    table
end

function runs(sizes)
    packed = NTuple{3,Int}[]
    i = 1
    while i<=length(sizes)
        w = sizes[i]
        start = i
        while i<=length(sizes) && sizes[i]==w
            i += 1
        end
        n = i-start
        if w>0
            push!(packed,(w,0,0))
            n -= 1
        end
        while n>=3
            k = min(n,w>0 ? 6 : 138)
            push!(packed,w>0 ? (16,k-3,2) : k<=10 ? (17,k-3,3) : (18,k-11,7))
            n -= k
        end
        append!(packed,fill((w,0,0),n))
    end
    packed
end

function longest(data,prior,i,minimum=2)
    limit = min(258,length(data)-i+1)
    best,dist = minimum,0
    limit <= best && return best,dist
    j = i
    # A suffix hit consumes the rest of the three-probe group.
    for _ in 1:(minimum<32 ? 43 : 11)
        for _ in 1:3
            j = prior[j]
            j==0 && return best,dist
            (data[i+best-1]==data[j+best-1] && data[i+best]==data[j+best]) || continue
            n = 0
            while n < limit && data[i+n]==data[j+n]
                n += 1
            end
            if n>best
                best,dist = n,i-j
                best==limit && return best,dist
            end
            break
        end
    end
    best,dist
end

function compress(data)
    prior = zeros(Int,length(data))
    heads = Dict{Int,Int}()
    # Position one corresponds to the reference's empty-chain sentinel.
    for i in 2:length(data)-2
        key = ((Int(data[i]) << 10) ⊻ (Int(data[i+1]) << 5) ⊻ Int(data[i+2])) & 32767
        prior[i] = get(heads,key,0)
        heads[key] = i
    end
    items = NTuple{3,Int}[]
    i = 1
    while i<=length(data)
        n,d = longest(data,prior,i)
        while d>0 && n<128
            next,offset = longest(data,prior,i+1,n)
            offset==0 && break
            push!(items,(Int(data[i]),0,0))
            i += 1
            n,d = next,offset
        end
        if d==0
            push!(items,(Int(data[i]),0,0))
            i += 1
        else
            push!(items,(256+searchsortedlast(LENGTHS,n),n,d))
            i += n
        end
    end
    push!(items,(256,0,0))
    out = UInt8[0x78,0x9c]
    bits = used = 0
    function emit(v,w)
        bits |= v << used
        used += w
        while used>=8
            push!(out,bits & 255)
            bits >>= 8
            used -= 8
        end
    end
    if length(data)<48
        emit(3,3)
        lit = vcat(fill(8,144),fill(9,112),fill(7,24),fill(8,8))
        dist = fill(5,32)
    else
        lit = widths(first.(items),257)
        dist = widths([searchsortedlast(DISTANCES,d)-1 for (_,_,d) in items if d>0],1)
        packed = runs(vcat(lit,dist))
        sizes = widths(first.(packed),19,7)
        table = codes(sizes)
        count = max(4,findlast(v->sizes[v+1]>0,ORDER))
        emit(5,3)
        emit(length(lit)-257,5)
        emit(length(dist)-1,5)
        emit(count-4,4)
        for v in ORDER[1:count]
            emit(sizes[v+1],3)
        end
        for (v,x,w) in packed
            emit(table[v+1]...)
            emit(x,w)
        end
    end
    literals,distances = codes(lit),codes(dist)
    for (v,n,d) in items
        emit(literals[v+1]...)
        if d>0
            j = v-256
            emit(n-LENGTHS[j],j==29 ? 0 : max(0,(j-1)÷4-1))
            j = searchsortedlast(DISTANCES,d)
            emit(distances[j]...)
            emit(d-DISTANCES[j],max(0,(j-1)÷2-1))
        end
    end
    used>0 && push!(out,bits)
    a,b = 1,0
    for x in data
        a = (a+x)%65521
        b = (b+a)%65521
    end
    append!(out,UInt8[b>>8,b&255,a>>8,a&255])
end
end
