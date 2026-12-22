# Native Go frontend

The module path stays `hegel.dev/go/hegel` so callers can use a local Go module replacement. Tested on Linux amd64 with Go 1.26.12 and `CGO_ENABLED=0`. The module uses only the Go standard library.

```go
hegel.Test(t, func(tc *hegel.T) {
    xs := hegel.Draw(tc, hegel.Lists(hegel.Integers(-10, 10)).MaxSize(8))
    if len(xs) > 8 { tc.Fail() }
}, hegel.WithSeed(17))
```

Run `CGO_ENABLED=0 go test ./...` from this directory.

## Source and current scope

Adapted from [Hegel's Go frontend at d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/go). See [frontend license](LICENSE) and [engine license](LICENSE.hegel). Collections and Composite use the original generator code. The sealed TestCase, combinators, labels, primitive generators and testing.T wrapper use native Go state. The distribution code follows the other Aufheben ports.

The initial 29 upstream tests comprise the composite and filter files, the label tests with a local label type and seven reproduction tests adapted to the native runner and its invalid-argument error. The FFI stub test, CLI tests and other frontend suites are outside this initial count.

The public runner supports generation, assumptions, first failures, coordinate reduction, sum redistribution and raw integer/boolean replay. General shrink scheduling, observable reports, persistent databases, targeting, stateful tests, temporal generators and many settings remain open. Events and targets are recorded locally without guiding search. Derandomization currently chooses a fixed seed. Panic handling and logging differ from upstream. Track portable conformance separately in [the matrix](../../CONFORMANCE.md).

The next 23 upstream tests in `generators_test.go` cover integer bounds including uint64, constants, sampling, maps and filters. The portable JSON-lines worker builds with `go build -o /tmp/go-worker ./cmd/worker`. It passed 250 unsigned windows including both sides of the sign bit. Unsigned failure replay is still open.

The portable verifier initially matched 635 runs, 21,954 calls and all
196 failure replays. It skips 66 text, bytes, tree and float runs.
The [historical audit](../../properties/reports/go-audit.json) passed
3,224 generated inputs and 12 reduced witnesses. Scalar thresholds,
mapped failures and list sums have an exact trace schedule on those cases.
The callback runner uses its own simpler coordinate reducer.

```sh
go test -v -run TestPortableCorpus
go build -o /tmp/go-worker ./cmd/worker
cd ../../properties
python audit.py --out /tmp/go-audit.json --worker /tmp/go-worker
```

## Complete frozen corpus at 41 families

Adding binary, Unicode, bounded recursive trees and both float widths
removed the verifier's skip list. All 701 runs, 24,005 calls and 196
replays passed. The [new campaign](../../properties/reports/go-41.json)
covered 1,640 fresh programs. The native suite includes 88 upstream tests
and two local tests. Additional selections cover maps, dependent flat maps,
OneOf, Optional, recursive limits and primitive generation. The recursive
mutation labels must distinguish leaf callbacks from subtree callbacks.

```sh
python -S conformance.py --worker /tmp/go-worker
python differential.py --replay-all reports/go-41.json --worker /tmp/go-worker
python differential.py --cases 40 --vary-budget --out /tmp/fresh.json --worker /tmp/go-worker
```

The IP generator supports both versions and automatic selection.
The complete upstream OneOf, Optional and IPAddresses test file brings
the selection to 91 upstream tests plus two local tests. IP generation
uses network-order bytes and math/big for large host offsets. All 716
frozen cases and 196 replays pass at 43 families. General integer ranges
above uint64 and IP failure shrinking are still open.
