package hegel_tests

import "core:fmt"
import "core:log"
import "core:slice"
import "core:strings"
import "core:testing"

import hg "../hegel"

@(test)
test_engine_version :: proc(t: ^testing.T) {
	testing.expect(t, hg.engine_version() != "")
}

@(test)
test_failure_is_shrunk_to_minimal_integer :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(int), "n")
		hg.expect(tc, n < 50)
	}, quiet())
	defer hg.destroy_run_result(&result)

	failure, ok := single_failure(t, result)
	if !ok {
		return
	}
	testing.expect_value(t, failure.output, "n: int = 50")
	testing.expect_value(t, failure.message, "expected n < 50 to be true")
	testing.expect(t, failure.blob != "")
	testing.expect(t, !failure.flaky)
	testing.expect(t, strings.has_suffix(failure.location.file_path, "runner_test.odin"))
}

@(test)
test_assert_fails_the_property :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		x := hg.draw(tc, hg.integers(i32, 0, 1000))
		assert(x < 10, "x is too big")
	}, quiet())
	defer hg.destroy_run_result(&result)

	failure, ok := single_failure(t, result)
	if !ok {
		return
	}
	testing.expect_value(t, failure.output, "draw_1: i32 = 10")
	expect_contains(t, failure.message, "x is too big")
}

@(test)
test_panic_fails_the_property :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		if hg.draw(tc, hg.booleans()) {
			panic("boom")
		}
	}, quiet())
	defer hg.destroy_run_result(&result)

	failure, ok := single_failure(t, result)
	if !ok {
		return
	}
	expect_contains(t, failure.message, "boom")
	testing.expect_value(t, failure.output, "draw_1: bool = true")
}

@(test)
test_log_error_fails_the_property :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(u8))
		if n > 3 {
			log.errorf("n = %d", n)
		}
	}, quiet())
	defer hg.destroy_run_result(&result)

	failure, ok := single_failure(t, result)
	if !ok {
		return
	}
	testing.expect_value(t, failure.message, "n = 4")
}

@(test)
test_fail_and_failf :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(int, 0, 100))
		if n == 100 {
			hg.fail(tc, "hit the top")
		}
		if n > 20 {
			hg.failf(tc, "%d is more than 20", n)
		}
	}, quiet(500))
	defer hg.destroy_run_result(&result)

	failure, ok := single_failure(t, result)
	if !ok {
		return
	}
	testing.expect_value(t, failure.message, "21 is more than 20")
}

@(test)
test_expect_value_message :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		n := hg.draw(tc, hg.integers(int, 0, 10))
		hg.expect_value(tc, n * 2, 0)
	}, quiet())
	defer hg.destroy_run_result(&result)

	failure, ok := single_failure(t, result)
	if !ok {
		return
	}
	testing.expect_value(t, failure.message, "expected n * 2 to be 0, got 2")
}

@(test) test_assume_filters_test_cases :: proc(t: ^testing.T) { hg.test(t, assume_filters_test_cases, quiet()) }

assume_filters_test_cases :: proc(tc: ^hg.Test_Case) {
	n := hg.draw(tc, hg.integers(int, 0, 100))
	hg.assume(tc, n % 2 == 0)
	hg.expect(tc, n % 2 == 0)
}

@(test)
test_rejecting_everything_is_a_health_check_error :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		hg.draw(tc, hg.integers(int))
		hg.reject(tc)
	}, quiet())
	defer hg.destroy_run_result(&result)

	testing.expect_value(t, result.status, hg.Run_Status.Error)
	testing.expect(t, result.error != "")
}

@(test)
test_generator_misuse_is_an_error :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		hg.draw(tc, hg.integers(int, 10, 0))
	}, quiet())
	defer hg.destroy_run_result(&result)

	testing.expect_value(t, result.status, hg.Run_Status.Error)
	expect_contains(t, result.error, "min_value 10 is greater than max_value 0")
}

@(test)
test_invalid_settings_are_an_error :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {}, {test_cases = 0})
	defer hg.destroy_run_result(&result)

	testing.expect_value(t, result.status, hg.Run_Status.Error)
}

@(test)
test_reproduce_rejects_a_bad_blob :: proc(t: ^testing.T) {
	s := quiet()
	s.reproduce = "not a blob"
	result := hg.run(proc(tc: ^hg.Test_Case) {}, s)
	defer hg.destroy_run_result(&result)
	testing.expect_value(t, result.status, hg.Run_Status.Error)
}

@(test)
test_reproducing_a_fixed_bug_passes :: proc(t: ^testing.T) {
	result := hg.run(proc(tc: ^hg.Test_Case) {
		hg.expect(tc, !hg.draw(tc, hg.booleans()))
	}, quiet())
	defer hg.destroy_run_result(&result)
	failure, ok := single_failure(t, result)
	if !ok {
		return
	}

	s := quiet()
	s.reproduce = failure.blob
	fixed := hg.run(proc(tc: ^hg.Test_Case) {
		hg.draw(tc, hg.booleans())
	}, s)
	defer hg.destroy_run_result(&fixed)
	testing.expect_value(t, fixed.status, hg.Run_Status.Passed)
}

@(test)
test_run_with_data_passes_data :: proc(t: ^testing.T) {
	Counter :: struct {
		calls: int,
	}
	counter: Counter
	result := hg.run_with_data(&counter, proc(tc: ^hg.Test_Case, c: ^Counter) {
		hg.draw(tc, hg.integers(int))
		c.calls += 1
	}, quiet(25))
	defer hg.destroy_run_result(&result)

	testing.expect_value(t, result.status, hg.Run_Status.Passed)
	testing.expect(t, counter.calls >= 25)
}

@(test)
test_fixed_seed_is_reproducible :: proc(t: ^testing.T) {
	Seen :: struct {
		values: [dynamic]i64,
	}
	collect :: proc(seed: u64) -> [dynamic]i64 {
		seen: Seen
		seen.values.allocator = context.allocator
		result := hg.run_with_data(&seen, proc(tc: ^hg.Test_Case, seen: ^Seen) {
			append(&seen.values, hg.draw(tc, hg.integers(i64)))
		}, {test_cases = 20, seed = seed, database = ""})
		hg.destroy_run_result(&result)
		return seen.values
	}
	a := collect(1234)
	defer delete(a)
	b := collect(1234)
	defer delete(b)
	testing.expect(t, slice.equal(a[:], b[:]))
}

@(test)
test_format_failure :: proc(t: ^testing.T) {
	failure := hg.Failure {
		message = "boom",
		output  = "x: int = 1\ny: int = 2",
		blob    = "AXic",
	}
	text := hg.format_failure(failure, true, context.temp_allocator)
	testing.expect_value(t, text, "Property failed with minimal example:\n    x: int = 1\n    y: int = 2\nboom\nReproduce with: hegel.Settings{reproduce = \"AXic\"}")
	without_blob := hg.format_failure(failure, false, context.temp_allocator)
	testing.expect(t, !strings.contains(without_blob, "Reproduce"))
}
