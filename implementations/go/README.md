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
