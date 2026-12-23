package hegel

import (
	"errors"
	"fmt"
	"io"
	"math"
	"math/rand/v2"
	"os"
	"slices"
	"testing"
)

var errPropTestFailed = errors.New("property test failed")
var errRunFailed = errors.New("property test run failed")
var errDidNotReproduce = errors.New("no reproduction blob reproduced the failure")

// ErrPropertyFailed identifies a counterexample. Use errors.Is on the error
// returned by Run, including when a replay reproduces a failure.
var ErrPropertyFailed = errPropTestFailed

// ErrDidNotReproduce identifies a replay for which no supplied recording
// reproduced the failure. The callback may have failed on incompatible draws.
var ErrDidNotReproduce = errDidNotReproduce

type runOptions struct {
	seed      uint64
	cases     int
	replays   []string
	output    io.Writer
	printBlob bool
	database  string
}
type testBody func(TestCase)

// Option configures Run or Test.
type Option func(*runOptions)

func WithTestCases(n int) Option { return func(o *runOptions) { o.cases = n } }
func WithSeed(seed int64) Option { return func(o *runOptions) { o.seed = uint64(seed) } }
func WithDerandomize(on bool) Option {
	return func(o *runOptions) {
		if on {
			o.seed = 0
		} else {
			o.seed = rand.Uint64()
		}
	}
}
func WithReplay(blob string) Option {
	return func(o *runOptions) {
		if blob != "" {
			o.replays = append(o.replays, blob)
		}
	}
}
func WithReproductionBlob(on bool) Option { return func(o *runOptions) { o.printBlob = on } }
func WithDatabase(path string) Option     { return func(o *runOptions) { o.database = path } }
func applyOpts(opts []Option) runOptions {
	o := runOptions{seed: rand.Uint64(), cases: 100, output: os.Stdout, printBlob: true}
	for _, opt := range opts {
		opt(&o)
	}
	return o
}
func Run(fn func(TestCase), opts ...Option) error { return run(1, fn, opts...) }
func MustRun(fn func(TestCase), opts ...Option) {
	if err := Run(fn, opts...); err != nil {
		panic(err)
	}
}
func Test(t *testing.T, fn func(*T), opts ...Option) {
	t.Helper()
	if err := Run(func(tc TestCase) { fn(&T{tc.native(), t}) }, opts...); err != nil {
		t.Fatal(err)
	}
}
func run(_ int, fn testBody, opts ...Option) error { return runNative(fn, applyOpts(opts)) }
func runNative(fn testBody, o runOptions) error {
	if o.cases <= 0 {
		return fmt.Errorf("%w: invalid test count", errRunFailed)
	}
	if o.database != "" {
		return fmt.Errorf("%w: persistent database unsupported", errRunFailed)
	}
	if len(o.replays) > 0 {
		var failures []error
		for _, s := range o.replays {
			prefix, err := choices(s)
			if err != nil {
				return err
			}
			if err := report(fn, prefix, o, false); errors.Is(err, errPropTestFailed) {
				failures = append(failures, err)
			} else if !errors.Is(err, errDidNotReproduce) {
				return err
			}
		}
		if len(failures) == 0 {
			return fmt.Errorf("%w: %w", errRunFailed, errDidNotReproduce)
		}
		return errors.Join(failures...)
	}
	r := seeded(o.seed)
	valid, invalid := 0, 0
	for valid < o.cases {
		var child *stream
		if valid+invalid > 0 || o.cases == 1 {
			child = r.spawn()
		}
		tc := newCase(child, nil)
		err := tc.invoke(fn)
		switch {
		case err == nil:
			valid++
		case errors.Is(err, errAssume):
			invalid++
			if invalid >= 50 && valid < 10 {
				return fmt.Errorf("%w: filter_too_much", errRunFailed)
			}
			if invalid > 458+100*valid {
				return nil
			}
		case failed(err):
			// Unsupported blob kinds still surface the original property failure.
			if _, e := blob(tc.tape()); e != nil {
				return fmt.Errorf("%w: %s", errPropTestFailed, err)
			}
			if len(tc.children) > 0 {
				best, _ := tc.reduceBranches(r, nil, func(trial *testCase, phase string) object {
					err := trial.invoke(fn)
					if failed(err) && trial.matches(trial.prefix) {
						return object{"verdict": "fail"}
					}
					return object{"verdict": "pass"}
				})
				if best != nil {
					return report(fn, best, o, true)
				}
				tape := tc.tape()
				for range 4 {
					trial := newCase(nil, tape)
					if !failed(trial.invoke(fn)) || !trial.matches(tape) {
						return errDidNotReproduce
					}
				}
				return report(fn, tape, o, true)
			}
			if tc.counted != nil && len(tc.nodes) == 1+int(tc.nodes[0].Value.(int64)) {
				best := tc.counted.reduce(tc.tape(), r, func(trial *testCase, phase string, eligible bool) bool { return failed(trial.invoke(fn)) })
				return report(fn, best, o, true)
			}
			return report(fn, minimizeCallback(fn, tc), o, true)
		default:
			return fmt.Errorf("%w: %w", errRunFailed, err)
		}
		if len(tc.nodes) == 0 {
			if valid == 0 {
				return fmt.Errorf("%w: unsatisfiable", errRunFailed)
			}
			break
		}
	}
	return nil
}
func failed(err error) bool { _, ok := err.(failureInvocationError); return ok }
func report(fn testBody, prefix []any, o runOptions, reproduce bool) error {
	tc := newCase(nil, prefix)
	tc.wantsOutput = true
	err := tc.invoke(fn)
	if err != nil && !failed(err) && !errors.Is(err, errAssume) {
		return fmt.Errorf("%w: %w", errRunFailed, err)
	}
	if !failed(err) || !tc.matchesReplay(prefix) {
		return fmt.Errorf("%w: %w", errRunFailed, errDidNotReproduce)
	}
	for _, note := range tc.notes {
		fmt.Fprintln(o.output, note)
	}
	if o.printBlob && reproduce {
		if s, e := blob(prefix); e == nil {
			fmt.Fprintf(o.output, "To reproduce this failure, add this option to the test:\nhegel.WithReplay(%q)\n", s)
		}
	}
	return fmt.Errorf("%w: %s", errPropTestFailed, err)
}

// Reduce scalar coordinates toward zero. Every accepted tape must replay
// exactly, including dynamic bounds, and must still fail.
func minimizeCallback(fn testBody, tc *testCase) []any {
	best := tc.tape()
	accept := func(xs []any) bool {
		test := newCase(nil, xs)
		if failed(test.invoke(fn)) && test.matches(xs) {
			best = xs
			return true
		}
		return false
	}
	for i := range best {
		v := best[i]
		try := func(value any) bool {
			xs := slices.Clone(best)
			xs[i] = value
			return accept(xs)
		}
		switch x := v.(type) {
		case bool:
			if x {
				try(false)
			}
		case int64:
			c := tc.nodes[i].Constraints
			center := min(c["max_value"].(int64), max(int64(0), c["min_value"].(int64)))
			if center == x || try(center) {
				continue
			}
			sign := int64(1)
			if x < center {
				sign = -1
			}
			a, b := uint64(0), uint64((x-center)*sign)
			for b-a > 1 {
				m := a + (b-a)/2
				if try(center + int64(m)*sign) {
					b = m
				} else {
					a = m
				}
			}
			// A smaller earlier coordinate may require increasing a later one.
			// Preserve their sum and retry the actual callback before accepting.
			x = best[i].(int64)
			if center == 0 && x > 0 {
				for j := len(best) - 1; j > i; j-- {
					y, ok := best[j].(int64)
					if !ok || y < 0 || y > math.MaxInt64-x {
						continue
					}
					xs := slices.Clone(best)
					xs[i], xs[j] = int64(0), x+y
					if accept(xs) {
						break
					}
				}
			}
		}
	}
	return best
}
