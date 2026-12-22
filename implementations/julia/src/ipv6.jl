# Ordered (network, host bits) pairs from Hegel special.rs.
const networks6 = Tuple{UInt128,Int}[
    (0x00000000000000000000000000000001, 0),
    (0x00000000000000000000000000000000, 0),
    (0x00000000000000000000ffff00000000, 32),
    (0x0064ff9b000000000000000000000000, 32),
    (0x0064ff9b000100000000000000000000, 80),
    (0x01000000000000000000000000000000, 64),
    (0x20010000000000000000000000000000, 105),
    (0x20010000000000000000000000000000, 96),
    (0x20010001000000000000000000000001, 0),
    (0x20010001000000000000000000000002, 0),
    (0x20010002000000000000000000000000, 80),
    (0x20010003000000000000000000000000, 96),
    (0x20010004011200000000000000000000, 80),
    (0x20010010000000000000000000000000, 100),
    (0x20010020000000000000000000000000, 100),
    (0x20010db8000000000000000000000000, 96),
    (0x20020000000000000000000000000000, 112),
    (0x2620004f800000000000000000000000, 80),
    (0xfc000000000000000000000000000000, 121),
    (0xfe800000000000000000000000000000, 118),
]

function ipv6!(tc,p)
    function host(n)
        hi = (Int128(1) << n) - 1
        x = if tc.rng === nothing
            0
        elseif n <= 64
            integer!(tc.rng,0,hi)
        else
            sampleinteger!(tc.rng,Int128(0),hi,unsigned_diffuse)
        end
        canonical(v) = v <= typemax(Int) ? Int(v) : Int128(v)
        push!(tc.nodes,intnode(0,canonical(hi),canonical(x)))
        UInt128(x)
    end
    p["mixed"] && iszero(host(1)) && return ipv4!(tc,p)
    address = if iszero(host(1))
        (host(64) << 64) | host(64)
    else
        idx = tc.rng === nothing ? 0 : integer!(tc.rng,0,length(networks6)-1)
        push!(tc.nodes,intnode(0,length(networks6)-1,idx))
        base,n = networks6[idx+1]
        base | host(n)
    end
    string(address,base=16,pad=32)
end
