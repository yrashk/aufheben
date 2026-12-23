package hegel

// Ordered special-purpose networks from Hegel special.rs (see LICENSE.hegel).
Network :: struct { base: u128, bits: uint }
@(private)
v4_networks := [?]Network{
    {0x00000000, 24}, // 0.0.0.0/8
    {0x0a000000, 24}, // 10.0.0.0/8
    {0x64400000, 22}, // 100.64.0.0/10
    {0x7f000000, 24}, // 127.0.0.0/8
    {0xa9fe0000, 16}, // 169.254.0.0/16
    {0xac100000, 20}, // 172.16.0.0/12
    {0xc0000000, 8}, // 192.0.0.0/24
    {0xc0000000, 3}, // 192.0.0.0/29
    {0xc0000008, 0}, // 192.0.0.8/32
    {0xc0000009, 0}, // 192.0.0.9/32
    {0xc000000a, 0}, // 192.0.0.10/32
    {0xc00000aa, 0}, // 192.0.0.170/32
    {0xc00000ab, 0}, // 192.0.0.171/32
    {0xc0000200, 8}, // 192.0.2.0/24
    {0xc01fc400, 8}, // 192.31.196.0/24
    {0xc034c100, 8}, // 192.52.193.0/24
    {0xc0586300, 8}, // 192.88.99.0/24
    {0xc0a80000, 16}, // 192.168.0.0/16
    {0xc0af3000, 8}, // 192.175.48.0/24
    {0xc6120000, 17}, // 198.18.0.0/15
    {0xc6336400, 8}, // 198.51.100.0/24
    {0xcb007100, 8}, // 203.0.113.0/24
    {0xf0000000, 28}, // 240.0.0.0/4
    {0xffffffff, 0}, // 255.255.255.255/32
}
@(private)
v6_networks := [?]Network{
    {0x00000000000000000000000000000001, 0}, // ::1/128
    {0x00000000000000000000000000000000, 0}, // ::/128
    {0x00000000000000000000ffff00000000, 32}, // ::ffff:0.0.0.0/96
    {0x0064ff9b000000000000000000000000, 32}, // 64:ff9b::/96
    {0x0064ff9b000100000000000000000000, 80}, // 64:ff9b:1::/48
    {0x01000000000000000000000000000000, 64}, // 100::/64
    {0x20010000000000000000000000000000, 105}, // 2001::/23
    {0x20010000000000000000000000000000, 96}, // 2001::/32
    {0x20010001000000000000000000000001, 0}, // 2001:1::1/128
    {0x20010001000000000000000000000002, 0}, // 2001:1::2/128
    {0x20010002000000000000000000000000, 80}, // 2001:2::/48
    {0x20010003000000000000000000000000, 96}, // 2001:3::/32
    {0x20010004011200000000000000000000, 80}, // 2001:4:112::/48
    {0x20010010000000000000000000000000, 100}, // 2001:10::/28
    {0x20010020000000000000000000000000, 100}, // 2001:20::/28
    {0x20010db8000000000000000000000000, 96}, // 2001:db8::/32
    {0x20020000000000000000000000000000, 112}, // 2002::/16
    {0x2620004f800000000000000000000000, 80}, // 2620:4f:8000::/48
    {0xfc000000000000000000000000000000, 121}, // fc00::/7
    {0xfe800000000000000000000000000000, 118}, // fe80::/10
}

// Components are visible in the trace but cannot be copied independently.
@(private)
address_component :: proc(tc: ^Test_Case, bits: uint) -> u128 {
    return u128(integer_field(tc, 0, (1<<bits)-1))
}

@(private)
address_words :: proc(tc: ^Test_Case) -> u128 {
    high := address_component(tc, 64)
    return high << 64 | address_component(tc, 64)
}

@(private)
special_address :: proc(tc: ^Test_Case, networks: []Network) -> u128 {
    network := networks[int(integer_field(tc, 0, i128(len(networks)-1)))]
    return network.base + address_component(tc, network.bits)
}

address_version :: proc(tc: ^Test_Case) -> int {
    return address_component(tc, 1) == 0 ? 4 : 6
}

ipv4 :: proc() -> Generator(u32) {
    generate :: proc(tc: ^Test_Case, data: rawptr) -> u32 {
        if address_component(tc, 1) != 0 {return u32(special_address(tc, v4_networks[:]))}
        value: u32
        for _ in 0..<4 {value = value << 8 | u32(address_component(tc, 8))}
        return value
    }
    return {generate, nil, label_of("hegel_odin.ipv4")}
}

ipv4_in :: proc(base: u32, prefix: uint) -> Generator(u32) {
    assert(prefix <= 32)
    mask := (i128(1) << (32-prefix)) - 1
    assert(i128(base) & mask == 0)
    generate :: proc(tc: ^Test_Case, data: rawptr) -> u32 {
        bounds := (^[2]i128)(data)
        return u32(integer_field(tc, bounds[0], bounds[1]))
    }
    return {generate, new_clone([2]i128{i128(base), i128(base)+mask}), label_of("hegel_odin.ipv4")}
}

ipv6 :: proc() -> Generator(u128) {
    generate :: proc(tc: ^Test_Case, data: rawptr) -> u128 {
        if address_component(tc, 1) == 0 {return address_words(tc)}
        return special_address(tc, v6_networks[:])
    }
    return {generate, nil, label_of("hegel_odin.ipv6")}
}

uuids :: proc(version: u8 = 0, allow_nil := false) -> Generator(u128) {
    assert(version <= 5 && (!allow_nil || version == 0))
    Options :: struct { version: u8, allow_nil: bool }
    generate :: proc(tc: ^Test_Case, data: rawptr) -> u128 {
        options := (^Options)(data)
        if options.allow_nil && boolean_field(tc, 0.1) {return 0}
        bits := address_words(tc)
        if options.version == 0 {return max(bits, 1)}
        return bits &~ ((15<<76) | (3<<62)) | u128(options.version)<<76 | 2<<62
    }
    return {generate, new_clone(Options{version, allow_nil}), label_of("hegel_odin.uuids")}
}
