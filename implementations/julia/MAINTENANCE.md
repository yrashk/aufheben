# Maintenance

## Prepare the Julia project

**From scratch.** This package introduces a new API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Native Julia 1.11 package. The worker and tests use JSON.jl for the portable protocol. Replay uses libz shipped with Julia on Linux. The runtime has no Rust library, subprocess or fixture dependency.

Run from this directory on 64-bit Julia.

```sh
julia --project -e 'using Pkg; Pkg.instantiate()'
julia --project test/runtests.jl
julia --project worker.jl
```

The [worker](../../properties/README.md) reads one request per line. Integer generation includes 64-bit boundaries, narrow CDF windows and the two-word range sampler. The portable interpreter shrinks scalar and affine thresholds and nonnegative list sums. The public API offers integer, boolean, float, text and byte generators, mapping, sampling and first-failure checks. General callback rejection remains open. See [open coverage](../../CONFORMANCE.md).

Distribution algorithms follow Hegel and the other Aufheben ports. See [Hegel's license](LICENSE.hegel), [the SunPro notice for the inverse-CDF tail](LICENSE.expm1) and [source inventory](../PORTS.md).

Tested on Julia 1.11.9 with JSON.jl 1.14.0. The native verifier matched all 739 runs, 25,261 calls and 198 failure replays. The worker also passed the [historical audit](../../properties/reports/julia-audit.json) of 3,224 inputs and 12 reduced witnesses, [250 value programs](../../properties/reports/julia-values.json), [400 dependent edge programs](../../properties/reports/dependent-edges.json) and [1,280 new inputs](../../properties/reports/julia-40.json) across all 40 families.

From `properties/` with the pinned oracle environment active, use

```sh
python -S conformance.py --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
python audit.py --out /tmp/julia-audit.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
python differential.py --replay-all reports/julia-40.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
python differential.py --cases 32 --vary-budget --out /tmp/fresh.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
```

## Mixed replay and arbitrary integers

`integers` accepts explicit BigInt bounds. Use `tuples` to draw multiple
fields from the same stream. A false result raises `PropertyFailure`
with the recorded tape in `blob`. Replay requires the same choice types,
valid values under the current constraints and another false result.

```julia
using Aufheben
limit = big(1) << 511
g = tuples(integers(-limit, limit), floats(width=32), binary(1, 8), text(1, 8))
property = x -> isempty(x[3])
try
    check(property, g; seed=37, cases=1)
catch err
    err isa PropertyFailure || rethrow()
    check(property, g; reproduce=err.blob)  # raises the reproduced failure
end
```

The replay seed and index describe the current invocation. The tape
stores choices only. Exception classification, arbitrary failure
minimization and wide threshold shrinking remain open.

After installing dependencies, run these commands from `properties/`.

```sh
worker='julia --project=../implementations/julia ../implementations/julia/worker.jl'
python -S replay_constraints.py --offline reports/replay-constraints.json --worker "$worker"
for campaign in campaign unbounded repeated seams combined; do
  python -S mixed_campaign.py --offline "reports/mixed-$campaign.json" --worker "$worker"
done
python recheck.py reports/julia-bigint.json --worker "$worker"
```

The first two checks use stored oracle data. The final command needs the
Python reference environment.

The [fixed pair checks](../../properties/README.md#fixed-pair-worker-rechecks)
cover two equally bounded integers in 0…hi with a positive sum threshold,
including interrupted attempts, redistribution and prefix replay.

### Counted draws

The portable worker supports a zero-based count followed by that many
integers, optionally narrowing the element range with the count.
It checks divisibility after consuming all draws. The native tests
cover prefix extension, repair after a copied count, malformed replay
and self-hosted range and verdict properties. The worker also
[shrinks empty-sequence failures](../../properties/README.md#shrinking-counted-draws-to-zero).
Tests cover [one- and two-element minima](../../properties/README.md#shrinking-counted-draws-to-two)
and [minima through ten](../../properties/README.md#upper-counted-minima)
with count limits up to ten. To check the historical mutations from
`properties/`, build the workers and run

```bash
python recheck.py reports/lean-{counted-before,counted,sized}.json \
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --worker ../implementations/nim/build/worker
```

See the [filtered campaign](../../properties/README.md#filtered-counted-draws)
for the rejection and health check comparisons.

Short replay bodies up to 8,192 bytes use a native single-block encoder
following miniz_oxide 0.8.9 ([license](LICENSE.miniz)). When the Huffman
table describing the block needs a code longer than seven bits, the
encoder redistributes code lengths. The regression test checks the
exact recording of a 31-item list reduced from [seed 713414](https://yrashk.com/aufheben/findings.html#F258)
and decodes it back to the original signed values. Bodies above 8,192 bytes
use zlib, which may produce different strings for the same choices.
See [F126](https://yrashk.com/aufheben/findings.html#F126).

The matcher searches groups of three candidates and checks for a
longer match at the next byte through length 127. The native regression
uses 291 zero bytes in a 300-byte tape body, exercising the length-258
symbol with no extra bits. The Julia worker matched all 321 traces and
failure blobs in the two reports, including the reduced witness.
To repeat from `properties/` after building, run

```bash
python report_matrix.py reports/branch-blocks-before.json reports/branch-blocks.json \
  --out /tmp/julia-blocks.json \
  --worker julia 'julia --project=../implementations/julia ../implementations/julia/worker.jl'
```

### Child streams

```julia
using Aufheben
g = tuples(cloned(integers(-8,8)), cloned(tuples(booleans(), integers(0,10))))
check(g; seed=73, cases=128) do (left, right)
    -8 <= left <= 8 && 0 <= right[2] <= 10
end
```

`cloned(g)` creates one child when drawn. The child advances its own random
stream and inherits sampling parameters. Nested integer and Boolean tapes
preserve creation order, including unused children. Replaying a child
cannot borrow a missing value from its parent or sibling.

The worker also accepts interleaved stream programs and reduces failures
in chains ending in one or two integers, or two root children with one
integer each. These reducers target the portable sum and window predicates.
Offsets may be arbitrary precision. The search distances must fit a native
`Int`. The public `check` reports and replays the original failure. General
shrinking of arbitrary Julia callbacks and arbitrary clone trees remains open.

### Repeated choices in required lists

At seed 1451875 and budget one, draw three or four integers from 0–2.
Fail if the sum reaches one. The reference tries three deletions in
succession that all stop at the same missing integer. The [native tests](test/runtests.jl)
check all three interruptions and replay the final list. They repeat
the check with a threshold of two.

From `properties/`, generate the two fresh reports in the
[required list campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
and run the Julia worker.

```bash
w='julia --project=../implementations/julia ../implementations/julia/worker.jl'
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json /tmp/sf187.json --worker "$w" --replay --check-fixed
```

Julia 1.11.9 matched all 88 generated larger-minimum programs, two
reductions and 528 varied-budget sum programs. All 446 failing runs
passed independent replay and the changed-threshold checks. These
checks cover the portable sum predicate.

## Shrink order after deleting a list element

With seed 1451900 and budget three, draw three to five integers from
zero through three and fail on a sum of nine. After accepting
`[3,3,3]`, the reference tries `[3,0,3]` before `[1,1,1]`.
The original Julia worker tested the equal elements together first.
The [native test](test/runtests.jl) checks six consecutive probes,
the complete callback count, replay and a raised threshold.

From `properties/` with the pinned oracle, generate `/tmp/after190.json`
using the [list order checks](../../properties/README.md#list-order-checks-after-the-scheduler-change).
Then run

```bash
w='julia --project=../implementations/julia ../implementations/julia/worker.jl'
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple}.json /tmp/after190.json --worker "$w" --replay --check-fixed
python recheck.py reports/{pair-limit,pair-cache,fixed-pair-wide,nim-redistribution-before,list-minima-extra}.json --worker "$w" --replay --check-fixed
```

Julia 1.11.9 matched 196 generated cases and four reductions on the
first run, then 196 generated cases, one reduction and 19 witnesses
on the second. All 267 failures passed independent replay and a
changed predicate. These results describe the portable programs.

## IP addresses and UUIDs

Use `ipv4()` for dotted addresses or `ipv4(0xc0000200,24)` for the
inclusive range 192.0.2.0 through 192.0.2.255. A subnet requires a
canonical base. `ipv6()` and `uuids(version=4)` return 32 lowercase
hex digits. `ipv6(mixed=true)` also draws dotted IPv4 addresses.
UUID versions 1 through 5 set version and variant bits. Only the
unversioned default can opt into the nil branch with `uuids(allow_nil=true)`.

```julia
using Aufheben

check(ipv4(0xc0000200,24), seed=1452048) do ip
    startswith(ip,"192.0.2.")
end
```

The [native tests](test/runtests.jl) exercise failure reproduction,
changed predicates, truncated tapes, mixed addresses and a 121-bit host
offset. The following check from `properties/` matched 289 unshrunk failure
tapes and both compression envelopes. General address shrinking remains
open.

```bash
python address_replay.py reports/{lean-addresses,ipv4-prefixes}.json \
  --worker julia 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --out /tmp/julia-address-replay.json
```

### Text after the last draw

A V1 tape can end with unused text containing a surrogate or a value
above U+10FFFF. The decoder preserves these 32-bit words as an opaque
field. Consuming the field as a string fails. A truncated field makes
the whole tape invalid, even when unused. The native tests cover both
cases and verify a lossless round trip of the unused bytes.

## Can a shared limit silence the alarm?

A meter sends up to ten readings and raises an alarm if they add up
to 13 or more. Run the same seed twice after building the worker.

```sh
julia --project=. worker.jl <<'END'
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":13,"shrink":false},"seed":275,"budget":1}
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":true,"fail_at":13,"shrink":false},"seed":275,"budget":1}
END
```

The first number in each tape tells you how many readings to expect.

| Limit | First tape | Total | Result |
| --- | --- | ---: | --- |
| Ten per reading | `[3, 7, 3, 3]` | 13 | Fail |
| Ten shared | `[3, 2, 1, 1]` | 4 | Pass |

Sharing gives each reading at most three units. Lower `fail_at` to
four to see both packets trigger the alarm. With shrinking off, the
runner keeps the packet that first triggered it.

## Why try a larger packet after reaching zero?

Suppose a meter must report a positive total. An empty packet already
breaks that rule. The shrinker still checks nearby counts. Watch the
first three probes by sending this line to the worker.

```json
{"seed":0,"budget":2,"program":{"kind":"counted-sum","lo":0,"hi":5,"sized":false,"fail_at":0,"fail_through":0,"shrink":true}}
```

| Draws | What the meter received | Verdict |
| --- | --- | --- |
| `[1, 4]` | One reading of four | Pass |
| `[5, 2, 3, 0, 4, 5]` | Five readings totaling fourteen | Pass |
| `[2]` | A count of two with no readings available | Interrupted |

Add `"multiple_of": 3` inside `program`. The first two totals now
get rejected. The third probe still runs out of readings. The final
tape stays `[0]`, the count followed by no readings.

## Which reading broke the silence?

A disconnected meter should report only zeros. The first packet to
break that rule contains a one and a zero. Can we drop either reading?

Send this request to the worker.

```json
{"seed":42,"budget":16,"program":{"kind":"counted-sum","lo":0,"hi":2,"sized":false,"fail_at":1,"shrink":true}}
```

The runner tries an empty packet. It passes. Keeping just the first
reading still exposes the signal, so the runner accepts `[1, 1]`.
The first one is the count. Replacing the remaining reading with
zero makes the test pass again.

Add `"fail_through": 1` inside `program`. The last probe, `[1, 2]`,
now passes. The smallest failure stays the same under both rules.

## Can seven shrink to one?

Send the request below to the worker. Look for the first failure
and the two attempts marked `"accepted": true`.

```json
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":1,"shrink":true}}
```

| Readings | Tape | What changed |
| --- | --- | --- |
| 7, 3, 3 | `[3, 7, 3, 3]` | First signal |
| 7 | `[1, 7]` | Dropped the last two readings |
| 1 | `[1, 1]` | Lowered the remaining reading |

Why does `[7]` appear twice in the trace? Removing the count leaves
seven in the count position. Each attempt now asks for seven readings
and has none left. Both are interrupted. A single reading of seven
needs **two** choices, `[1, 7]`.

## Callback reduction

`shrink=true` shares the scalar reducer with the program interpreter.
The judge reconstructs the generator's public value on every unique
probe. Repeated probes use the cached verdict. Confirmations and final
replay execute the callback again. For interval widths through `typemax(Int)`, one raw
integer uses that schedule. Wider values and compound integer/Boolean
callbacks use local coordinate reduction. The generator reruns with a
strict prefix, and unused suffix choices drop from the final blob.
The packet at seed 275, budget 1 produces the same final two choices
and blob as the pinned counted runner. The probe schedule differs.
General extension, child streams and nonnumeric shrinking remain open.

Run the native tests here. From the oracle environment, compare the
public callback sequence, final value and blob on 20 scalar programs.

```sh
julia --project test/runtests.jl
python ../../properties/julia_callbacks.py > /tmp/julia-callbacks.jsonl
julia --project test/callback.jl < /tmp/julia-callbacks.jsonl
```

The same comparison also runs ten packet searches and checks the first
input, the passing zero prefix, the final failing tuple and blob, replay
and a changed threshold. Seed 7 with limit two and one case produced
`[2,0,1]`. The previous reducer kept both readings. Retrying the suffix
after lowering the selector yields `[1,1]`. The zero-prefix and retry
regression spans limits two through ten, including seed 2 at limit ten.
The [coarse pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/coarse.rs)
motivates the three retries. Here only strictly shorter shapes qualify.
Same-length changes of choice type and exact callback order remain open.
