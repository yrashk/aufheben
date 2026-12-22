// Adapted from hegel-odin 19fa871 under Apache-2.0 for native Aufheben execution.
package hegel

import "base:runtime"
import "core:c"
import "core:fmt"

import "core:mem/virtual"

import "core:strings"
import "core:testing"
Verbosity :: enum c.int {
	Normal  = 0,
	Quiet   = 1,
	Verbose = 2,
	Debug   = 3,
}

Backend :: enum c.int {
	Default  = 1,
	URandom  = 2,
}

// Bit positions of `hegel_phase_t`; a `Phases` set has the C flag layout.
Phase :: enum u32 {
	Explicit = 0,
	Reuse    = 1,
	Generate = 2,
	Target   = 3,
	Shrink   = 4,
}
Phases :: bit_set[Phase; u32]
ALL_PHASES :: Phases{.Explicit, .Reuse, .Generate, .Target, .Shrink}

// Bit positions of `hegel_health_check_t`; a `Health_Checks` set has the C
// flag layout.
Health_Check :: enum u32 {
	Filter_Too_Much         = 0,
	Too_Slow                = 1,
	Test_Cases_Too_Large    = 2,
	Large_Initial_Test_Case = 3,
}
Health_Checks :: bit_set[Health_Check; u32]
ALL_HEALTH_CHECKS :: Health_Checks{.Filter_Too_Much, .Too_Slow, .Test_Cases_Too_Large, .Large_Initial_Test_Case}


// Settings for native property execution. See README for supported options.
Settings :: struct {
	// Number of valid test cases to try before declaring the property held.
	test_cases:               Maybe(int),
	// Fixes the random seed, making the run reproducible.
	seed:                     Maybe(u64),
	// Uses zero when no explicit seed is supplied.
	derandomize:              Maybe(bool),
	// Only the disabled database ("") is supported.
	database:                 Maybe(string),
	// Reserved for database support.
	database_key:             string,
	verbosity:                Maybe(Verbosity),
	phases:                   Maybe(Phases),
	suppress_health_checks:   Maybe(Health_Checks),
	// Keep searching after the first failure to report every distinct bug.
	report_multiple_failures: Maybe(bool),
	// Print a statistics block for `event` / `event_value` at the end.
	show_statistics:          Maybe(bool),
	// Include the reproduction blob in failure reports.
	print_blob:               Maybe(bool),
	// Reserved for compatibility.
	unbounded_choices:        Maybe(bool),
	backend:                  Maybe(Backend),
	// Named profiles are unsupported.
	profile:                  string,
	// Replay exactly this reproduction blob instead of generating test cases.
	reproduce:                string,
    observe: Observer,
    observer_data: rawptr,
}

Run_Status :: enum u8 {
	Passed, // Every test case satisfied the property.
	Failed, // The property failed; see `Run_Result.failures`.
	Error,  // The run itself failed (health check, misuse); see `Run_Result.error`.
}

// One distinct counterexample, as observed when replaying its minimal example.
Failure :: struct {
	message:  string,
	location: runtime.Source_Code_Location,
	// The draws and notes printed while replaying the minimal example.
	output:   string,
	// The key the engine grouped this failure under.
	origin:   string,
	// Replays this failure via `Settings.reproduce`. Empty when unavailable.
	blob:     string,
	// The failure did not reproduce on replay.
	flaky:    bool,
}

Run_Result :: struct {
	status:     Run_Status,
	error:      string,
	failures:   []Failure,
	print_blob: bool,
	allocator:  runtime.Allocator,
}

// A property: a procedure that draws values and checks they behave.
Property :: #type proc(tc: ^Test_Case)

@(private)
Run_State :: struct {
	property:       Property,
	data_property:  proc(tc: ^Test_Case, data: rawptr),
	user_data:      rawptr,
	arena:          virtual.Arena,
	allocator:      runtime.Allocator,
}

/*
Runs `property` against many generated test cases, shrinking a single integer failure to a
smaller example when possible, and returns the outcome. Release the result with
`destroy_run_result`.

Inside the property:

- `context.allocator` and `context.temp_allocator` point at an arena that is
  reset after every test case, so drawn values never need freeing (and must
  not be kept past the test case).
- `assert`, `panic`, `hegel.expect`, and error-level `log` calls fail the test
  case at their location and stop it; `defer`s between that point and the
  property's entry are skipped.
- Hardware faults such as out-of-bounds indexing still crash the process.
*/
run :: proc(property: Property, settings := Settings{}, allocator := context.allocator, loc := #caller_location) -> Run_Result {
	rs := Run_State{property = property}
	return run_state(&rs, settings, allocator, loc)
}

// Like `run`, but passes `data` to the property.
run_with_data :: proc(data: ^$D, property: proc(tc: ^Test_Case, data: ^D), settings := Settings{}, allocator := context.allocator, loc := #caller_location) -> Run_Result {
	rs := Run_State{data_property = transmute(proc(tc: ^Test_Case, data: rawptr))property, user_data = data}
	return run_state(&rs, settings, allocator, loc)
}

/*
Runs `property` as part of a `core:testing` test, failing `t` with a report of
each minimal failing example.

	@(test)
	test_reverse_twice :: proc(t: ^testing.T) {
		hegel.test(t, proc(tc: ^hegel.Test_Case) {
			xs := hegel.draw(tc, hegel.lists(hegel.integers(int)))
			ys := slice.clone(xs)
			slice.reverse(ys)
			slice.reverse(ys)
			hegel.expect(tc, slice.equal(xs, ys))
		})
	}
*/
test :: proc(t: ^testing.T, property: Property, settings := Settings{}, loc := #caller_location) {
	result := run(property, settings, context.allocator, loc)
	defer destroy_run_result(&result)
	report(t, result, loc)
}

// Like `test`, but passes `data` to the property.
test_with_data :: proc(t: ^testing.T, data: ^$D, property: proc(tc: ^Test_Case, data: ^D), settings := Settings{}, loc := #caller_location) {
	result := run_with_data(data, property, settings, context.allocator, loc)
	defer destroy_run_result(&result)
	report(t, result, loc)
}

// Fails `t` once per failure in `result`, or once for a run error.
report :: proc(t: ^testing.T, result: Run_Result, loc := #caller_location) {
	switch result.status {
	case .Passed:
	case .Error:
		testing.expectf(t, false, "hegel: %s", result.error, loc = loc)
	case .Failed:
		for failure in result.failures {
			message := format_failure(failure, result.print_blob, context.temp_allocator)
			failure_loc := failure.location if failure.location.file_path != "" else loc
			testing.expect(t, false, message, loc = failure_loc)
		}
	}
}

/*
Renders a failure the way `test` reports it:

	Property failed with minimal example:
	    xs: []int = {0, 0}
	expected slice.equal(xs, ys) to be true
	Reproduce with: hegel.Settings{reproduce = "AXicY2BgYGA..."}
*/
format_failure :: proc(failure: Failure, print_blob := true, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	if failure.flaky {
		strings.write_string(&b, "Flaky failure: the minimal example passed when replayed.\n")
	}
	if failure.output != "" {
		strings.write_string(&b, "Property failed with minimal example:\n")
		output := failure.output
		for line in strings.split_lines_iterator(&output) {
			if line != "" {
				fmt.sbprintf(&b, "    %s\n", line)
			}
		}
	} else {
		strings.write_string(&b, "Property failed.\n")
	}
	strings.write_string(&b, failure.message)
	if print_blob && failure.blob != "" {
		fmt.sbprintf(&b, "\nReproduce with: hegel.Settings{{reproduce = %q}}", failure.blob)
	}
	return strings.to_string(b)
}

destroy_run_result :: proc(result: ^Run_Result) {
	context.allocator = result.allocator
	delete(result.error)
	for f in result.failures {
		delete(f.message)
		delete(f.output)
		delete(f.origin)
		delete(f.blob)
	}
	delete(result.failures)
	result^ = {}
}
@(private)
run_property :: proc(tc: ^Test_Case, data: rawptr) {
	rs := (^Run_State)(data)
	if rs.property != nil {
		rs.property(tc)
	} else {
		rs.data_property(tc, tc.user_data)
	}
}
