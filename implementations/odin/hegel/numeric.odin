// Adapted from hegel-odin 19fa871 under Apache-2.0 for native Aufheben execution.
package hegel

import "base:intrinsics"


/*
Integers of type `T` in `[min_value, max_value]`, defaulting to the whole
range of `T`. Shrinks towards zero (or the bound nearest it).

	hegel.integers(int)
	hegel.integers(u8, max_value = 9)
	hegel.integers(i128, -1 << 100, 1 << 100)
*/
integers :: proc($T: typeid, min_value: Maybe(T) = nil, max_value: Maybe(T) = nil) -> Generator(T) where intrinsics.type_is_integer(T) {
	State :: struct {
		lo, hi: T,
	}
	generate :: proc(tc: ^Test_Case, data: rawptr) -> T {
		s := (^State)(data)
		if s.lo > s.hi {
			usage_error(tc, "integers: min_value %v is greater than max_value %v", s.lo, s.hi)
		}
        return T(integer_choice(tc, i128(s.lo), i128(s.hi), intrinsics.type_is_unsigned(T) && size_of(T) == 16))
	}
	state := State{min_value.? or_else min(T), max_value.? or_else max(T)}
	return {generate, new_clone(state), label_of("hegel_odin.integers")}
}

// `true` with probability `p`, shrinking towards `false`.
booleans :: proc(p := 0.5) -> Generator(bool) {
	generate :: proc(tc: ^Test_Case, data: rawptr) -> bool {
		p := (^f64)(data)^
		if !(p >= 0 && p <= 1) {
			usage_error(tc, "booleans: p must be in [0, 1], got %v", p)
		}
        return boolean_choice(tc, p)
	}
	return {generate, new_clone(p), label_of("hegel_odin.booleans")}
}
