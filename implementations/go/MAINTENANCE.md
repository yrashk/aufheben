# Maintenance

## Use the local Go module

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The module path stays `hegel.dev/go/hegel` so callers can use a local Go module replacement. Tested on Linux amd64 with Go 1.26.12 and `CGO_ENABLED=0`. The module uses only the Go standard library.

Run `CGO_ENABLED=0 go test ./...` from this directory.

## Source and current scope

Adapted from [Hegel's Go frontend at d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/go). See [frontend license](LICENSE) and [engine license](LICENSE.hegel). Collections and Composite use the original generator code. The sealed TestCase, combinators, labels, primitive generators and testing.T wrapper use native Go state. The distribution code follows the other Aufheben ports.

The initial 29 upstream tests comprise the composite and filter files, the label tests with a local label type and seven reproduction tests adapted to the native runner and its invalid-argument error. The FFI stub test, CLI tests and other frontend suites are outside this initial count.

The public runner supports generation, assumptions, first failures, coordinate reduction, sum redistribution and raw and compressed mixed replay. General shrink scheduling, observable reports, persistent databases, targeting, stateful tests, temporal generators and many settings remain open. Events and targets are recorded locally without guiding search. Derandomization currently chooses a fixed seed. Panic handling and logging differ from upstream. Track portable conformance separately in [the matrix](../../CONFORMANCE.md).

The next 23 upstream tests in `generators_test.go` cover integer bounds including uint64, constants, sampling, maps and filters. The portable JSON-lines worker builds with `go build -o /tmp/go-worker ./cmd/worker`. It passed 250 unsigned windows including both sides of the sign bit.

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
frozen cases and 196 replays pass at 43 families. IP failure shrinking remains open.

## Arbitrary integers and mixed replay

`BigIntegers(lo, hi)` is an Aufheben extension using inclusive
`*big.Int` bounds. It copies the inputs and returns a fresh value for
each draw. The sampler switches distributions outside signed 128-bit
bounds. The [native tests](mixed_test.go) exercise six widths, raw
and compressed Rust tapes, mutable results, invalid constraints,
unsigned integers, exceptional floats and malformed encodings.

```go
limit := new(big.Int).Lsh(big.NewInt(1), 511)
g := hegel.BigIntegers(new(big.Int).Neg(limit), limit)
hegel.Test(t, func(tc *hegel.T) {
    x := hegel.Draw(tc, g)
    if new(big.Int).Abs(x).Cmp(limit) > 0 { tc.Fail() }
}, hegel.WithSeed(37))
```

From this directory with Go 1.26.12, run

```sh
export CGO_ENABLED=0
go test -v ./...
go vet ./...
go build -o /tmp/go-worker ./cmd/worker
cd ../../properties
for campaign in campaign unbounded repeated seams combined; do
  python -S mixed_campaign.py --offline "reports/mixed-$campaign.json" --worker /tmp/go-worker
done
python recheck.py reports/go-bigint.json --worker /tmp/go-worker
```

The final command needs the reference environment. The verifier matched
739 runs, 25,261 calls and 198 failure replays. Mixed replay covers
arbitrary integers, Booleans, IEEE choices, binary data and Unicode
strings. The portable scalar reducer works with arbitrary-precision offsets and
signed 64-bit search distances. List reduction still assumes machine
integers. General minimization of arbitrary integers and mixed tuples
remains open. See the [wide offset campaign](../../properties/README.md#wide-offset-failures).

## Counted integer sequences

The local `DrawCounted` helper draws a length followed by that many direct
integer choices. With sizing enabled, a length of four and maximum ten
gives elements in the range zero through two.

```go
err := hegel.Run(func(tc hegel.TestCase) {
    xs := hegel.DrawCounted(tc, 10, true)
    tc.Assume(len(xs)%2 == 0)
    if len(xs) >= 2 {
        tc.Fail()
    }
}, hegel.WithSeed(42), hegel.WithTestCases(32))
```

This deliberately fails. The smallest failing array contains two zeros.
Its replay tape is `[2, 0, 0]`, including the count. Pass the printed blob
to `hegel.WithReplay` to repeat the failure. The [API tests](counted_test.go)
check the callback counts and reject replays with a passing predicate.

The [exact-length campaign](../../properties/README.md#exact-length-failures)
checks standalone failures determined by length. Positive minima are tested
through maximum ten. Bounds through 65 cover reductions to zero. Arbitrary
element predicates, nested counted loops and matching every mutation in the
public runner remain outside this scope.

## Cloned streams

The local `Clone` helper creates a child for use inside the current
callback. Siblings can be revisited in any order. Use them sequentially.

```go
err := hegel.Run(func(tc hegel.TestCase) {
    child := hegel.Clone(tc)
    a := hegel.Draw(child, hegel.Integers(-10, 10))
    flag := hegel.Draw(child, hegel.Booleans())
    b := hegel.Draw(hegel.Clone(child), hegel.Integers(-10, 10))
    if flag && a+b == 8 {
        tc.Fail()
    }
}, hegel.WithSeed(100), hegel.WithTestCases(1))
```

This fails with draws `9, true, -1`. The [API tests](clones_test.go) also
reproduce the pinned oracle's blob. A replay may stop after drawing
`9` or leave the child unused. Reading a Boolean in place of the
integer still invalidates replay. The [idle chain campaign](../../properties/README.md#idle-clone-chains)
covers generation, confirmation and replay. A chain ending in one integer
also supports shrinking. For example, with seed 100 and budget ten, draw
an integer from zero through ten inside two nested children. Fail on any
positive value. Go finds four and reduces it to one in 111 callbacks,
including 96 interrupted deletion attempts.

The [unsigned boundary campaign](../../properties/README.md#unsigned-boundaries-in-cloned-streams)
covers signed, unsigned and arbitrary-precision endpoints. The distance
from the origin must fit a signed 64-bit search.

## Two sibling integers

Create both children before drawing from either one. Each child may have
its own range. The reducer visits children in creation order and runs the
callback in the order you wrote it.

```go
err := hegel.Run(func(tc hegel.TestCase) {
    left, right := hegel.Clone(tc), hegel.Clone(tc)
    g := hegel.Integers(0, 10)
    y := hegel.Draw(right, g)
    x := hegel.Draw(left, g)
    if x+y >= 7 {
        tc.Fail()
    }
}, hegel.WithSeed(100), hegel.WithTestCases(10))
```

This finds a failure and minimizes it to `left = 3`, `right = 4`.
Swapping the two draws produces the same replay blob. The
[sibling checks](../../properties/README.md#sibling-integer-boundaries)
also exercise opposite signs and arbitrary-precision endpoints. Drawing
from the first child before creating the second, more than two children,
and multiple draws per child remain outside the sibling reduction claim.

## Two integers in one child

The [pair transfer campaign](../../properties/README.md#transferring-a-sum-inside-one-child)
checks a different shape. Both integers belong to one child at the end
of a chain. Shrinking can move value from the first draw to the second.

```go
err := hegel.Run(func(tc hegel.TestCase) {
    leaf := hegel.Clone(hegel.Clone(hegel.Clone(tc)))
    x := hegel.Draw(leaf, hegel.Integers(0, 257))
    y := hegel.Draw(leaf, hegel.Integers(0, 9))
    if x+y >= 12 {
        tc.Fail()
    }
}, hegel.WithSeed(100), hegel.WithTestCases(10))
```

The smallest possible first value is three. At that point the second
must be nine. The [test](clones_test.go) checks that result, 244 callbacks,
190 interruptions and replay with both the original and a changed threshold.

Pair reduction supports identical bounds or two ranges beginning at zero.
The search permits distances up to 2⁶⁰ from the closest legal value to
zero. This leaves room for sums and coordinated moves. Larger search
distances, arbitrary pairs of bounds and longer leaves remain open.

### Repeated choices in required lists

The [larger minimum campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
checks 88 generated programs and two reductions with three to five
required integers. All 90 traces, independent failure replays and
changed thresholds matched. The smallest examples include three
identical interruptions before the engine finishes shrinking.

### Recursive replay

The worker matched all 96 [tree programs](../../properties/reports/tree-varied.json)
with one draw per program. The [replay check](../../properties/tree_replay.py)
compares the final event and consumed choices, cross-decodes the failure
in both directions, tries raw and compressed envelopes and removes the
ordinary finish marker to test rejection. After two completed retries,
the next marker is forced false even if its tape slot is missing or
stale. Run from this directory with the pinned
oracle environment active.

```bash
CGO_ENABLED=0 go build -o /tmp/go194 ./cmd/worker
cd ../../properties
python tree_replay.py reports/tree-varied.json --worker /tmp/go194
```

The [native regression](recursive_test.go) uses a tape that discards the
leaf `-2` before drawing the pair `[3, 0]`. Recursive shrinking remains
outside this replay check.

## IP address and UUID replay

`Draw(tc, IPAddresses().IPv6())` accepts saved wide host choices through
`WithReplay`. The [native replay tests](address_replay_test.go) exercise
the last address in fc00::/7, two maximum unsigned words, a changed
predicate and invalid fields. The worker also supports unconditional
IPv4 and UUID probes. This comparison covers failure immediately after
a draw. It does not establish general shrinking of address predicates.

From `properties/` with the pinned oracle, run

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go204 ./cmd/worker)
python address_replay.py reports/{lean-addresses,ipv4-prefixes}.json \
  --worker go /tmp/go204 --out /tmp/go-address-replay.json
```

All 289 cases matched for generation and replay with the original,
raw and compressed tapes. Removing the final field prevented replay.

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.
Build the worker with `go build -o /tmp/go-worker ./cmd/worker`.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    /tmp/go-worker | grep -o '"verdict":"[a-z]*"'
done
```

Expect `fail` at 34 and `pass` at 35. Both runs admit the total because
34 is divisible by 17. Change the divisor to 3 and remove the `grep`
pipeline to see the rejection error.

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    /tmp/go-worker | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
done
```

The first run fails with `[3,7,3,3]`. The readings sum to exactly 13.
With the shared limit each of three readings can reach at most 3.
This time `[3,2,1,1]` passes. Set `shrink` to `false` explicitly to
keep the first failure unchanged.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  /tmp/go-worker | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
```

The runner starts from `[3,1,10,4]`. It tries `[0]`, keeps `[1,1]`,
then tries `[1,0]`. The last attempt passes. The smallest failure is
one reading of one.

Change the seed to `275` and replace `awk` and `head` with
`sed -n '7,12p'` to see the first six shrink attempts. From
`[3,7,3,3]`, the runner keeps `[1,7]`. The packet `[1,0]` passes.
It tries seven twice as a count, but neither attempt supplies any
readings. Both stop with `interrupted`. Lowering the reading to one
gives the same smallest failure, `[1,1]`. A failing packet whose first
reading is zero still falls outside this search.

## Replay errors in public examples

The pinned Go runner keeps its error markers private. The native API
exports aliases `ErrPropertyFailed` and `ErrDidNotReproduce` for use
with `errors.Is`. Run `go test -count=1 ./...` to check the public examples
and the incompatible prefix regression. Removing the error identity
check would let a callback that reached Fail on a substituted text value
masquerade as a reproduced failure.

## Unused text on replay

V1 text declares a count of 32-bit words. The decoder rejects a
truncated suffix and retains complete non-scalar records as opaque
data. The [native regression](mixed_test.go) checks that a failure
before the text draw reproduces, while consuming the non-scalar
choice prevents reproduction. It covers both surrogate endpoints,
0x110000 and 0xffffffff.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  /tmp/go-worker | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Wide affine products

Go 1.26.12. `go test -count=1 ./...` passed, including 739 corpus runs, 25,261 calls and 198 actual failure replays. Both manual tests passed. Rejecting an empty slice failed on [] and removing the cap failed at seven. WithReplay on AAEAAAAACgEAAAAH reproduced the failure and reported no reproduction after repair.

Seed 1499001 of `properties/wide_flag_runs.py` matched 60 requests. The comparison covers integer and Boolean tuple leaves. Arbitrary heterogeneous comparisons and general product shrinking remain outside this check.

## Binary32 overflow replay (F489, F490, F499, F501, F502)

Ran `go test -count=1 ./...` (Go 1.26.12). The native test replays a negative zero ceiling,
a cancellation tie and the adjacent mantissa, then inverts the predicate.
Both README tests passed with `go test -count=1 -v -run` and the test name. Rejecting empty slices failed on [] and uncapping delivery failed at seven items.

The [paired campaigns](../../properties/README.md#rechecking-the-endpoint-repair)
matched both seeds on all 29 subsets for this path. These finite tests
cover the selected replay boundaries. They leave general shrinking open.

## Projected scalar float replay

Go 1.26.12, manual edition 2. The slice and delivery examples passed. Rejecting empty slices and removing the fee cap each produced a replayable failure.
Run `go test ./...` here. The package and example tests passed.

[Worker checks](../../properties/README.md#replaying-generated-winners) exercise 622 scalar float replays on this
path. The worker compares the projected callback with the numeric
failure window and preserves raw choice bits. A missing threshold
keeps unconditional replay. The worker still lacks exact generation
and shrinking across F507–510. Mixed tuple comparisons remain open.

## Float tuple replay

Go 1.26.12. Both edition 2 examples passed. Rejecting empty slices and removing the delivery cap each produced a replayable failure.
Run `go test ./...` here. Package and example tests passed.

[Tuple comparisons](../../properties/README.md#float-tuple-replay-repairs) cover 496 replays per tested path.
The comparator decodes the callback word and compares it with an exact integer using math/big. These checks do not establish general mixed tuple
generation or shrink parity.

## Scalar and singleton float replay

Go 1.26.12. Both edition 2 tasks passed. Rejecting empty slices and removing the delivery cap both failed.
Run `go test ./...` here. Package and example tests passed.

[Replay checks](../../properties/README.md#scalar-and-singleton-repairs) cover 622 earlier outcomes and 336 new
steps per path. Scalar and tuple replay use the same exact integer comparison. The engine checks binary32 bounds before taking an exclusive step.
The wire protocol does not distinguish exception types on rejected
requests. Exact shrinking at the largest finite value remains open.
