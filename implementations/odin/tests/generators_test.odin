package hegel_tests

import "core:encoding/uuid"
import "core:math"
import "core:mem/virtual"
import "core:net"
import "core:slice"
import "core:strings"
import "core:testing"
import "core:text/regex"
import "core:time/datetime"
import "core:unicode/utf8"

import hg "../hegel"

// Runs `property`, which should fail, and returns the output of its minimal
// example.
minimal :: proc(t: ^testing.T, property: hg.Property, test_cases := 1000, loc := #caller_location) -> string {
	result := hg.run(property, quiet(test_cases), loc = loc)
	defer hg.destroy_run_result(&result)
	failure, ok := single_failure(t, result, loc)
	if !ok {
		return ""
	}
	return strings.clone(failure.output, context.temp_allocator)
}

@(test) test_integers_respect_bounds :: proc(t: ^testing.T) { hg.test(t, integers_respect_bounds, quiet()) }

integers_respect_bounds :: proc(tc: ^hg.Test_Case) {
	a := hg.draw(tc, hg.integers(i8))
	hg.expect(tc, a >= min(i8) && a <= max(i8))
	b := hg.draw(tc, hg.integers(int, -5, 5))
	hg.expect(tc, b >= -5 && b <= 5)
	c := hg.draw(tc, hg.integers(u16, min_value = 100))
	hg.expect(tc, c >= 100)
	d := hg.draw(tc, hg.integers(i64, max_value = -1))
	hg.expect(tc, d <= -1)
	e := hg.draw(tc, hg.integers(int, 7, 7))
	hg.expect_value(tc, e, 7)
}

@(test) test_wide_integers_respect_bounds :: proc(t: ^testing.T) { hg.test(t, wide_integers_respect_bounds, quiet()) }

wide_integers_respect_bounds :: proc(tc: ^hg.Test_Case) {
	a := hg.draw(tc, hg.integers(u64, min_value = 1 << 63))
	hg.expect(tc, a >= 1 << 63)
	b := hg.draw(tc, hg.integers(u128, min_value = 1 << 100))
	hg.expect(tc, b >= 1 << 100)
	c := hg.draw(tc, hg.integers(i128, min_value = -(1 << 120), max_value = -(1 << 119)))
	hg.expect(tc, c >= -(1 << 120) && c <= -(1 << 119))
	d := hg.draw(tc, hg.integers(uint, 10, 20))
	hg.expect(tc, d >= 10 && d <= 20)
}

@(test)
test_wide_integers_reach_extremes :: proc(t: ^testing.T) {
	out := minimal(t, proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(u128, min_value = max(u128) - 10), "n")
		hg.expect(tc, n < max(u128) - 3)
	})
	testing.expect_value(t, out, "n: u128 = 340282366920938463463374607431768211452")
	out = minimal(t, proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(i128, max_value = min(i128) + 10), "n")
		hg.expect(tc, n > min(i128) + 3)
	})
	testing.expect_value(t, out, "n: i128 = -170141183460469231731687303715884105725")
	out = minimal(t, proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(u64), "n")
		hg.expect(tc, n < 1 << 63)
	})
	testing.expect_value(t, out, "n: u64 = 9223372036854775808")
}

@(test)
test_integers_shrink_towards_zero :: proc(t: ^testing.T) {
	out := minimal(t, proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(int), "n")
		hg.expect(tc, n > -1000)
	})
	testing.expect_value(t, out, "n: int = -1000")
}

@(test) test_booleans_respect_extreme_probabilities :: proc(t: ^testing.T) { hg.test(t, booleans_respect_extreme_probabilities, quiet()) }

booleans_respect_extreme_probabilities :: proc(tc: ^hg.Test_Case) {
	hg.expect(tc, hg.draw(tc, hg.booleans(1)))
	hg.expect(tc, !hg.draw(tc, hg.booleans(0)))
}

@(test)
test_booleans_find_true :: proc(t: ^testing.T) {
	out := minimal(t, proc(tc: ^hg.Test_Case) {
		hg.expect(tc, !hg.draw(tc, hg.booleans()))
	})
	testing.expect_value(t, out, "draw_1: bool = true")
}
@(test) test_just_and_sampled_from :: proc(t: ^testing.T) { hg.test(t, just_and_sampled_from, quiet()) }

just_and_sampled_from :: proc(tc: ^hg.Test_Case) {
	hg.expect_value(tc, hg.draw(tc, hg.just("hello")), "hello")
	word := hg.draw(tc, hg.sampled_from([]string{"red", "green", "blue"}))
	hg.expect(tc, slice.contains([]string{"red", "green", "blue"}, word))
}

@(test)
test_sampled_from_shrinks_towards_first :: proc(t: ^testing.T) {
	out := minimal(t, proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.sampled_from([]int{10, 20, 30, 40}), "n")
		hg.expect(tc, n < 30)
	})
	testing.expect_value(t, out, "n: int = 30")
}

@(test)
test_sampled_from_empty_is_an_error :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		hg.draw(tc, hg.sampled_from([]int{}))
	}, quiet())
	defer hg.destroy_run_result(&result)
	testing.expect_value(t, result.status, hg.Run_Status.Error)
	expect_contains(t, result.error, "sampled_from")
}

Direction :: enum {
	North,
	East,
	South,
	West,
}

@(test)
test_enum_values :: proc(t: ^testing.T) {
	out := minimal(t, proc(tc: ^hg.Test_Case) {
		d := hg.draw(tc, hg.enum_values(Direction), "d")
		hg.expect(tc, d != .South)
	})
	testing.expect_value(t, out, "d: Direction = Direction.South")
}

@(test) test_one_of_stays_in_its_branches :: proc(t: ^testing.T) { hg.test(t, one_of_stays_in_its_branches, quiet()) }

one_of_stays_in_its_branches :: proc(tc: ^hg.Test_Case) {
	n := hg.draw(tc, hg.one_of(hg.integers(int, 0, 9), hg.integers(int, 100, 109)))
	hg.expect(tc, (n >= 0 && n <= 9) || (n >= 100 && n <= 109))
}
@(test)
test_impossible_filter_is_a_health_check_error :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		hg.draw(tc, hg.filtered(hg.integers(int), proc(n: int) -> bool { return false }))
	}, quiet())
	defer hg.destroy_run_result(&result)
	testing.expect_value(t, result.status, hg.Run_Status.Error)
}

// Adapted from hegel-odin 19fa871. Use bounded integer map keys until text is supported.
@(test) test_lists_respect_size_bounds :: proc(t: ^testing.T) { hg.test(t, lists_respect_size_bounds, quiet()) }

lists_respect_size_bounds :: proc(tc: ^hg.Test_Case) {
	xs := hg.draw(tc, hg.lists(hg.booleans(), min_size = 2, max_size = 6))
	hg.expect(tc, len(xs) >= 2 && len(xs) <= 6)
	exact := hg.draw(tc, hg.lists(hg.integers(u8), min_size = 3, max_size = 3))
	hg.expect_value(tc, len(exact), 3)
	nested := hg.draw(tc, hg.lists(hg.lists(hg.integers(int, 0, 3), max_size = 2), max_size = 3))
	hg.expect(tc, len(nested) <= 3)
	for inner in nested {
		hg.expect(tc, len(inner) <= 2)
	}
}

@(test) test_unique_lists_sets_and_maps :: proc(t: ^testing.T) { hg.test(t, unique_lists_sets_and_maps, quiet()) }

unique_lists_sets_and_maps :: proc(tc: ^hg.Test_Case) {
	xs := hg.draw(tc, hg.unique_lists(hg.integers(int, 0, 20), min_size = 5, max_size = 10))
	hg.expect(tc, len(xs) >= 5 && len(xs) <= 10)
	sorted := slice.clone(xs)
	slice.sort(sorted)
	hg.expect(tc, len(slice.unique(sorted)) == len(xs))

	set := hg.draw(tc, hg.sets(hg.integers(u8, 0, 9), min_size = 3))
	hg.expect(tc, len(set) >= 3)
	for k in set {
		hg.expect(tc, k <= 9)
	}

	m := hg.draw(tc, hg.maps(hg.integers(int, 0, 20), hg.booleans(), min_size = 1, max_size = 4))
	hg.expect(tc, len(m) >= 1 && len(m) <= 4)
}
