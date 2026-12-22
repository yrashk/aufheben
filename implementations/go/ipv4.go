package hegel

import (
	"encoding/binary"
	"net/netip"
)

// Ordered (network, maximum offset) pairs from Hegel special.rs.
var networks = [][2]int64{
	{0x00000000, 16777215}, {0x0a000000, 16777215}, {0x64400000, 4194303},
	{0x7f000000, 16777215}, {0xa9fe0000, 65535}, {0xac100000, 1048575},
	{0xc0000000, 255}, {0xc0000000, 7}, {0xc0000008, 0},
	{0xc0000009, 0}, {0xc000000a, 0}, {0xc00000aa, 0},
	{0xc00000ab, 0}, {0xc0000200, 255}, {0xc01fc400, 255},
	{0xc034c100, 255}, {0xc0586300, 255}, {0xc0a80000, 65535},
	{0xc0af3000, 255}, {0xc6120000, 131071}, {0xc6336400, 255},
	{0xcb007100, 255}, {0xf0000000, 268435455}, {0xffffffff, 0},
}

func (tc *testCase) ipv4(p object) netip.Addr {
	// Octets are internal choices, not standalone generator spans.
	integer := func(lo, hi int64) int64 {
		v := tc.rng.integer(lo, hi)
		tc.nodes = append(tc.nodes, intNode(lo, hi, v))
		return v
	}
	var n int64
	if base, ok := p["base"].(int64); ok {
		n = integer(base, base+(1<<(32-p["prefix"].(int64)))-1)
	} else if integer(0, 1) == 0 {
		for range 4 {
			n = n*256 + integer(0, 255)
		}
	} else {
		net := networks[integer(0, int64(len(networks)-1))]
		n = net[0] + integer(0, net[1])
	}
	var buf [4]byte
	binary.BigEndian.PutUint32(buf[:], uint32(n))
	return netip.AddrFrom4(buf)
}
