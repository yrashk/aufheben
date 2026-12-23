module hegel

import math.big

pub enum AddressKind {
	ipv4
	ipv6
	uuid
}

pub struct AddressGenerator {
pub:
	kind      AddressKind
	base      u32
	prefix    int = -1
	mixed     bool
	version   int
	allow_nil bool
}

pub struct AddressChoice {
pub:
	flag   bool
	bit    bool
	bounds WideIntegers
	value  big.Integer
}

pub struct AddressTrial {
pub:
	value   string
	choices []AddressChoice
}

struct AddressCase {
	replay bool
mut:
	reader  TapeReader
	child   Stream
	minimal bool
	choices []AddressChoice
}

fn (mut c AddressCase) integer(lo big.Integer, hi big.Integer) !big.Integer {
	g := WideIntegers{ low: lo, high: hi }
	v := if c.replay {
		if c.reader.left == 0 { return error('missing address integer') }
		start := c.reader.pos
		c.reader.pos = record_end(c.reader.data, start, 0)!
		c.reader.left--
		g.read_integer(c.reader.data[start..c.reader.pos])!
	} else if c.minimal {
		lo
	} else {
		g.draw(mut c.child)
	}
	c.choices << AddressChoice{ bounds: g, value: v }
	return v
}

fn (mut c AddressCase) number(lo u64, hi u64) !u64 {
	return c.integer(big.integer_from_u64(lo), big.integer_from_u64(hi))!.str().u64()
}

fn (mut c AddressCase) ipv4(g AddressGenerator) !string {
	mut x := u64(0)
	if g.prefix >= 0 {
		x = c.number(g.base, u64(g.base) + (u64(1) << u32(32 - g.prefix)) - 1)!
	} else if c.number(0, 1)! == 0 {
		for _ in 0 .. 4 { x = x * 256 + c.number(0, 255)! }
	} else {
		n := networks4[c.number(0, u64(networks4.len - 1))!]
		x = n.base + c.number(0, (u64(1) << n.bits) - 1)!
	}
	return [x >> 24, (x >> 16) & 255, (x >> 8) & 255, x & 255].map(it.str()).join('.')
}

fn (mut c AddressCase) ipv6(g AddressGenerator) !string {
	if g.mixed && c.number(0, 1)! == 0 { return c.ipv4(AddressGenerator{})! }
	if c.number(0, 1)! == 0 { return c.words(0, false)! }
	n := networks6[c.number(0, u64(networks6.len - 1))!]
	base := big.integer_from_radix(n.base, 16)!
	offset := c.integer(big.zero_int, big.one_int.left_shift(n.bits) - big.one_int)!
	h := (base + offset).hex()
	return '0'.repeat(32 - h.len) + h
}

// Keep the unmasked words in the trace even when formatting a versioned UUID.
fn (mut c AddressCase) words(version int, uuid bool) !string {
	mut high := c.number(0, max_u64)!
	mut low := c.number(0, max_u64)!
	if version != 0 {
		high = (high & ~u64(0xf000)) | (u64(version) << 12)
		low = (low & ((u64(1) << 62) - 1)) | (u64(1) << 63)
	} else if uuid && high == 0 && low == 0 {
		low = 1
	}
	return '${high:016x}${low:016x}'
}

fn (mut c AddressCase) uuid(g AddressGenerator) !string {
	if g.allow_nil {
		nil_draw := if c.replay {
			n := c.reader.next()!
			if !n.flag { return error('expected nil decision') }
			n.value != 0
		} else {
			!c.minimal && c.child.coin(0.1)
		}
		c.choices << AddressChoice{ flag: true, bit: nil_draw }
		if nil_draw { return '0'.repeat(32) }
	}
	return c.words(g.version, true)!
}

fn (g AddressGenerator) validate() ! {
	if g.version < 0 || g.version > 5 || g.prefix < -1 || g.prefix > 32 {
		return error('invalid address settings')
	}
	if g.prefix >= 0 && u64(g.base) % (u64(1) << u32(32 - g.prefix)) != 0 {
		return error('unaligned network')
	}
}

fn (mut c AddressCase) draw(g AddressGenerator) !AddressTrial {
	value := match g.kind {
		.ipv4 { c.ipv4(g)! }
		.ipv6 { c.ipv6(g)! }
		.uuid { c.uuid(g)! }
	}
	return AddressTrial{ value: value, choices: c.choices }
}

pub fn (g AddressGenerator) replay(blob string) !AddressTrial {
	g.validate()!
	mut c := AddressCase{ replay: true, reader: reader(payload(blob)!)! }
	result := c.draw(g)!
	c.reader.finish()!
	return result
}

pub fn (t AddressTrial) blob() !string {
	if t.choices.len > 255 { return error('too many address choices') }
	mut raw := [u8(t.choices.len), 0, 0, 0]
	for n in t.choices {
		if n.flag { raw << [u8(1), u8(n.bit)] } else { n.bounds.write_integer(mut raw, n.value)! }
	}
	return encode_envelope(raw)!
}

pub fn (g AddressGenerator) generate(s Settings) ![]AddressTrial {
	g.validate()!
	if s.budget < 1 { return error('invalid budget') }
	mut parent := root(s.seed)
	mut trials := []AddressTrial{}
	for i in 0 .. s.budget {
		minimal := i == 0 && s.budget > 1
		mut c := AddressCase{
			minimal: minimal
			child:   if minimal {
				Stream{}
			} else {
				parent.spawn_case()
			}
		}
		trials << c.draw(g)!
	}
	return trials
}

// Network order from Hegel special.rs (LICENSE.hegel).
struct Network4 {
	base u64
	bits u32
}

struct Network6 {
	base string
	bits u32
}

const networks4 = [
	Network4{0x00000000, 24},
	Network4{0x0a000000, 24},
	Network4{0x64400000, 22},
	Network4{0x7f000000, 24},
	Network4{0xa9fe0000, 16},
	Network4{0xac100000, 20},
	Network4{0xc0000000, 8},
	Network4{0xc0000000, 3},
	Network4{0xc0000008, 0},
	Network4{0xc0000009, 0},
	Network4{0xc000000a, 0},
	Network4{0xc00000aa, 0},
	Network4{0xc00000ab, 0},
	Network4{0xc0000200, 8},
	Network4{0xc01fc400, 8},
	Network4{0xc034c100, 8},
	Network4{0xc0586300, 8},
	Network4{0xc0a80000, 16},
	Network4{0xc0af3000, 8},
	Network4{0xc6120000, 17},
	Network4{0xc6336400, 8},
	Network4{0xcb007100, 8},
	Network4{0xf0000000, 28},
	Network4{0xffffffff, 0},
]
const networks6 = [
	Network6{'00000000000000000000000000000001', 0},
	Network6{'00000000000000000000000000000000', 0},
	Network6{'00000000000000000000ffff00000000', 32},
	Network6{'0064ff9b000000000000000000000000', 32},
	Network6{'0064ff9b000100000000000000000000', 80},
	Network6{'01000000000000000000000000000000', 64},
	Network6{'20010000000000000000000000000000', 105},
	Network6{'20010000000000000000000000000000', 96},
	Network6{'20010001000000000000000000000001', 0},
	Network6{'20010001000000000000000000000002', 0},
	Network6{'20010002000000000000000000000000', 80},
	Network6{'20010003000000000000000000000000', 96},
	Network6{'20010004011200000000000000000000', 80},
	Network6{'20010010000000000000000000000000', 100},
	Network6{'20010020000000000000000000000000', 100},
	Network6{'20010db8000000000000000000000000', 96},
	Network6{'20020000000000000000000000000000', 112},
	Network6{'2620004f800000000000000000000000', 80},
	Network6{'fc000000000000000000000000000000', 121},
	Network6{'fe800000000000000000000000000000', 118},
]
