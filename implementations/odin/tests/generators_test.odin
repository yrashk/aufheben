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
