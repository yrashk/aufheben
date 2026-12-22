# Ordered (network, maximum offset) pairs from Hegel special.rs.
const networks = Tuple{Int,Int}[
    (0x00000000, 16777215), (0x0a000000, 16777215), (0x64400000, 4194303),
    (0x7f000000, 16777215), (0xa9fe0000, 65535), (0xac100000, 1048575),
    (0xc0000000, 255), (0xc0000000, 7), (0xc0000008, 0),
    (0xc0000009, 0), (0xc000000a, 0), (0xc00000aa, 0),
    (0xc00000ab, 0), (0xc0000200, 255), (0xc01fc400, 255),
    (0xc034c100, 255), (0xc0586300, 255), (0xc0a80000, 65535),
    (0xc0af3000, 255), (0xc6120000, 131071), (0xc6336400, 255),
    (0xcb007100, 255), (0xf0000000, 268435455), (0xffffffff, 0)
]

function ipv4!(tc,p)
    function integer(lo,hi)
        v = tc.rng === nothing ? lo : integer!(tc.rng,lo,hi)
        push!(tc.nodes,intnode(lo,hi,v))
        v
    end
    address = if haskey(p,"base")
        integer(p["base"],p["base"] + (1 << (32-p["prefix"]))-1)
    elseif integer(0,1) == 0
        foldl((a,_) -> a*256+integer(0,255), 1:4, init=0)
    else
        base,limit = networks[integer(0,length(networks)-1)+1]
        base + integer(0,limit)
    end
    join(((address >> k) & 255 for k in (24,16,8,0)), ".")
end
