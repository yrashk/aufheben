package hegel

import (
	"math"
	"math/big"
	"net/netip"
)

// IPAddressGenerator configures and generates IP addresses.
// Use [IPAddresses] to create one, then chain builder methods to configure it.
type IPAddressGenerator struct {
	// version is 0 (unset; both v4 and v6), 4, or 6.
	version int
}

var _ Generator[netip.Addr] = IPAddressGenerator{}

// IPAddresses returns a Generator that produces IP addresses.
func IPAddresses() IPAddressGenerator {
	return IPAddressGenerator{}
}

// IPv4 restricts the generator to IPv4 addresses only.
func (g IPAddressGenerator) IPv4() IPAddressGenerator {
	g.version = 4
	return g
}

// IPv6 restricts the generator to IPv6 addresses only.
func (g IPAddressGenerator) IPv6() IPAddressGenerator {
	g.version = 6
	return g
}

func (g IPAddressGenerator) draw(tc TestCase) (netip.Addr, error) {
	t := tc.native()
	if g.version == 4 || g.version == 0 && t.integer(0, 1, false) == 0 {
		return t.ipv4(nil), nil
	}
	return t.ipv6(), nil
}

// The order is observable when selecting an IANA special range.
var networks6 = []netip.Prefix{
	netip.MustParsePrefix("::1/128"),
	netip.MustParsePrefix("::/128"),
	netip.MustParsePrefix("::ffff:0.0.0.0/96"),
	netip.MustParsePrefix("64:ff9b::/96"),
	netip.MustParsePrefix("64:ff9b:1::/48"),
	netip.MustParsePrefix("100::/64"),
	netip.MustParsePrefix("2001::/23"),
	netip.MustParsePrefix("2001::/32"),
	netip.MustParsePrefix("2001:1::1/128"),
	netip.MustParsePrefix("2001:1::2/128"),
	netip.MustParsePrefix("2001:2::/48"),
	netip.MustParsePrefix("2001:3::/32"),
	netip.MustParsePrefix("2001:4:112::/48"),
	netip.MustParsePrefix("2001:10::/28"),
	netip.MustParsePrefix("2001:20::/28"),
	netip.MustParsePrefix("2001:db8::/32"),
	netip.MustParsePrefix("2002::/16"),
	netip.MustParsePrefix("2620:4f:8000::/48"),
	netip.MustParsePrefix("fc00::/7"),
	netip.MustParsePrefix("fe80::/10"),
}

var largeDiffuse = func() []*big.Int {
	xs := make([]*big.Int, 0, len(unsignedDiffuse)+8)
	for _, v := range unsignedDiffuse {
		xs = append(xs, new(big.Int).SetUint64(v))
	}
	for _, str := range []string{"18446744073709551616", "32589158477190044730", "36893488147419103232"} {
		n, _ := new(big.Int).SetString(str, 10)
		for delta := int64(-1); delta <= 1; delta++ {
			v := new(big.Int).Add(n, big.NewInt(delta))
			if !v.IsUint64() {
				xs = append(xs, v)
			}
		}
	}
	return xs
}()

// Wide IPv6 host fields range from 80 to 121 bits. All curated constants
// are in range. The middle component uses a binary64 inverse CDF.
func (r *stream) wideHost(limit *big.Int) *big.Int {
	if r == nil {
		return new(big.Int)
	}
	u := r.unit()
	cut := r.ints[0]
	if u < cut {
		switch r.index(4) {
		case 0:
			return new(big.Int)
		case 1:
			return limit
		case 2:
			return big.NewInt(1)
		default:
			return new(big.Int).Sub(limit, big.NewInt(1))
		}
	}
	cut += r.ints[1]
	if u < cut {
		return new(big.Int).SetUint64(unsignedSpecial[r.index(len(unsignedSpecial))])
	}
	if u < cut+r.ints[2] {
		return largeDiffuse[r.index(len(largeDiffuse))]
	}
	hi, _ := limit.Float64()
	a, b := cdf(-.5), cdf(hi+.5)
	v := math.Round(inverse(a + r.unit()*(b-a)))
	if v >= hi {
		return limit
	}
	n, _ := big.NewFloat(max(0, v)).Int(nil)
	return n
}
func (tc *testCase) host(n int) *big.Int {
	if n < 64 {
		return big.NewInt(tc.rawInteger(0, (int64(1)<<n)-1, false))
	}
	limit := new(big.Int).Lsh(big.NewInt(1), uint(n))
	limit.Sub(limit, big.NewInt(1))
	// Preserve a supplied 64- or 121-bit field without adding an integer
	// span. matchesReplay rejects repaired or missing fields.
	value := new(big.Int)
	if i := len(tc.nodes); i < len(tc.prefix) {
		switch tc.prefix[i].(type) {
		case int64, uint64, *big.Int:
			value = clampBig(asBig(tc.prefix[i]), value, limit)
		}
	} else if n == 64 {
		v := sampleInteger(tc.rng, uint64(0), uint64(math.MaxUint64), unsignedSpecial, unsignedDiffuse, 0, 0x1p64)
		value = new(big.Int).SetUint64(v)
	} else {
		value = tc.rng.wideHost(limit)
	}
	tc.nodes = append(tc.nodes, node{"integer", value, false, object{"min_value": int64(0), "max_value": limit, "weights": nil, "shrink_towards": int64(0)}})
	return value
}
func (tc *testCase) ipv6() netip.Addr {
	var addr [16]byte
	if tc.rawInteger(0, 1, false) == 0 {
		tc.host(64).FillBytes(addr[:8])
		tc.host(64).FillBytes(addr[8:])
	} else {
		network := networks6[tc.rawInteger(0, int64(len(networks6)-1), false)]
		base := network.Addr().As16()
		tc.host(128 - network.Bits()).FillBytes(addr[:])
		for i, b := range base {
			addr[i] |= b
		}
	}
	return netip.AddrFrom16(addr)
}
