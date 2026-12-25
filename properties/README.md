# Port conformance

A worker reads one UTF-8 JSON object per line and flushes one JSON response
per request. It must reset engine state between requests. Keep stdout for
the protocol. Each generation request contains only `program`, `seed` and `budget`.
The response contains `trace` and `result`. See
[the shared fixture format](../fixtures/README.md) and
[worker examples](../README.md#check-an-implementation). Preserve JSON types
and integer precision. The harness checks draws, individual choice nodes,
partial draws, verdicts, phases, shrink acceptance, final results and blobs.

For floating-point bounds preserve the sign in input numbers such as
`-0.0`. In observations the negative zero choice and any negative zero
bound use `["float",["integer","9223372036854775808"]]`. The callback
uses `["f64","8000000000000000"]`. Positive zero stays numeric `0.0` in
the observation and has sixteen zero digits in the callback. Compare
the bits even when numeric equality would identify both zeros.

Run from this directory. Substitute the port command after `--worker`.
The offline runner uses the Python standard library and the frozen corpus.
Each port should also provide a native standalone check, including actual
replay of every failure blob and properties running on its own engine.

```sh
python3 -S conformance.py --worker racket ../implementations/racket/worker.rkt
```

Use a separate environment to produce oracle data and run fresh comparisons.

```sh
python3 -m venv /tmp/aufheben-reference
. /tmp/aufheben-reference/bin/activate
python -m pip install -r requirements.txt
python -m unittest -q
python reference.py --check
python reference.py --extra ../fixtures/extra.json --check
python composition.py --check
python oracle.py --check
python budgets.py --check
python outcomes.py --check
python dependent_edges.py --check
python unsigned64.py --check
python differential.py --vary-budget --cases 50 --out /tmp/campaign.json --worker racket ../implementations/racket/worker.rkt
```

Run the [differential procedures](DIFFERENTIAL.md) for minimized witnesses
and negative controls. Never include a reference library in the port.

## Mixed primitive replay

The replay operation runs on 13 worker paths with different generator coverage. Send
`{"op":"replay","program":...,"blob":...}` with a tuple program. The
worker draws once from the blob, applies an always-failing predicate
and returns `event` (final draws, verdict, phase and choice nodes) plus
`blob` re-encoded from consumed choices. Missing or incompatible requested choices
must produce an error. A failure may leave a valid suffix unused. The event includes the reconstructed
nodes for comparison with the original final observation. The Python
replay callback itself may omit observations.

The [mixed campaign](mixed_campaign.py) uses Hegel to permute five fields,
vary constraints and draw unsigned seeds. Each program contains an
integer, Boolean, bounded float, byte array and Unicode string. The
producer disables shrinking to keep arbitrary values in the tape. It
compares the original final observation with native generation and replay,
compares uncompressed payloads byte for byte and replays the native tape
through the original engine. The offline check verifies the saved events
and payloads without importing Hegel. Both modes include negative controls.

From this directory after building Java, run

```sh
python mixed_campaign.py --seed 15382917307428368723 --cases 128 --worker 'racket ../implementations/racket/worker.rkt' --worker ../implementations/java/worker.sh --out /tmp/mixed.json
python -S mixed_campaign.py --offline reports/mixed-campaign.json --worker 'racket ../implementations/racket/worker.rkt' --worker ../implementations/java/worker.sh
```

Only the program and seed go to the generation worker. Only the program
and incoming tape go to the replay worker. Integer tags apply recursively
to request fields and observations. Different valid DEFLATE streams may
encode identical payloads. The two shrunk examples in
[mixed-replay.json](reports/mixed-replay.json) exercise raw and compressed
envelopes separately.

The [unbounded campaign](reports/mixed-unbounded.json) adds 256 generated
programs and four directed width-32 tuple controls. Seeds 25, 77, 84 and
203 cover positive infinity, negative zero, a noncanonical NaN and
negative infinity respectively. Run from this directory with

```sh
python mixed_campaign.py --unbounded --seed 17993070681365786234 --cases 256 \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/java/worker.sh --out /tmp/unbounded.json
```

To replay without the reference wheel, replace the first line up to the
backslash with `python -S mixed_campaign.py --offline reports/mixed-unbounded.json`
and omit `--out /tmp/unbounded.json`.

The [repeated-field campaign](reports/mixed-repeated.json) permutes
two float widths, two binary fields, two Unicode fields, an integer and a
Boolean. One float is bounded and the other is unrestricted. A two-field
control isolates [F54](https://yrashk.com/aufheben/findings.html#F54).
Build the native workers first. Run the six paths together with

```sh
python mixed_campaign.py --repeated --seed 15481357421707484504 --cases 128 \
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/java/worker.sh --out /tmp/repeated.json
```

### Signed integer boundaries in mixed tuples

The [integer campaign](reports/mixed-seams.json) adds a singleton and
a three-value interval around a signed power of two. The exponents include
7, 15, 31, 53, 63, 64, 127, 128, 255 and 511. Permuting these fields with
other choices checks both signed encoding and stream position. Run from
this directory after building the workers.

```sh
python mixed_campaign.py --seams --seed 13896047582396645230 --cases 160 \
  --worker 'node ../implementations/typescript/dist/worker.js' \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/java/worker.sh --out /tmp/seams.json
```

The oracle test `test_signed_integer_tape_boundaries` independently builds
the expected two-choice payload with signed little-endian bytes for
both signs and all three offsets at every exponent. The comparison
requires exactly one complete zlib stream for compressed tapes.

### Combined mixed choices

[The combined campaign](reports/mixed-combined.json) combines repeated
fields, unbounded floats and signed integer boundaries in the same
tuple. It includes 96 generated programs and five directed controls.
Build the Go worker as described in [its README](../implementations/go/README.md).
To repeat the nine-worker comparison, use the command above with its
first line replaced by

```sh
python mixed_campaign.py --repeated --seams --unbounded --seed 14487932580469741442 --cases 96 --worker /tmp/go-worker \
```

Change the output path to `/tmp/combined.json`. Both live and offline
runs now check the first case in a raw envelope and in a zlib stream
using stored blocks, including when compression increases size. Each
worker must return identical events and consumed choice bytes for both.

### Replay after a constraint changes

[The constraint report](reports/replay-constraints.json) records 16 fresh
permuted programs and eight edits each. For integer and float bounds,
byte lengths and Unicode alphabets, one edit preserves every legal value
and one excludes the recorded value. The worker must first replay the
unaltered program. On a compatible edit it must report the same draws
and consumed choices with updated constraints. The Rust replay callback
omits nodes, so the recorder obtains the updated constraint from a fresh
Rust generation. For disjoint edits the reference must raise
`DidNotReproduce`. The worker protocol checks for an error without an
event and does not compare exception text.

```sh
python replay_constraints.py --seed 4394917410414095172 --cases 16 \
  --out /tmp/replay-constraints.json \
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --worker /tmp/go-worker \
  --worker 'node ../implementations/typescript/dist/worker.js' \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/java/worker.sh
```

The live command prints 64 expected reference rejection diagnostics.
For offline use replace the first two lines with
`python -S replay_constraints.py --offline reports/replay-constraints.json \`.
Run `python -S -m unittest test_replay_constraints` to verify the harness
rejects stale constraints and workers that accept or reject everything.

### Partially overlapping bounds

[The overlap campaign](reports/replay-overlap.json) splits nonconstant
integer, byte length and text length intervals at the midpoint. The
left edit keeps the lower half. The right edit moves the lower bound
above the midpoint and extends the upper bound by one. Both edited
domains contain legal values from the original domain. Exactly one
contains the recorded choice. Text lengths count Unicode scalars and
binary lengths count decoded bytes. The report includes 96 integer,
86 byte length and 86 text length edits.

```sh
python replay_constraints.py --overlap --seed 8569098848167704106 --cases 48 \
  --out /tmp/replay-overlap.json \
  --worker ../implementations/cpp/build/check \
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --worker /tmp/go-worker \
  --worker 'node ../implementations/typescript/dist/worker.js' \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/java/worker.sh
```

The reference prints 134 expected rejection diagnostics. For offline
use pass `--offline reports/replay-overlap.json` with the worker options.

### Float replay at signed zero

The [float split](reports/replay-float-split.json) draws 64 mixed
programs with a float in `[-1, 1]` and adds four directed examples for
positive and negative zero at both widths. Replay against `[-1, -0.0]`
and `[+0.0, 1]` must accept exactly the half matching the recorded
binary64 sign. The original Rust core checks both edits. A separate
Rust generation supplies the expected revised constraints.

```sh
python replay_constraints.py --float-split --seed 338126711053667570 --cases 64 \
  --out /tmp/replay-float-split.json \
  --worker ../implementations/nim/build/worker \
  --worker ../implementations/cpp/build/check \
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --worker /tmp/go-worker \
  --worker 'node ../implementations/typescript/dist/worker.js' \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/java/worker.sh
```

The reference prints 68 expected rejection diagnostics. For offline
use pass `--offline reports/replay-float-split.json` with the worker options.

### Changing float width on replay

The [width campaign](reports/replay-width.json) changes one unbounded
float width at a time in 96 generated tuples with two floats each.
Fourteen directed controls include both zero and infinity behavior,
a noncanonical NaN, overflow remapping and subnormal rejection. The
recorder independently computes callback bits from the raw choice and
compares them with Rust replay. Unedited fields and consumed tape bytes
must stay identical. See [F56](https://yrashk.com/aufheben/findings.html#F56).

```sh
python replay_constraints.py --width-change --cases 96 --seed 15954261213066504461 \
  --out /tmp/replay-width.json \
  --worker ../implementations/nim/build/worker \
  --worker ../implementations/cpp/build/check \
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --worker /tmp/go-worker \
  --worker 'node ../implementations/typescript/dist/worker.js' \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/java/worker.sh
```

The reference prints 18 expected rejection diagnostics. For offline use
pass `--offline reports/replay-width.json` with the worker options.

### Mixed machine integer tapes

`--integer-tapes` permutes full signed and unsigned 64-bit draws with
two intervals near bit boundaries. A Boolean at either end makes reversed
programs incompatible. Check generation, final callbacks, exact decompressed
bytes, alternate compression, extended programs and reversed programs.
The live run also asks the original core to replay each worker's output.
Repeat `--worker` to compare multiple engines in one run.

```bash
worker=../implementations/rust/target/debug/check
python mixed_campaign.py --integer-tapes --cases 96 --seed 18227796369404767771 --out /tmp/integer-tapes.json --worker "$worker"
python -S mixed_campaign.py --offline reports/mixed-integer-tapes.json --worker "$worker"
```

### Shifted integer failure windows

Generate a failure interval containing a power of two or its negative.
Vary the generator bounds independently around that point, up to a width
of 65,535. The [semantic test](test_oracle.py) checks verdicts and accepted
steps. If generation finds a failure, the expected minimum is zero clamped
to the failure interval. This also covers generator ranges crossing zero.

```bash
python differential.py --family shifted-window --cases 160 --vary-budget --seed 3761082315886462321 --out /tmp/shifted-window.json --worker ../implementations/rust/target/debug/check
python -m unittest test_oracle.OracleProperties.test_shifted_window_minimum
python recheck.py reports/shifted-window.json --worker 'racket ../implementations/racket/worker.rkt' --worker ../implementations/rust/target/debug/check
```

### Fixed pair sum

`fixed-pair-sum` generates exactly two integers from zero through a shared
upper bound, then fails when their sum reaches a threshold. The oracle
checks the lexicographic minimum and interrupted draws. The retained
[initial Rust report](reports/fixed-pair-before.json) contains three
reduced discrepancies. The first 128 programs overlap the 256-case rerun.
A second seed supplies a separate campaign.

From this directory with the Rust worker built, use a fresh directory
for exporting full traces. Both native verifiers consume the same files.

```bash
worker=../implementations/rust/target/debug/check
out=$(mktemp -d)
for seed in 15522275302122066163 3169189817856574318; do
  python differential.py --family fixed-pair-sum --cases 256 --vary-budget --seed "$seed" --out "$out-$seed.json" --worker "$worker"
done
python recheck.py reports/{fixed-pair-before,fixed-pair,fixed-pair-fresh}.json --worker 'racket ../implementations/racket/worker.rkt' --worker "$worker"
python differential.py --replay reports/fixed-pair-before.json --export "$out/reduced.json" --worker "$worker"
python differential.py --replay-all reports/fixed-pair-fresh.json --export "$out/fresh.json" --worker "$worker"
"$worker" "$out"
for file in "$out"/*.json; do racket ../implementations/racket/compare.rkt "$file"; done
```

### Fixed pair replay

The `fixed-pair-bytes` family shifts the threshold and upper bound around
signed byte widths and powers of two. After building the workers, run
these commands in Bash from this directory.

```bash
(cd ../implementations/go && go build -o /tmp/auf-go ./cmd/worker)
workers=(--worker /tmp/auf-go --worker 'python -S ../implementations/python/worker.py'
         --worker 'python -S ../implementations/python/frontend_worker.py'
         --worker 'racket ../implementations/racket/worker.rkt'
         --worker ../implementations/rust/target/debug/check)
python differential.py --family fixed-pair-bytes --seed 8712059438171638153 --cases 128 --vary-budget --out /tmp/pair-bytes.json --worker /tmp/auf-go
python recheck.py reports/fixed-pair*.json "${workers[@]}"
python pair_replay.py reports/fixed-pair-bytes.json "${workers[@]}"
```

For every failure replay two, one and zero choices, then require rejection
on an extra draw, a passing threshold and a reduced upper bound. The original
core checks each positive variant and the first set of negative controls.
Divergence diagnostics for those controls are expected. Workers must return
the exact consumed choice bytes even when the input tape contains more.

### Replay every tuple prefix

Both modes of `mixed_campaign.py` now replay every strict prefix of each
tuple, including the empty tuple. The live run checks the original core
at each stopping point. Workers return their consumed choices. The checker
slices the original payload at record boundaries and updates only the
count, preserving the original float bits and signed integer widths.

From this directory in Bash after building all workers, run

```bash
workers=(--worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl'
  --worker /tmp/auf-go --worker 'node ../implementations/typescript/dist/worker.js'
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb'
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll'
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll'
  --worker 'python -S ../implementations/python/worker.py'
  --worker 'python -S ../implementations/python/frontend_worker.py'
  --worker 'racket ../implementations/racket/worker.rkt'
  --worker ../implementations/java/worker.sh --worker ../implementations/cpp/build/check
  --worker ../implementations/nim/build/worker)
python mixed_campaign.py --repeated --seams --unbounded --seed 1162635135058609146 --cases 48 --out /tmp/prefix-mixed.json "${workers[@]}"
workers+=(--worker ../implementations/rust/target/debug/check)
python mixed_campaign.py --integer-tapes --seed 3805626539963124969 --cases 64 --out /tmp/prefix-integers.json "${workers[@]}"
python -S mixed_campaign.py --offline reports/prefix-integers.json "${workers[@]}"
```

### V1 decoder boundaries

The [decoder report](reports/v1-decoder.json) records a one-Boolean tuple
from the pinned frontend. It covers every possible value byte in a raw
and a compressed tape, plus 32 Hegel-generated combinations of a Boolean
byte and an arbitrary suffix. Each combination runs with the suffix
inside a raw payload, inside a compressed payload, after a zlib stream
and with a second zlib stream encoding the opposite Boolean. Eight
invalid cases exercise incomplete records, unknown tags and broken zlib
streams. Successful replays must re-encode a canonical 0 or 1.

Use the 13-worker Bash array from [tuple replay](#replay-every-tuple-prefix).

```bash
python decoder_campaign.py --seed 11622969135701482301 --cases 32 --out /tmp/v1-decoder.json
python -S decoder_campaign.py --offline reports/v1-decoder.json "${workers[@]}"
python -m unittest test_decoder_campaign
```

The mixed campaign also replaces a Boolean byte with 255 in each tuple,
adds an undeclared byte and a second compressed stream, and checks
that the other choices retain their exact bits. The payload checker
remains strict for worker output. Input compatibility allows more than
the canonical encoder emits.

### Historical integer records

The [integer report](reports/integer-decoder.json) uses Python 0.6.1
and libhegel 0.53.8 as the input decoder. For each legacy integer subtag,
test six bit patterns and truncate a record. Add tag 10 zero and padded
positive and negative numbers through ±2²⁵⁶. Hegel draws another 64
combinations of subtag, value and sign padding. Run each input raw
and compressed. A following Boolean checks record alignment. For malformed
records the Boolean comes first so skipping the unread tail would cause
a false acceptance. On successful replay, check the full event and
minimal signed little-endian tag 10 output, including one byte for zero.

Use the same worker array as for the Boolean decoder.

```bash
python integer_decoder.py --seed 7241936 --cases 64 --out /tmp/integer-decoder.json
python -S integer_decoder.py --offline reports/integer-decoder.json "${workers[@]}"
python -m unittest test_decoder_campaign
```

### OCaml integer boundaries

The [integer-int63 campaign](reports/integer-int63.json) crosses −2⁶² and
2⁶² where Yojson changes between machine integers and decimal literals.
It varies the interval width around the 256 cutoff, at 1,024 and up to
2⁵⁹. Bounds within the signed 64-bit JSON range must remain numbers.
Use the [prefix replay worker array](#replay-every-tuple-prefix) including Rust.

```bash
workers+=(--worker ../implementations/ocaml/_build/default/check.exe)
python recheck.py reports/integer-int63.json "${workers[@]}"
```

### Shifted divisibility

[The original report](reports/shifted-divisible.json) preserves a reduced
failure on the initial native OCaml reducer. This property draws a range
around a positive or negative power of two, a divisor and a failure window
containing a multiple. Suppress the early filter check and vary the budget.
This tests whether a mutation can cross a run of rejected choices and still
be accepted. Compare candidate order, acceptance and the final blob.

```bash
w=../implementations/ocaml/_build/default/check.exe
python differential.py --family shifted-divisible --cases 128 --vary-budget --seed 3462594792023740148 --out /tmp/shifted.json --worker "$w"
python differential.py --family shifted-divisible --cases 256 --vary-budget --seed 6817715409010453212 --out /tmp/shifted-second.json --worker "$w"
python recheck.py reports/{shifted-divisible,shifted-divisible-order-before,ocaml-shrink}.json --worker "$w"
```

For the [third campaign](reports/shifted-divisible-verified.json), use
the same worker array as for the OCaml integer boundaries above.

```bash
python differential.py --family shifted-divisible --cases 96 --vary-budget --seed 77754557384904214 --out /tmp/shifted-verified.json --worker "$w"
python recheck.py reports/{shifted-divisible,shifted-divisible-order-before,shifted-divisible-verified}.json "${workers[@]}"
```

### Wide fixed pairs

The [fixed-pair-wide campaign](reports/fixed-pair-wide.json) includes
bounds and thresholds around 2⁵³ and up to 2⁶⁰. Both the sum and its
threshold fit a signed 63-bit OCaml integer. Using binary64 to transport
them can change the result. Use the five workers in [fixed pair replay](#fixed-pair-replay)
and the OCaml executable.

```bash
workers+=(--worker ../implementations/ocaml/_build/default/check.exe)
python differential.py --family fixed-pair-wide --seed 935308182282217640 --cases 96 --vary-budget --out /tmp/fixed-pair-wide.json --worker ../implementations/ocaml/_build/default/check.exe
python recheck.py reports/{ocaml-pairs,ocaml-pairs-small,fixed-pair-wide}.json "${workers[@]}"
python pair_replay.py reports/fixed-pair-wide.json "${workers[@]}"
```

### List element spans

`sum-span` draws lists with maximum sizes from three to eight and values
in 0…hi, where hi is between one and three. Repeated integers exercise
deletion after a successful attempt. The semantic test checks single-element
minima and the callback order for [F06](https://yrashk.com/aufheben/findings.html#F06).
The separate comparison requires the [original OCaml adapter](../baselines/README.md)
in the supplied cache and a built native OCaml worker. It checks draws,
verdicts and status in both modes, including the original ungrouped default.

```bash
w=../implementations/ocaml/_build/default/check.exe
python differential.py --family list --family list-precision --family list-boundaries --family sum-span --family sum --cases 96 --vary-budget --seed 310927486143282335 --out /tmp/ocaml-lists.json --worker "$w"
python recheck.py reports/{ocaml-lists,ocaml-span-sums}.json --worker "$w"
python ocaml_spans_native.py --cache /tmp/battery
```

### Duplicate vector mutations

`list-saturation` uses one or two possible values for every element.
After ten valid examples, copying a span often produces a cached vector.
Choosing the spans still advances the parent stream. With seed 7, lengths
2…5 and constant zero elements, calls 10 through 12 have lengths 4, 4, 3.
The test also checks which continuation flags are forced. The last command
removes a forced marker from the worker response. Expect exit 1 with all
eight cases detected at `.choice_nodes[0].was_forced`.

```bash
w=../implementations/rust/target/debug/check
python recheck.py reports/{ocaml-lists,ocaml-span-sums,fixed-pair*}.json --worker "$w"
python differential.py --family list-saturation --family sum-span --family sum --cases 96 --vary-budget --seed 1076680800079467349 --out /tmp/rust-lists.json --worker "$w"
python recheck.py reports/rust-lists.json --worker "$w"
python differential.py --control --family list-saturation --cases 8 --vary-budget --seed 135317544 --out /tmp/rust-list-control.json --worker "$w"
```

### Multi-element sums

`sum-required-four` uses four slots, element bounds 0…hi, hi from
one to five and a threshold greater than 3 × hi. No shorter list can
fail. In the [96 generated programs](reports/rust-four.json), 26 failed
and 70 completed without finding a failure. The [other 256 programs](reports/rust-multi.json)
include two- and three-element minima and byte boundaries. See
[F71](https://yrashk.com/aufheben/findings.html#F71)
for an earlier counterexample. With the Rust worker from `aa4364a`,
the same four families in the same order, 24 cases each and seed
374375403724213 produced [31 discrepancies](reports/rust-multi-before.json).
Both corrected ports passed all 96 inputs and six reduced witnesses.

```bash
w=../implementations/rust/target/debug/check
oc=../implementations/ocaml/_build/default/check.exe
sums=(--family sum-pairs --family sum-wide-pairs --family sum-byte-boundaries --family sum-required-triples)
python differential.py "${sums[@]}" --cases 64 --vary-budget --seed 217765419870504 --out /tmp/rust-multi.json --worker "$w"
python differential.py --family sum-required-four --cases 96 --vary-budget --seed 9353091230248041 --out /tmp/rust-four.json --worker "$w"
python recheck.py reports/{rust-multi-before,rust-multi,rust-four}.json --worker "$w" --worker "$oc"
python recheck.py reports/{sum-pairs*,sum-required-triples*,sum-wide-pairs,java-sum-bytes,sum-triplets*}.json --worker "$w" --worker "$oc"
```

### Required list elements

`sum-nonempty` and `sum-min-two` require one and two elements respectively.
The maximum is one to three larger. The element range is 0…hi with hi
in 1…9. The threshold is in 1…hi, so a minimum-length counterexample can
put the whole threshold in its last slot. [F72](https://yrashk.com/aufheben/findings.html#F72)
and [F73](https://yrashk.com/aufheben/findings.html#F73)
document the earlier workers. The reports whose names end in `before`
retain those failures. Recheck the inputs against a current worker.

```bash
rk='racket ../implementations/racket/worker.rkt'
workers=(--worker "$rk" --worker 'python -S ../implementations/python/worker.py' --worker 'python -S ../implementations/python/frontend_worker.py' --worker ../implementations/rust/target/debug/check --worker ../implementations/ocaml/_build/default/check.exe)
python differential.py --family sum-nonempty --cases 192 --vary-budget --seed 3289068666409126 --out /tmp/nonempty.json --worker racket ../implementations/racket/worker.rkt
python differential.py --family sum-min-two --cases 192 --vary-budget --seed 10322378412 --out /tmp/min-two.json --worker racket ../implementations/racket/worker.rkt
python recheck.py reports/{nonempty*,min-two*}.json "${workers[@]}"
python recheck.py reports/{rust-multi,rust-four,ocaml-span-sums,rust-lists}.json "${workers[@]}"
```

### List extension budget

`sum-continuation` requires one or two binary integers, allows eight to
twelve further elements and fails when any element is one. The maximum
varies around the point where the probability stops increasing.
The [reduction](reports/sum-continuation-before.json) exposed the
16-choice probe limit in [F74](https://yrashk.com/aufheben/findings.html#F74).
The [second campaign](reports/sum-continuation.json) used Racket.
A [third salt](reports/sum-continuation-ocaml.json) puts the outer
generator's simplest seeds in the original OCaml binding's signed range.

```bash
python differential.py --family sum-continuation --cases 160 --seed 841627699142910 --vary-budget --out /tmp/extension.json --worker racket ../implementations/racket/worker.rkt
python differential.py --family sum-continuation --cases 96 --seed 9430729210084092946 --vary-budget --out /tmp/extension-ocaml.json --worker ../implementations/ocaml/_build/default/check.exe
# Use the workers array from Required list elements or repeat --worker per port.
python recheck.py reports/sum-continuation*.json "${workers[@]}"
```

### Signed 32-bit windows

`int32-window` places a bounded failure window around either signed 32-bit
transition. Spans include 255, 256 and 257. Both endpoints remain outside
the window, and optional parity filtering leaves the pivot eligible.
The semantic test checks both signs, every draw and its verdict. The
[new inputs](reports/clojure-int32.json) include fresh seeds and varied budgets.

```bash
w=../implementations/clojure/worker.sh
python differential.py --family int32-window --cases 160 --vary-budget --seed 12733984061421979366 --out /tmp/int32.json --worker "$w"
python recheck.py reports/clojure-int32.json --worker "$w" --worker 'racket ../implementations/racket/worker.rkt'
```

See the [Clojure setup and rechecks](../implementations/clojure/README.md)
and [original replay comparison](../baselines/reports/int32.json).

### Fixed vector copy mutations

The `fixed-vector-copies` family removes continuation flags by setting
both size bounds equal. Sizes range from 2 to 33, including neighbors
of powers of two. Narrow ranges increase the chance of duplicate
candidates. Inputs around ±2⁵³ check whether nearby values stay distinct.
The [semantic regression](test_differential.py) follows the source at
callback ten through three novel copies and the next fresh draw.

```bash
python recheck.py reports/clojure-vectors.json --worker ../implementations/clojure/worker.sh --worker 'racket ../implementations/racket/worker.rkt'
```

See [Clojure vector checks](../implementations/clojure/MAINTENANCE.md#fixed-vectors-and-pair-shrinking)
for fresh seed generation, historical pair regressions and replay controls.

### Fixed pair worker rechecks

Run from properties/ after building the workers. The Go path assumes
`go build -o /tmp/go-worker ./cmd/worker` in implementations/go. Adjust
the Rust path if using a separate Cargo target directory. Use Bash.

```bash
pairs=(--worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl'
  --worker /tmp/go-worker
  --worker 'node ../implementations/typescript/dist/worker.js'
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb'
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll'
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll'
  --worker 'python -S ../implementations/python/worker.py'
  --worker 'python -S ../implementations/python/frontend_worker.py'
  --worker 'racket ../implementations/racket/worker.rkt'
  --worker ../implementations/java/worker.sh
  --worker ../implementations/cpp/build/check
  --worker ../implementations/nim/build/worker
  --worker ../implementations/rust/target/debug/check
  --worker ../implementations/ocaml/_build/default/check.exe
  --worker ../implementations/clojure/worker.sh)
python recheck.py reports/clojure-vectors.json "${pairs[@]}"
python pair_replay.py reports/clojure-vectors.json --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide "${pairs[@]}"
# Additional historical checks
python recheck.py reports/fixed-pair*.json reports/ocaml-pairs*.json "${pairs[@]}"
python pair_replay.py reports/fixed-pair-wide.json "${pairs[@]}"
```

Fixed vectors omit continuation flags. Removing a choice can interrupt
the next draw. At seed 1, budget 128, bounds 0…9 and threshold 12, the
oracle interrupts attempts at indices 10 and 11 and finishes at [3,9].
The [semantic tests](test_differential.py) cover the five confirmation
callbacks, first reduction, and two nonzero elements at the minimum.
The replay harness selects the three threshold families from a mixed
report. It checks full, one-element and empty prefixes and rejects longer
draws, a passing predicate and incompatible bounds.

### BEAM integer windows

`integer-tag-window` crosses the signed 60-bit small-integer boundary
of the 64-bit BEAM. Both endpoints pass or are rejected. A failure
window includes the even pivot, so filtering still permits a failure.
The semantic tests check bounds and verdicts independently, plus an
exact negative-side trace from [F79](https://yrashk.com/aufheben/findings.html#F79).

```bash
# Use the pairs array from Fixed pair worker rechecks after building Elixir.
python recheck.py reports/elixir-scalars.json --family integer-tag-window "${pairs[@]}" --worker ../implementations/elixir/worker.sh
```

All 16 paths matched 96 cases. The [Elixir README](../implementations/elixir/README.md)
gives the generation command for the entire 14-family report.

### Signed byte windows

`integer-byte-window` crosses both signed limits for widths of one through
seven bytes. The negative transition uses the complement of the positive
one. A narrow failure window and variable budgets exercise passing runs
and reduction. The semantic test checks all 28 neighboring encodings
directly against signed little-endian bytes.

```bash
# Use the pairs array from Fixed pair worker rechecks.
python differential.py --family integer-byte-window --cases 192 --seed 4075927103411327695 --vary-budget --out /tmp/byte-window.json --worker ../implementations/elixir/worker.sh
python recheck.py reports/byte-window.json "${pairs[@]}" --worker ../implementations/elixir/worker.sh --worker ../implementations/erlang/worker.sh
```

All 17 worker paths matched the [192 programs](reports/byte-window.json).
The [Erlang instructions](../implementations/erlang/README.md) include a
second seed. [F80](https://yrashk.com/aufheben/findings.html#F80)
compares the original bindings.

### Bounded integral builders

`bounded-integral` samples signed and unsigned 8-, 16- and 32-bit endpoints,
places the failure interval within four values of a limit, and varies the
span across the small sampler cutoff. [F81](https://yrashk.com/aufheben/findings.html#F81)
explains why the first shrink observation can report a failing zero as
unaccepted. The stored pre-fix Erlang report includes the reduction.

```bash
# Use pairs from Fixed pair worker rechecks.
python differential.py --family bounded-integral --cases 192 --seed 3113824350015238801 --vary-budget --out /tmp/bounded.json --worker ../implementations/erlang/worker.sh
python recheck.py reports/bounded-integral-before.json "${pairs[@]}" --worker ../implementations/elixir/worker.sh --worker ../implementations/erlang/worker.sh
```

### Scalar probe regressions

The [Haskell campaigns](../implementations/haskell/README.md) add
bounded typed generators, strict floating probability tokens, and
integer tail and reflected shrink regressions. The third campaign
contains a time-limited reduction. The seed 52 check in
`test_differential.py` isolates its pass ordering in a smaller range.

```bash
# After building the ports, reuse pairs from Fixed pair worker rechecks.
w=$(cd ../implementations/haskell && cabal list-bin exe:check)
python recheck.py reports/bounded-integral-before.json reports/haskell-scalars{,-third}.json \
  --family bounded-integral --family shifted-divisible "${pairs[@]}" \
  --worker ../implementations/elixir/worker.sh --worker ../implementations/erlang/worker.sh --worker "$w"
```

The selected reports contain 576 generated programs and two reductions.
For the original Haskell and Rust comparison run `python bounded.py`
from baselines/ with both projects prepared.

### Wide integer tails

`signed-wide-tail` selects either sign, 64, 65, 80, 96, 112 or 127
magnitude bits, and spans of 255, 256, 257, 2^(bits−16) or half the
positive endpoint rounded down. This tests narrow uniform windows and
inverse-CDF samples past the machine-word boundary. The semantic test
checks draw bounds, choice values and decimal tags independently.

After building the ports, reuse `pairs` from Fixed pair worker rechecks.
From properties/ with the oracle environment active

```bash
w=$(cd ../implementations/haskell && cabal list-bin exe:check)
odin=../implementations/odin/build/check
more=(--worker ../implementations/elixir/worker.sh --worker ../implementations/erlang/worker.sh --worker "$w")
python recheck.py reports/odin-scalars.json --family signed-wide-tail \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker ../implementations/ocaml/_build/default/check.exe \
  --worker ../implementations/clojure/worker.sh "${more[@]}"
python recheck.py reports/odin-scalars.json --family bounded-integral --family shifted-divisible \
  "${pairs[@]}" "${more[@]}" --worker "$odin"
```

All eight additional workers matched the 96 wide cases after [F87](https://yrashk.com/aufheben/findings.html#F87).
All 19 paths matched 192 bounded and shifted cases. See the
[Odin verification commands](../implementations/odin/MAINTENANCE.md#verification)
for the fresh campaign, historical recheck and negative control.

### Mapped tuple mutation

`affine-copies` generates two to five maps over the same integer range.
The scales include zero and negative values. The semantic test checks
every mapped result against the original integer choice, with a separate
seeded regression for callback 11. The initial Odin campaign found
[F88](https://yrashk.com/aufheben/findings.html#F88).
Repeating it after fixing the map exposed [F89](https://yrashk.com/aufheben/findings.html#F89).

From properties/ after building [Swift](../implementations/swift/README.md)
and [Odin](../implementations/odin/README.md)

```bash
w=../implementations/odin/build/check
python differential.py --family affine-copies --cases 128 --vary-budget --seed 567465391181617193 --out /tmp/odin-affine.json --worker "$w"
python recheck.py reports/{odin-affine,odin-affine-before,odin-affine-mapped,swift-scalars,swift-nassersala,swift-semantical}.json --family affine-copies --worker 'racket ../implementations/racket/worker.rkt' --worker 'python -S ../implementations/python/worker.py' --worker 'python -S ../implementations/python/frontend_worker.py' --worker ../implementations/odin/build/check --worker ../implementations/swift/.build/debug/Check --worker ../implementations/swift/nassersala/.build/debug/Check --worker ../implementations/swift/semantical/.build/debug/Check
```

The corrected Odin engine matched 128 fresh cases. The combined recheck
matched 544 generated cases and two reductions on seven paths. The
two initial reports deliberately repeat the same 64 inputs at different
stages of the fix. Three Swift paths share the same native engine.

## Dynamic counts and signed 128-bit transitions

These four families brought the default set to 113. In `counted-draws`, draw n
from 0..hi then n independent integers from the same interval. In
`sized-draws`, use 0..floor(hi/max(1,n)) for the elements. Record the
count and elements as separate draws. `integer-i128-seam` crosses the
signed width boundary in both directions. `i128-failure` requires the
final failure to occupy 17 signed bytes.

With the pinned Python environment and a built Lean checker, run from here

```bash
w=../implementations/lean/.lake/build/bin/checker
campaign() {
  python differential.py --family "$1" --cases "$2" --vary-budget --seed "$3" --out "/tmp/$1.json" --worker "$w"
}
campaign counted-draws 192 24113573061882
campaign sized-draws 192 211039278436
campaign integer-i128-seam 192 808367005190293173
campaign i128-failure 128 672002179590010172
python recheck.py reports/lean-{wide-failures,seam,scalars}.json --family integer-i128-seam --family i128-failure --family mapped-window --family bounded-integral --family shifted-divisible --replay --worker "$w"
python recheck.py reports/lean-{counted,counted-before,sized}.json --worker "$w" --worker 'racket ../implementations/racket/worker.rkt'
```

Repeat `--worker` to compare more engines. With `--replay` every oracle
failure gets an independent replay request. The worker must return the
final event and the tape it consumed. Different compression is allowed.
A selection with no failures cannot establish replay coverage and exits
with an error. The [Lean port](../implementations/lean/README.md) lists
the historical and negative controls.

### Checking whether a failure still applies

For an integer or affine output x, or a failing count x, `--check-fixed` sends
the original blob with a singleton failure interval one step away from x.
The bounds and mapping remain unchanged. Integer, counted and list workers must
return the passing callback and consumed tape. For other kinds, use
`--replay-only --check-fixed` to require the same strict evidence.
The combined generation and replay check for those other kinds still
accepts rejection of a changed request, which cannot distinguish a
decoder error from disappearance of the failure. The original replay
must always match the event and tape exactly.

```bash
python recheck.py reports/lean-scalars.json --family bounded-integral \
  --family shifted-divisible --family mapped-window --replay --check-fixed \
  --worker ../implementations/lean/.lake/build/bin/checker \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker 'python -S ../implementations/python/frontend_worker.py'
```

The test suite includes a deliberately faulty worker that repeats the correct
failure regardless of the predicate. Only the changed request exposes it.

### Scalar tape compatibility

With the pinned oracle environment, run these from `properties/`.

```bash
python scalar_replay.py --seed 328826904109 --cases 32 \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker 'python -S ../implementations/python/worker.py'
python scalar_replay.py --seed 774839871267490 --cases 64 \
  --worker ../implementations/lean/.lake/build/bin/checker
```

Repeat `--worker` for each built adapter. Each seed generates new integer
and affine programs with Hegel and includes one fixed zero probe. For every
failure the oracle independently replays raw and compressed variants.
The harness distinguishes InvalidArgument (malformed tape) from
DidNotReproduce (incompatible draw) on the reference path. On worker paths
it requires an error for either, without comparing diagnostic text.
For matches it checks the final callback and canonical bytes of the consumed
choices against the original run. Replay observations in the original
Python binding do not provide these nodes.

Variants cover the ten legacy integer tags where representable, signed
extension and zero-length magnitudes, undeclared bytes, declared unused
Boolean and clone suffixes, excessive nesting, wrong types, out-of-range
values, unknown tags and truncation. Integer widths determine which variants
apply. A zero-valued draw triggers the depth and empty-magnitude probes.
The [findings](https://yrashk.com/aufheben/findings.html) include minimized inputs for F95 and F96.

## Cloned choice streams

The default families include `clone-streams` and `clone-failures`.
Both select only the generate phase. A `streams` program supplies integer
bounds, steps and an optional `fail_at` threshold for the sum of the
draws, counting true as one. Each step begins with an operation and
stream index. An integer step can supply its own inclusive bounds as
`["int", stream, lo, hi]`. The root is 0. `clone` creates the next index. `int` and `boolean`
append a callback draw in execution order. Choice nodes are nested at
clone creation positions. The shorter spelling `int` avoids ambiguity
with the lossless integer tag. Direct primitive and generator spans are
included in each child's constraints.

```json
{"program":{"kind":"streams","lo":0,"hi":10,"steps":[["clone",0],["clone",0],["int",0],["int",2],["int",1]],"fail_at":0},"seed":1,"budget":1}
```

Run with the pinned environment in this directory. The recheck and replay commands
take repeated worker arguments. The examples use Bash.

```bash
python clone_fixtures.py --check
python differential.py --family clone-pair --family clone-pair-nested --cases 192 --vary-budget --seed 8172440922893 --out /tmp/pairs.json
python differential.py --family clone-siblings --cases 320 --vary-budget --seed 4817377711 --out /tmp/siblings.json
python differential.py --family clone-sibling-window --cases 192 --vary-budget --seed 6549870123 --out /tmp/sibling-window.json
python differential.py --family clone-shrink --cases 128 --vary-budget --seed 431923 --out /tmp/threshold.json
python differential.py --family clone-window --cases 160 --vary-budget --seed 398244 --out /tmp/window.json
python differential.py --family clone-streams --family clone-failures \
  --cases 192 --vary-budget --seed 48623821451278 --out /tmp/clones.json
python differential.py --cases 32 --vary-budget --seed 64879898310581213 --out /tmp/all.json
workers=(--worker 'racket ../implementations/racket/worker.rkt'
         --worker 'python -S ../implementations/python/worker.py'
         --worker 'python -S ../implementations/python/frontend_worker.py')
python recheck.py reports/racket-115.json "${workers[@]}"
python recheck.py reports/clone-{before,streams,shrink,window,siblings,sibling-window,pair-before,pairs}.json --replay "${workers[@]}"
python clone_replay.py reports/clone-{before,streams,shrink,window,siblings,sibling-window,pair-before,pairs}.json "${workers[@]}"
```

The schedule checks swap adjacent independent draws, append a child draw
that exceeds the recorded choices, and request a Boolean in place of a
child integer. The [supplemental corpus](fixtures/clone-streams.json)
is separate from the 739 common cases while other ports lack this operation.
For a chain of one or more clones followed by one integer draw from the
last child, add `"shrink":true` to the program. The `clone-shrink` family tests
nonnegative thresholds. The `clone-window` family varies signed bounds
and uses an inclusive failure interval from `fail_at` to `fail_through`.
Both vary depth from one to four. Compare the [phase regression](test_clone_streams.py)
and [fifteen frozen reductions](fixtures/clone-shrink.json).

The same flag enables two root children created before drawing a single
integer from each. The `clone-siblings` and `clone-sibling-window` families
test both draw orders and compare thresholds or inclusive failure windows
on the sum. The blob stores children in creation order. Replay checks
swap the draws and verify partial observations separately from final values.

For two draws within one child, use the same flag and identical bounds. The `clone-pair` family uses a single child, and `clone-pair-nested`
uses chains of depth two through four with upper bounds including 255,
256 and 257. The oracle fails on the sum. Verify partial interrupted
draws and the zero-length spans of an attempted second integer.
Replay controls replace each integer with a Boolean separately and
append an extra integer draw. The original Python frontend campaign
used seed 8793778914 with 384 varied budgets. See [F101](https://yrashk.com/aufheben/findings.html#F101).

The signed child pair families use bounds containing zero. They test a
minimum positive sum, a maximum negative sum, and an inclusive interval
on the sum. From this directory with the Bash worker array above, run

```bash
python differential.py --family clone-pair-positive --family clone-pair-negative \
  --cases 384 --seed 7768590021 --vary-budget --out /tmp/signed.json \
  --worker python -S ../implementations/python/worker.py
python differential.py --family clone-pair-window --cases 256 --seed 762718019 \
  --vary-budget --out /tmp/windows.json
python signed_pairs.py --out /tmp/signed-grid.json
python recheck.py reports/clone-pair-{signed,window}.json /tmp/signed-grid.json --replay "${workers[@]}"
python clone_replay.py reports/clone-pair-{signed,window}.json /tmp/signed-grid.json "${workers[@]}"
```

The grid finds a real seed for every ordered starting pair in each of
seven small ranges. For each start it tests every immediately failing
one-sided sum threshold between the starting sum and zero. It checks
the final draws by exhaustive search before exporting cases for replay.

For positive-only and negative-only bounds, the finite check enumerates
thresholds between each starting sum and twice the allowed value nearest
zero. The wide campaign varies sign and depth around powers of two,
including the integer tag boundary. Use the same worker array.

```bash
python differential.py --family clone-pair-above --family clone-pair-below \
  --cases 384 --seed 8493206167 --vary-budget --out /tmp/offsets.json
python differential.py --family clone-pair-wide --cases 192 --seed 87746413992 \
  --vary-budget --out /tmp/wide.json
python signed_pairs.py --offsets --out /tmp/grid-offsets.json
python recheck.py reports/clone-pair-{offsets,wide}.json /tmp/grid-offsets.json --replay "${workers[@]}"
python clone_replay.py reports/clone-pair-{offsets,wide}.json /tmp/grid-offsets.json "${workers[@]}"
```

For unequal limits within one child, use zero lower bounds and set the
second maximum on the draw itself, as in
`[["clone",0],["int",1],["int",1,0,3]]`. Two siblings can each use
independent signed bounds. The replay checks also raise the last upper
bound by one and then separately exclude the recorded value. Python
0.6.1 reports the actual draws on explicit replay but omits the choice
tree. The verifier updates the expected constraint on the original
tree to check the native observation after widening.

```bash
python differential.py --family clone-pair-limits --cases 512 --seed 64479883 \
  --vary-budget --out /tmp/limits.json --worker python -S ../implementations/python/frontend_worker.py
python differential.py --family clone-sibling-bounds --cases 256 --seed 7983439913 \
  --vary-budget --out /tmp/sibling-ranges.json
python signed_pairs.py --limits --out /tmp/limgrid.json
reports=(reports/clone-{limits-before,limits,sibling-bounds-before,sibling-ranges}.json /tmp/limgrid.json)
python recheck.py "${reports[@]}" --replay "${workers[@]}"
python clone_replay.py "${reports[@]}" "${workers[@]}"
```

The finite check covers every ordered pair of distinct maxima from
0 through 4, every legal pair of starting values and each threshold
from zero through the starting sum. It checks the expected minimum
by independently enumerating legal pairs.

The `clone-pair-primitive` family tests two integer draws on one child
around signed and unsigned primitive boundaries. The sum and failure
window may exceed the width of either draw. With the workers above, run

```bash
python differential.py --family clone-pair-primitive --seed 7953429017 \
  --cases 192 --vary-budget --out /tmp/primitive.json
python recheck.py /tmp/primitive.json --replay "${workers[@]}"
python clone_replay.py /tmp/primitive.json "${workers[@]}"
```

The [original binding comparison](../baselines/README.md#rust-and-python-clone-streams)
checks the same generated inputs. The replay checker selects stream
programs by kind, including reductions in newly added families.

### Filtered counted draws

Draw n from 0..hi, then n more integers. When `sized` is true, use
0..floor(hi/max(n,1)) for each element. Check divisibility of n only
after all elements have been drawn. Compare every rejected callback
and the final health check or pass result. The
[semantic test](test_differential.py) independently checks cardinality,
bounds, choice values and the verdict.

With all workers built, run from this directory in Bash.

```bash
python differential.py --family counted-filter --cases 192 --vary-budget \
  --seed 582379714411 --out /tmp/counted-filter.json
python differential.py --family counted-filter --cases 96 --vary-budget \
  --seed 8300438179 --out /tmp/count-filter-fresh.json \
  --worker ../implementations/odin/build/check
base=../implementations
workers=(
  --worker "racket $base/racket/worker.rkt"
  --worker "python -S $base/python/worker.py"
  --worker "python -S $base/python/frontend_worker.py"
  --worker "julia --project=$base/julia $base/julia/worker.jl"
  --worker "$base/nim/build/worker"
  --worker "$base/lean/.lake/build/bin/checker"
  --worker "$base/odin/build/check"
  --worker "$base/swift/.build/debug/Check"
  --worker "$base/swift/nassersala/.build/debug/Check"
  --worker "$base/swift/semantical/.build/debug/Check"
)
python recheck.py reports/{counted-filter,*-count-filter-before,count-filter-fresh}.json "${workers[@]}"
```

These programs exercise generation, mutation, rejection and health
checks. They do not raise property failures or produce failure blobs.

### Counted failure replay

Use the ten-worker Bash array in [filtered counted draws](#filtered-counted-draws).
The first report records initial failures with generation only. The
second records positive thresholds with shrinking enabled and budget 32.

```bash
python counted_replay.py /tmp/counted.json --seed 853730289 --cases 128 "${workers[@]}"
python counted_replay.py /tmp/shrunk.json --seed 511024801 --cases 64 --shrink "${workers[@]}"
for f in reports/counted-replay{,-shrunk}.json; do
  python -S counted_replay.py "$f" --offline "${workers[@]}"
done
```

Live checks ask the pinned core to replay every variant and each distinct
returned blob. Explicit Python replay omits choice observations. The
checker reconstructs the expected constraints from the count and compares
the consumed integer records byte for byte after decompression. It tests
changed counts, bounds, filters, cleared and changed predicates, truncated
tapes, wrong types and unused suffixes. The offline check uses the stored
programs and blobs without importing Hegel. Each invocation includes
three [removed predicate controls](reports/removed-predicate-before.json).

### Shrinking counted draws to zero

The `counted-zero` family draws n in 0..hi and then n integers,
optionally limiting each element to floor(hi/max(1,n)). A failure
window includes zero. With budget greater than one the first simple
example already fails. Use `--budget 1` to start with a random count.
This option also fixes the inner budget while reducing mismatches.
A campaign without either budget flag retains the usual default.

```bash
python differential.py --family counted-zero --cases 384 --seed 725976342790 \
  --budget 1 --out /tmp/counted-random.json
python differential.py --family counted-zero --cases 256 --seed 510041175 \
  --budget 1 --out /tmp/counted-fresh.json \
  --worker python -S ../implementations/python/frontend_worker.py
python recheck.py reports/counted-zero-*.json --replay \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'python -S ../implementations/python/frontend_worker.py' \
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --worker ../implementations/nim/build/worker
```

The [findings](https://yrashk.com/aufheben/findings.html#F113)
explain the original failures. The checks include interrupted draws,
the 16-choice continuation limit, fresh suffixes after an improvement
and actual replay of the final failure. Positive count thresholds still
have separate [replay coverage](#counted-failure-replay).

### Shrinking counted draws to one

The `counted-one` family draws n in 0..hi with 1 ≤ hi ≤ 10. Draw n
elements bounded by hi or floor(hi/max(1,n)). Fail when 1 ≤ n ≤ a
generated upper threshold. A failing run should minimize to `[1,0]`.
A small budget can miss the failure entirely.

From `properties/` with all five workers built, run

```bash
python differential.py --family counted-one --seed 6627912003 --cases 192 \
  --vary-budget --out /tmp/one.json
python differential.py --family counted-one --seed 730986112 --cases 128 \
  --budget 1 --out /tmp/one-single.json \
  --worker python -S ../implementations/python/frontend_worker.py
workers=(
  --worker 'racket ../implementations/racket/worker.rkt'
  --worker 'python -S ../implementations/python/worker.py'
  --worker 'python -S ../implementations/python/frontend_worker.py'
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl'
  --worker ../implementations/nim/build/worker
)
python recheck.py reports/counted-{one,zero}*.json --replay "${workers[@]}"
python counted_replay.py reports/counted-replay-shrunk.json --history-minimum 1 "${workers[@]}"
```

The last command checks the live oracle against the saved first failure,
callback count, accepted count, minimum and blob for the 36 threshold-one
runs. It compares every callback and result with each worker and still
runs the replay controls for all 64 programs. See [F116 and F117](https://yrashk.com/aufheben/findings.html#F116).

### Shrinking counted draws to two

The `counted-two` family draws a count in 0..hi, where 2 ≤ hi ≤ 10,
and uses the fixed or count-dependent element bounds above. Fail for
counts from two through a generated upper threshold. When generation
reaches a failure the minimum is `[2,0,0]`. The oracle checks the
three random continuations after the one-element branch passes,
duplicate choices, cached probes, interruptions and acceptance flags.

From `properties/`, reuse the Bash `workers` array above.

```bash
python differential.py --family counted-two --seed 65794311685 --cases 192 \
  --vary-budget --out /tmp/two.json
python differential.py --family counted-two --seed 60831571939 --cases 128 \
  --budget 1 --out /tmp/two-single.json \
  --worker python -S ../implementations/python/frontend_worker.py
python recheck.py reports/counted-two*.json --replay "${workers[@]}"
python counted_replay.py reports/counted-replay-shrunk.json --history-minimum 2 "${workers[@]}"
```

The history command selects 15 earlier threshold-two failures for live
comparison and exercises edited replay tapes for all 64 saved programs.
See [F118 and F119](https://yrashk.com/aufheben/findings.html#F118).

### Count filters and failure windows

`counted-filter-window` draws n and n elements with bounds as in
`counted-two`. Reject n unless it is a multiple of the divisor, then
fail if n falls inside the generated inclusive window. Divisor two can
move the first failure from one to two. For larger divisors the window
either includes zero or ends before the first positive multiple.
This deliberately includes unreachable failures and filter health checks.

From `properties/` with the five-worker array defined above, run

```bash
python differential.py --family counted-filter-window --cases 256 --vary-budget \
  --seed 942516897 --out /tmp/filtered-window.json
python differential.py --family counted-filter-window --cases 160 --budget 1 \
  --seed 6719359812 --out /tmp/filtered-single.json \
  --worker python -S ../implementations/python/frontend_worker.py
python recheck.py reports/counted-filter-window*.json --replay --check-fixed "${workers[@]}"
python -m unittest test_counted_replay
```

For counted runs `recheck.py` independently checks element bounds,
completion, rejection before failure, accepted attempts and agreement
between the final failure and decoded blob. It also asks the live oracle
to reject each changed-predicate replay. The separate [boundary witnesses](reports/filtered-minimum-before.json)
include a minimum of three outside this family's supported history
range. See [F120–F122](https://yrashk.com/aufheben/findings.html#F120).

### Three-element counted minima

The `counted-three` family draws n in 0..3, then n integers in 0..3
or 0..floor(3/max(1,n)). Only three fails. Shorter positive counts
either pass or are rejected by a divisibility filter. The worker sees
both the declared failure window and the filter.

From `properties/`, use the five-worker array above.

```bash
python differential.py --family counted-three --seed 2691051783 --cases 320 \
  --vary-budget --out /tmp/three.json
python differential.py --family counted-three --seed 9916507286 --cases 192 \
  --budget 1 --out /tmp/three-single.json \
  --worker python -S ../implementations/python/frontend_worker.py
python counted_starts.py --seed 76158992356 --out /tmp/starts.json
cmp /tmp/starts.json reports/counted-three-starts.json
python recheck.py reports/counted-three*.json reports/filtered-minimum-before.json \
  --replay --check-fixed "${workers[@]}"
python -m unittest test_counted_replay
```

[Seed selection](counted_starts.py) uses the pinned oracle with only
generation enabled and stops when every initial failing triple has
appeared once per bound rule. The 64 fixed-bound and eight count-dependent
starts are then rerun with shrinking enabled. This exhausts the possible
starting triples under those bounds. It does not exhaust random suffixes,
seeds, budgets or predicates. See [F123](https://yrashk.com/aufheben/findings.html#F123).

### Wider count bounds

The `counted-three-wide` family draws n in 0..hi for hi from 4 through
10. Draw n elements in 0..hi or 0..floor(hi/max(1,n)). Unfiltered
windows start at three. Filtered windows start anywhere in 1..3 and
reject nonmultiples of three. Both vary the upper endpoint from three
through hi. A failing run should minimize to `[3,0,0,0]`.

From `properties/` with the five-worker array above, run

```bash
python differential.py --family counted-three-wide --seed 51657976129 \
  --cases 192 --vary-budget --out /tmp/three-wide.json
python differential.py --family counted-three-wide --seed 6162508131 \
  --cases 128 --budget 1 --out /tmp/three-wide-single.json \
  --worker python -S ../implementations/python/frontend_worker.py
python recheck.py reports/counted-three-wide*.json reports/counted-bound-shift.json \
  --replay --check-fixed "${workers[@]}"
python counted_replay.py reports/counted-replay-shrunk.json --history-minimum 3 "${workers[@]}"
```

The last command checks all eight threshold-three histories from the
older positive-threshold corpus, plus replay controls for all 64 runs.
The [paired boundary cases](reports/counted-bound-shift.json) start
with identical choices but different constraints. See [F124](https://yrashk.com/aufheben/findings.html#F124).

### Four- and five-element counted minima

The `counted-four` and `counted-five` families draw counts and elements
as in the wider three-element campaign. Each chooses an upper count
bound from its minimum through ten. Filtered programs reject counts
that are not multiples of the minimum. Unfiltered programs start their
failure window at the minimum. Both vary its upper endpoint. Generation
may miss the failure.

From `properties/`, use the five-worker array above.

```bash
python differential.py --family counted-four --family counted-five \
  --seed 2796175431 --vary-budget --cases 160 --out /tmp/long.json
python differential.py --family counted-four --family counted-five \
  --seed 4869381757 --budget 1 --cases 112 --out /tmp/long-single.json \
  --worker python -S ../implementations/python/frontend_worker.py
python recheck.py reports/counted-long*.json --replay --check-fixed "${workers[@]}"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories "${workers[@]}"
```

The last command checks every saved failure against the live oracle
and compares its full callback trace with each worker. It also checks
the edited tapes. To isolate one threshold, replace `--all-histories`
with `--history-minimum 4` or another saved threshold. Offline mode
checks replay only. See [F125](https://yrashk.com/aufheben/findings.html#F125).

### Six-element counted minima

`counted-six` draws a count from zero through a generated limit of
6..10. Elements use the same limit or its floor quotient by the
positive count. An optional divisibility filter rejects counts outside
multiples of six. The failure window always includes six. From
`properties/`, use the five-worker array above.

```bash
python differential.py --family counted-six --seed 2095778011 \
  --vary-budget --cases 160 --out /tmp/six.json
python differential.py --family counted-six --seed 9351445612 \
  --budget 1 --cases 112 --out /tmp/six-single.json \
  --worker python -S ../implementations/python/frontend_worker.py
python recheck.py reports/counted-six*.json reports/counted-long*.json \
  --replay --check-fixed "${workers[@]}"
python -m unittest test_counted_replay
```

The [original campaign](reports/counted-six-before.json) used seed
836155309, 32 cases and varied budgets. Its reduced input also exposes
[F126](https://yrashk.com/aufheben/findings.html#F126).
The oracle test checks later count probes at seven and eight even
though native support ends at six.

### Upper counted minima

Use the five-worker array above from this directory. The [original run](reports/counted-upper-before.json)
used seed 892718331 and 16 varied-budget inputs per family.

```bash
families=(--family counted-seven --family counted-eight --family counted-nine --family counted-ten)
python differential.py "${families[@]}" --seed 1357408165 --vary-budget --cases 96 \
  --out /tmp/upper.json --worker python -S ../implementations/python/worker.py
python differential.py "${families[@]}" --seed 7500971837 --budget 1 --cases 64 \
  --out /tmp/upper-single.json --worker python -S ../implementations/python/frontend_worker.py
python recheck.py reports/counted-{six,upper}*.json --replay --check-fixed "${workers[@]}"
```

## Property matrix

The [published table](https://yrashk.com/aufheben/properties.html#counted-seven)
uses [one shared sample](reports/matrix.json) from hegeltest 0.6.1 and
libhegel 0.53.8. Each family gets six programs with varied budgets,
using seed 8019339572 and the same family salts as differential.py.
To reproduce a subset from this directory, run

```sh
python matrix.py --out /tmp/matrix.json \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker racket 'racket ../implementations/racket/worker.rkt'
```

Use one `--worker ID COMMAND` for each built worker. IDs match the directory,
except `python-frontend` for the public runner and `nassersala` and
`semantical` for Swift. C++ and Clojure have separate `-adapted` paths.
Ruby uses one shared portable interpreter. The `ruby-meganemura-adapted`
worker runs it with the [adapted constructors](../implementations/ruby/meganemura-adapted/README.md).
Workers receive a program, seed and budget. The comparison covers full traces
and results, including failure blobs. Separate explicit replay checks, self-hosted
properties and the original binding baselines are outside this table.

Each worker row reports matched inputs, unequal traces and error responses
separately. Indices refer to the zero-based inputs array. To send one directly
to a worker, remove the family key. Only an explicit unsupported response is
labeled unsupported. Other errors may indicate a missing feature or a bug.
A difference is a witness to investigate, never an automatic attribution of
fault. Missing rows are untested. The Pages job rebuilds the tables from the
checked-in sample. It does not install every language runtime or rerun the
sample on each push. The source revision on the table dates the evidence.

The two C++ workers use IDs `cpp` (standalone) and `cpp-adapted` (upstream
generators). They share an engine. For a partial refresh, verify identical
`inputs`, `seed`, `count`, `hegeltest` and `libhegel` before replacing worker
rows. Record the new commit in `revisions` for each refreshed worker.
Other workers retain the top-level `revision` unless separately overridden.

### Copying compatible tuple choices

F129 compares narrow and wider domains, arities three through nine and
budgets around the tenth successful case. The `affine-copies` control
also includes maps that hide the raw choices. From `properties/`, substitute
the worker command to check another port.

```sh
python differential.py --seed 17192407210407641 --cases 64 --family tuple-copies --family affine-copies --vary-budget --out /tmp/copies.json --worker racket ../implementations/racket/worker.rkt
python differential.py --replay reports/tuple-copies-before.json --worker racket ../implementations/racket/worker.rkt
python differential.py --replay-all reports/tuple-copies-before.json --worker racket ../implementations/racket/worker.rkt
```

### Swift counted regressions

Build both packages as described in [the Swift guide](../implementations/swift/README.md).
Run from this directory with the pinned Python oracle environment.

```bash
w=../implementations/swift
workers=(--worker "$w/nassersala/.build/debug/Check" --worker "$w/semantical/.build/debug/Check")
python recheck.py reports/swift-counted-deflate-before.json --replay --check-fixed "${workers[@]}"
families=()
for suffix in zero one two three three-wide four five six seven eight nine ten filter-window; do
  families+=(--family "counted-$suffix")
done
python differential.py --seed 93077329874926 --vary-budget --cases 12 "${families[@]}" --out /tmp/swift-counts.json --worker "$w/nassersala/.build/debug/Check"
python recheck.py /tmp/swift-counts.json --replay --check-fixed "${workers[@]}" --worker 'racket ../implementations/racket/worker.rkt' --worker 'python -S ../implementations/python/worker.py'
python matrix.py --out /tmp/swift-matrix.json "${workers[@]}"
python merge_matrix.py reports/matrix.json /tmp/swift-matrix.json
```

The merge command checks the oracle versions, seed, sample size and exact
ordered inputs before replacing complete worker rows. Review the printed
changes before committing. Rebuild workers from the checked-out revision
before running the matrix, as the revision identifies the checkout.

### Julia clone streams and wide cancellation

Run in Bash from this directory with the pinned Python environment and
the Julia package instantiated. The first two campaigns vary creation,
draw and shrink order. The third probes cancellation beyond machine
integer limits. The replay edits exercise exhaustion, wrong types, bounds
changes and swapped sibling draws.

```bash
julia_worker=(julia --project=../implementations/julia ../implementations/julia/worker.jl)
workers=(--worker "${julia_worker[*]}" --worker 'racket ../implementations/racket/worker.rkt' --worker 'python -S ../implementations/python/worker.py')
python differential.py --seed 730193225145 --cases 64 --vary-budget --family clone-streams --family clone-failures --out /tmp/jcl.json --worker "${julia_worker[@]}"
args=()
for f in shrink window pair pair-nested pair-positive pair-negative pair-window pair-above pair-below pair-wide pair-limits pair-primitive siblings sibling-window sibling-bounds; do
  args+=(--family clone-$f)
done
python differential.py --seed 817825261910214 --vary-budget --cases 24 "${args[@]}" --out /tmp/jfixed.json --worker "${julia_worker[@]}"
python recheck.py --replay /tmp/jcl.json /tmp/jfixed.json "${workers[@]}"
python clone_replay.py /tmp/jcl.json /tmp/jfixed.json "${workers[@]}"
python recheck.py --replay reports/clone-{before,limits-before,pair-before,sibling-bounds-before}.json --worker "${julia_worker[*]}"
python differential.py --family clone-cancellation --seed 8019245281392431 --vary-budget --cases 64 --out /tmp/canc1.json --worker python -S ../implementations/python/worker.py
workers+=(--worker 'python -S ../implementations/python/frontend_worker.py')
python recheck.py --replay /tmp/canc1.json "${workers[@]}"
python clone_replay.py /tmp/canc1.json "${workers[@]}"
```

### Signed 128-bit shrink boundary

The nearest failing choice crosses from 16 to 17 signed bytes. Compare
the entire search and replay it again after changing the predicate.

```bash
python differential.py --seed 873602412 --cases 128 --family i128-failure --vary-budget --out /tmp/wide412.json --worker ../implementations/nim/build/worker
python recheck.py /tmp/wide412.json reports/lean-wide-failures.json --family i128-failure --worker ../implementations/nim/build/worker --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' --worker 'racket ../implementations/racket/worker.rkt' --worker 'python -S ../implementations/python/worker.py' --replay --check-fixed
```

### Nim clone streams

The two campaigns below cover all 18 stream families. Run from this directory
after compiling the Nim worker. Each failure also runs with edited tapes or
programs. The additional shape checks replace an integer with a new child,
read a child as an integer and request a missing sibling after the final draw.

```bash
python differential.py --seed 875634233 --cases 48 --vary-budget --family clone-streams --family clone-failures --family clone-cancellation --out /tmp/nclone1.json --worker ../implementations/nim/build/worker
args=()
for f in shrink window pair pair-nested pair-positive pair-negative pair-window pair-above pair-below pair-wide pair-limits pair-primitive siblings sibling-window sibling-bounds; do
  args+=(--family clone-$f)
done
python differential.py --seed 728461910835 --cases 24 --vary-budget "${args[@]}" --out /tmp/nclone2.json --worker ../implementations/nim/build/worker
workers=(--worker ../implementations/nim/build/worker --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' --worker 'racket ../implementations/racket/worker.rkt' --worker 'python -S ../implementations/python/worker.py')
python recheck.py /tmp/nclone{1,2}.json --replay "${workers[@]}" && python clone_replay.py /tmp/nclone{1,2}.json "${workers[@]}"
python recheck.py --replay reports/clone-{before,limits-before,pair-before,sibling-bounds-before}.json --worker ../implementations/nim/build/worker
python -m unittest test_clone_streams
```

### Wide offset failures

Run from this directory with the [Go](../implementations/go/README.md),
[C++](../implementations/cpp/README.md) and
[adapted C++](../implementations/cpp/adapted/README.md) workers built.
The earlier [report](reports/wide-offset-before.json) preserves the
17 Go compression discrepancies from seed `33245670891` and the reduced
case. The same case also exposed a different compressed form in both
C++ paths. The oracle test independently checks the closest failing value
and signed little-endian payload. Generation compares the complete blob,
while explicit replay compares the event and consumed tape.

```bash
(cd ../implementations/go && go build -o /tmp/go133worker ./cmd/worker)
workers=(--worker /tmp/go133worker --worker ../implementations/cpp/build/check --worker ../implementations/cpp/build/adapted-worker --worker ../implementations/nim/build/worker --worker 'python -S ../implementations/python/worker.py' --worker 'racket ../implementations/racket/worker.rkt' --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl')
python differential.py --seed 874509311907 --family wide-offset-failure --cases 192 --vary-budget --out /tmp/ofnew.json --worker /tmp/go133worker
python differential.py --seed 873602412 --cases 128 --family i128-failure --vary-budget --out /tmp/wide412.json --worker /tmp/go133worker
python recheck.py reports/wide-offset-before.json /tmp/wide412.json /tmp/ofnew.json --replay --check-fixed "${workers[@]}"
python -m unittest test_differential.HarnessTests.test_wide_offset_minimum_and_signed_bytes
```

### Replay block widths

A single signed choice plus ten header bytes produces 47, 48, 49, 64,
65, 75, 127 or 128 bytes before compression. Every program fails, even
with budget one. Run after defining the workers above.

```bash
python differential.py --family replay-block-width --seed 67278251249 --cases 96 --vary-budget --out /tmp/block133.json --worker /tmp/go133worker
python recheck.py /tmp/block133.json --replay --check-fixed "${workers[@]}"
python -m unittest test_differential.HarnessTests.test_replay_block_width
```

To recheck the original F133 differences, run the following against
the saved 128 programs and one reduction with the corresponding workers
built. This command exits nonzero when compressed bytes disagree.

```bash
b=../implementations
python recheck.py reports/wide-offset-before.json --replay --check-fixed \
  --worker "$b/java/worker.sh" --worker "ruby --disable-gems $b/ruby/worker.rb" \
  --worker "node $b/typescript/dist/worker.js" \
  --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll" \
  --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll" \
  --worker "$b/lean/.lake/build/bin/checker"
```

### Patterned replay bodies

These checks exercise the ten writers that differed on the original
`replay-block-width` sample. Build each worker first. Run from this
directory using Bash. The last command checks signed widths, envelope
selection, exact signed payloads and the independently computed minimum.

```bash
b=../implementations
workers=(
 --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll" --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll" --worker "$b/java/worker.sh"
 --worker "node $b/typescript/dist/worker.js" --worker "ruby --disable-gems $b/ruby/worker.rb"
 --worker "$b/elixir/worker.sh" --worker "$b/erlang/worker.sh"
 --worker "$(find $b/haskell/dist-newstyle -name check -type f |head -1)" --worker "$b/clojure/worker.sh" --worker "$b/ocaml/_build/default/check.exe"
)
python differential.py --seed 5296481474 --family replay-block-width --family wide-offset-failure --cases 96 --vary-budget --out /tmp/fresh134.json --worker "$b/java/worker.sh"
python differential.py --seed 67278251249 --family replay-block-width --cases 96 --vary-budget --out /tmp/block133.json --worker /tmp/go133worker
python recheck.py /tmp/fresh134.json reports/wide-offset-before.json /tmp/block133.json --replay --check-fixed "${workers[@]}"
python differential.py --seed 9671200314 --family replay-block-pattern --cases 128 --vary-budget --out /tmp/pattern134.json --worker "$b/java/worker.sh"
python recheck.py /tmp/pattern134.json --replay --check-fixed "${workers[@]}" \
  --worker "racket $b/racket/worker.rkt" --worker "python -S $b/python/worker.py" \
  --worker "$b/nim/build/worker" --worker /tmp/go133worker --worker "$b/cpp/build/check"
python -m unittest test_differential.HarnessTests.test_patterned_integer_envelopes
```

As in the [wide offset campaign](#wide-offset-failures), build the Go
worker with `(cd ../implementations/go && go build -o /tmp/go133worker ./cmd/worker)`.
The 128 patterned cases produced 83 compressed envelopes and 45 raw ones.
Exact comparisons include the choice of envelope and all compressed bytes.
A second check replays each failure and compares the consumed tape. A
third changes the predicate and checks that the old failure no longer holds.

### OCaml wide offsets

The [range rejection](reports/ocaml-block-before.json) and
[zero-bit offsets](reports/ocaml-offset-before.json) were recorded during
the sampler change. Recheck the original cases and four reductions with

```bash
python recheck.py reports/ocaml-{block,offset}-before.json --replay --check-fixed \
  --worker ../implementations/ocaml/_build/default/check.exe
```

### Filtered wide integers

`wide-residue` starts just beyond a power of two, excludes the first
endpoint by divisibility and varies the failure boundary. The negative
version reflects the whole interval. Each trace checks the full integer
in the callback, choice node and failure tape. The five unreported
confirmation calls expose the callback value alone.

[The arithmetic comparison](reports/wide-residue-local.json) records
24 cases where the reference stopped short of the closest eligible
failure. Here `failures` counts those cases, independently of worker
comparisons. Of 128 programs, 124 failed the generated predicate, three
passed and one reached the filter health check. See
[F135](https://yrashk.com/aufheben/findings.html#F135).

From this directory, rebuild the witness and compare any built worker.

```bash
python residue_minima.py /tmp/residue.json
cmp reports/wide-residue-local.json /tmp/residue.json
worker=../implementations/rust/target/debug/check
python recheck.py reports/wide-residue-local.json --worker "$worker" --replay --check-fixed
python differential.py --family wide-residue --seed 6421527793 --cases 128 --vary-budget \
  --out /tmp/residue-worker.json --worker "$worker"
```

Reproduce the combined native Rust check with the same worker.

```bash
wide_run() {
  local name=$1 seed=$2 count=$3 family
  shift 3
  local args=()
  for family in "$@"; do args+=(--family "$family"); done
  python differential.py --seed "$seed" --cases "$count" --vary-budget \
    "${args[@]}" --out "/tmp/$name.json" --worker "$worker"
}
wide_run pattern134 9671200314 128 replay-block-pattern
wide_run fresh134 5296481474 96 replay-block-width wide-offset-failure
wide_run block133 67278251249 96 replay-block-width
wide_run ofnew 874509311907 192 wide-offset-failure
wide_run rufresh135 325612862712 128 bigint signed-wide-tail integer-i128-seam \
  i128-failure wide-offset-failure replay-block-pattern
python recheck.py reports/ocaml-{block,offset}-before.json reports/wide-offset-before.json \
  /tmp/{pattern134,fresh134,block133,ofnew,rufresh135}.json reports/wide-residue-local.json \
  --worker "$worker" --replay --check-fixed
```

### Interleaved clone schedules

`clone-interleaved` draws from the parent between sibling creations, creates a
grandchild and mixes signs, Booleans and an optional empty child. The
[semantic test](test_clone_streams.py) traverses the nested tree in callback
order, checks primitive types and bounds, and requires every stream to be
consumed. The changed predicate in `recheck.py` uses the sum of all draws.
The original Python binding checks the edited predicate against the blob.

From this directory with all six workers built, run

```bash
b=../implementations
workers=(--worker "ruby --disable-gems $b/ruby/worker.rb"
         --worker "racket $b/racket/worker.rkt" --worker "python -S $b/python/worker.py"
         --worker "python -S $b/python/frontend_worker.py" --worker "$b/nim/build/worker"
         --worker "julia --project=$b/julia $b/julia/worker.jl")
families=(--family clone-streams --family clone-failures --family sized-draws --family counted-draws)
python differential.py "${families[@]}" --seed 336610222 --cases 48 --vary-budget \
  --out /tmp/ruby136.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python differential.py --family clone-interleaved --seed 8808173368 --cases 128 --vary-budget \
  --out /tmp/inter136.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python recheck.py /tmp/{ruby136,inter136}.json --replay --check-fixed "${workers[@]}"
python clone_replay.py /tmp/{ruby136,inter136}.json "${workers[@]}"
python recheck.py reports/{clone-before,clone-streams,lean-counted,lean-sized,lean-counted-before}.json \
  "${families[@]}" --replay --check-fixed --worker "ruby --disable-gems $b/ruby/worker.rb"
```

Include wide cancellation cases to exercise the distinction between
native oracle bounds and tagged worker inputs in
[F136](https://yrashk.com/aufheben/findings.html#F136).

```bash
python differential.py --family clone-cancellation --seed 806325673 --cases 128 --vary-budget \
  --out /tmp/cancel136.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python recheck.py /tmp/{ruby136,inter136,cancel136}.json --replay --check-fixed "${workers[@]}"
```

### Nested scalar shrinking

`clone-offset-window` chooses a strict interior threshold on a short interval
beyond 2⁶³, 2⁶⁴, 2¹²⁷, 2¹²⁸, 2²⁵⁵ or 2⁵¹¹, then optionally mirrors the
interval. The [semantic check](test_clone_streams.py) reconstructs the
signed little-endian leaf and each enclosing clone tag. It checks deletions
at every level and verifies that accepted values stay inside the window.

Use the six-worker array and three campaign outputs from
[interleaved clone schedules](#interleaved-clone-schedules).

```bash
python differential.py --family clone-shrink --family clone-window --vary-budget \
  --seed 7365448338 --cases 96 --out /tmp/ruby137.json \
  --worker ruby --disable-gems "$b/ruby/worker.rb"
python differential.py --family clone-offset-window --vary-budget \
  --seed 930183565 --cases 96 --out /tmp/wide137.json \
  --worker ruby --disable-gems "$b/ruby/worker.rb"
python recheck.py /tmp/{ruby137,wide137}.json --replay --check-fixed "${workers[@]}"
python recheck.py reports/clone-{shrink,window}.json \
  /tmp/{wide137,ruby137,ruby136,inter136,cancel136}.json --replay --check-fixed \
  --worker "ruby --disable-gems $b/ruby/worker.rb"
```

### Opposite sibling offsets

The two branch bounds in `clone-sibling-offsets` have opposite signs, up
to 2²⁵⁶ in magnitude plus a small offset. Sign assignment and draw order
vary independently. The [semantic test](test_clone_streams.py) swaps
whole draw instructions, preserving the bound on each stream, and checks
the final sum, reversed callback values and identical tape. The
[deletion witness](https://yrashk.com/aufheben/findings.html#F106)
exercises the prefix cache with distinct ranges.

From this directory, use the six-worker array in
[interleaved clone schedules](#interleaved-clone-schedules).

```bash
python differential.py --family clone-siblings --family clone-sibling-window \
  --family clone-sibling-bounds --vary-budget --cases 64 --seed 8632194891 \
  --out /tmp/ruby138.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python differential.py --family clone-sibling-offsets --vary-budget --cases 128 \
  --seed 63120129107 --out /tmp/wide138.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python recheck.py /tmp/{ruby138,wide138}.json --replay --check-fixed "${workers[@]}"
python clone_replay.py /tmp/{ruby138,wide138}.json "${workers[@]}"
python recheck.py reports/clone-{siblings,sibling-window,sibling-bounds-before,sibling-ranges}.json \
  --replay --check-fixed --worker "ruby --disable-gems $b/ruby/worker.rb"
```

### Nested pair limits

The `clone-pair-limit-window` family adds two or three levels of clone
nesting and an upper failure threshold to the asymmetric-limit checks.
One integer can have a singleton range. The other has an upper bound
between 32 and 257. For the generated windows the first possible sum is
`fail_at`, so the smallest first draw is `max(0, fail_at - second_max)`.
The [semantic test](test_clone_streams.py) also checks every interrupted
prefix against its position's bounds.

Use the six-worker array from [interleaved clone schedules](#interleaved-clone-schedules).

```bash
pairs=()
for name in clone-pair clone-pair-{above,below,positive,negative,window,nested,wide,limits,primitive}; do
  pairs+=(--family "$name")
done
python differential.py "${pairs[@]}" --vary-budget --cases 48 --seed 1858443841 \
  --out /tmp/ruby139.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python differential.py --family clone-pair-limit-window --vary-budget --cases 128 \
  --seed 252092075 --out /tmp/wide139.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python recheck.py /tmp/{ruby139,wide139}.json --replay --check-fixed "${workers[@]}"
python clone_replay.py /tmp/{ruby139,wide139}.json "${workers[@]}"
python recheck.py reports/clone-{pair*,limits*}.json --replay --check-fixed \
  --worker "ruby --disable-gems $b/ruby/worker.rb"
```

### Counted continuation limit

A shrink attempt can increase the count beyond the recorded suffix. The
reference draws up to sixteen new values before reporting an overrun.
`counted-continuation` varies the upper bound around 16, 32 and 64, the
size policy, divisibility filter and failure window. Compare every callback.
In [F138](reports/counted-continuation-before.json) the first probe zeroed one
element. The next probe should start from the accepted tape even though
the tentative probe also failed. The final empty sequence hid the difference.

Run from this directory in Bash after building the native workers. The archived
report preserves the 128 varied cases and their minimized discrepancy. The
second campaign gives each program one example to isolate shrink attempts.

```bash
b=../implementations
w="ruby --disable-gems $b/ruby/worker.rb"
workers=(--worker "ruby --disable-gems $b/ruby/worker.rb" --worker "racket $b/racket/worker.rkt" --worker "python -S $b/python/worker.py" --worker "python -S $b/python/frontend_worker.py" --worker "$b/nim/build/worker" --worker "julia --project=$b/julia $b/julia/worker.jl"
  --worker "$b/lean/.lake/build/bin/checker" --worker "$b/odin/build/check"
  --worker "$b/swift/nassersala/.build/debug/Check"
  --worker "$b/swift/semantical/.build/debug/Check")
families=()
for suffix in zero one two three three-wide four five six seven eight nine ten filter filter-window; do
  families+=(--family "counted-$suffix")
done
python differential.py "${families[@]}" --cases 32 --vary-budget --seed 6255034712 \
  --out /tmp/ruby140.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python differential.py --family counted-continuation --vary-budget --cases 128 \
  --seed 44321079 --out /tmp/wide140.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python differential.py --family counted-continuation --budget 1 --cases 512 \
  --seed 1185051358 --out /tmp/stress140.json --worker ruby --disable-gems "$b/ruby/worker.rb"
python recheck.py /tmp/ruby140.json reports/counted-continuation-before.json \
  /tmp/stress140.json --replay --check-fixed "${workers[@]}"
python recheck.py $(find reports -name 'count*.json' ! -name 'counted-replay*' | sort) \
  --worker "$w" --replay --check-fixed
python counted_replay.py reports/counted-replay.json --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker "$w"
```

### Exact-length failures

The [first Go campaign](reports/go-counted-before.json) varied 17 families
with seed `7021546571`, 32 programs per family and varied budgets. Three
attempt histories differed. Hegel reduced the two affected families in
2,024 and 167 attempts. Both discrepancies were in the acceptance flag
when shrinking duplicates. The public test in
[Go](../implementations/go/counted_test.go) and the
[oracle test](test_differential.py) preserve the six-element case.

`counted-exact-length` holds the lower and upper failure thresholds equal.
An element can equal the length. The filter divides the failing length
exactly, so the target is reachable while shorter probes can be rejected.
The comparison covers the order of the probes, including those that pass.

From this directory, build the Go worker and reuse the Bash `workers`
array in [Counted continuation limit](#counted-continuation-limit).

```bash
(cd ../implementations/go && CGO_ENABLED=0 go test ./... &&
  CGO_ENABLED=0 go build -o /tmp/go141 ./cmd/worker)
python differential.py --family counted-exact-length --cases 128 --seed 1630014721 \
  --vary-budget --out /tmp/exact141.json --worker /tmp/go141
python recheck.py /tmp/exact141.json reports/go-counted-before.json \
  --replay --check-fixed --worker /tmp/go141 "${workers[@]}"
python recheck.py $(find reports -name 'count*.json' ! -name 'counted-replay*' | sort) \
  --replay --check-fixed --worker /tmp/go141
python counted_replay.py reports/counted-replay.json --worker /tmp/go141
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker /tmp/go141
```

### Idle clone chains

`clone-idle-chain` creates siblings, draws from the first, grows the second
to depth two through twelve, and creates an empty child at a varying point
along that chain. The [semantic test](test_clone_streams.py) removes the
empty child and runs the same seed again. Both draws from the first sibling
must agree. Leaf draws may change only when the leaf itself created the
empty child. The test also checks that the observation tree contains the
empty record, even though it produced no direct draws.

Run from this directory in Bash. Initialize `workers` as in
[Interleaved clone schedules](#interleaved-clone-schedules).

```bash
(cd ../implementations/go && CGO_ENABLED=0 go test ./... &&
  CGO_ENABLED=0 go build -o /tmp/go142 ./cmd/worker)
workers+=(--worker /tmp/go142)
python differential.py --family clone-streams --family clone-failures \
  --family clone-interleaved --family clone-cancellation --cases 128 \
  --vary-budget --seed 4126107014 --out /tmp/go142.json --worker /tmp/go142
python differential.py --family clone-idle-chain --cases 128 --vary-budget \
  --seed 3811560221 --out /tmp/idle142.json --worker /tmp/go142
python recheck.py /tmp/{go142,idle142}.json --replay --check-fixed "${workers[@]}"
python clone_replay.py /tmp/{go142,idle142}.json "${workers[@]}"
python recheck.py reports/clone-{before,streams}.json --worker /tmp/go142 --replay --check-fixed
python clone_replay.py reports/clone-{before,streams}.json --worker /tmp/go142
```

### Unsigned boundaries in cloned streams

`clone-unsigned-seam` places one integer inside one to four children.
The range crosses 2⁶³ or 2⁶⁴. A failure window begins on the high side.
When a failure is found, the [oracle test](test_clone_streams.py) checks
that the minimum equals the start of that window and that the observed
integer retains its decimal tag. The replay checks widen the range and
then exclude the recorded value. Only the first edit should reproduce.

The [earlier Go report](reports/go-clone-offset-before.json) contains
64 programs each for `clone-shrink`, `clone-window` and
`clone-offset-window` with varied budgets and seed `3101973447`.
The last family exposed three confirmation failures. The smallest case
has only one branch and three possible values.

Run from this directory in Bash after initializing the six-worker array
in [Interleaved clone schedules](#interleaved-clone-schedules).

```bash
(cd ../implementations/go && CGO_ENABLED=0 go test ./... &&
  CGO_ENABLED=0 go build -o /tmp/gofix143 ./cmd/worker)
workers+=(--worker /tmp/gofix143)
python differential.py --family clone-unsigned-seam --cases 128 --seed 1847201301 \
  --vary-budget --out /tmp/seam143.json --worker /tmp/gofix143
python recheck.py reports/go-clone-offset-before.json /tmp/seam143.json \
  --replay --check-fixed "${workers[@]}"
python clone_replay.py reports/go-clone-offset-before.json /tmp/seam143.json "${workers[@]}"
python recheck.py reports/clone-{shrink,window,before,streams}.json \
  --worker /tmp/gofix143 --replay --check-fixed
```

### Sibling integer boundaries

`clone-sibling-seams` creates two children before either draws. One range
crosses 2⁶³ or 2⁶⁴ and the other crosses the negative of that boundary.
The sum falls within a machine word. Each draw keeps its own bounds when
the [semantic test](test_clone_streams.py) reverses the order. It checks
verdicts and acceptance flags at every callback, compares choice trees
and reversed draws for complete callbacks, and requires identical failure
blobs. An interruption can leave different partial draws in each order.

Run from this directory in Bash with the six-worker array from
[Interleaved clone schedules](#interleaved-clone-schedules).

```bash
(cd ../implementations/go && CGO_ENABLED=0 go test ./... &&
  CGO_ENABLED=0 go build -o /tmp/go144 ./cmd/worker)
workers+=(--worker /tmp/go144)
python differential.py --family clone-siblings --family clone-sibling-window \
  --family clone-sibling-bounds --family clone-sibling-offsets --cases 64 \
  --seed 8021935520 --vary-budget --out /tmp/go144.json --worker /tmp/go144
python differential.py --family clone-sibling-seams --cases 128 --seed 617103394 \
  --vary-budget --out /tmp/seam144.json --worker /tmp/go144
python recheck.py /tmp/{go144,seam144}.json --replay --check-fixed "${workers[@]}"
python clone_replay.py /tmp/{go144,seam144}.json "${workers[@]}"
python recheck.py reports/clone-sibl*.json --worker /tmp/go144 --replay --check-fixed
```

### Transferring a sum inside one child

`clone-pair-transfer` draws two values from zero through different maxima.
The second maximum is smaller than the failure threshold. If the second
draw can reach nine and the sum must reach twelve, then the smallest
possible failing pair in draw order is `[3, 9]`. The [semantic test](test_clone_streams.py)
checks this rule at depths one through four. It also checks bounds and
the failure predicate at every accepted shrink.

Run from this directory in Bash after initializing the six-worker array
in [Interleaved clone schedules](#interleaved-clone-schedules).

```bash
(cd ../implementations/go && CGO_ENABLED=0 go test ./... &&
  CGO_ENABLED=0 go build -o /tmp/go145 ./cmd/worker)
workers+=(--worker /tmp/go145)
families=()
for name in clone-pair clone-pair-{above,below,positive,negative,window,nested,wide,limits,primitive,limit-window}; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 32 --seed 793648215 --vary-budget \
  --out /tmp/go145.json --worker /tmp/go145
python differential.py --family clone-pair-transfer --cases 128 --seed 5234141782 \
  --vary-budget --out /tmp/transfer145.json --worker /tmp/go145
python recheck.py /tmp/{go145,transfer145}.json --replay --check-fixed "${workers[@]}"
python clone_replay.py /tmp/{go145,transfer145}.json "${workers[@]}"
python recheck.py reports/clone-{pair*,limits*}.json --worker /tmp/go145 --replay --check-fixed
```

For the Go regression run over earlier stream shapes, regenerate the
temporary reports in [Unsigned boundaries](#unsigned-boundaries-in-cloned-streams)
and [Sibling integer boundaries](#sibling-integer-boundaries). Then run

```bash
python recheck.py reports/clone-{shrink,window,sibl*,streams,before}.json \
  reports/go-clone-offset-before.json /tmp/{seam143,go144,seam144}.json \
  --worker /tmp/go145 --replay --check-fixed
```

### Precision in unique collections

`unique-precision` asks for a fixed-size vector or set whose size equals
the entire integer population. The ranges cross signed powers of two near
the limits of exact binary64 representation. For every complete callback,
the [semantic checks](test_differential.py) require the full population.
Vectors preserve first occurrence order. Sets use sorted order. Discarded
duplicates remain visible in the choice stream.

For failing lists, `recheck.py --replay --check-fixed` now raises the
threshold to one more than the recorded sum. The reference must reject
the original blob under the changed predicate. Each worker then has to
reject that blob or report that the property passed.

From this directory in Bash, with the six workers in
[Interleaved clone schedules](#interleaved-clone-schedules) and the Go
worker from [Transferring a sum](#transferring-a-sum-inside-one-child), run

```bash
b=../implementations
sh "$b/cpp/test.sh"
sh "$b/cpp/adapted/test.sh"
worker="$b/cpp/build/adapted-worker"
workers+=(--worker /tmp/go145 --worker "$b/cpp/build/check" --worker "$worker")
families=()
for f in list list-{boundaries,precision,saturation} sum \
  sum-{pairs,triplets,wide-pairs,required-triples,byte-boundaries,span,required-four,nonempty,min-two,continuation} \
  fixed-pair-{sum,bytes,wide} fixed-vector-copies permutation subsequence unique \
  set flatmap filter discard filter-boundaries unique-pressure repeated-populations; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 16 --seed 918217408 \
  --vary-budget --out /tmp/cpp146.json --worker "$worker"
python differential.py --family unique-precision --cases 128 --seed 1873288945 \
  --vary-budget --out /tmp/edge146.json --worker "$worker"
python recheck.py /tmp/cpp146.json --replay --check-fixed "${workers[@]}"
python recheck.py /tmp/edge146.json "${workers[@]}"
```

### Nested alias paths

For `nested-alias-paths`, a draw such as `[[2, 2]]` can come from a tuple
or a two-element list. Each 2 can be constant, drawn from [2, 2] or
sampled from repeated copies. The [semantic test](test_differential.py)
walks the oracle's choices in order. It checks the list continuation bits,
the pair shape before JSON conversion, each scalar selector and the extra
integer or index when required. The final stop bit must end the stream.
Worker comparison also checks constraints and forced flags.

Use the nine workers and `worker` from [Precision in unique collections](#precision-in-unique-collections)
in Bash from this directory.

```bash
families=()
for f in flags palette product branch records nested alias-branches mixed-records \
  nested-limits tuple-copies affine-copies; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 48 --seed 918650201 \
  --vary-budget --out /tmp/cpp147.json --worker "$worker"
python differential.py --family nested-alias-paths --cases 128 --seed 784363408 \
  --vary-budget --out /tmp/alias147.json --worker "$worker"
python recheck.py /tmp/cpp147.json /tmp/alias147.json "${workers[@]}"
```

### Signed endpoints

`signed-endpoints` selects the first or last signed 8-, 16-, 32- or
64-bit value. Its failure interval contains exactly that point. A nearby
value must pass, including when the failing endpoint is −2⁶³. The oracle
test checks the verdict against every completed draw. Both Clojure paths
also exercise each endpoint and replay the blob against the adjacent
value as a negative control.

Start with the nine workers in [Precision in unique collections](#precision-in-unique-collections).
Run in Bash from this directory.

```bash
sh "$b/clojure/adapted/test.sh"
adapted="$b/clojure/adapted/worker.sh"
workers+=(--worker "$b/clojure/worker.sh" --worker "$adapted")
python differential.py --family signed-endpoints --cases 96 --seed 3415776 \
  --vary-budget --out /tmp/end148.json --worker "$adapted"
python recheck.py /tmp/end148.json --replay --check-fixed "${workers[@]}"
```

The [upstream callback check](../baselines/README.md#generated-property-sample)
accepts the same generated report. Keep native workers off the classpath
when testing the original.

### Compact dependent intervals

Draw two endpoints, then draw between them. `dependent-compact` keeps
the population small near zero, the binary64 precision boundary and the
signed 64-bit limits. The [semantic test](test_differential.py) checks
the third interval and its encoded choices for equal, full and partial
ranges. [F141](https://yrashk.com/aufheben/findings.html#F141) records
a disagreement after ten passing callbacks.

Use Bash in this directory with the eleven workers from
[Signed endpoints](#signed-endpoints) and each port built per its guide.

```bash
beam=(--worker "$b/elixir/worker.sh" --worker "$b/erlang/worker.sh")
workers+=("${beam[@]}" --worker "$b/java/worker.sh" \
  --worker "node $b/typescript/dist/worker.js" \
  --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll" \
  --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll")
python differential.py --family dependent --family dependent-span \
  --family dependent-edges --family dependent-unsigned --family dependent-compact \
  --cases 64 --seed 922713589 --vary-budget --out /tmp/dep150.json \
  --worker "$b/elixir/worker.sh"
python recheck.py reports/dependent-compact-before.json /tmp/dep150.json "${workers[@]}"
python recheck.py reports/{clojure-int32,clojure-scalars,elixir-scalars,erlang-scalars}.json \
  "${beam[@]}" --worker "$b/clojure/worker.sh" --worker "$b/clojure/adapted/worker.sh"
```

The [pre-fix report](reports/dependent-compact-before.json) used seed
4913487, 24 cases, varied budgets and the Clojure worker after wiring
the dependent callback and before correcting the mutation logic.

### Dependent sampling cutoff

Draw two integers from an interval with width 256…264. The distance
between them determines whether the third draw crosses back below the
sampling cutoff. Compare the choices, recorded bounds and callbacks
even when mutation makes the two endpoints equal.

Continue with the 17 workers and reports from
[Compact dependent intervals](#compact-dependent-intervals). Build
the remaining workers using their implementation guides.

```bash
rust="$b/rust/target/debug/check"
workers+=(--worker "$rust" --worker "$b/ocaml/_build/default/check.exe" \
  --worker "$(cd "$b/haskell" && cabal list-bin exe:check)" \
  --worker "$b/lean/.lake/build/bin/checker" --worker "$b/odin/build/check" \
  --worker "$b/swift/nassersala/.build/debug/Check" \
  --worker "$b/swift/semantical/.build/debug/Check")
python differential.py --family dependent-pool --cases 128 --vary-budget \
  --seed 785132088 --out /tmp/pool151.json --worker "$rust"
python recheck.py reports/dependent-compact-before.json /tmp/dep150.json \
  /tmp/pool151.json "${workers[@]}"
```

### Elixir mixed tuples

The [initial run](reports/elixir-product-before.json) used family
`product`, 128 varied budgets and seed 95177300. Hegel reduced a difference
to two booleans on callback 11. After building both Mix projects, run
from here with the oracle environment and Racket on PATH.

```bash
w=../implementations/elixir
python differential.py --family product --family dependent-pool --family dependent-compact \
  --family mapped --family weighted --family signed-endpoints --cases 128 \
  --vary-budget --seed 678954007 --out /tmp/efresh153.json --worker "$w/adapted/worker.sh"
python recheck.py /tmp/efresh153.json reports/elixir-product-before.json \
  reports/elixir-scalars.json reports/dependent-compact-before.json \
  --worker "$w/worker.sh" --worker "$w/adapted/worker.sh" \
  --worker "racket ../implementations/racket/worker.rkt"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w/adapted/worker.sh"
# Expected failure. Corrupt the first forced flag on callback 11 only.
python differential.py --family product --cases 16 --vary-budget --seed 372099174 \
  --control --out /tmp/econtrol153.json --worker "$w/adapted/worker.sh"
```

All three workers matched 2,264 generated cases and two reductions.
The control detected nine altered traces in 16 programs. Short runs and
empty choice sequences do not receive the alteration.

### Zig and Common Lisp scalar campaigns

Use Zig 0.14.1, SBCL 2.5.2, Racket 8.16 CS and the pinned oracle environment.
Build the [Zig worker](../implementations/zig/README.md) and run the
[SBCL checks](../implementations/sbcl/README.md) first. From this directory
in Bash, generate 896 varied-budget programs independently of both new
workers, then add the original and reduced regressions.

```bash
families=()
for name in boolean weighted probability-neighbors probability-half probability-mantissa \
  dependent dependent-span dependent-compact dependent-pool dependent-edges dependent-unsigned \
  integer integer-edges integer-tails integer-landmarks signed-endpoints unsigned64 mapped \
  mapped-even threshold even exhausted sparse window divisible shifted-divisible mapped-window \
  unsigned-threshold; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 32 --vary-budget --seed 374892521425 \
  --out /tmp/pair155.json --worker racket ../implementations/racket/worker.rkt
zig=../implementations/zig/zig-out/bin/worker
sbcl=../implementations/sbcl/worker.sh
racket="racket ../implementations/racket/worker.rkt"
python recheck.py /tmp/pair155.json reports/dependent-compact-before.json \
  reports/sbcl-tails-before.json reports/zig-wide-before.json \
  ../implementations/zig/signed-endpoints-before.json --replay --check-fixed \
  --worker "$zig" --worker "$sbcl" --worker "$racket"
python recheck.py reports/sbcl-blocks-before.json --replay --check-fixed \
  --worker "$sbcl" --worker "$racket"
python matrix.py --out /tmp/matrix155ports.json --worker zig "$zig" --worker sbcl "$sbcl"
```

Each worker matched 1,528 generated inputs and five reductions, with
258 replays and 258 changed predicates. These counts include repeated
inputs from earlier reports. The three extra SBCL compression witnesses
exceed Zig's integer range. SBCL and Racket matched all three including
replay and changed predicates.

The [SBCL report](reports/sbcl-tails-before.json) uses the same fresh
seed with just dependent-unsigned and integer-tails. Five comparisons
differed before the base-two logarithm fix. The [Zig report](reports/zig-wide-before.json)
used seed 129504788, 96 cases each of integer-tails, integer-landmarks,
dependent-span, dependent-unsigned and signed-wide-tail with varied budgets.
The initial guard rejected 24 inputs at signed 128-bit limits. The worker
now uses wider intermediate arithmetic and checks floating-point values
before conversion. See [F143](https://yrashk.com/aufheben/findings.html#F143)
and [F144](https://yrashk.com/aufheben/findings.html#F144).

## OCaml mixed tuples

Build both [OCaml workers](../implementations/ocaml/adapted/README.md) first.
From this directory with the oracle environment and Racket available, run

```bash
w=../implementations/ocaml/_build/default
python differential.py --family product --family dependent-pool --family dependent-compact \
  --family mapped --family weighted --family signed-endpoints --family list \
  --family list-boundaries --family sum-pairs --family int32-window --family bigint \
  --cases 64 --vary-budget --seed 79102017 --out /tmp/ocfresh.json --worker "$w/adapted/check.exe"
python recheck.py /tmp/ocfresh.json reports/ocaml-product-before.json reports/elixir-product-before.json \
  --replay --check-fixed --worker "$w/adapted/check.exe" --worker "$w/check.exe" \
  --worker "racket ../implementations/racket/worker.rkt"
# Expected failure on the nine programs that reach the altered callback.
python differential.py --family product --cases 16 --vary-budget --seed 372099174 \
  --control --out /tmp/occontrol.json --worker "$w/adapted/check.exe"
```

Each worker matched 896 generated cases including 704 fresh programs,
two reductions, 181 independent replays and 181 changed predicates.
The [initial campaign](reports/ocaml-product-before.json) used seed 71633042,
64 product cases and varying budgets. It found 16 discrepancies.

## Zig mixed tuples and empty tapes

Build the [Zig worker](../implementations/zig/README.md) with Zig 0.14.1.
Run from this directory with the pinned Python oracle, Racket and the
[adapted OCaml worker](../implementations/ocaml/adapted/README.md).

```bash
b=../implementations
w=$b/zig/zig-out/bin/worker
python differential.py --family product --family affine-copies --family tuple-copies \
  --family dependent-pool --family weighted --family int32-window --family signed-endpoints \
  --cases 96 --vary-budget --seed 5981348341 --out /tmp/z160.json --worker "$w"
python recheck.py /tmp/z160.json reports/zig-product-before.json \
  reports/tuple-copies-before.json reports/elixir-product-before.json \
  reports/ocaml-product-before.json "$b/zig/signed-endpoints-before.json" \
  --replay --check-fixed --worker "$w" --worker "racket $b/racket/worker.rkt" \
  --worker "$b/ocaml/_build/default/adapted/check.exe"
python differential.py --family product --family tuple-copies --family affine-copies \
  --cases 192 --vary-budget --seed 745601238 --out /tmp/z162.json --worker "$w"
# Expected failure when the first choice's forced flag changes on callback 11.
python differential.py --family product --cases 32 --vary-budget --seed 39652019 \
  --control --out /tmp/zc161.json --worker "$w"
```

The initial 672 programs matched, but the historical Elixir campaign exposed
four all-constant tuples with a different callback count. A second campaign
with seed 5619804 and 384 varied-budget product cases produced seven
differences and a [two-constant reduction](reports/zig-product-before.json).
After fixing early termination, each of the three workers matched 1,440
generated cases and six reductions, including 166 independent replays and
166 changed predicates. Zig matched a further 576 fresh cases. The deliberate
corruption was detected in 13 of 32 cases.

For a cross-language check, keep the generated file from the second fresh
campaign. Build the workers listed below and run from this directory.

```bash
(cd "$b/go" && go build -o /tmp/go162 ./cmd/worker)
python recheck.py /tmp/z162.json reports/zig-product-before.json --family product \
  --worker "$w" --worker "$b/sbcl/worker.sh" --worker "$b/elixir/worker.sh" \
  --worker "$b/elixir/adapted/worker.sh" --worker "$b/ocaml/_build/default/check.exe" \
  --worker "$b/ocaml/_build/default/adapted/check.exe" \
  --worker "ruby --disable-gems $b/ruby/worker.rb" \
  --worker "ruby --disable-gems $b/ruby/meganemura-adapted/worker.rb" \
  --worker "racket $b/racket/worker.rkt" --worker "python -S $b/python/worker.py" \
  --worker "python -S $b/python/frontend_worker.py" --worker "$b/nim/build/worker" \
  --worker /tmp/go162 --worker "julia --project=$b/julia $b/julia/worker.jl"
```

All 14 worker paths matched 576 product programs and one reduction each.

## Erlang mixed tuples

Run `./test.sh` in [implementations/erlang](../implementations/erlang/README.md)
with OTP 28.5.0.9. From this directory, using the oracle environment,
Racket and the built Elixir adaptation, run

```bash
w=../implementations/erlang/worker.sh
python differential.py --family product --family affine-copies --family tuple-copies \
  --family dependent-pool --family weighted --family bigint --family signed-endpoints \
  --family wide-residue --cases 96 --vary-budget --seed 17891372003 \
  --out /tmp/er164.json --worker "$w"
python recheck.py /tmp/er164.json reports/{erlang,zig,elixir,ocaml}-product-before.json \
  reports/tuple-copies-before.json --replay --check-fixed --worker "$w" \
  --worker "racket ../implementations/racket/worker.rkt" --worker ../implementations/elixir/adapted/worker.sh
# Expected failure on the 13 altered traces.
python differential.py --family product --cases 32 --vary-budget --seed 39652019 \
  --control --out /tmp/ec164.json --worker "$w"
```

The [initial report](reports/erlang-product-before.json) records 17
differences in 64 varied-budget product inputs with seed 791731002.
After the fix all 768 fresh inputs matched. Each worker matched 1,536
generated cases and six reductions with 138 independent replays and
138 changed predicates.

For passing flat scalar tuples, `oracle.validate_product` now reconstructs
fields directly from the tape. It verifies the choice count, order, types,
bounds, forced flags, integer tags and the single callback for a tuple
with no choices. Deliberate corruptions are tested in `test_oracle.py`.

With this validation enabled, repeat the 14-worker command in the preceding
section with `reports/erlang-product-before.json` added to the report list
and `--worker "$b/erlang/worker.sh"` appended. Keep the Zig worker in that
command. All 15 workers matched 640 generated cases and two reductions.

## Bounded lists and replay on the BEAM

Use OTP 28.5.0.9, Elixir 1.19.7 and OCaml 5.3.0. Build the native
[Erlang](../implementations/erlang/README.md), [Elixir](../implementations/elixir/README.md),
[adapted Elixir](../implementations/elixir/adapted/README.md) and
[OCaml](../implementations/ocaml/adapted/README.md) workers. From here
with Bash, Racket and the pinned oracle environment, run

```bash
b=../implementations
oc=$b/ocaml/_build/default
beam=(--worker "$b/erlang/worker.sh" --worker "$b/elixir/worker.sh" --worker "$b/elixir/adapted/worker.sh")
families=(--family list --family flags --family palette --family list-boundaries \
          --family list-precision --family list-saturation --family fixed-vector-copies)
python differential.py "${families[@]}" --cases 64 --vary-budget --seed 65271288 \
  --out /tmp/bf165.json --worker "$b/erlang/worker.sh"
python recheck.py /tmp/bf165.json reports/{erlang-list-before,java-list-precision,java-lists,ocaml-lists,rust-lists}.json \
  "${families[@]}" "${beam[@]}" --worker "$oc/check.exe" --worker "$oc/adapted/check.exe" \
  --worker "racket $b/racket/worker.rkt"
python differential.py --family fixed-pair-sum --family fixed-pair-wide --family sum \
  --family sum-nonempty --family sum-min-two --family sum-span --family sum-required-four \
  --cases 32 --vary-budget --seed 1128365001 --out /tmp/bs165.json --worker racket "$b/racket/worker.rkt"
python recheck.py /tmp/bs165.json reports/{ocaml,rust}-lists.json --replay-only --check-fixed "${beam[@]}"
# Expected failure. Flip the forced flag on the first required continuation.
python differential.py --family list-boundaries --cases 20 --vary-budget --seed 1990851 \
  --control --out /tmp/bc165.json --worker "$b/elixir/adapted/worker.sh"
```

The [original Erlang list campaign](reports/erlang-list-before.json)
used seed 159790190 and 16 varied-budget cases each of list and flags.
All 32 differed. Four reductions distinguish the extra length choice from
incorrect choice contents. The six workers now match 1,152 generated
cases including 448 fresh programs and all four reductions. The forced
flag control detected all 13 altered examples.

Racket matched 224 fresh sum programs. Combining these with historical
reports, each BEAM worker replayed 504 failures and passed 504 changed
predicates. Replay-only mode skipped 488 nonfailures. It bypasses native
generation, checks the complete final event and decompressed tape, then
requires the same event with a passing verdict under the changed predicate.
A worker error fails that check. This measures replay independently of
the generation and shrinking scores.

The Python oracle reconstructs flat sequence elements from their choices
and checks the intervening continuation probabilities, forced flags and
length bounds. Unreported and interrupted events are excluded from this
reconstruction. Trace comparisons still include them.

## Fixed pair reduction on the BEAM

Use the worker builds and environment from the bounded list checks above.
From this directory run

```bash
b=../implementations
families=(--family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide)
python differential.py "${families[@]}" --cases 64 --vary-budget --seed 6301178821 \
  --out /tmp/ef166.json --worker "$b/erlang/worker.sh"
python recheck.py /tmp/ef166.json reports/{erlang-pair-before,fixed-pair-before,fixed-pair-bytes,fixed-pair-wide}.json \
  --replay --check-fixed --worker "$b/erlang/worker.sh" --worker "$b/elixir/worker.sh" \
  --worker "$b/elixir/adapted/worker.sh" --worker "racket $b/racket/worker.rkt" \
  --worker "$b/ocaml/_build/default/adapted/check.exe"
python differential.py --family fixed-pair-sum --family fixed-pair-wide --family fixed-pair-bytes \
  --cases 64 --vary-budget --seed 9322148513 --out /tmp/ea166.json --worker "$b/elixir/adapted/worker.sh"
# Expected failure. Change the first shrink decision only.
python differential.py --family fixed-pair-sum --cases 24 --vary-budget --seed 622374816 \
  --control --out /tmp/ec166.json --worker "$b/elixir/adapted/worker.sh"
```

The [initial Erlang campaign](reports/erlang-pair-before.json) used the
control seed and budget schedule without corruption. It found 19 differences
in 24 programs. After adding the pair search, all five workers matched
568 generated cases including 192 fresh inputs and four reductions. Each
worker replayed 263 failures with 263 changed predicates. Adapted Elixir
matched another 192 fresh inputs. The control detected all 19 altered
decisions and reduced the discrepancy to a pair of bits.

The native tests exercise six thresholds including values that require
both coordinates to stay positive. For a shared upper bound H and threshold
T, the smallest pair starts with max(0, T − H). Its second element supplies
the remainder. The full trace also checks interrupted deletion attempts,
probe order and whether each candidate was accepted.

## Zig bounded lists

Build the [Zig worker](../implementations/zig/README.md) with Zig 0.14.1.
From this directory, run

```bash
w=../implementations/zig/zig-out/bin/worker
python differential.py --family list --family list-boundaries --family list-precision \
  --family list-saturation --family fixed-vector-copies --family flags --family palette \
  --cases 128 --vary-budget --seed 415670176 --out /tmp/zig167fresh.json --worker "$w"
python recheck.py /tmp/zig167fresh.json \
  reports/{erlang-list-before,java-list-precision,java-lists,zig-product-before,dependent-compact-before}.json \
  --worker "$w"
# Expected failure on 19 traces with a changed forced continuation.
python differential.py --family list --cases 32 --control --vary-budget --seed 79510476 \
  --out /tmp/zig167negative.json --worker "$w"
```

Zig matched all 896 fresh programs. With historical inputs, the worker
matched 1,624 generated cases and six reductions. The sequence checks
cover generation through length 64 in the native API. List failure
replay and reduction remain open.

## Variable list reduction on the BEAM

Use Elixir 1.19.7 on OTP 28.5.0.9 and the workers built for the bounded
list campaign. From this directory in Bash, run

```bash
b=../implementations
beam=(--worker "$b/erlang/worker.sh" --worker "$b/elixir/worker.sh" --worker "$b/elixir/adapted/worker.sh")
python differential.py --family sum --family sum-triplets --family sum-pairs --family sum-wide-pairs \
  --family sum-required-triples --family sum-byte-boundaries --family sum-required-four \
  --family sum-span --family sum-nonempty --family sum-min-two --family sum-continuation \
  --cases 48 --seed 3964102439 --vary-budget --out /tmp/erl167fresh.json --worker "$b/erlang/worker.sh"
python differential.py --family sum --family sum-span --family sum-triplets --family sum-pairs \
  --family sum-wide-pairs --family sum-byte-boundaries --family sum-required-triples \
  --family sum-required-four --family sum-nonempty --family sum-min-two --family sum-continuation \
  --cases 48 --vary-budget --seed 784672104 --out /tmp/ex168.json --worker "$b/elixir/adapted/worker.sh"
inputs=(/tmp/erl167fresh.json reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh}.json)
python recheck.py "${inputs[@]}" --replay --check-fixed "${beam[@]}" \
  --worker "racket $b/racket/worker.rkt" --worker "$b/ocaml/_build/default/adapted/check.exe"
python recheck.py "${inputs[@]}" --replay-only --check-fixed "${beam[@]}"
# Expected failure. Drop one repeated interrupted callback without editing the returned lists.
python differential.py --family sum-min-two --cases 16 --vary-budget --seed 748604017 \
  --control --out /tmp/neg168.json --worker "$b/elixir/worker.sh"
```

The [Erlang baseline for this change](reports/erlang-sum-before.json)
had 24 differences in 24 sum programs with seed 880317341. The first
[Elixir comparison](reports/elixir-list-before.json) had 42 differences
across 48 sum and sum-min-two cases with seed 266981702. The
[first Elixir reducer](reports/elixir-deletion-before.json) missed nine
interruption traces with seed 784672104. A successful deletion can reach
the minimum between two spans at one position. Only an interrupted attempt
marks the position visited.

Both 528-case campaigns matched after the fix. Across five workers the
recheck matched 1,404 generated inputs and 12 reductions per worker.
Every path replayed 1,075 failures with changed-predicate controls. The
stricter replay-only check on the three BEAM paths required all 1,075
changed events to return a passing verdict with the original choices and
skipped 341 nonfailures. The oracle now checks interrupted scalar list
prefixes as well as completed lists. An interrupted prefix cannot contain
a terminating false marker or yield a list.

The tested scope is one list of integers from zero to a shared upper
bound with minimum size zero through two. Sum predicates require up to
four nonzero elements. General multi-list and nested shrinking, larger
required minima and arbitrary predicates still need separate evidence.

## Interrupted list cross-check

The [deletion control](reports/interrupted-list-control.json) changed all
16 programs. Removing one repeated interruption produced 15 first
differences in the choice nodes and one in the acceptance flag. The
rechecker takes only the inputs and reductions from this report. It runs
the workers normally and regenerates the expected traces without corruption.

From this directory, build the workers per their guides. Use Bash with the
oracle environment. These commands use a shared Cargo target directory for
the two Rust builds.

```bash
b=../implementations
oc=$b/ocaml/_build/default
rust=/tmp/auf-native-rust
cargo build --locked --manifest-path "$b/rust/Cargo.toml" --target-dir "$rust" --bin check
cargo build --locked --manifest-path "$b/rust/adapted/Cargo.toml" --target-dir "$rust" --bin check-adapted
(cd "$b/go" && go build -o /tmp/go162 ./cmd/worker)
workers=(--worker "$b/erlang/worker.sh" --worker "$b/elixir/worker.sh" --worker "$b/elixir/adapted/worker.sh"
  --worker "$oc/check.exe" --worker "$oc/adapted/check.exe"
  --worker "$rust/debug/check" --worker "$rust/debug/check-adapted"
  --worker "$b/cpp/build/check" --worker "$b/cpp/build/adapted-worker"
  --worker "ruby --disable-gems $b/ruby/worker.rb" --worker "ruby --disable-gems $b/ruby/meganemura-adapted/worker.rb"
  --worker "racket $b/racket/worker.rkt" --worker "python -S $b/python/worker.py" --worker "python -S $b/python/frontend_worker.py"
  --worker "$b/nim/build/worker" --worker /tmp/go162 --worker "julia --project=$b/julia $b/julia/worker.jl"
  --worker "$b/java/worker.sh" --worker "node $b/typescript/dist/worker.js"
  --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll"
  --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll")
python recheck.py reports/{interrupted-list-control,elixir-deletion-before}.json \
  --family sum-min-two --family sum-continuation --replay --check-fixed "${workers[@]}"
```

All 21 paths matched 112 generated programs and four reductions. Each
path also replayed 113 failure tapes and stopped reporting the original
failure for 113 changed predicates. Some paths share an engine. This
check counts worker paths and covers just these two property families.

## Fixed pair improvement limit

The first Zig pair campaign exposed a missing stopping condition in
`fixed-pair-wide` (F154). The supplemental probes keep the reduced seed
and budget while moving the upper bound from 2^54 through 2^61. They also
retain the original failure. Count accepted improvements separately from
callbacks. At 500 improvements the very next callback must be the final
one with unchanged choices, values and verdict.

Run from this directory in Bash with the pinned oracle. Build the workers
as in their implementation guides, using `/tmp/auf-native-rust` as the Cargo
target directory for both Rust builds. The two groups can run separately.

```bash
python pair_limit.py >/tmp/pair-limit.json && cmp /tmp/pair-limit.json reports/pair-limit.json
(cd ../implementations/go && go build -o /tmp/go174 ./cmd/worker)
first=(--worker ../implementations/odin/build/check \
  --worker "racket ../implementations/racket/worker.rkt" \
  --worker "python -S ../implementations/python/worker.py" \
  --worker "python -S ../implementations/python/frontend_worker.py" \
  --worker /tmp/go174 \
  --worker ../implementations/zig/zig-out/bin/worker \
  --worker "ruby --disable-gems ../implementations/ruby/worker.rb" \
  --worker "ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb" \
  --worker "../implementations/nim/build/worker" \
  --worker "julia --project=../implementations/julia ../implementations/julia/worker.jl")
python recheck.py reports/pair-limit.json --replay --check-fixed "${first[@]}"
b=../implementations;oc=$b/ocaml/_build/default;rust=/tmp/auf-native-rust/debug
workers=(--worker "$b/erlang/worker.sh" --worker "$b/elixir/worker.sh" --worker "$b/elixir/adapted/worker.sh" --worker "$oc/check.exe" --worker "$oc/adapted/check.exe"
 --worker "$rust/check" --worker "$rust/check-adapted" --worker "$b/cpp/build/check" --worker "$b/cpp/build/adapted-worker"
 --worker "$b/clojure/worker.sh" --worker "$b/clojure/adapted/worker.sh"
 --worker "$b/java/worker.sh" --worker "node $b/typescript/dist/worker.js" --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll" --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll")
python recheck.py reports/pair-limit.json --replay --check-fixed "${workers[@]}"
```

Each of the 25 workers matched nine traces, nine independent failure
replays and nine changed predicates. Five probes reach the cap. These
supplement the six scored examples. They do not test elapsed-time limits
or the separate guard for stalled searches.

## Filter retry visibility

An integer filter retries up to three times. Keep all choices, including
the rejected ones. An exhausted callback is interrupted and cannot start
a span mutation. The [F155 campaign](reports/zig-filter-before.json)
contains two reduced examples. One requires inspecting choices even
though the returned integer agrees.

Generate the two fresh reports and run the negative control from the
[Zig guide](../implementations/zig/examples/README.md#positions-dependent-lists-and-filters).
The control removes a rejected attempt only when a retry exists.
Use the same toolchains and Go build as in the fixed pair check above.
Run from this directory in Bash.

```bash
b=../implementations
workers=(
 --worker "racket $b/racket/worker.rkt"
 --worker "python -S $b/python/worker.py"
 --worker "python -S $b/python/frontend_worker.py"
 --worker /tmp/go174
 --worker $b/zig/zig-out/bin/worker
 --worker "ruby --disable-gems $b/ruby/worker.rb"
 --worker "ruby --disable-gems $b/ruby/meganemura-adapted/worker.rb"
 --worker "$b/nim/build/worker"
 --worker "julia --project=$b/julia $b/julia/worker.jl"
 --worker "$b/cpp/build/check"
 --worker "$b/cpp/build/adapted-worker"

 --worker "$b/clojure/worker.sh"
 --worker "$b/clojure/adapted/worker.sh"

 --worker "$b/java/worker.sh"
 --worker "node $b/typescript/dist/worker.js"
 --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll"
 --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll"
)
python recheck.py reports/zig-filter-before.json "${workers[@]}"
python recheck.py /tmp/fz176.json /tmp/discard176.json "${workers[@]}"
```

## Nested generator spans

The [F156 report](reports/swift-nested-before.json) reduces a structural
mutation discrepancy to two empty Boolean lists surrounding a Boolean pair.
The first ten draws agree. Callback eleven distinguishes the generator
groups. The Swift guide includes the command to check both frontends.
For the other 18 paths start with the Bash worker array from
[filter retry visibility](#filter-retry-visibility). Use the Haskell
package's Cabal environment and have SBCL on PATH.

```bash
hs=$(cd ../implementations/haskell && cabal list-bin exe:check)
nested=()
for ((i=1; i<${#workers[@]}; i+=2)); do
  if [[ ${workers[i]} != "$b/zig/zig-out/bin/worker" ]]; then
    nested+=(--worker "${workers[i]}")
  fi
done
python recheck.py reports/swift-nested-before.json "${nested[@]}" \
  --worker "$hs" --worker "$b/sbcl/worker.sh"
```

## Fixed pair cache observations

[The F157 campaign](pair_cache.py) holds the seed, budget and bounds
fixed while exercising all ten positive sum thresholds for a pair in
0…5. Callback numbers in [the report](reports/pair-cache.json) start at
one. For threshold one the initial failure is [4, 1]. The final pair
[0, 1] first appeared at callback eight. There are no visible acceptances.
For threshold ten there are also no visible acceptances, but the initial
and final pair agree.

The oracle now checks the order and verdicts of the confirmations,
strict improvement on visible acceptances and the existence of a prior
failing callback with the final pair. A cached failing probe can become
the new best pair without another visible acceptance. This check applies
to fixed nonnegative integer pairs with lower bound zero and a sum
threshold, excluding divisibility or parity filters.

Use the two Bash arrays from [the limit check](#fixed-pair-improvement-limit)
before changing `workers` for any other test. From this directory run

```bash
python pair_cache.py >/tmp/pair-cache.json && cmp /tmp/pair-cache.json reports/pair-cache.json
w=../implementations/odin/build/check
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide --cases 128 --vary-budget --seed 1451793 --out /tmp/opair179.json --worker "$w"
python recheck.py reports/pair-cache.json /tmp/opair179.json --replay --check-fixed "${first[@]}" "${workers[@]}"
```

All 25 paths matched the ten witnesses and the 384 varied-budget cases.
Each path replayed 196 failures and checked 196 changed predicates.
The [negative controls](test_pair_limit.py) corrupt verdicts, confirmation
choices, acceptance flags, final callbacks and the reported result.

## Distinct integer traces

For unique lists and sets, `oracle.validate_unique` reconstructs the
collection from integer attempts in order, including repeated attempts.
It checks continuation probabilities, required starts and forced stops.
More than `max(3, 2 * distinct_count)` duplicates interrupt generation
below the minimum and end the collection otherwise. Fixed lengths omit
continuations. Set normalization happens after checking the attempts.

The [Zig campaign](../implementations/zig/examples/README.md#nested-choices-and-uniqueness)
used `--control` to remove a duplicate and its continuation while retaining
the original output and verdict. Of 24 programs per family, 22 pressure,
24 precision, 18 set and 22 unique programs contained duplicates. All 86
alterations were detected. The ten untouched programs matched.

Repeat the four families with corruption disabled, including the seven
reduced controls. Use the ten workers in `first` from the
[fixed pair check](#fixed-pair-improvement-limit), then add the two C++,
two Clojure, Java, TypeScript, C#, F# and both Swift paths. Run in Bash
from this directory after generating the reports above.

```bash
b=../implementations
python recheck.py /tmp/z180a.json /tmp/z180uc.json reports/unique-pressure.json --family set --family unique --family unique-pressure --family unique-precision \
  "${first[@]}" --worker "$b/cpp/build/check" --worker "$b/cpp/build/adapted-worker" \
  --worker "$b/clojure/worker.sh" --worker "$b/clojure/adapted/worker.sh" \
  --worker "$b/java/worker.sh" --worker "node $b/typescript/dist/worker.js" \
  --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll" \
  --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll" \
  --worker "$b/swift/nassersala/.build/debug/Check" --worker "$b/swift/semantical/.build/debug/Check"
```

Each of the 20 paths matched 560 generated cases (384 fresh, 96 control
inputs and 80 historical) and seven reductions with corruption disabled.
These 11,340 comparisons leave the matrix denominator unchanged.

## Filter trace validation

For every portable integer filter, `oracle.validate_filter` decodes
the bounded choices and checks that each rejected attempt is divisible
by the divisor. The first nonmultiple must end the callback and become
its only draw. Three misses yield an interruption with no draw. Only
successful callbacks advance the budget.

Fifty interruptions before ten successes trigger the filter health
check unless suppressed. If the number of interruptions exceeds
`458 + 100 * successes`, a run with no successes is unsatisfiable.
The validator rejects early termination, extra callbacks and changes to
the final status. See the [SBCL guide](../implementations/sbcl/MAINTENANCE.md#retry-and-position-checks)
for fresh cases, deliberate corruption and rechecks.

With corruption disabled, SBCL, Racket and native Python matched 512
generated programs and four reductions across the filter, filter-boundary,
discard and high-precision uniqueness cases.

## Position tapes

`oracle.validate_selection` reconstructs permutations, subsequences and
dictionaries independently of worker output. Every integer refers to
the positions still available. Its upper bound must decrease by one
after each pick. Two positions can contain the same value. Subsequences
restore position order, and dictionaries draw a Boolean immediately
after selecting each key. Exhausting the population ends generation
without an extra continuation choice.

Generate the reports and set `b`, `w` and `hs` from the
[Lean campaign](../implementations/lean/examples/README.md#structural-choices-and-replay).
Use the `first` array from the [fixed pair check](#fixed-pair-improvement-limit).
Run in Bash with SBCL and the pinned oracle on PATH.

```bash
python recheck.py /tmp/l182b.json reports/{cpp-dict-before,java-dict-capacity,repeated-populations}.json \
  --family dict --family dict-capacity --family permutation --family subsequence --family repeated-populations \
  "${first[@]}" --worker "$hs" --worker "$w" --worker "$b/sbcl/worker.sh" --worker "$b/cpp/build/check" \
  --worker "$b/java/worker.sh" --worker "node $b/typescript/dist/worker.js" \
  --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll" \
  --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll" \
  --worker "$b/swift/nassersala/.build/debug/Check" --worker "$b/swift/semantical/.build/debug/Check"
```

Each of the 20 workers matched 320 fresh position programs, 248
historical cases and one reduction. All 11,380 comparisons used the
independent position validator.

## Binary tree attempts

`oracle.validate_tree` reads each attempt in depth-first order. It checks
target bounds, forced leaves at the depth limit, integer constraints,
retry markers and the nine-attempt limit. An attempt that exceeds the
leaf budget stops immediately after the leaf decision, before drawing an
integer. A complete attempt ends with a retry marker. The validator
independently calculates each branching probability, including on
abandoned attempts. For a binary tree every completed branch has two
children. At attempt index `i`, the tail probability is `1 / (3 + 2i)`.
For a target above one, the validator computes the expected leaf count
at that probability, then adds levels with branching probability 0.95
and interpolates the transition level. A forced leaf at the depth
limit has probability zero.

The [Rust campaign](../implementations/rust/examples/README.md#structural-collections-and-binary-trees)
generated 384 fresh programs. Use its Bash variables and reports. Build the Go
worker as in the [pair checks](#fixed-pair-improvement-limit), then run

```bash
python recheck.py /tmp/r183t.json --worker "$w" --worker "$ad" --worker "$b/cpp/build/check" \
  --worker "dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll" --worker "dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll" \
  --worker /tmp/go174 --worker "$b/java/worker.sh" --worker "julia --project=$b/julia $b/julia/worker.jl" \
  --worker "$b/nim/build/worker" --worker "python -S $b/python/worker.py" --worker "python -S $b/python/frontend_worker.py" \
  --worker "racket $b/racket/worker.rkt" --worker "ruby --disable-gems $b/ruby/worker.rb" \
  --worker "ruby --disable-gems $b/ruby/meganemura-adapted/worker.rb" --worker "node $b/typescript/dist/worker.js"
```

All 15 workers matched all 384 traces. With `--control` the comparator
caught all 39 changes to the first branch of a discarded attempt, 20 in
the budget family and 19 in the limits family. Nine other programs had no
discarded attempt. The successful suffix and returned tree were untouched.

## Nested choices and branch selectors

Two branches can return the same value. To check which one ran,
`validate_composition` follows the selector, consumes only that child's
choices and reconstructs the result. It checks scalar bounds, forced
markers, continuation decisions, callback counts and complete consumption
of the tape. A negative control changes the selector alone.

With hegeltest 0.6.1 and libhegel 0.53.8, both Elixir frontends, Erlang,
both OCaml frontends and Racket matched 1,656 fresh varied-budget programs,
1,588 historical programs and 13 reductions each. The five updated paths
also matched 1,308 historical sum programs and 12 reductions each, including
906 independent replays and 906 changed predicates per path.

Run from properties/ with the native workers built and both Elixir projects
compiled in dev mode.

```bash
b=../implementations
w=$b/elixir/worker.sh
ad=$b/elixir/adapted/worker.sh
erl=$b/erlang/worker.sh
oc=$b/ocaml/_build/default
export MIX_ENV=dev
python differential.py --family product --family records --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family set --family unique --family unique-pressure --family unique-precision --family flags --family palette --cases 72 --vary-budget --seed 1451841 --out /tmp/e184a.json --worker "$w"
python differential.py --family permutation --family subsequence --family repeated-populations --family flatmap --family dict --family dict-capacity --family filter --family filter-boundaries --family discard --cases 72 --vary-budget --seed 1451842 --out /tmp/e184b.json --worker "$ad"
python recheck.py /tmp/e184a.json reports/{lean-spans-before,swift-nested-before,java-nested-limits,unique-pressure}.json --worker "$w" --worker "$ad" --worker "$erl" --worker "$oc/check.exe" --worker "$oc/adapted/check.exe" --worker "racket $b/racket/worker.rkt"
python recheck.py /tmp/e184b.json reports/{clojure-flatmap-before,cpp-dict-before,java-dict-capacity,repeated-populations,zig-filter-before}.json --worker "$w" --worker "$ad" --worker "$erl" --worker "$oc/check.exe" --worker "$oc/adapted/check.exe" --worker "racket $b/racket/worker.rkt"
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json --replay --check-fixed --worker "$w" --worker "$ad" --worker "$erl" --worker "$oc/check.exe" --worker "$oc/adapted/check.exe"
python matrix.py --out /tmp/m184.json --worker elixir "$w" --worker elixir-adapted "$ad" --worker erlang "$erl" --worker ocaml "$oc/check.exe" --worker ocaml-adapted "$oc/adapted/check.exe"
# Deliberate corruption. Expect a nonzero exit.
python differential.py --family nested-alias-paths --family alias-branches --cases 24 --budget 12 --control --seed 1451843 --out /tmp/e184c.json --worker "$ad"
```

The adapted Elixir control detected 24/24 nested cases and 23/24 branch
cases. One program produced only empty sequences and had no selector to
alter. With corruption disabled all 30 native paths matched the 144 fresh
alias programs, 48 control inputs and two reduced cases (5,820 comparisons).
Reuse the Bash arrays from the [pair campaign](#fixed-pair-improvement-limit)
with SBCL on PATH and both Rust binaries under /tmp/auf-native-rust/debug.

```bash
hs=$(cd "$b/haskell" && cabal list-bin exe:check)
python recheck.py /tmp/e184a.json /tmp/e184c.json --family alias-branches --family nested-alias-paths \
  "${first[@]}" "${workers[@]}" --worker "$hs" --worker "$b/lean/.lake/build/bin/checker" \
  --worker "$b/sbcl/worker.sh" --worker "$b/swift/nassersala/.build/debug/Check" \
  --worker "$b/swift/semantical/.build/debug/Check"
```

## Zig variable list reduction

A failing list can improve by losing an element even when its first value
increases. For example, [3] is simpler than [0, 3] when the failure
threshold is 3. For integer lists starting at zero, `validate_sum_history`
checks length first and breaks ties by element order. It independently
checks the sum verdict, five confirmations, visible improvements and the
final failure against the set of previously failing probes. A cached
failure can become final without a second acceptance callback.

The [initial campaign](reports/zig-deletion-before.json) caught 19
differences in 704 programs. After a deletion reached the minimum size,
the first attempted cut at that size could occur on the second half of
a span. Skipping that cut lost an interrupted callback. The two reduced
examples exercise a maximum length of three and ten respectively. At
5d46ec1 Zig tracks the last attempted position instead of relying on
the parity of the cursor.

Run from properties/ after building the Zig worker. The first command
regenerates the original inputs against the current worker. The retained
report preserves the two original reductions.

```bash
w=../implementations/zig/zig-out/bin/worker
python differential.py --family sum --family sum-byte-boundaries --family sum-continuation --family sum-min-two --family sum-nonempty --family sum-pairs --family sum-required-four --family sum-required-triples --family sum-span --family sum-triplets --family sum-wide-pairs --cases 64 --vary-budget --seed 1451851 --out /tmp/z185.json --worker "$w"
python differential.py --family sum --family sum-byte-boundaries --family sum-continuation --family sum-min-two --family sum-nonempty --family sum-pairs --family sum-required-four --family sum-required-triples --family sum-span --family sum-triplets --family sum-wide-pairs --cases 32 --vary-budget --seed 1451852 --out /tmp/zx185.json --worker "$w"
python recheck.py reports/zig-deletion-before.json /tmp/zx185.json --replay --check-fixed --worker "$w" --worker "python -S ../implementations/python/worker.py" --worker "racket ../implementations/racket/worker.rkt"
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json reports/zig-deletion-before.json /tmp/zx185.json --replay --check-fixed --worker "$w"
python matrix.py --worker zig "$w" --out /tmp/zm185.json
```

Zig, native Python and Racket each matched 1,056 generated cases and
two reductions with 744 independent replays and 744 changed predicates.
The combined Zig check also includes 1,308 historical cases and twelve
earlier reductions.

To test the comparator, remove a repeated interruption when present and
check detection against an independent count of eligible oracle traces.

```bash
python - "$w" <<'PY'
import json, subprocess, sys
import differential as d
with subprocess.Popen([sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as worker:
    control = d.Campaign(worker, True)
    for batch in json.load(open("reports/zig-deletion-before.json"))["batches"]:
        eligible = detected = 0
        for x in batch["inputs"]:
            t = d.oracle.record(x["program"], x["seed"], x["budget"])["trace"]
            repeated = any(a == b and a["verdict"] == "interrupted" for a, b in zip(t, t[1:]))
            mismatch = control.check(x)
            assert bool(mismatch) == repeated, (x, mismatch)
            eligible += repeated
            detected += bool(mismatch)
        print(batch["family"], eligible, detected, flush=True)
PY
```

The comparator detected all 349 deletions and reported no differences
on the other 355 inputs. The combined Zig run matched 2,364 programs
and 14 reductions with 1,650 independent replays and 1,650 changed
predicates.

A separate negative control generated 32 cases and detected 18 changes.
With corruption disabled all 32 inputs and five category-specific
reductions matched, including 37 independent replays and 37 changed
predicates.

```bash
# Intentional mismatches. Expect a nonzero exit for the first command.
python differential.py --family sum-min-two --family sum-continuation --control --cases 16 --budget 12 --seed 1451853 --out /tmp/zc185.json --worker "$w"
python recheck.py /tmp/zc185.json --worker "$w" --replay --check-fixed
```

## Clojure vectors and finite maps

Two populations can produce identical values from different positions.
For example, drawing index 0 or 1 from `["a","a","b"]` leaves the
same remaining values. Either path satisfies the structural validator.
Only the exact choice comparison distinguishes them. The negative
control changes one index to an adjacent equal item. The dictionary
control appends a forced stop after the final key has been removed.
The oracle also checks the number of callbacks. An empty population or
a fixed zero length produces a single callback. A singleton population
with a required index still consumes the case budget.

Use Bash from properties/ with hegeltest 0.6.1 and libhegel 0.53.8.

```bash
b=../implementations
w=$b/clojure/worker.sh
ad=$b/clojure/adapted/worker.sh
python differential.py --family permutation --family subsequence --family repeated-populations --family dict --family dict-capacity --vary-budget --seed 1451861 --cases 80 --out /tmp/cf186.json --worker "$w"
python recheck.py /tmp/cf186.json reports/{cpp-dict-before,java-dict-capacity,repeated-populations}.json --worker "$w" --worker "$ad" --worker "racket $b/racket/worker.rkt" --worker "$b/zig/zig-out/bin/worker"
# Intentional corruption. Expect a nonzero exit.
python differential.py --family repeated-populations --family dict-capacity --control --cases 24 --budget 12 --seed 1451863 --out /tmp/cc186.json --worker "$ad"
```

Both Clojure frontends, Racket and Zig matched 648 generated inputs
and one reduction. The controls detected all 16 eligible position
changes and all 14 eligible extra stop markers. The remaining 18
programs had no eligible callback.

Repeat the comparison with corruption disabled using the Bash arrays
from the [pair campaign](#fixed-pair-improvement-limit), SBCL on PATH
and both Rust workers under /tmp/auf-native-rust/debug.

```bash
export MIX_ENV=dev
hs=$(cd "$b/haskell" && cabal list-bin exe:check)
python recheck.py /tmp/cf186.json /tmp/cc186.json \
  "${first[@]}" "${workers[@]}" --worker "$hs" --worker "$b/lean/.lake/build/bin/checker" \
  --worker "$b/sbcl/worker.sh" --worker "$b/swift/nassersala/.build/debug/Check" \
  --worker "$b/swift/semantical/.build/debug/Check"
```

All 30 paths matched the 448 generated programs and two reductions
with corruption disabled, for 13,500 trace comparisons.

### Clojure bisection regression

The first implementation of variable vector reduction used the wrong
half of the interval after a successful probe. Four of 48 generated
programs diverged in the [saved sum campaign](reports/clojure-bisection-before.json).
Hegel reduced the first difference to a list of at most two integers
between zero and five with a failure threshold of five. At callback
index 43 the oracle tried `[5, 1]` and the candidate tried `[1]`.
The same defect changed the first visible acceptance decision on
other inputs. The native test `vector-bisection-acceptance` retains one
such case with a threshold of six.

```bash
python differential.py --family sum --cases 48 --vary-budget --seed 1451862 --out /tmp/clsum186.json --worker "$ad"
python differential.py --family sum --family sum-byte-boundaries --family sum-continuation --family sum-min-two --family sum-nonempty --family sum-pairs --family sum-required-four --family sum-required-triples --family sum-span --family sum-triplets --family sum-wide-pairs --cases 48 --vary-budget --seed 1451864 --out /tmp/csf186.json --worker "$ad"
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json reports/zig-deletion-before.json --replay --check-fixed --worker "$w" --worker "$ad"
python recheck.py reports/clojure-bisection-before.json /tmp/csf186.json --replay --check-fixed --worker "$w" --worker "$ad" --worker "racket $b/racket/worker.rkt" --worker "$b/zig/zig-out/bin/worker"
python matrix.py --out /tmp/cm186.json --worker clojure "$w" --worker clojure-adapted "$ad" --worker cpp-adapted "$b/cpp/build/adapted-worker"
```

Before correction, the historical run differed on 319 inputs per
Clojure frontend, 278 first differing in choices and 41 in acceptance.
After correction both matched all 2,012 generated inputs and 14
reductions. Each passed 1,405 independent replays and 1,405 changed
thresholds. The separate fresh run and saved sum regression matched on
both Clojure paths, Racket and Zig with 576 generated programs, one
reduction, 427 independent replays and 427 changed thresholds per path.

### Dictionary key preservation

Both Clojure paths, both C++ paths and Racket matched 48 additional
programs. They exercise empty keys, slashes, embedded NULs, non-BMP
characters and two distinct representations of accented text.
The worker must preserve the original strings during serialization.

```bash
python - <<'PY'
import json
import hegel as h
from hegel import generators as g
inputs=[]
def prop(tc):
    palette = ["", "/", "a/b", "b", ":", "Ω", "é", "e\u0301", "🙂", "a\x00b", "0", "false"]
    keys = list(tc.draw(g.permutations(palette)))
    hi = tc.draw(g.integers(1, len(keys)))
    lo = tc.draw(g.integers(0, hi))
    p = dict(kind="dict", values=keys, minimum=lo, maximum=hi)
    inputs.append(dict(program=p, seed=tc.draw(g.integers(0, 2**64-1)),
                       budget=tc.draw(g.sampled_from([1, 2, 11, 32]))))
h.run(prop, seed=1451865, test_cases=48, database=None, phases=[h.Phase.generate])
with open("/tmp/keys186.json","w") as f:
    json.dump(dict(hegeltest=h.__version__,libhegel=h._native.version(),batches=[dict(family="dict", inputs=inputs, findings=[])]), f)
PY
python recheck.py /tmp/keys186.json --worker "$w" --worker "$ad" --worker "$b/cpp/build/adapted-worker" --worker "$b/cpp/build/check" --worker "racket $b/racket/worker.rkt"
```

## Required list elements and repeated choices

[The supplementary generator](list_minima.py) asks Hegel for three to five
required integers, one to three optional slots, a sum threshold, a seed and
a budget. A single nonzero value can reach the threshold. The remaining
required zeros give the shrinker repeated choices to try deleting.

The [initial SBCL report](reports/list-minima-before.json) retained all
24 inputs and reduced ten differences independently by first differing
field (seven choice histories and three acceptance flags). Both reductions
use seed 1451875 and budget 1. Draw three or four integers in 0–2 and
fail at sum 1 or 2. At callbacks 37–39 the oracle runs out of tape after
`[true, 0, true, 2, true]` each time. No list returns. The checks in
[test_list_minima.py](test_list_minima.py) regenerate the inputs, verify
the arithmetic and reject a trace with a missing callback.

From this directory with hegeltest 0.6.1, libhegel 0.53.8 and built workers,
use the two worker arrays from the [fixed pair check](#fixed-pair-improvement-limit).
Use the current Go build and include SBCL on PATH.

```bash
b=../implementations
hs=$(cd "$b/haskell" && cabal list-bin exe:check)
s=$b/sbcl/worker.sh
r="racket $b/racket/worker.rkt"
(cd "$b/go" && go build -o /tmp/go187 ./cmd/worker)
first=("${first[@]/go174/go187}")
python -m unittest test_list_minima
python list_minima.py --worker "$s" --out /tmp/repeat.json
python list_minima.py --worker "$s" --out /tmp/minfresh187.json --seed 1451873 --cases 64
python differential.py --family sum --family sum-span --family sum-nonempty --family sum-min-two --family sum-triplets --family sum-pairs --family sum-wide-pairs --family sum-byte-boundaries --family sum-continuation --family sum-required-triples --family sum-required-four --cases 48 --seed 1451871 --vary-budget --out /tmp/sf187.json --worker "$s"
python recheck.py reports/list-minima-before.json \
  "${first[@]}" "${workers[@]}" --worker "$hs" --worker "$b/lean/.lake/build/bin/checker" \
  --worker "$s" --worker "$b/swift/nassersala/.build/debug/Check" \
  --worker "$b/swift/semantical/.build/debug/Check"
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json /tmp/sf187.json --worker "$s" --worker "$hs" --worker "$r" --replay --check-fixed
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json /tmp/sf187.json --worker /tmp/go187 --worker "$b/zig/zig-out/bin/worker" --worker "python -S $b/python/worker.py" --worker "python -S $b/python/frontend_worker.py" --replay --check-fixed
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json --replay --check-fixed --worker "$b/clojure/worker.sh" --worker "$b/clojure/adapted/worker.sh"
python recheck.py reports/{clojure-bisection-before,zig-deletion-before,erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json --replay --check-fixed --worker "$s" --worker "$hs" --worker "$r"
python matrix.py --out /tmp/m187.json --worker haskell "$hs" --worker sbcl "$s"
python matrix.py --out /tmp/m2_187.json --worker racket "$r" --worker go /tmp/go187 --worker clojure "$b/clojure/worker.sh" --worker clojure-adapted "$b/clojure/adapted/worker.sh" --worker python "python -S $b/python/worker.py" --worker python-frontend "python -S $b/python/frontend_worker.py" --worker zig "$b/zig/zig-out/bin/worker"
```

The 24 original programs, two reductions and 64 fresh cases matched
on Haskell, SBCL, Racket, Go, Zig, both Python paths and both Clojure
paths. Each passed 90 independent replays and 90 changed thresholds.
The first seven paths also matched 528 additional varied-budget sum
programs (356 failures). Haskell, SBCL and Racket matched 2,060 historical
programs and 15 reductions with 1,452 replays and changed thresholds each.

On the 26 retained inputs across 30 paths, discrepancies fell from 608
to 518 as the two Python, two Clojure, Go and Zig fixes landed. The latter
count includes 390 worker errors or unsupported inputs on 15 paths
(Odin, Erlang, both Elixirs, both OCaml, both Rust, both C++, Java,
TypeScript, Lean and both Swift). Both Ruby paths, C# and F# supplied
choice nodes for an unreported callback on all 26 inputs apiece. Nim
and Julia each differed on eight choice histories and four acceptance
flags. These are supplemental results outside the scored 167 families.

## Checking the saved list regressions

In [the Ruby campaign](reports/ruby-list-minima-before.json), every one
of 48 generated lists exposed a missing confirmation. Hegel retained
one reduction after 867 attempts. The first generated input was already
minimal for this generator. Compare the [older SBCL cases](reports/list-minima-before.json).
The first two reports contribute 75 executions per worker, including all
three reductions. The [combined matrix](reports/list-minima-matrix.json)
also includes the [36 higher thresholds](#sums-requiring-several-nonzero-elements).
Repeated cases retain their original positions.

Use Bash from this directory with the built workers, the `first` and
`workers` arrays and `b`, `s`, `hs` and Go binary from the
[previous section](#required-list-elements-and-repeated-choices).
Use the same MIX_ENV as the Elixir builds. Generate the 64 extra inputs
with seed 1451873 as above.

```bash
python list_minima.py --worker "ruby --disable-gems $b/ruby/worker.rb" --seed 1451880 --cases 48 --out /tmp/ruby-minima.json
python -m unittest test_list_minima
ids=(odin racket python python-frontend go zig ruby ruby-meganemura-adapted nim julia
  erlang elixir elixir-adapted ocaml ocaml-adapted rust rust-adapted cpp cpp-adapted
  clojure clojure-adapted java typescript csharp fsharp haskell lean sbcl nassersala semantical)
cmds=("${first[@]}" "${workers[@]}" --worker "$hs" --worker "$b/lean/.lake/build/bin/checker"
  --worker "$s" --worker "$b/swift/nassersala/.build/debug/Check" --worker "$b/swift/semantical/.build/debug/Check")
args=()
for i in "${!ids[@]}"; do args+=(--worker "${ids[i]}" "${cmds[2*i+1]}"); done
python report_matrix.py reports/{list-minima-before,ruby-list-minima-before,list-minima-multiple}.json --out reports/list-minima-matrix.json "${args[@]}"
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json reports/ruby-list-minima-before.json --replay --check-fixed --worker "ruby --disable-gems ../implementations/ruby/worker.rb" --worker "ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb" --worker ../implementations/nim/build/worker --worker "julia --project=../implementations/julia ../implementations/julia/worker.jl" --worker "dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll" --worker "dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll" --worker ../implementations/erlang/worker.sh --worker ../implementations/elixir/worker.sh --worker ../implementations/elixir/adapted/worker.sh
python recheck.py reports/{clojure-bisection-before,zig-deletion-before,erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json /tmp/sf187.json --replay --check-fixed --worker "ruby --disable-gems ../implementations/ruby/worker.rb" --worker "ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb"
python matrix.py --out /tmp/m188.json --worker ruby "ruby --disable-gems ../implementations/ruby/worker.rb" --worker ruby-meganemura-adapted "ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb" --worker nim ../implementations/nim/build/worker --worker julia "julia --project=../implementations/julia ../implementations/julia/worker.jl" --worker csharp "dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll" --worker fsharp "dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll" --worker erlang ../implementations/erlang/worker.sh --worker elixir ../implementations/elixir/worker.sh --worker elixir-adapted ../implementations/elixir/adapted/worker.sh
```

The combined matrix records the tested Git revision, oracle versions
and SHA-256 of each saved report. Within each batch, reduced examples
precede generated programs. Witness indices start at zero across all
reports. The site verifies the report hashes, row counts and witness
locations before publishing the table on F160. The table compares full
traces and final results. The separate replay check also reruns each
failure with an increased threshold.

At 73bc118, 18 workers matched all 75 saved executions. Twelve reported
errors on all 75. The adapted C++ worker reported a missing final case.
The other eleven reported unsupported programs or unsupported shrinking.
Across the 26 earlier cases alone this leaves 312 worker errors and no
returned differences, down from 390 errors and 128 returned differences.

All nine changed paths matched 136 generated programs and three reductions,
139 independent replays and 139 changed thresholds each. Both Ruby paths
also matched 2,588 other programs and 15 reductions, with 1,808 replays
and changed thresholds each. That check includes the 528 new sum programs
from the previous section. Tests cover integer lists where one nonzero
element can satisfy the new thresholds. They leave arbitrary failure
predicates and nested reductions open.

## Sums requiring several nonzero elements

The [second generator mode](list_minima.py) chooses thresholds strictly
above the largest element and at most the largest possible sum at the
minimum length. The [36 programs](reports/list-minima-multiple.json)
cover minimum lengths three to five. The oracle produced 5,407 callbacks,
including 3,360 interruptions. Two programs exhausted their valid budgets
without failing. The remaining 34 failures exercise two, three, four
and five nonzero values.

For each failure the [arithmetic test](test_list_minima.py) fills positions
from left to right. Put the smallest integer in each position that leaves
enough capacity to reach the threshold. For example, with five integers
bounded by two and a target of four, this gives `[0, 0, 0, 2, 2]`.
The test compares that answer with the oracle and rotates nonconstant
lists to check that the comparator detects changes of order even if the
sum stays the same. This claim about the observed minimum applies to
these small examples. Shrinkers can stop at a search limit in general.

From this directory use the arrays and worker binaries from
[the saved list checks](#checking-the-saved-list-regressions).
The full matrix command there runs all 30 paths. At f6c2824 the four workers listed separately below supported replay only.
As of df16452 all 30 can run these full histories.

```bash
python list_minima.py --multiple --seed 1451890 --cases 36 --out /tmp/multi189.json --worker /tmp/go187
python -m unittest test_list_minima test_report_matrix
supported=()
for i in "${!ids[@]}"; do
  case ${ids[i]} in odin|lean|nassersala|semantical) continue ;; esac
  supported+=(--worker "${cmds[2*i+1]}")
done
python recheck.py reports/list-minima-multiple.json --replay --check-fixed "${supported[@]}"
python recheck.py reports/{list-minima-before,ruby-list-minima-before,list-minima-multiple}.json --replay-only --check-fixed --worker "$b/odin/build/check" --worker "$b/lean/.lake/build/bin/checker" --worker "$b/swift/nassersala/.build/debug/Check" --worker "$b/swift/semantical/.build/debug/Check"
python matrix.py --out /tmp/m189.json --worker java "$b/java/worker.sh" --worker typescript "node $b/typescript/dist/worker.js" --worker rust "$rust/check" --worker rust-adapted "$rust/check-adapted" --worker ocaml "$oc/check.exe" --worker ocaml-adapted "$oc/adapted/check.exe" --worker cpp "$b/cpp/build/check" --worker cpp-adapted "$b/cpp/build/adapted-worker"
python matrix.py --out /tmp/m2_189.json --worker nim "$b/nim/build/worker" --worker lean "$b/lean/.lake/build/bin/checker"
```

The Java, TypeScript, C++, OCaml and Rust workers also reran the 139
cases described above and the 528 sum inputs in `/tmp/sf187.json`.
All eight paths matched all 667 histories, with 495 independent replays
and 495 raised thresholds each. For each worker command `w` run

```bash
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json reports/ruby-list-minima-before.json /tmp/sf187.json --worker "$w" --replay --check-fixed
```

### Nim redistribution regression

Before d2fcf30 one Nim trace differed at callback 93. The oracle
and Nim both finished at `[0, 0, 0, 2, 2]` with the same blob, but the
oracle recorded 164 callbacks and Nim recorded 157. The other 25
list-capable paths matched all 36 traces. Every path in that comparison
passed 34 independent replays and 34 changed thresholds.

The [Nim report](reports/nim-redistribution-before.json) repeats the
same inputs to retain the original difference and its reduction.
To reproduce the old mismatch, use a Nim 2.2.4 debug worker built from
759bd3b with the command in the [Nim guide](../implementations/nim/README.md).
The first command should report one discrepancy. Use the current workers
for the second command, with the supported array above.

```bash
python list_minima.py --multiple --seed 1451890 --cases 36 --out /tmp/nim-multi189.json --worker /tmp/nim189old
python recheck.py reports/nim-redistribution-before.json --reduced-only --replay --check-fixed "${supported[@]}"
```

Hegel stopped shrinking after 600 attempts at the 300-second slow-shrink
limit. Its retained example uses seed 1451890, budget one, three or four
integers from zero to three and threshold six. The first disagreement is
at callback 84. The oracle accepts `[0, 0, 3, 3]` and the old worker tries
`[0, 0, 1, 3]`. Holding seed, budget and lengths fixed, all eight smaller
combinations of upper bound and threshold within these limits matched.
The retained witness has no claim to global minimality. It is checked
separately from the 111 published matrix inputs, avoiding double counting
the original 36 generated programs.

### Counted mutations and list pass order

With hegeltest 0.6.1 and libhegel 0.53.8 the [Zig campaign](reports/zig-counted-before.json)
preserves 432 inputs and two reductions. Use an initial build with the
generation repair disabled to observe the historical errors. The current
worker should match. The [Zig guide](../implementations/zig/examples/README.md#count-prefixed-draws)
gives the replay and control commands. The combined recheck passed 1,488
generated programs and five reductions with 1,061 replays and 1,061
changed predicates. The continuation control changed 19 of 24 histories
and detected all 19. The other five had no long interrupted continuation.

```bash
w=../implementations/zig/zig-out/bin/worker
families=()
for f in counted-{continuation,draws,eight,exact-length,filter,filter-window,five,four,nine,one,seven,six,ten,three,three-wide,two,zero} sized-draws; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 24 --vary-budget --seed 1451900 --out /tmp/zig190.json --worker "$w"
```

The separate [list campaign](reports/list-multiple-high-before.json)
uses seed 1451901. To reproduce both historical matrices, use workers
from df16452 and the Bash arrays from
[the saved list checks](#checking-the-saved-list-regressions).
The second report includes the 48 generated cases and the one
reduction. Keep both matrices separate from the six cases per ranked
family. Use a new output file for later revisions.

```bash
python list_minima.py --multiple --seed 1451901 --cases 48 --out /tmp/high.json --worker /tmp/go187
python report_matrix.py reports/{list-minima-before,ruby-list-minima-before,list-minima-multiple}.json --out /tmp/list111.json "${args[@]}"
python report_matrix.py reports/list-multiple-high-before.json --out /tmp/list49.json "${args[@]}"
python -m unittest test_list_minima test_counted_replay
```

The generator shrinks by discrepancy category. The older worker hit
the 300-second limit after 1,596 attempts. The generated programs are
reproducible, but timing can change the reduction. Recheck the retained
input to compare the same callbacks across builds.

### List order checks after the scheduler change

From `properties/` with Go 1.26.12, Racket 8.16 and the 528 sum
inputs in `/tmp/sf187.json` generated above, run

```bash
(cd ../implementations/go && CGO_ENABLED=0 go test ./... && CGO_ENABLED=0 go build -o /tmp/go190 ./cmd/worker)
sh ../implementations/racket/test.sh
r='racket ../implementations/racket/worker.rkt'
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,nim-redistribution-before,pair-limit,pair-cache,fixed-pair-wide}.json /tmp/sf187.json --replay --check-fixed --worker /tmp/go190 --worker "$r"
python list_minima.py --multiple --cases 40 --seed 1451903 --out /tmp/after190.json --worker /tmp/go190
python recheck.py /tmp/after190.json --replay --check-fixed --worker /tmp/go190 --worker "$r"
python matrix.py --out /tmp/m190c.json --worker go /tmp/go190 --worker racket "$r"
```

The combined recheck matched 816 generated cases, five reductions
and 19 witnesses, with 576 independent replays and 576 predicate
changes on each path. The next 40 fresh cases matched as well,
including 36 replays and 36 predicate changes per worker.
To repeat the 30-path run above, replace `/tmp/go187` in the worker
array with the current binary before constructing `args`.

### Failures requiring optional elements

With `--extra`, Hegel draws a minimum length from three through five,
an extra capacity from one through three, and an element maximum from
one through five. It then draws a threshold strictly greater than the
largest possible sum at the minimum length. The final failing list
must use at least one optional slot. For threshold *t* and upper bound
*u*, the shortest possible length is *ceil(t/u)*. The smallest ordered
failure puts the remaining sum in the first slot and *u* everywhere
else.

From `properties/` with hegeltest 0.6.1, libhegel 0.53.8 and the Go
worker built [above](#list-order-checks-after-the-scheduler-change):

```bash
python list_minima.py --extra --seed 1451910 --cases 64 --worker /tmp/go190 --out /tmp/extra191.json
python -m unittest test_list_minima
python recheck.py reports/{list-minima-extra,list-extra-boundary}.json --replay --check-fixed --worker /tmp/go190
```

The [first 64 programs](reports/list-minima-extra.json) produced 11
failures. None required all three optional slots. The [additional
witness](reports/list-extra-boundary.json) is input 215 from the same
stream, using a threshold of six for zeroes and ones. It requires
three mandatory and three optional elements. The tests regenerate the
inputs and check both forced and unforced stops, the ordered minimum,
and a negative control that marks the first optional continuation as
forced without changing the final draws or failure blob.

### Strict list replay after a threshold change

A worker can reject a failure tape because the predicate passed or
because replay never finished. Only a complete passing callback proves
that the same choices reached the property. In the [initial check](reports/list-replay-before.json)
at 58920ff, all 30 paths matched 55 failing replays, and 12 also
returned the passing event and consumed tape for every changed threshold.
The other 18 returned errors for all 55 changes. The report stores each
worker's first error and count. This measures what the adapter exposes.
A public reproduction API can correctly signal that the failure is gone.

The direct Python, frontend Python, Racket and Go workers now report
passing list events with a supplied threshold. The public APIs keep
their existing behavior. The Python frontend captures the completed
callback before the runner raises DidNotReproduce and checks the
consumed prefix against the tape. A decoder error cannot stand in for
a passing event.

From `properties/`, using the pinned oracle and the worker arrays
from [the saved list checks](#checking-the-saved-list-regressions):

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go191 ./cmd/worker)
paths=(--worker /tmp/go191 --worker "racket ../implementations/racket/worker.rkt" --worker "python -S ../implementations/python/worker.py" --worker "python -S ../implementations/python/frontend_worker.py")
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --replay-only --check-fixed "${paths[@]}"
python list_replay.py "${paths[@]}"
python pair_replay.py reports/fixed-pair-wide.json "${paths[@]}"
```

To check all 30 paths, substitute the current Go worker in `cmds` and
use `"${cmds[@]}"` in the first command. The 59 passing programs have
no failure tape. The [seven checks](list_replay.py) use the F163
reduction to test the original failure, a raised threshold, a valid
unused suffix, a missing stop, a forced continuation recorded as a stop, a narrowed
integer range and a removed predicate. The fixed-pair run also
matched 42 reproductions and 42 negative controls per worker.

### Comparing full histories by campaign

The [combined report](reports/list-multiple-high-matrix.json) compares
49 histories from F163, 64 generated optional-element inputs and one
additional boundary case. Each source has a SHA-256 digest, input count
and starting index. The findings page verifies each source and reports
how many worker paths matched all inputs in that campaign. Its overall
worker table uses all 114 histories. These checks remain separate from
the six inputs per ranked family.

With Bash in `properties/`, build the workers at 58920ff and use the
[30-worker arrays](#checking-the-saved-list-regressions) with the Go
binary from 1af9d12 or later.

```bash
python report_matrix.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --out /tmp/list114.json "${args[@]}"
selected=()
for i in "${!ids[@]}"; do
  case ${ids[i]} in
    python|python-frontend|zig|ruby|ruby-meganemura-adapted|nim|julia)
      selected+=(--worker "${ids[i]}" "${cmds[2*i+1]}") ;;
  esac
done
python matrix.py --out /tmp/ranked191.json "${selected[@]}"
```

### Checking list callbacks across workers

Use the [30-worker arrays](#checking-the-saved-list-regressions) in Bash
with the updated Go binary. From `properties/`, build the workers at
784fccb for the full histories and ranked checks. The replay report was
generated at 3015753. The later C++ change only affects shrinking fixed
pairs. The oracle uses hegeltest 0.6.1 and libhegel 0.53.8.

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go191 ./cmd/worker)
cmds[9]=/tmp/go191
args=()
for i in "${!ids[@]}"; do args+=(--worker "${ids[i]}" "${cmds[2*i+1]}"); done
python list_replay.py "${cmds[@]}" --ids "${ids[@]}" --record /tmp/list-replay-current.json
python report_matrix.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --out /tmp/list114.json "${args[@]}"
python -m unittest test_list_minima test_merge_matrix test_report_matrix
```

The [recorded replay check](reports/list-replay-current.json) covers
55 original failures, 55 raised thresholds and seven targeted tape
variants per worker. It writes the report only after every comparison
succeeds. The recorded file includes hashes of the three input reports.
The generation report measures the whole history separately, including
the 59 programs that produced no tape. Both `--replay` and `--replay-only`
with `--check-fixed` now require an exact passing event and consumed
tape for list threshold changes.

The following fresh run used Hegel to draw 56 programs requiring
several nonzero elements and 48 requiring optional elements. Each
campaign used budgets 1, 2, 3, 8, 9, 10, 11, 12, 31, 32, 33 and 64.

```bash
python list_minima.py --multiple --seed 1451920 --cases 56 --out /tmp/f192.json --worker /tmp/go191
python list_minima.py --extra --seed 1451921 --cases 48 --out /tmp/e192.json --worker /tmp/go191
selected=()
for i in "${!ids[@]}"; do
  case ${ids[i]} in
    racket|go|ocaml|ocaml-adapted|rust|rust-adapted|cpp|cpp-adapted|java|typescript|csharp|fsharp)
      selected+=(--worker "${cmds[2*i+1]}") ;;
  esac
done
python recheck.py /tmp/{f192,e192}.json --replay --check-fixed "${selected[@]}"
python recheck.py reports/{pair-cache,pair-limit,fixed-pair-wide}.json --replay --check-fixed --worker "$b/cpp/build/check" --worker "$b/cpp/build/adapted-worker"
```

Each selected worker matched all 104 histories and reproduced 61
failures. A separate run with `--replay-only --check-fixed` also matched
the final event and consumed tape on all 61 raised thresholds per worker.

For the separate fixed-pair replay check across all 30 paths, run

```bash
python recheck.py reports/{pair-cache,pair-limit,fixed-pair-wide}.json --replay-only --check-fixed "${cmds[@]}"
```

All 33 failing programs reproduced and all 33 raised thresholds passed
with the exact event and consumed choices on every path. The other 82
programs produced no tape.

### List bounds around powers of two

The [36 saved programs](reports/list-minima-seams.json) cover every upper
bound immediately below, at and above 8, 16 and 32. They also cover all
12 budgets in the differential generator. The sum threshold exceeds
the largest single element and can still be reached at the minimum
length. This exercises transfers and bisection over a wider range than
the earlier campaigns with upper bounds from one through five.

The [semantic test](test_list_minima.py) regenerates the programs,
checks the observed minimum independently, and compares successive
accepted lists by length first, then lexicographically. For a threshold
of 17, a bound of 8 and three required elements, the least failing list
is `[1, 8, 8]`. A move from `[2, 7, 8]` to that list improves the first
element while preserving the sum. In 10,045 reference callbacks, 217
proposals were accepted. In 123 cases, the accepted list had
the same length and sum as the preceding accepted list.

From `properties/` use the [worker arrays](#checking-the-saved-list-regressions)
with the current Go worker and the same Mix environment used to build
both Elixir workers. The first command generates new cases and shrinks
each category of difference with Hegel. The second compares the saved
cases with all 30 paths.

```bash
python list_minima.py --seams --seed 1451932 --cases 36 --worker /tmp/go191 --out /tmp/seams193.json
python recheck.py reports/list-minima-seams.json --replay --check-fixed "${cmds[@]}"
python -m unittest test_list_minima
```

The separate higher-threshold and optional-element campaigns used
fresh seeds on the nine paths updated for F163, Go and Racket.

```bash
python list_minima.py --multiple --seed 1451930 --cases 48 --worker /tmp/go191 --out /tmp/f193.json
python list_minima.py --extra --seed 1451931 --cases 40 --worker /tmp/go191 --out /tmp/e193.json
selected=()
for i in "${!ids[@]}"; do
  case ${ids[i]} in
    elixir|elixir-adapted|clojure|clojure-adapted|haskell|lean|sbcl|nassersala|semantical)
      selected+=(--worker "${cmds[2*i+1]}") ;;
  esac
done
python recheck.py /tmp/{f193,e193}.json --replay --check-fixed "${selected[@]}" --worker "racket $b/racket/worker.rkt" --worker /tmp/go191
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary,pair-cache,pair-limit,fixed-pair-wide}.json --replay --check-fixed "${selected[@]}"
```

### Recursive failure replay

The [varied campaign](reports/tree-varied.json) contains 24 Hegel-generated
programs in each of four families. The [control](reports/tree-discard-control.json)
flips a forced flag on a discarded attempt when one exists. Six of 12
programs exposed that change. After 130 attempts Hegel reduced the
discrepancy to a depth-one program with leaf values fixed at 1. Callback
40 still returns `[1, 1]`. The third choice now has a different forced
flag. The [comparison report](reports/tree-generation-matrix.json)
rechecks all 96 programs plus the 12 controls and one reduction without
injecting the change.

The [replay check](tree_replay.py) runs each of the 96 programs again
with budget one and an unconditional failure. It disables shrinking to
preserve the generated tree. It checks a normal draw, then compares the
final callback from replay with the original reference failure. The
reference decodes the worker's tape and the harness compares decompressed
choice bytes. Both raw and compressed envelopes must work. Removing an
ordinary stop must produce an error even if all leaf values are present.
A [forced stop](#forced-decisions-in-tree-replay) can be reconstructed.

From `properties/`, load the [30-worker arrays](#checking-the-saved-list-regressions)
and build the updated Go worker. The following Bash commands select
the paths with all four ranked tree families at the time of this run.

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go194 ./cmd/worker)
cmds[9]=/tmp/go194
treecmds=()
treeargs=()
for i in "${!ids[@]}"; do
  case ${ids[i]} in
    odin|zig|cpp-adapted|ocaml|ocaml-adapted|haskell|lean|nassersala|semantical) continue ;;
  esac
  treecmds+=(--worker "${cmds[2*i+1]}")
  treeargs+=(--worker "${ids[i]}" "${cmds[2*i+1]}")
done
python differential.py --family tree --family tree-budgets --family tree-capacity --family tree-limits --cases 24 --vary-budget --seed 1451940 --out /tmp/f194.json --worker /tmp/go194
# Intentional control, exits with status 1.
python differential.py --family tree-limits --cases 12 --seed 1451941 --vary-budget --control --out /tmp/control194.json --worker ../implementations/clojure/worker.sh
python report_matrix.py reports/{tree-varied,tree-discard-control}.json --out /tmp/tree194matrix.json "${treeargs[@]}"
python tree_replay.py reports/tree-varied.json "${treecmds[@]}"
python recheck.py reports/{trees,tree-budgets,java-trees,java-tree-capacity}.json --worker ../implementations/clojure/worker.sh --worker ../implementations/clojure/adapted/worker.sh
python -m unittest test_tree_replay test_oracle test_differential
```

### Adapted C++ tree and value checks

The [initial tree campaign](reports/cpp-tree-map-before.json) used
`--family tree --family tree-budgets --cases 24 --vary-budget --seed 1451950`.
The initial worker used `gs::tuples(child,child).map(...)` to project
a pair to JSON. To reproduce the fault before the [signed leaf fix](#signed-integer-leaves-in-binary-trees), at revision `89c9b0f`,
replace `return project(gs::tuples(child,child));` with
`return gs::tuples(child,child).map([](auto pair){ return json(pair); });`.
The additional span alters mutation proposals. The frozen verifier and
the F167 probe in the test script both catch the change. The first
reduction takes 169 attempts and the second takes 86.

Build with `sh implementations/cpp/adapted/test.sh` at the repository root.
From this directory, load the worker arrays as in [recursive failure replay](#recursive-failure-replay).
Add the adaptation to the 21 earlier paths. The [tree comparison](reports/cpp-tree-map-matrix.json)
covers the 48 original programs and two reductions. The [value comparison](reports/cpp-values-matrix.json)
includes 168 [fresh programs](reports/cpp-adapted-values.json) and historical cases.

```bash
w=../implementations/cpp/build/adapted-worker
python tree_replay.py reports/tree-varied.json --worker "$w"
python report_matrix.py reports/cpp-tree-map-before.json --out /tmp/f167.json "${treeargs[@]}" --worker cpp-adapted "$w"
python report_matrix.py reports/{tree-varied,tree-discard-control,cpp-tree-map-before,trees,tree-budgets,java-trees,java-tree-capacity}.json --out /tmp/cppt195.json --worker cpp-adapted "$w"
families=()
for kind in alphabet alphabet-order binary byte-lengths byte-plateau character-filters ipv4 ipv4-boundaries ipv6 string-boundaries text unicode unicode-seams uuid; do
  families+=(--family "$kind")
done
python differential.py "${families[@]}" --cases 12 --vary-budget --seed 1451951 --out /tmp/values195.json --worker "$w"
python report_matrix.py reports/{cpp-adapted-values,cpp-text,cpp-uuid,ipv4,ipv6,java-binary,java-text,unicode-seams,unicode,uuid}.json --out /tmp/valm195.json --worker cpp-adapted "$w" --worker cpp ../implementations/cpp/build/check
python matrix.py --out /tmp/m195.json --worker cpp-adapted "$w"
```

### OCaml tree spans

Build both workers with `dune build` and run `dune runtest --force` from
`implementations/ocaml`. The [span control](reports/ocaml-root-before.json)
moves the root span from around the entire generator to around each
attempt. Child spans stay in place. This reproduces 16 mismatches with
`--family tree --family tree-limits --cases 16 --vary-budget --seed 1451961`.
The first reduction changed a decision without changing the returned
leaf. In the second, callback 12 returned a pair instead of a leaf.
Both corrected OCaml frontends run the latter [regression](../implementations/ocaml/native.ml).

The [fresh campaign](reports/ocaml-trees.json) varies the generation
budget independently for each program. The [comparison](reports/ocaml-tree-matrix.json)
includes both reductions and all original control inputs. A second run
forces failure at budget one and exercises replay. The oracle checks
the retry decision for the first ten callbacks, before mutation can
supply a recorded marker. A binary tree retries if it has fewer than
half the target leaves and the target is within twice the reachable
expectation. After two such retries the marker is forced false.
The [negative test](test_tree_replay.py) stops after a complete leaf
with a valid marker but an incorrect decision for a fresh draw.

From `properties/`, load the [worker arrays](#checking-the-saved-list-regressions)
and use the rebuilt Go binary from [recursive failure replay](#recursive-failure-replay).

```bash
o=../implementations/ocaml/_build/default
cmds[9]=/tmp/go194
treecmds=()
treeargs=()
for i in "${!ids[@]}"; do
  case ${ids[i]} in
    odin|zig|haskell|lean|nassersala|semantical) continue ;;
  esac
  treecmds+=(--worker "${cmds[2*i+1]}")
  treeargs+=(--worker "${ids[i]}" "${cmds[2*i+1]}")
done
python differential.py --family tree --family tree-budgets --family tree-limits --family tree-capacity --cases 48 --vary-budget --seed 1451960 --out /tmp/tr196.json --worker "$o/check.exe"
python report_matrix.py reports/{ocaml-trees,ocaml-root-before}.json --out /tmp/f168.json "${treeargs[@]}"
python tree_replay.py reports/ocaml-trees.json "${treecmds[@]}"
ocargs=(--worker ocaml "$o/check.exe" --worker ocaml-adapted "$o/adapted/check.exe")
python report_matrix.py reports/{tree-varied,tree-discard-control,cpp-tree-map-before,trees,tree-budgets,java-trees,java-tree-capacity,ocaml-trees,ocaml-root-before}.json --out /tmp/all196.json "${ocargs[@]}"
python matrix.py --out /tmp/m196.json "${ocargs[@]}"
python list_replay.py --worker "$o/check.exe" --worker "$o/adapted/check.exe" --ids ocaml ocaml-adapted --record /tmp/list196.json
python -m unittest test_tree_replay
```

### Forced decisions in tree replay

[Eleven probes](tree_markers.py) isolate the difference between a
recorded Boolean and a forced decision. Depth zero forces every branch
decision to false. Each attempt draws a single integer in 1 through 3.
The first two attempts can request another attempt. After both do so,
the third stop is forced false.

The [input tapes](reports/tree-markers-before.json) include three ordinary
replay examples, three truncated examples, a suffix and four substitutions.
Each substitution places true or an integer at a forced position. A forced
position consumes an available slot, even one with the wrong type. The
last forced stop may also be missing. The reference accepts all nine valid
tapes and raises `DidNotReproduce` when either ordinary stop is missing.
These two expected rejections can print diagnostics on stderr.

The pinned Python observer exposes the final value on explicit replay
but does not supply the choice nodes or a replacement blob. We verify
the value or exception directly against the reference. We separately
construct the expected trace and canonical choices, validate the
tree semantics, and compare decompressed worker tape bytes.
The [current results](reports/tree-markers-current.json) cover the
same workers as the [generation campaign](reports/tree-native-matrix.json).
The [historical rerun](reports/tree-native-history.json) covers the new
Haskell and Swift tree generators.

From `properties/`, build the [worker arrays](#checking-the-saved-list-regressions)
and select the 27 paths with tree support for this run.

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go197 ./cmd/worker)
cmds[9]=/tmp/go197
treecmds=()
treeargs=()
for i in "${!ids[@]}"; do
  case ${ids[i]} in odin|zig|lean) continue ;; esac
  treecmds+=(--worker "${cmds[2*i+1]}")
  treeargs+=(--worker "${ids[i]}" "${cmds[2*i+1]}")
done
na=../implementations/swift/nassersala/.build/debug/Check
se=../implementations/swift/semantical/.build/debug/Check
newargs=(--worker haskell "$hs" --worker nassersala "$na" --worker semantical "$se")
python differential.py --family tree --family tree-limits --family tree-capacity --family tree-budgets --seed 1451970 --vary-budget --cases 32 --out /tmp/trees197.json --worker "$hs"
python differential.py --family tree --family tree-limits --family tree-budgets --family tree-capacity --seed 1451971 --vary-budget --cases 32 --out /tmp/swift197.json --worker ../implementations/swift/.build/debug/Check
python report_matrix.py reports/{haskell,swift}-trees.json --out /tmp/g197.json "${treeargs[@]}"
python report_matrix.py reports/{tree-varied,tree-discard-control,cpp-tree-map-before,trees,tree-budgets,java-trees,java-tree-capacity,ocaml-trees,ocaml-root-before}.json --out /tmp/hist197.json "${newargs[@]}"
python tree_replay.py reports/haskell-trees.json "${treecmds[@]}"
python tree_markers.py --out /tmp/current197.json "${treeargs[@]}"
python list_replay.py --worker "$hs" --worker "$na" --worker "$se" --ids haskell nassersala semantical --record /tmp/list197.json
python matrix.py --out /tmp/m197.json "${newargs[@]}"
python -m unittest test_tree_replay
```

### Signed integer leaves in binary trees

[tree_integers.py](tree_integers.py) varies the depth, leaf budget, seed,
test budget and width of intervals near ±2³¹, ±2⁵³ and the signed 64-bit
limits. A tagged integer occupies one leaf. The semantic check compares
encoded values only when reading wire traces.

The [adapted C++ campaign](reports/cpp-tree-integers-before.json) at
`89c9b0f` found three mismatches in 64 programs. After 168 reduction
attempts the first difference was a pair of −2⁶³ leaves on the fifth
callback (depth 1, leaf limit 2, seed 1451980, budget 8). At that revision
the JSON constructor read the two tags as object entries with the same
key. The worker now appends each child to an explicit array. The
[negative control](reports/tree-integers-control.json) changed forced
status in a discarded attempt. Eight of 16 programs detected the change.
After 101 reduction attempts a single leaf at depth one and budget one
was sufficient, even with identical draw values.

From `properties/`, build the [worker arrays](#checking-the-saved-list-regressions).
Use the current harness with a separately built adapted worker from
`89c9b0f` for the original discrepancy. The control intentionally exits 1.

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go197 ./cmd/worker)
cmds[9]=/tmp/go197
args=()
for i in "${!ids[@]}"; do args+=(--worker "${ids[i]}" "${cmds[2*i+1]}"); done
lean=../implementations/lean/.lake/build/bin/checker
odin=../implementations/odin/build/check
zig=../implementations/zig/zig-out/bin/worker
lastargs=(--worker odin "$odin" --worker zig "$zig" --worker lean "$lean")
for spec in lean:1451980 odin:1451982 zig:1451983; do
  port=${spec%:*}
  python differential.py --family tree --family tree-limits --family tree-budgets \
    --family tree-capacity --cases 32 --vary-budget --seed "${spec#*:}" \
    --out "/tmp/$port-trees.json" --worker "${!port}"
done
python tree_integers.py --seed 1451980 --cases 64 \
  --worker ../implementations/cpp/build/adapted-worker --out /tmp/signed.json
python tree_integers.py --seed 1451984 --cases 16 --control \
  --worker "$lean" --out /tmp/control.json
python matrix.py --out /tmp/ranked.json "${lastargs[@]}"
python report_matrix.py reports/{tree-varied,tree-discard-control,cpp-tree-map-before,trees,tree-budgets,java-trees,java-tree-capacity,ocaml-trees,ocaml-root-before,haskell-trees,swift-trees}.json \
  --out /tmp/history.json "${lastargs[@]}"
python report_matrix.py reports/{lean-trees,odin-trees,zig-trees,cpp-tree-integers-before,tree-integers-control}.json \
  --out /tmp/signed-matrix.json "${args[@]}"
python tree_replay.py reports/cpp-tree-integers-before.json "${cmds[@]}" \
  --ids "${ids[@]}" --record /tmp/replay.json
python tree_markers.py --out /tmp/markers.json "${args[@]}"
```

The [history check](reports/tree-all-history.json) includes 1,245 saved
examples per new tree worker. The [combined comparison](reports/tree-signed-matrix.json)
checks 384 varied-budget inputs and 82 signed examples including reductions
with injection disabled. [Replay](reports/tree-signed-replay.json) generates
one failing draw per signed C++ input, including the reduction. It checks
the returned event, tape, envelope handling and a missing final marker.
One of 65 stops was forced. The [eleven focused probes](reports/tree-markers-all.json)
reuse the same tapes as the earlier forced-decision experiment.

### Signed cardinality and integer replay

The ranked `signed-cardinality` generator draws an interval
crossing 2¹²⁷ or its negative counterpart. It varies the number of legal
integers by one on either side of powers of two, and places the boundary
near either endpoint or in the middle. Reflection uses −x−1 to preserve
two’s-complement width. This exercises the switch between bounded and
large integer sampling. It is the 168th ranked family. The preceding 167 families retain their
seed assignments.

At d4dc4d0, Odin rejected [49 of 96 inputs](reports/signed-cardinality-before.json).
The reduction took 81 attempts and left the pair −2¹²⁷−1 and −2¹²⁷.
The [intermediate worker](reports/odin-wide-padding.json) supported both
values but exposed a decimal formatting issue in two cases in this
campaign and six more in `bigint`. Two reductions isolated a padded
constraint after 169 attempts and a padded draw after 240. The latter
is a singleton −680564733841876926926749214863536422913. To reproduce
the intermediate formatting at a87bdec, return the string from
`big.int_to_string` directly after checking its error in
`implementations/odin/hegel/big.odin`. The corrected worker removes
padding after the sign while preserving zero.

The [second seed](reports/signed-cardinality-extra.json) includes
2¹²⁷−1 legal values, missing in the first sample. The [combined report](reports/signed-wide-matrix.json)
counts 547 entries per worker, including the same 96 boundary programs
before and during the Odin fix. There are 451 distinct combinations of
program, seed and budget. Each of the three reduced witnesses is included.
A [separate historical run](reports/signed-wide-history.json) checked
1,122 examples each on Odin, Zig and both Swift paths.

For a minimal changed-predicate example, draw an integer between 2¹²⁷−1
and 2¹²⁷, seed 4054718678240620815, budget 1. Fail at 2¹²⁷.
Replay the resulting tape with the failure interval restricted to the
smaller endpoint. The saved value is the larger endpoint and must pass.
The public reference runner signals `DidNotReproduce`. We verify that
signal separately. The protocol requires a worker to expose the final
callback and consumed tape, including when this predicate passes.
The expected passing event comes from the original final event with
only the verdict changed. We compare the decompressed tape bytes.

The [initial errors](reports/signed-wide-errors.json) record the first
changed request, first error and total per affected path. The 18 paths
returned errors on every changed predicate. The remaining 12 supplied
a passing callback on every change. The [strict rerun](reports/signed-wide-replay.json)
uses the same [112 programs](reports/signed-wide.json). Only failures
supply replay tapes. This experiment checks the comparison workers.
Public runner behavior is unchanged.

From `properties/`, build the [worker arrays](#checking-the-saved-list-regressions).
Use the older Odin worker for the initial discrepancy and the intermediate
formatting described above for the second. Current builds should match.

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go199 ./cmd/worker)
cmds[9]=/tmp/go199
args=()
four=()
for i in "${!ids[@]}"; do
  triple=(--worker "${ids[i]}" "${cmds[2*i+1]}")
  args+=("${triple[@]}")
  case ${ids[i]} in zig|odin|semantical|nassersala) four+=("${triple[@]}") ;; esac
done
python matrix.py --out /tmp/ranked.json "${args[@]}"
python report_matrix.py reports/{bigint-before,bigint,wide-offset-before,wide-residue-local,ocaml-block-before}.json \
  --out /tmp/older.json "${four[@]}"
python differential.py --family signed-cardinality --cases 96 --vary-budget \
  --seed 1451990 --out /tmp/boundary.json --worker ../implementations/odin/build/check
python differential.py --family signed-cardinality --family bigint --family integer-i128-seam \
  --cases 96 --vary-budget --seed 1451990 --out /tmp/padding.json --worker ../implementations/odin/build/check
python differential.py --family signed-cardinality --cases 48 --vary-budget \
  --seed 1452002 --out /tmp/extra.json --worker ../implementations/zig/zig-out/bin/worker
python differential.py --cases 16 --seed 1451999 --vary-budget --family integer-i128-seam \
  --family i128-failure --family bigint --family wide-offset-failure --family wide-residue \
  --family replay-block-width --family replay-block-pattern --out /tmp/wide.json \
  --worker racket ../implementations/racket/worker.rkt
python report_matrix.py reports/{signed-cardinality-before,odin-wide-padding,signed-cardinality-extra,signed-wide}.json \
  --out /tmp/generation.json "${args[@]}"
python recheck.py reports/signed-wide.json --replay-only --check-fixed "${cmds[@]}" \
  --ids "${ids[@]}" --record /tmp/strict.json
```

### Declared records after a wide scalar

Use the same worker array as above. The two intervals each contain one
signed 128-bit endpoint and its nearest neighbor outside that range.
The predicate forces the 17-byte neighbor to be the only failure, so
shrinking cannot move it back into 16 bytes.

```bash
python scalar_replay.py --signed-boundary "${cmds[@]}"
```

The [58 variants](scalar_replay.py) include 26 compatible and 32
incompatible requests. Both raw and zlib envelopes go through explicit
reference replay. The positive value also fits a legacy unsigned
128-bit field. The negative value has no legacy representation.
At b029e11, Zig accepted an unknown tag or a truncated clone after
the integer. SBCL rejected a valid empty or nonempty clone in that
position. Each behavior caused eight discrepancies across signs and
envelopes. The other 28 paths matched every case.

A shorter example uses the range 0 through 2¹²⁷ and fails at 0. The raw
tape starts with a count of two and a legacy signed byte zero. With no
second record (`AAIAAAAAAAA=`) the reference raises `InvalidArgument`.
Appending an empty clone (`AAIAAAAAAAAFAAAAAA==`) produces a valid
failure at 0. The worker must re-encode just the zero it consumed.

### Counted draws and replay

The shared matrix uses eighteen counted families. A program draws a count
and then that many integers, with a constant upper bound or a bound
divided by the count. This differs from drawing a list with a Boolean
continuation before each element. The checks include interrupted draws,
rejection and the sequence of accepted and rejected shrink proposals.

The [Erlang experiment](reports/erlang-counted-before.json) found three
discrepancies in 48 continuation programs. With one test case and seed
7624080738303461111, the first count is 11. The reference zeroes three
copies of 13 together, then two copies of 8, before trying count zero.
The intermediate worker skipped both groups. Hegel retained the same
witness after 1,318 attempts. A [separate test](test_counted_replay.py)
uses maximum 11 and seed 16. The groups are 9, 3 and 1. Removing only
these attempts preserves the final result and fails trace comparison.

The [joint comparison](reports/counted-joint-matrix.json) combines those
Erlang cases with an [SBCL campaign](reports/sbcl-counted.json),
[one-case budgets](reports/counted-one-single.json), 288 [TypeScript cases](reports/typescript-counted.json)
and 216 cases each from [Rust](reports/rust-counted.json) and
[Java](reports/java-counted.json). At 1e3a5e4 all 30 native paths
matched 1,305 entries each, including 1,300 distinct combinations of
program, seed and budget. The comparison retains repeated examples and
the Erlang reduction. Each path reproduced 765 failing callbacks and
765 passing changes. The remaining 540 examples had no failure tape.
The [initial replay controls](reports/counted-pass-errors.json) showed nine
workers that returned errors on all 76 changed predicates. The [strict
comparison](reports/counted-joint-replay.json) requires the complete
passing event and consumed tape. The reference public runner reports
that the failure disappeared. The portable comparison also verifies
the callback against the original with only the verdict changed.

The [replay checker](counted_replay.py) tests a raised lower threshold
and, for positive counts, a lowered upper threshold. With a positive
count it also places the final element exactly at its legal maximum,
then one beyond it. Only the latter tape should be rejected. A missing
predicate remains an error, including on scalar and affine requests.

Build the [worker arrays](#checking-the-saved-list-regressions) in
`properties/` using current builds for every worker.

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go202 ./cmd/worker)
cmds[9]=/tmp/go202
args=()
for i in "${!ids[@]}"; do args+=(--worker "${ids[i]}" "${cmds[2*i+1]}"); done
(cd ../implementations/typescript && npm test)
families=()
for family in $(python -c 'import json; print(*sorted(b["family"] for b in json.load(open("reports/typescript-counted.json"))["batches"]))'); do
  families+=(--family "$family")
done
python differential.py --seed 1452019 --cases 16 --vary-budget "${families[@]}" \
  --out /tmp/typescript-counted.json --worker node ../implementations/typescript/dist/worker.js
python differential.py --seed 1452027 --cases 12 --vary-budget "${families[@]}" \
  --out /tmp/rust-counted.json --worker "$rust/check"
python differential.py --seed 1452031 --cases 12 --vary-budget "${families[@]}" \
  --out /tmp/java-counted.json --worker ../implementations/java/worker.sh
reports=(reports/{erlang-counted-before,sbcl-counted,counted-one-single,typescript-counted,rust-counted,java-counted}.json)
python report_matrix.py "${reports[@]}" --out /tmp/generation.json "${args[@]}"
python recheck.py "${reports[@]}" --replay-only --check-fixed \
  "${cmds[@]}" --ids "${ids[@]}" --record /tmp/replay.json
python counted_replay.py reports/counted-replay.json "${cmds[@]}"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories "${cmds[@]}"
python -m unittest test_counted_replay
```

To regenerate the new campaigns on the corrected workers, use the
[SBCL commands](../implementations/sbcl/MAINTENANCE.md#counted-integer-draws)
and the following five families. The original Erlang reduction is stored
in the report because the corrected worker no longer produces it.

```bash
python differential.py --seed 1452003 --cases 48 --vary-budget \
  --family counted-draws --family sized-draws --family counted-filter \
  --family counted-zero --family counted-continuation \
  --out /tmp/erlang.json --worker ../implementations/erlang/worker.sh
```

### Scalar predicates on the same tape

[The minimal check](scalar_predicates.py) uses the integer zero on
`AAEAAAAACgEAAAAA`. With an identity generator the callback sees zero.
With the map `2*x + 1` it sees one. In both cases the choice node must
still contain zero. For each worker we check the failing threshold, a
threshold one higher, and removal of the predicate. The oracle checks
both generation and replay. The public runner reports a stale failure
when the callback passes. The worker must also show the passing callback
and the choices it consumed. The report records an error on a changed
threshold as unverified.

The [earlier responses](reports/affine-removed-before.json) show the
five false reproductions. After those fixes, [the first audit](reports/scalar-predicates-before.json)
verified the changed integer predicate on all 30 paths and the changed
affine predicate on 16. Compare [the second audit](reports/scalar-predicates.json).
The [fresh campaign](reports/affine-predicates.json) checks positive and
negative multipliers, parity filters and bounded failure windows. The
[whole histories](reports/affine-predicates-matrix.json) and [strict replay](reports/affine-predicates-replay.json)
use the same 96 inputs.

Build the [worker arrays](#checking-the-saved-list-regressions) in
`properties/` with current binaries. Run the following commands.

```bash
workers=()
commands=()
for i in "${!ids[@]}"; do
  cmd=${cmds[2*i+1]}
  workers+=(--worker "${ids[i]}" "$cmd")
  commands+=(--worker "$cmd")
done
python scalar_predicates.py "${workers[@]}" --out /tmp/scalar-predicates.json
python differential.py --seed 1452029 --cases 24 --vary-budget \
  --family mapped --family mapped-even --family descending-map --family mapped-window \
  --out /tmp/affine-predicates.json --worker "$rust/check"
python report_matrix.py reports/affine-predicates.json "${workers[@]}" --out /tmp/affine-generation.json
python recheck.py reports/affine-predicates.json --replay-only --check-fixed \
  "${commands[@]}" --ids "${ids[@]}" --record /tmp/affine-replay.json
python -m unittest test_scalar_predicates
```

### Addresses and UUID components

The [SBCL](reports/sbcl-addresses-before.json) and
[OCaml](reports/ocaml-addresses-before.json) campaigns exposed a mistake
in how the first implementations grouped the fields for mutation.
Both diverged on the eleventh callback. Each report retains reductions
for IPv4, IPv6 and UUIDs. The IPv4 boundaries agreed throughout.

At dbd2d4c the [joint comparison](reports/addresses-joint-matrix.json)
also included [fresh Rust inputs](reports/rust-addresses.json), a
[Lean campaign](reports/lean-addresses.json), the [initial Clojure
campaign](reports/clojure-addresses-before.json) and [all IPv4
prefixes](reports/ipv4-prefixes.json). The Clojure campaign exposed
a numeric cast calling a generator during UUID versioning. All 30
paths matched the 1,192 histories after the fixes. These include
1,185 distinct program, seed and budget combinations and seven
retained reductions.

The oracle rebuilds each draw using CIDR ranges and UUID version rules,
checks raw integer bounds and encodings, and requires the exact number of
choices. Across 20,989 callbacks it observed every special range (24 IPv4
and 20 IPv6), both mixed families, both unrestricted branches, all six
version options and both outcomes of the nil flag. The prefix schedule
uses Hegel to choose a network base, seed and budget for each prefix
length from 0 to 32. These checks measure generation.

From `properties/` use the [worker arrays](#checking-the-saved-list-regressions)
and current builds as in [counted draws](#counted-draws-and-replay).

```bash
families=(--family ipv4 --family ipv4-boundaries --family ipv6 --family uuid)
python differential.py "${families[@]}" --seed 1452037 --cases 32 --vary-budget \
  --out /tmp/rust-addresses.json --worker "$rust/check"
python differential.py "${families[@]}" --seed 1452041 --cases 64 --vary-budget \
  --out /tmp/lean-addresses.json --worker ../implementations/lean/.lake/build/bin/checker
python differential.py "${families[@]}" --seed 1452043 --cases 32 --vary-budget \
  --out /tmp/clojure-addresses.json --worker ../implementations/clojure/adapted/worker.sh
python address_coverage.py --seed 1452047 --out /tmp/ipv4-prefixes.json
cmp /tmp/ipv4-prefixes.json reports/ipv4-prefixes.json
addresses=(reports/{sbcl-addresses-before,ocaml-addresses-before,rust-addresses,lean-addresses,ipv4-prefixes,clojure-addresses-before}.json)
python address_coverage.py "${addresses[@]}"
python report_matrix.py "${addresses[@]}" --out /tmp/addresses.json "${args[@]}"
python -m unittest test_addresses
```

### IP and UUID failure replay

[The first run](reports/addresses-replay-before.json) used the workers
at 664e141. Fourteen paths matched 289 probes each. The remaining 16
rejected all 289. The [repeat run](reports/addresses-replay-current.json)
uses the same inputs. Rebuild the workers from the indicated revision
and use the [worker arrays](#checking-the-saved-list-regressions) from
`properties/`. Ensure the Go command points at a current binary.

```bash
(cd ../implementations/go && CGO_ENABLED=0 go build -o /tmp/go204 ./cmd/worker)
cmds[9]=/tmp/go204
args=()
for i in "${!ids[@]}"; do args+=(--worker "${ids[i]}" "${cmds[2*i+1]}"); done
python address_replay.py reports/{lean-addresses,ipv4-prefixes}.json \
  --out /tmp/addresses-replay.json "${args[@]}"
python -m unittest test_address_replay test_addresses
```

For each seed the [probe](address_replay.py) uses a one-case budget
and fails immediately with shrinking disabled. The pinned runner must
reproduce its own failure and reject the same tape with the last
choice removed. Each native worker must generate the same single case,
replay the original and two alternate encodings, and reject the shortened
tape. The comparison requires identical choice bounds, raw values and
consumed payload bytes. A changed UUID version can conceal a change in
the source words. The tests flip an overwritten bit and require the
comparison to fail even when the projected value is unchanged.

The probes are unconditional. They do not test general address
predicates or shrinking. A worker error on a missing field alone does
not establish why the worker rejected it.

### Special network replay bounds

[The boundary probe](address_bounds.py) constructs two tapes per
special network. Both select the special branch and the same network.
The first uses the largest legal host offset and the second increments
it by one. For `fc00::/7`, this means 2¹²¹ − 1 and 2¹²¹. A singleton
network still consumes a zero offset and rejects one. The pinned
reference must reproduce the first failure and reject the second.
Each worker must also preserve the exact event and consumed bytes of
the valid tape. The [report](reports/address-bounds.json) stores both
tapes, the expected event and a map of failed networks per worker.
An empty map indicates that all 44 pairs passed.

Use the same worker array as the [failure replay check](#ip-and-uuid-failure-replay).

```bash
python address_bounds.py --out /tmp/address-bounds.json "${args[@]}"
python -m unittest test_address_bounds
```

### Bytes, Unicode and filtered characters

With the [worker arrays](#checking-the-saved-list-regressions) and current
builds, run these commands from `properties/`. The reference uses
hegeltest 0.6.1 and libhegel 0.53.8. Each family has its own salt.

```bash
kinds=(binary byte-lengths byte-plateau text alphabet alphabet-order unicode unicode-seams string-boundaries character-filters)
families=()
for kind in "${kinds[@]}"; do families+=(--family "$kind"); done
python differential.py "${families[@]}" --seed 1452051 --cases 32 --vary-budget \
  --out /tmp/clojure-sized.json --worker ../implementations/clojure/worker.sh
python differential.py "${families[@]}" --seed 1452055 --cases 48 --vary-budget \
  --out /tmp/rust-sized.json --worker "$rust/check"
python differential.py "${families[@]}" --seed 1452056 --cases 32 --vary-budget \
  --out /tmp/lean-sized.json --worker ../implementations/lean/.lake/build/bin/checker
python differential.py "${families[@]:0:16}" --family character-filters --family string-boundaries \
  --seed 1452059 --cases 48 --vary-budget --out /tmp/haskell-sized.json --worker "$hs"
sized=(reports/{nim-strings,clojure-sized,rust-sized,haskell-sized-before}.json)
python report_matrix.py "${sized[@]}" --out /tmp/sized-joint-matrix.json "${args[@]}"
python address_replay.py reports/clojure-sized.json --out /tmp/sized-replay.json "${args[@]}"
python -m unittest test_sized
```

The [joint comparison](reports/sized-joint-matrix.json) preserves 1,520
generated programs and two reduced witnesses, all distinct as triples of
program, seed and budget. Budgets range from 1 to 64. Lean's extra 320
cases are separate. Replaying the saved inputs preserves the reduced
Haskell case even when a new run finds no discrepancy to shrink.

The oracle reconstructs intervals from codec limits, exclusions, inclusions
and the surrogate gap. It checks scalar counts, canonical base64, choice
constraints, the public draw and early termination on an empty alphabet.
The [replay probe](address_replay.py) forces a failure on the first draw
and compares both tape envelopes. It sends a shortened tape for the 311
cases with one choice. The other nine have an empty alphabet and no
choice to remove. Compare [before](reports/sized-replay-before.json)
with [after](reports/sized-replay-current.json). This does not exercise
general shrinking of byte or Unicode values.

### Floating-point generation and standalone replay

The [Rust](reports/rust-floats.json) and [adapted Rust](reports/rust-adapted-floats.json)
campaigns exercise all nine float families with varied callback budgets.
The [joint comparison](reports/float-joint-matrix.json) adds four historical
campaigns with nine reduced failures. It retains 2,169 executions and
2,165 distinct program, seed and budget combinations per worker. The
sample includes the 16 paths that supported all nine families at b66a736.

The [oracle](oracle.py) checks the unrounded binary64 value against the
signed interval, including which zero is legal. It checks the minimum
magnitude, NaN and infinity permissions and the exact bits of the public
draw. When a finite raw choice overflows binary32, its mantissa selects
a point in the finite interval before rounding.

The [standalone probe](address_replay.py) reruns each of the 864 Rust
inputs with a one-call budget and an unconditional failure. It compares
the recorded choice to the tape bytes, replays both envelopes and requires
a missing choice to be rejected. Compare [before](reports/float-replay-before.json)
and [after](reports/float-replay-current.json).

[Boundary probes](float_bounds.py) inject 18 patterns per width. Each
choice must reproduce on the original domain and fail to reproduce after
a change to one bound. In particular, the upper bound negative zero
excludes positive zero. Direct reproduction reports the public draw but
no choice nodes. The probe reconstructs the expected node from the injected
bits and constraints and checks the reference projection. A worker error
alone does not identify the reason the changed domain was rejected.

Use Bash in `properties/` with the [worker arrays](#checking-the-saved-list-regressions)
and hegeltest 0.6.1 with libhegel 0.53.8. Set `rust` to the directory
containing the two built binaries.

```bash
fams=()
for k in float32 float64 float-adjacent float-bounds float-extremes float-fraction float-normal-seam float-subnormal float-zero; do
  fams+=(--family "$k")
done
python differential.py "${fams[@]}" --cases 96 --seed 1452061 --vary-budget --out /tmp/rust-floats.json --worker "$rust/check"
python differential.py "${fams[@]}" --cases 64 --seed 1452063 --vary-budget --out /tmp/rust-adapted-floats.json --worker "$rust/check-adapted"
python mixed_campaign.py --seed 1452062 --cases 96 --unbounded --repeated --seams --worker "$rust/check" --worker "$rust/check-adapted"
floatargs=()
for i in "${!ids[@]}"; do
  case "${ids[i]}" in
    racket|python|python-frontend|go|ruby|ruby-meganemura-adapted|nim|julia|rust|rust-adapted|cpp|cpp-adapted|java|typescript|csharp|fsharp)
      floatargs+=(--worker "${ids[i]}" "${cmds[2*i+1]}") ;;
  esac
done
floatcases=(reports/{rust-floats,rust-adapted-floats,float-rank-before,float-zero-before,float-zero-neighbor,java-floats-before}.json)
python report_matrix.py "${floatcases[@]}" --out /tmp/float-joint.json "${floatargs[@]}"
python address_replay.py reports/rust-floats.json --jobs 4 --out /tmp/float-replay.json "${floatargs[@]}"
python float_bounds.py --out /tmp/float-bounds.json "${floatargs[@]}"
python -m unittest test_float_choices test_float_bounds
```

### Extending the floating-point comparison to 23 paths

At ff5550d, Clojure, OCaml and Swift each contributed two frontend
paths, and Zig contributed one. The Swift inputs were generated against
the shared engine. Both frontends subsequently ran the same histories.
The four campaigns added 1,296 histories to the 2,169 above. All ten
source files feed the [expanded comparison](reports/float-expanded-matrix.json).
The [replays](reports/float-expanded-replay.json) and
[boundary checks](reports/float-expanded-bounds.json) cover the seven
additions. F183 retains its original 16 paths.

Continue in the same Bash shell with the arrays above and the same
oracle versions. Build the shared Swift executable in `implementations/swift`
as well as each frontend. Set `swift_worker` to that executable.

```bash
added=()
for i in "${!ids[@]}"; do
  case "${ids[i]}" in
    zig|clojure|clojure-adapted|ocaml|ocaml-adapted|nassersala|semantical)
      added+=(--worker "${ids[i]}" "${cmds[2*i+1]}") ;;
  esac
done
for spec in "clojure 48 1452081 ../implementations/clojure/worker.sh" \
            "swift 32 1452082 $swift_worker" \
            "zig 32 1452083 ../implementations/zig/zig-out/bin/worker" \
            "ocaml 32 1452084 ../implementations/ocaml/_build/default/check.exe"; do
  read -r port count seed command <<< "$spec"
  python differential.py "${fams[@]}" --cases "$count" --seed "$seed" --vary-budget \
    --out "/tmp/$port-floats.json" --worker "$command"
done
fresh=(reports/{clojure,zig,swift,ocaml}-floats.json)
python report_matrix.py "${floatcases[@]}" "${fresh[@]}" --out /tmp/expanded.json "${floatargs[@]}" "${added[@]}"
python address_replay.py reports/rust-floats.json --jobs 3 --out /tmp/replay.json "${added[@]}"
python float_bounds.py --out /tmp/bounds.json "${added[@]}"
python matrix.py --out /tmp/added.json "${added[@]}"
```

### Binary64 endpoint sweep

[Singleton domains](reports/float-endpoints.json) exercise both signs
of 192 magnitudes. The same result must appear in the encoded bounds,
the raw choice and the public draw. The [SBCL input report](reports/sbcl-decimal-before.json)
adds 288 generated programs and two reductions. All 24 paths at 4a62428
matched all 674 inputs, for [16,176 comparisons](reports/float-endpoint-matrix.json).
These programs test the decimal strings emitted by Python's JSON writer.
Other decimal representations and host-language parsers can behave differently.

Use the float arrays above with hegeltest 0.6.1, libhegel 0.53.8 and SBCL 2.5.2.

```bash
python float_endpoints.py /tmp/float-endpoints.json
cmp /tmp/float-endpoints.json reports/float-endpoints.json
python report_matrix.py reports/{float-endpoints,sbcl-decimal-before}.json \
  --out /tmp/endpoint-matrix.json "${floatargs[@]}" "${added[@]}" \
  --worker sbcl ../implementations/sbcl/worker.sh
python -m unittest test_float_endpoints
```

### Completing the nine sampled float families

After the [23-path comparison](#extending-the-floating-point-comparison-to-23-paths),
the [next five paths](reports/float-five-matrix.json) each ran 5,300
histories. These include the SBCL input sequences before each fix, with
nine and two reductions respectively. The final SBCL campaign reruns the
same 288 programs. The [Haskell and Lean comparison](reports/float-final-matrix.json)
adds 288 new Haskell inputs and 288 Lean inputs with two reductions.
The [Lean rerun](reports/lean-floats.json) preserves the same seeds and
budgets. Repeated inputs count as executions, not independent evidence.

Continue with the worker arrays and versions above. The six generated
campaigns used the following worker IDs and seeds, each with 32 cases
per family. Each file holds 288 histories.

```bash
five=()
last=()
for i in "${!ids[@]}"; do
  id=${ids[i]}
  command=${cmds[2*i+1]}
  case "$id" in
    sbcl) seed=1452091 ;;
    elixir) seed=1452092 ;;
    erlang) seed=1452093 ;;
    odin) seed=1452094 ;;
    haskell) seed=1452096 ;;
    lean) seed=1452097 ;;
    elixir-adapted) five+=(--worker "$id" "$command"); continue ;;
    *) continue ;;
  esac
  python differential.py "${fams[@]}" --cases 32 --seed "$seed" --vary-budget \
    --out "/tmp/$id-floats.json" --worker "$command"
  case "$id" in
    lean|haskell) last+=(--worker "$id" "$command") ;;
    *) five+=(--worker "$id" "$command") ;;
  esac
done
histories=("${floatcases[@]}" "${fresh[@]}" reports/{sbcl-zero-before,sbcl-decimal-before,float-endpoints,odin-floats,elixir-floats,erlang-floats}.json)
for group in five final; do
  selected=("${five[@]}")
  if [[ $group == final ]]; then
    selected=("${last[@]}")
    histories+=(reports/{haskell-floats,lean-nan-before}.json)
  fi
  python report_matrix.py "${histories[@]}" --out "/tmp/float-$group-matrix.json" "${selected[@]}"
  python address_replay.py reports/rust-floats.json --jobs 2 --out "/tmp/float-$group-replay.json" "${selected[@]}"
  python float_bounds.py --out "/tmp/float-$group-bounds.json" "${selected[@]}"
  python matrix.py --out "/tmp/ranked-$group.json" "${selected[@]}"
done
```

### Nested integer streams on eight more frontend paths

The [expanded comparison](reports/clone-expanded-matrix.json) uses all
26 `clone-*` families, 12 programs per family with varied budgets. The
[historical run](reports/clojure-clones-before.json) found two differences
and reduced one of them. Retain that result alongside the
[earlier pair probes](reports/clojure-pair-before.json). Shrinking hit
its time limit on some of these cases. The saved reductions reproduce
the discrepancy without a claim of minimality.

Run from `properties/` with the Bash worker arrays above. The Swift seed
was first exercised with the shared checker. Both APIs then ran the
same inputs. Each report contains the program, budget and seed.
Use hegeltest 0.6.1 and libhegel 0.53.8.

```bash
clone_families=()
for name in $(python -c 'import json; print(*sorted({x["family"] for x in json.load(open("reports/matrix.json"))["inputs"] if x["family"].startswith("clone-")}))'); do
  clone_families+=(--family "$name")
done
clone_args=()
clone_workers=()
for i in "${!ids[@]}"; do
  id=${ids[i]}
  command=${cmds[2*i+1]}
  case "$id" in
    clojure|clojure-adapted|ocaml|ocaml-adapted|rust|rust-adapted|nassersala|semantical)
      clone_args+=(--worker "$id" "$command")
      clone_workers+=(--worker "$command") ;;
    *) continue ;;
  esac
  case "$id" in
    clojure) seed=1452107 ;;
    ocaml) seed=1452102 ;;
    rust) seed=1452105 ;;
    nassersala) seed=1452106; command=../implementations/swift/.build/debug/Check ;;
    *) continue ;;
  esac
  python differential.py "${clone_families[@]}" --cases 12 --vary-budget --seed "$seed" \
    --out "/tmp/$id-clones.json" --worker "$command"
done
python matrix.py --out /tmp/clone-ranked.json "${clone_args[@]}"
python report_matrix.py reports/{clojure,ocaml,rust,swift}-clones.json reports/clojure-clones-before.json \
  --out /tmp/clone-expanded.json "${clone_args[@]}"
python recheck.py reports/clojure-pair-before.json reports/*clone*before*.json --reduced-only \
  --replay --check-fixed "${clone_workers[@]}"
```

Before adding the Rust interleaving reduction, this covered 13 reductions per worker. Eleven produced
failure blobs and passed changed-predicate controls. For each new campaign,
run `clone_replay.py` with its two worker commands to edit clone creation
order, primitive tags, bounds and schedules.

After restoring the outer integer generator span in both Rust workers,
repeat the expanded comparison with only the two Rust commands. The
[recheck](reports/clone-rust-recheck-matrix.json) preserves the original
order. For the [smaller comparison](reports/rust-interleaved-matrix.json),
replace the input files with `reports/rust-clone-{before,fresh}.json`.
The fresh campaign used `--family clone-streams --cases 128 --vary-budget --seed 1452115`.

### Blood and V

The [Blood sampler](../implementations/blood/README.md) ran
[672 fresh inputs](reports/blood-generation.json). The
[V worker](../implementations/v/README.md) ran [256 scalar inputs](reports/v-generation.json)
and [216 collection and composition inputs](reports/v-collections.json).
Keep the [earlier Blood](reports/blood-copy-before.json) and
[earlier V](reports/v-wide-before.json) discrepancies as regression cases.

The [shared comparison](reports/blood-v-matrix.json) uses 32 programs per
family from each port for Boolean, weighted Boolean, integer and wide
integer generation. It adds the two large integer reductions from F189,
for 258 histories on each of Blood, V, Racket and Rust. The
[replay comparison](reports/blood-v-replay.json) selects threshold and
even-only programs from the V report. It checks repaired predicates
separately from the original failing cases. The first workers rejected
all 47 repaired predicates as stale failures. Returning a final passing
event now establishes that the tape was actually consumed.

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, build the
workers as described in the guides. Point `rust` at the directory with
the native Rust executable.

```bash
blood=../implementations/blood/worker
v=../implementations/v/build/worker
python port_overlap.py /tmp/blood-v-shared.json /tmp/blood-v-controls.json
cmp /tmp/blood-v-shared.json reports/blood-v-shared.json
cmp /tmp/blood-v-controls.json reports/blood-v-controls.json
python report_matrix.py reports/blood-v-shared.json --out /tmp/shared.json \
  --worker blood "$blood" --worker v "$v" \
  --worker racket 'racket ../implementations/racket/worker.rkt' --worker rust "$rust/check"
python recheck.py reports/blood-v-controls.json --replay-only --check-fixed \
  --worker "$blood" --worker "$v" --record /tmp/controls.json --ids blood v
python matrix.py --out /tmp/new-ports.json --worker blood "$blood" --worker v "$v"
python -m unittest test_port_overlap
```

### Scalar, sized and child stream cross-checks

Run in Bash from this directory with hegeltest 0.6.1 and libhegel
0.53.8. Build the [Java](../implementations/java/README.md),
[TypeScript](../implementations/typescript/README.md),
[Blood](../implementations/blood/README.md) and [V](../implementations/v/README.md)
workers first. Their guides include the independent campaign commands.

```bash
java=../implementations/java/worker.sh
ts='node ../implementations/typescript/dist/worker.js'
blood=../implementations/blood/worker
v=../implementations/v/build/worker
racket='racket ../implementations/racket/worker.rkt'
families=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --seed 1452131 --cases 24 --vary-budget \
  --out /tmp/java-streams.json --worker "$java"
python recheck.py /tmp/java-streams.json --replay --check-fixed --worker "$java"
python clone_replay.py reports/swift-clones.json --worker "$java"
python report_matrix.py reports/java-streams{,-before}.json --out /tmp/java-streams-matrix.json \
  --worker java "$java" --worker typescript "$ts" --worker racket "$racket"
python report_matrix.py reports/typescript-clones.json --out /tmp/typescript-clones-matrix.json \
  --worker typescript "$ts" --worker racket "$racket"
python report_matrix.py reports/blood-scalar.json --out /tmp/blood-scalar-matrix.json \
  --worker blood "$blood" --worker racket "$racket"
python recheck.py reports/blood-scalar-before.json --reduced-only --replay --check-fixed \
  --worker "$blood" --worker "$racket"
python report_matrix.py reports/{v-sized,nim-strings,clojure-sized,rust-sized,haskell-sized-before}.json \
  --out /tmp/v-sized-matrix.json --worker v "$v" --worker racket "$racket"
python address_replay.py reports/{v,clojure}-sized.json --out /tmp/v-sized-replay.json \
  --worker v "$v" --worker racket "$racket"
```

Java matched 216 fresh inputs, 148 failure replays and 148 changed
predicates. The Swift campaign supplied 1,569 replay edits, including
76 reordered schedules. The [three-worker comparison](reports/java-streams-matrix.json)
also preserves the earlier run with four reductions. It repeats all
216 inputs. [TypeScript and Racket](reports/typescript-clones-matrix.json)
also matched 312 programs from seed 1452119. TypeScript passed 237
replays and changed predicates, plus 1,637 schedule and tape edits.

[Blood and Racket](reports/blood-scalar-matrix.json) matched 672 histories
from seed 1452121. The earlier encoder produced three
[reduced compression discrepancies](reports/blood-scalar-before.json).
Both workers passed all three replays and changed predicates.
[V and Racket](reports/v-sized-matrix.json) matched 240 new programs
from seed 1452122 and 1,522 historical ones. The [560 replay checks](reports/v-sized-replay.json)
include uncompressed, compressed and short tapes.

### Seed transport and Clever

The [seed comparison](reports/seed-boundaries-matrix.json) sends ten seeds
through six programs apiece. They include neighbors that become identical
if parsed as binary64. Each Boolean run uses a budget of 32, each integer
run 13. The integer endpoints exercise both sides of zero, the binary64
consecutive-integer limit and signed 64-bit limits. See F194 for two short
draw sequences that distinguish adjacent seeds.

From `properties/`, use hegeltest 0.6.1 and libhegel 0.53.8. Build the
[Clever worker](../implementations/clever/README.md) and use the Bash
`args` array of 30 workers from the list-minimum comparison above.

```bash
w=../implementations/clever/worker
blood=../implementations/blood/worker
v=../implementations/v/build/worker
python seed_boundaries.py /tmp/seed-boundaries.json
cmp /tmp/seed-boundaries.json reports/seed-boundaries.json
python -m unittest test_seed_boundaries
python report_matrix.py reports/seed-boundaries.json --out /tmp/seed-boundaries-matrix.json \
  "${args[@]}" --worker blood "$blood" --worker v "$v" --worker clever "$w"
families=()
for f in boolean integer wide sparse exhausted integer-{edges,int63,landmarks,tails} \
    weighted probability-{edges,neighbors,mantissa,half}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 24 --seed 1452211 --vary-budget \
  --out /tmp/clever-probability.json --worker "$w"
python differential.py "${families[@]}" --cases 32 --seed 1452212 --vary-budget \
  --out /tmp/clever-int63.json --worker "$w"
python matrix.py --worker clever "$w" --out /tmp/clever-ranked.json
```

The [endpoint campaign](reports/clever-probability-before.json) produced
11 probability representation differences across 336 programs and
three reductions. After preserving the floating-point type, a
[second campaign](reports/clever-int63-before.json) yielded one large
integer difference across 448 programs. The reduction takes one draw.
At e1a77d0, the [33-path comparison](reports/clever-original-matrix.json)
includes both the original and reduced cases. The other 32 paths
matched all 449 inputs. Rebuild the comparison in that revision with
the same workers and the saved input report.

After fixing the logarithm, 672 [new programs](reports/clever-generation.json)
matched with seed 1452213. Use the same Bash variables as above.

```bash
python differential.py "${families[@]}" --cases 48 --seed 1452213 --vary-budget \
  --out /tmp/clever-generation.json --worker "$w"
python report_matrix.py reports/{clever-probability-before,clever-int63-before,clever-generation,blood-v-shared}.json \
  --out /tmp/clever-generation-matrix.json --worker clever "$w" --worker blood "$blood" \
  --worker v "$v" --worker racket 'racket ../implementations/racket/worker.rkt'
```

The [recheck](reports/clever-generation-matrix.json) combines both
historical searches, four reductions, the fresh sample and the earlier
258 shared inputs. Counts include repeated inputs. No shrinking or
failure replay is implied by these generation comparisons.

## Scalar tape compatibility

The [initial comparison](reports/scalar-tapes-before.json) at c4744bd records
all 33 worker paths against hegeltest 0.6.1 and libhegel 0.53.8. The generator
adds a zero sentinel to 16 Hegel-generated integer and affine programs. Both
the raw and zlib envelopes are tested. Each worker gets 484 reproducing
failures, the same 484 choices under a repaired predicate and 328 invalid
requests. These are replay probes, separate from the generation ranking.

The oracle replay API exposes failing draws but no new blob or choice nodes.
For a valid variant, we first verify that replay reproduces the generated
draws. The worker must return the original final callback and **consumed**
tape payload from generation.
The reference signals a repaired predicate with DidNotReproduce. For the
worker protocol we require a passing callback with the original choices and
payload. Invalid cases require an error, without comparing diagnostic text.
The report stores the first witness and occurrence count per path, mode and
variant. The Pages tests regenerate the samples and check their digest.

Run these commands from this directory after building the workers. Repeat
`--worker ID COMMAND` for additional paths. The older scalar replay totals
elsewhere in this guide predate the new suffix and overflow checks.

```bash
b=../implementations
workers=(--worker blood "$b/blood/worker" --worker v "$b/v/build/worker"
         --worker racket "racket $b/racket/worker.rkt")
python scalar_matrix.py --cases 16 --seed 1452225 "${workers[@]}" \
  --worker clever "$b/clever/worker" --out /tmp/scalar-tapes.json
python recheck.py reports/blood-scalar.json --replay-only --check-fixed \
  --worker "$b/blood/worker" --worker "$b/v/build/worker" \
  --worker "$b/clever/worker" --worker "racket $b/racket/worker.rkt" \
  --record /tmp/new-ports-scalar-replay.json --ids blood v clever racket
python report_matrix.py reports/{blood-sized,nim-strings,clojure-sized,rust-sized,haskell-sized-before}.json \
  --out /tmp/blood-sized-matrix.json "${workers[@]}"
python address_replay.py reports/{blood,v,clojure}-sized.json \
  --out /tmp/blood-sized-replay.json "${workers[@]}"
```

The [Blood guide](../implementations/blood/README.md) gives the generation
command for 320 fresh binary, text and character cases (seed 1452131,
32 per family, varied budgets). Blood, V and Racket each matched
[1,842 histories](reports/blood-sized-matrix.json) including 1,522 historical
inputs and [880 replay checks](reports/blood-sized-replay.json).
Blood, V, Clever and Racket each matched [498 actual scalar failures and
498 repaired predicates](reports/new-ports-scalar-replay.json), skipping
174 histories without failures.

To repeat the full comparison, start with the same 30-path Bash `args`
array used for the list-minimum comparison, then add the three newer paths.
The fresh seed produces fewer probes because some variants target a zero
choice or require the choice to fit in a particular legacy field width.

```bash
b=../implementations
all=("${args[@]}" --worker blood "$b/blood/worker" --worker v "$b/v/build/worker"
     --worker clever "$b/clever/worker")
python scalar_matrix.py --seed 1452225 --cases 16 "${all[@]}" --out /tmp/scalar-tapes-after.json
python scalar_matrix.py --seed 1452311 --cases 16 "${all[@]}" --out /tmp/scalar-tapes-fresh.json
python -m unittest test_scalar_replay test_scalar_matrix
```

## Clever shrinking and short integer tapes

Clever 0.4.0 now generates scalar failures. The [Clever guide](../implementations/clever/README.md)
shows the native callback, threshold law and verifier. For the [fresh scalar
campaign](reports/clever-scalar.json), run from this directory with the
same Bash `all` array as the 33-path scalar tape comparison above.

```bash
families=()
for k in threshold even mapped mapped-even unsigned-threshold window sparse-threshold \
    divisible divisible-window negative-window offset-threshold crossing-window \
    shifted-window shifted-divisible mapped-window descending-map integer-byte-window \
    integer-tag-window int32-window signed-endpoints bounded-integral; do
  families+=(--family "$k")
done
python differential.py "${families[@]}" --cases 48 --seed 1452321 --vary-budget \
  --out /tmp/clever-scalar.json --worker ../implementations/clever/worker
python short_tapes.py /tmp/short-tapes.json
for name in clever-scalar short-tapes; do
  python report_matrix.py "reports/$name.json" --out "/tmp/$name-matrix.json" "${all[@]}"
done
b=../implementations
python recheck.py reports/clever-scalar.json --replay-only --check-fixed \
  --worker "$b/clever/worker" --worker "$b/blood/worker" --worker "$b/v/build/worker" \
  --worker "racket $b/racket/worker.rkt" --record /tmp/clever-scalar-replay.json \
  --ids clever blood v racket
python -m unittest test_short_tapes
```

The [154 singleton programs](reports/short-tapes-matrix.json) isolate exact
integer serialization. With a single possible choice, no smaller failure can
explain a different blob. All 33 paths agreed with hegeltest 0.6.1 over
libhegel 0.53.8 on 103 shorter raw payloads, 32 ties and 19 shorter zlib
streams. The reference emits raw bytes on ties. This result concerns
signed 64-bit choices only.

### Signed 32-bit landmarks

The [initial Clever scalar comparison](reports/clever-scalar-before-matrix.json)
at 0d98b2f identified two V differences. The [before report](reports/v-landmarks-before.json)
has 96 programs and both reductions. Hegel took 2,524 and 3,025 attempts
respectively to shrink them while preserving the mismatch category. To
reproduce, build the V worker at 0d98b2f as `/tmp/v-before` and the corrected
worker at cbd79be as described in the [V guide](../implementations/v/README.md).
Run from `properties/` with the same 33-worker `all` array.

```bash
args235=(--family integer-byte-window --family int32-window --vary-budget)
python differential.py "${args235[@]}" --cases 48 --seed 1452321 \
  --out /tmp/v-landmarks-before.json --worker /tmp/v-before
python differential.py "${args235[@]}" --cases 192 --seed 1452351 \
  --out /tmp/v-landmarks-fresh.json --worker ../implementations/v/build/worker
python landmark_pools.py /tmp/landmark-pools.json
python recheck.py reports/v-landmarks-before.json --replay --check-fixed \
  --worker ../implementations/v/build/worker --worker ../implementations/clever/worker \
  --worker 'racket ../implementations/racket/worker.rkt'
python report_matrix.py reports/{v-landmarks-before,v-landmarks-fresh,landmark-pools}.json \
  --out /tmp/v-landmarks-matrix.json "${all[@]}"
python -m unittest test_landmark_pools
```

V, Clever and Racket each matched the 96 initial histories and two reductions,
including 73 independent replays and 73 changed predicates. The [pooled
candidate checks](landmark_pools.py) place each signed landmark on the
boundary and inside the interval, with spans below, at and above 256.
The old V executable differed on 17 of the 84 inputs. Its replacement
matched all 84.

At cbd79be all 33 worker paths matched both the
[1,008-program rerun](reports/clever-scalar-matrix.json) and the
[566 boundary checks](reports/v-landmarks-matrix.json). These totals
overlap by 96 program inputs from the original two failing families.
The [separate replay report](reports/clever-scalar-replay.json) records
747 independent failure replays and 747 changed predicates per worker
in Clever, Blood, V and Racket. Those checks already matched before
the V generation fix. The other 261 programs had no failure to replay.

## Series generation

The [boundary comparison](reports/series-boundaries-matrix.json) at
26d2e98 uses 12 programs with seed 42 and budgets 1, 9, 10, 11, 12, 13
and 24, plus two impossible filters. A budget of one bypasses the
minimal draw. Larger budgets count valid callbacks. At ten valid
callbacks the runner can start copying compatible choices.
The [independent checks](test_series_boundaries.py) test prefix stability,
derived bounds, retry limits, sampling by position and dictionary
capacity. Negative controls alter the choice history while preserving
the values returned to the callback.

From this directory, use hegeltest 0.6.1, libhegel 0.53.8 and the
33-worker Bash array from the scalar tape comparison.

```bash
python series_boundaries.py /tmp/series-boundaries.json
cmp /tmp/series-boundaries.json reports/series-boundaries.json
python -m unittest test_series_boundaries
python report_matrix.py reports/series-boundaries.json --out /tmp/series-boundaries-matrix.json "${all[@]}"
```

## Sequence comparisons

Use the same Bash `all` array as the scalar tape comparison. Each triple
contains `--worker`, the implementation ID and its command. The four
source files retain the family order, seeds, budgets and input programs.
To regenerate them with hegeltest 0.6.1 and libhegel 0.53.8, run from
`properties/` with the native workers built.

```bash
sources=(reports/{clever-series,clever-positions,blood-series,blood-positions}.json)
for src in "${sources[@]}"; do
    name=${src##*/}
    read -ra opts < <(python - "$src" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print('--seed', d['seed'], '--cases', d['cases'],
      *('--family ' + b['family'] for b in d['batches']))
PY
    )
    python differential.py "${opts[@]}" --vary-budget --out "/tmp/$name" \
        --worker "../implementations/${name%%-*}/worker"
    cmp "$src" "/tmp/$name"
done
python report_matrix.py "${sources[@]}" --out /tmp/series-generation-matrix.json "${all[@]}"
```

The [matrix](reports/series-generation-matrix.json) covers 416 and 288
Clever inputs plus 448 and 320 Blood inputs. Every path matched all
1,472 histories. Repeated values test position selection, including the
final singleton choice. The seed-42 examples in F203 and F204 run in
`python -m unittest test_series_boundaries`.

```bash
paths=()
cohort=()
for ((i=0; i<${#all[@]}; i+=3)); do
    cohort+=("${all[i+1]}")
    paths+=(--worker "${all[i+2]}")
done
python counted_replay.py /tmp/series-counted.json --seed 1452161 --cases 32 --shrink \
    --worker ../implementations/blood/worker
cmp reports/series-counted.json /tmp/series-counted.json
python counted_replay.py reports/series-counted.json "${paths[@]}" \
    --record /tmp/series-counted-replay.json --ids "${cohort[@]}"
```

Each path passed [490 checks on 32 failures and three historical controls](reports/series-counted-replay.json).
The live oracle checks the outcome of each tape edit. The comparator also
checks the returned event and consumed choices. Full shrink histories are
outside this replay measurement.

```bash
b=../implementations
w=(--worker "$b/clever/worker" --worker "$b/blood/worker"
   --worker "$b/v/build/worker" --worker "racket $b/racket/worker.rkt")
names=(clever blood v racket)
python list_replay.py "${w[@]}" --record /tmp/new-ports-list-replay.json --ids "${names[@]}"
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,list-minima-extra,list-extra-boundary,list-minima-seams,fixed-pair-wide,typescript-counted}.json \
    --replay-only --check-fixed "${w[@]}" --record /tmp/new-ports-sequence-replay.json --ids "${names[@]}"
```

The [list comparison](reports/new-ports-list-replay.json) has 55 failures,
55 changed predicates and seven focused checks per worker, skipping 59
nonfailures. The [nine-source run](reports/new-ports-sequence-replay.json)
has 401 failures and 401 changed predicates per worker, skipping 244
nonfailures. The campaigns overlap and their counts should stay separate.

## Alphabet equivalence and sized choices

With hegeltest 0.6.1 and libhegel 0.53.8, [the alphabet check](alphabet_equivalence.py)
compares each generated history with the same seed and budget under two
changes to the alphabet. It reverses the string and then duplicates the
first character of that reversal. The check keeps precomposed and
decomposed accents separate. All 33 paths matched [63 histories](reports/alphabet-equivalence-matrix.json).
The [fresh sized comparison](reports/clever-sized-matrix.json) used 48
programs in each of ten families. Clever and Racket also matched
[2,082 historical cases](reports/clever-sized-history-matrix.json).

Run these commands in this directory using the Bash `all` array from
the scalar tape comparison.

```bash
python alphabet_equivalence.py /tmp/alphabet-equivalence.json
cmp /tmp/alphabet-equivalence.json reports/alphabet-equivalence.json
python -m unittest test_sized
python report_matrix.py reports/alphabet-equivalence.json --out /tmp/alphabet-equivalence-matrix.json "${all[@]}"
families=(binary byte-lengths byte-plateau text alphabet alphabet-order unicode unicode-seams string-boundaries character-filters)
opts=()
for f in "${families[@]}"; do opts+=(--family "$f"); done
c=../implementations/clever/worker
python differential.py --vary-budget --seed 1452421 --cases 48 "${opts[@]}" --out /tmp/clever-sized.json --worker "$c"
cmp /tmp/clever-sized.json reports/clever-sized.json
python report_matrix.py reports/clever-sized.json --out /tmp/clever-sized-matrix.json "${all[@]}"
python report_matrix.py reports/{blood-sized,v-sized,nim-strings,clojure-sized,rust-sized,haskell-sized-before}.json \
    --out /tmp/clever-sized-history-matrix.json --worker clever "$c" --worker racket "racket ../implementations/racket/worker.rkt"
python matrix.py --worker clever "$c" --out /tmp/clever-ranked.json
```

For each input, force an immediate failure with shrinking disabled.
[All 33 paths](reports/clever-sized-replay.json) reproduced the final
event and decoded choices for the original, raw and compressed tapes.
Each rejected 470 shortened tapes. The other ten inputs used empty
alphabets, so there was no choice to remove.

```bash
python address_replay.py reports/clever-sized.json --out /tmp/clever-sized-replay.json "${all[@]}"
```

## Unsigned wire boundaries

The [comparison at 9fa7fdd](reports/unsigned-seams-matrix.json) covers
2,070 histories per path. These include 1,088 fresh inputs, 117 fixed
boundary probes, 96 inputs from the earlier Clever run plus four
reductions, and 765 historical examples including three reductions.
The oracle compares the original node values and constraints against
the encoded callback integers. Re-encoding both sides would mask a
missing decimal tag.

From this directory with hegeltest 0.6.1, libhegel 0.53.8 and the
33-path `all` array above, run the following commands.

```bash
python unsigned_seams.py /tmp/unsigned-seams.json
cmp /tmp/unsigned-seams.json reports/unsigned-seams.json
python -m unittest test_unsigned_seams test_oracle
common=(--family dependent-pool --family dependent-span --family dependent-unsigned)
python differential.py --vary-budget --seed 1452451 --cases 96 "${common[@]}" --family unsigned64 \
    --out /tmp/v-unsigned.json --worker ../implementations/v/build/worker
python differential.py --vary-budget --seed 1452452 --cases 64 "${common[@]}" --family unsigned64 \
    --out /tmp/blood-unsigned.json --worker ../implementations/blood/worker
python differential.py --vary-budget --seed 1452457 --cases 64 --family unsigned64 "${common[@]}" \
    --family dependent-edges --family dependent-compact --family dependent \
    --out /tmp/clever-unsigned.json --worker ../implementations/clever/worker
python report_matrix.py reports/{v-unsigned,blood-unsigned,clever-unsigned,clever-unsigned-before,unsigned-seams,dependent-unsigned,dependent-unsigned-holdout,go-dependent-unsigned-before,julia-dependent-unsigned-before,nim-dependent-unsigned-before,unsigned64}.json \
    --out /tmp/unsigned-seams-matrix.json "${all[@]}"
```

To reproduce the four original unsupported requests, use the Clever
binary built at 318d91f with `--seed 1452453 --cases 24` and the same
family order as V. These checks exercise generation. They do not
establish failure reduction or tape compatibility.

## Wide integer generation

All 33 paths matched [126 shifted intervals](reports/wide-intervals-matrix.json).
For each sign and span the seed stays fixed while the upper endpoint
of the positive interval moves from one below the pivot to one above it.
The mirror uses `-x-1` to preserve signed width. The [tests](test_wide_intervals.py)
also verify the offsets published in F207.

The [historical run](reports/native-bigint-history-matrix.json) covers
2,724 inputs each in Blood, Clever, V and Racket. Use hegeltest 0.6.1 and
libhegel 0.53.8 with the same `all` array as the unsigned run.

```bash
python wide_intervals.py /tmp/wide-intervals.json
cmp /tmp/wide-intervals.json reports/wide-intervals.json
python -m unittest test_wide_intervals
python report_matrix.py reports/wide-intervals.json --out /tmp/wide-intervals-matrix.json "${all[@]}"
b=../implementations
python report_matrix.py reports/{bigint-before,bigint,cpp-bigint,go-bigint,java-bigint,julia-bigint,lean-seam,nim-bigint,signed-cardinality-before,signed-cardinality-extra,upper-seam}.json \
    --out /tmp/native-bigint-history-matrix.json --worker clever "$b/clever/worker" \
    --worker blood "$b/blood/worker" --worker v "$b/v/build/worker" --worker racket "racket $b/racket/worker.rkt"
```

The following campaigns vary budgets as well as seeds. To reproduce
`clever-bigint-before.json`, use the Clever binary from 10a4325 with
24 cases, seed 1452470, the same five families as V and then
`--family signed-cardinality`. That run had 106 unsupported inputs out
of 144. The five reductions keep the unsupported cases in the comparison.

```bash
families=(--family signed-wide-tail --family integer-seam --family integer-upper-seam --family integer-i128-seam --family bigint)
python differential.py --seed 1452462 --cases 64 --vary-budget "${families[@]}" \
    --out /tmp/blood-bigint.json --worker "$b/blood/worker"
python differential.py --seed 1452463 --cases 96 --vary-budget "${families[@]}" \
    --out /tmp/v-bigint.json --worker "$b/v/build/worker"
python differential.py --seed 1452464 --cases 128 --vary-budget --family signed-cardinality \
    --out /tmp/v-cardinality.json --worker "$b/v/build/worker"
python differential.py --seed 1452473 --cases 96 --vary-budget --family bigint --family integer-i128-seam \
    --family signed-cardinality --family signed-wide-tail --family integer-seam --family integer-upper-seam \
    --out /tmp/clever-bigint.json --worker "$b/clever/worker"
python report_matrix.py reports/{v-bigint,v-cardinality,blood-bigint,clever-bigint,clever-bigint-before}.json \
    --out /tmp/native-bigint-matrix.json "${all[@]}"
```

### Wide failures and long integer tapes

Run from `properties/` with hegeltest 0.6.1 and libhegel 0.53.8.
`long_tapes.py` uses Hegel to vary sign, period, starting byte, seed
and serialized length around the previous 128-byte cutoff. A failing
singleton with budget one isolates serialization from shrink decisions.
The 147-byte case needs a sign byte above its 1,088-bit magnitude.
The original seed produced 60 discrepancies in 96 inputs with Racket
before the encoder change. The saved report includes one reduction.
Regenerating it with the fixed worker should produce zero differences.

```bash
r='racket ../implementations/racket/worker.rkt'
python long_tapes.py --seed 1452520 --worker "$r" --out /tmp/old-widths.json
python long_tapes.py --seed 1452521 --cases 128 --worker "$r" --out /tmp/new-widths.json
python -m unittest test_long_tapes
```

Use the 33 ID and command pairs from the generation matrix with
`report_matrix.py reports/long-tapes{-before,}.json` (expand the two
filenames as below). For the four-worker comparison, build each worker
following its implementation guide. The two before reports for Blood
and V preserve intermediate compressors, including V's original zlib
writer paired with its new reducer. They are regression inputs.

```bash
ids=(blood clever v racket)
commands=(../implementations/blood/worker ../implementations/clever/worker ../implementations/v/build/worker "$r")
compare=()
replay=()
for i in "${!ids[@]}"; do
  compare+=(--worker "${ids[i]}" "${commands[i]}")
  replay+=(--worker "${commands[i]}")
done
families=(--family i128-failure --family wide-residue --family wide-offset-failure --family replay-block-width --family replay-block-pattern)
python differential.py --vary-budget --seed 1452502 --cases 48 "${families[@]}" --out /tmp/blood-shrink.json --worker "${commands[0]}"
python differential.py --vary-budget --seed 1452503 --cases 64 "${families[@]}" --out /tmp/clever-shrink.json --worker "${commands[1]}"
python differential.py --vary-budget --seed 1452511 --cases 64 --family i128-failure --family wide-offset-failure --family wide-residue --family replay-block-width --family replay-block-pattern --out /tmp/v-shrink.json --worker "${commands[2]}"
wide=(reports/{signed-wide,wide-offset-before,wide-residue-local,ocaml-block-before,blood-shrink-before,v-shrink-before,blood-shrink,clever-shrink,v-shrink}.json)
long=(reports/long-tapes-before.json reports/long-tapes.json)
python report_matrix.py "${wide[@]}" "${compare[@]}" --out /tmp/native-wide-shrink-matrix.json
python recheck.py "${wide[@]}" "${long[@]}" --replay-only --check-fixed --exact-blob \
  "${replay[@]}" --record /tmp/native-wide-strict.json --ids "${ids[@]}"
```

Default replay checks the event and decoded choices. `--exact-blob`
also compares the complete encoded string, including compression, on
both original and changed predicates. A repaired predicate must pass
on the same draw. A decoder error fails the check.

### Cloned stream reductions and partial replay

Use Python 3.12, hegeltest 0.6.1 and libhegel 0.53.8 from this directory.
The [Java comparison](reports/java-clones-matrix.json) covers all 26
stream families at varied budgets. The [nine-family comparison](reports/stream-chains-matrix.json)
includes Erlang, Elixir and two early C++ runs with three reductions.
The early runs used the initial branch implementations before the parent
GMP integer mutation fix. Regenerating with current code tests the original
inputs. Recheck the saved files to include the reductions.

```bash
java=../implementations/java/worker.sh
racket='racket ../implementations/racket/worker.rkt'
go=../implementations/go/worker  # go build -o worker ./cmd/worker from implementations/go
cpp=../implementations/cpp/build/check
adapted=../implementations/cpp/build/adapted-worker
erlang=../implementations/erlang/worker.sh
elixir=../implementations/elixir/worker.sh
adapted_elixir=../implementations/elixir/adapted/worker.sh
all=()
for f in $(python -c 'import json; print(*sorted({x["family"] for x in json.load(open("reports/matrix.json"))["inputs"] if x["family"].startswith("clone-")}))'); do
  all+=(--family "$f")
done
python differential.py "${all[@]}" --vary-budget --seed 1452532 --cases 24 --out /tmp/java-clones.json --worker "$java"
python report_matrix.py reports/java-clones.json --worker java "$java" --worker racket "$racket" \
  --worker go "$go" --out /tmp/java-clones-matrix.json
python recheck.py reports/java-clones.json --replay-only --check-fixed --exact-blob \
  --worker "$java" --worker "$racket" --worker "$go" \
  --record /tmp/java-clones-strict.json --ids java racket go

nine=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  nine+=(--family "$f")
done
python differential.py "${nine[@]}" --vary-budget --seed 1452147 --cases 64 --out /tmp/erlang-clones.json --worker "$erlang"
python differential.py "${nine[@]}" --vary-budget --seed 1452531 --cases 24 --out /tmp/cpp-streams.json --worker "$cpp"
python differential.py "${nine[@]}" --vary-budget --seed 1452532 --cases 24 --out /tmp/cpp-adapted-streams.json --worker "$adapted"
python differential.py "${nine[@]}" --vary-budget --seed 145253811 --cases 24 --out /tmp/cpp-mixed.json --worker "$cpp"
python differential.py "${nine[@]}" --vary-budget --seed 145253812 --cases 24 --out /tmp/cpp-adapted-mixed.json --worker "$adapted"
python differential.py --family clone-streams --family clone-failures --family clone-interleaved \
  --family clone-idle-chain --family clone-cancellation "${nine[@]:10}" --vary-budget --seed 1452094 \
  --cases 32 --out /tmp/elixir-clones.json --worker "$elixir"
paths=(--worker cpp "$cpp" --worker cpp-adapted "$adapted")
python report_matrix.py reports/{cpp-mixed-before,cpp-adapted-mixed}.json "${paths[@]}" --out /tmp/cpp-mixed-matrix.json
paths+=(--worker java "$java" --worker erlang "$erlang" --worker elixir "$elixir" \
  --worker elixir-adapted "$adapted_elixir" --worker racket "$racket")
python report_matrix.py reports/{erlang-clones,elixir-clones,cpp-streams-before,cpp-adapted-streams-before}.json \
  "${paths[@]}" --out /tmp/stream-chains-matrix.json
python stream_mutations.py
python report_matrix.py reports/stream-mutations.json "${paths[@]}" --out /tmp/stream-mutations-matrix.json
python clone_prefix.py "${paths[@]}" --out /tmp/clone-prefix.json
python -m unittest test_clone_prefix
```

For the final two comparisons append the remaining ID and command pairs
from the generation matrix to `paths` to cover the 23 paths in
[the prefix report](reports/clone-prefix.json). Each of six schedules
(two shapes at three seeds) checks five callback prefixes, exhaustion of
an existing child and a read from a missing sibling. Explicit reproduction
supplies the public draws. Generating each shorter schedule independently
supplies its expected observation tree and serialized choices. The probe
compares the decoded tape. It does not equate all valid compression streams
with an exact replay of the original envelope. See also the [initial results](reports/clone-prefix-before.json).

The [mutation probe](reports/stream-mutations-matrix.json) uses budgets
10, 11 and 20 with the same seed and schedule. The first ten successful
callbacks establish the control before copying begins. These supplemental
programs overlap the ranked families and do not add to the ranking.

To repeat the C++ rerun, use the same four nine-family input files
and just the two C++ workers. For Java's separate historical check
use these commands.

```bash
python report_matrix.py reports/{erlang-clones,elixir-clones,cpp-streams-before,cpp-adapted-streams-before}.json \
  --worker cpp "$cpp" --worker cpp-adapted "$adapted" --out /tmp/stream-chains-cpp-matrix.json
python recheck.py reports/clone-{siblings,sibling-bounds-before,sibling-ranges,sibling-window}.json \
  --worker "$java" --replay --check-fixed --exact-blob
python recheck.py reports/clone-{limits-before,limits,pair-before,pair-offsets,pair-primitive,pair-signed,pair-wide,pair-window,pairs}.json \
  --worker "$java" --replay --check-fixed --exact-blob
```

### Paired branches and compressed replay

Use the worker variables and nine families from the preceding section.
The 17 other clone families exercise paired draws and sibling streams.
Keep the saved family order when regenerating the campaigns.

```bash
pairs=()
for family in $(python -c 'import json; print(*(b["family"] for b in json.load(open("reports/erlang-pairs.json"))["batches"]))'); do
  pairs+=(--family "$family")
done
v=../implementations/v/build/worker
python differential.py "${pairs[@]}" --vary-budget --seed 1452571 --cases 12 --out /tmp/erlang-pairs.json --worker "$erlang"
python differential.py "${pairs[@]}" --vary-budget --seed 1452572 --cases 24 --out /tmp/elixir-pairs.json --worker "$elixir"
python differential.py "${pairs[@]}" --vary-budget --seed 1452573 --cases 24 --out /tmp/cpp-branch-pairs.json --worker "$cpp"
python differential.py "${nine[@]}" --vary-budget --seed 1452574 --cases 32 --out /tmp/v-streams.json --worker "$v"
python report_matrix.py reports/{erlang-pairs,elixir-pairs,cpp-branch-pairs}.json "${paths[@]}" --out /tmp/branch-pairs-matrix.json
python recheck.py reports/{v-streams,java-streams,java-streams-before}.json --replay-only --check-fixed --exact-blob \
  --worker "$v" --worker "$racket" --worker "$go" --record /tmp/v-streams-strict.json --ids v racket go
```

To isolate replay encoding, constrain each child to one integer. The first
campaign varies signed width. At 74d7f16 it produced 56 differences and
one reduction. The second changes the low bytes independently. A third
[fixed case](reports/branch-probe.json) exercises match selection on a
143-byte tape. The unit test checks it against `branch_blocks.probe()`.
The commands below check a subset. For the published comparison supply
the other worker IDs and commands from the [list regression instructions](#checking-the-saved-list-regressions)
to match the worker keys in the [report](reports/branch-blocks-matrix.json).

```bash
py='python -S ../implementations/python/worker.py'
python branch_blocks.py --seed 1452575 --out /tmp/branch-blocks.json --worker "$py"
python branch_blocks.py --seed 1452576 --varied --cases 192 --out /tmp/varied.json --worker "$py"
subset=("${paths[@]}" --worker v "$v" --worker go "$go" --worker python "$py")
python report_matrix.py reports/{v-streams,stream-mutations}.json "${subset[@]}" --out /tmp/v-streams-matrix.json
python report_matrix.py reports/{branch-blocks-before,branch-blocks,branch-probe}.json "${subset[@]}" --out /tmp/branch-blocks-matrix.json
python recheck.py reports/{branch-blocks-before,branch-blocks,branch-probe}.json --replay-only --check-fixed --exact-blob \
  --worker "$v" --worker "$racket" --worker "$go" --record /tmp/branch-blocks-strict.json --ids v racket go
python -m unittest test_branch_blocks
```

### Child-stream campaigns for Blood, Clever, SBCL and V

From this directory use the same `nine` and `pairs` arrays as above.
The workers are built using their individual implementation guides.
Use SBCL 2.5.2, V 0.5.3, Clever 0.4.0, Blood 0.0.19, hegeltest 0.6.1
and libhegel 0.53.8.

```bash
b=../implementations
sb=$b/sbcl/worker.sh
v=$b/v/build/worker
bl=$b/blood/worker
cl=$b/clever/worker
rk="racket $b/racket/worker.rkt"
go=$b/go/worker
duo=(--worker v "$v" --worker sbcl "$sb")
four=("${duo[@]}" --worker blood "$bl" --worker clever "$cl")
python differential.py "${nine[@]}" --vary-budget --seed 1452591 --cases 48 --out /tmp/blood-streams.json --worker "$bl"
python differential.py "${nine[@]}" --vary-budget --seed 1452593 --cases 32 --out /tmp/clever-streams.json --worker "$cl"
python differential.py "${nine[@]}" --vary-budget --seed 1452595 --cases 24 --out /tmp/sbcl-streams.json --worker "$sb"
python differential.py "${pairs[@]}" --vary-budget --seed 1452596 --cases 12 --out /tmp/sbcl-pairs.json --worker "$sb"
python differential.py "${pairs[@]}" --vary-budget --seed 1452601 --cases 32 --out /tmp/v-pairs.json --worker "$v"
python branch_blocks.py --shrinking --cases 96 --seed 1452602 --out /tmp/branch-blocks-shrink.json --worker "$v"
python child_limits.py
python clone_prefix.py "${four[@]}" --out /tmp/clone-prefix-new.json
streams=(reports/{blood-streams,clever-streams,sbcl-streams,stream-mutations,branch-blocks-before,branch-blocks,branch-probe}.json)
python report_matrix.py "${streams[@]}" "${four[@]}" --worker racket "$rk" --out /tmp/new-streams-matrix.json
python recheck.py "${streams[@]}" --replay-only --check-fixed --exact-blob \
  --worker "$bl" --worker "$cl" --worker "$sb" --worker "$v" --record /tmp/new-streams-strict.json --ids blood clever sbcl v
python report_matrix.py reports/{v-pairs,sbcl-pairs,branch-blocks-shrink}.json "${duo[@]}" \
  --worker racket "$rk" --worker go "$go" --out /tmp/expanded-pairs-matrix.json
python recheck.py reports/{v-pairs,branch-blocks-shrink}.json --replay-only --check-fixed --exact-blob \
  --worker "$v" --worker "$rk" --worker "$go" --record /tmp/v-pairs-strict.json --ids v racket go
python recheck.py reports/{sbcl-pairs,branch-blocks-shrink}.json --replay-only --check-fixed --exact-blob \
  --worker "$sb" --worker "$v" --worker "$rk" --record /tmp/sbcl-pairs-strict.json --ids sbcl v racket
python report_matrix.py reports/child-limits.json "${duo[@]}" --out /tmp/child-limits-matrix.json
python recheck.py reports/sbcl-pair-before.json --worker "$sb"
python matrix.py "${four[@]}" --out /tmp/ranked.json
python -m unittest test_branch_blocks test_clone_prefix
```

The [child limits comparison](reports/child-limits-matrix.json) adds
the previous 23 paired-stream workers to the two shown in the command.
Each program pins one integer to zero, then varies the other ceiling,
the order, the depth and the seed. The property fails for every pair.
A worker that only reproduces the minimal failure can miss a rejected
attempt. The [original SBCL case](reports/sbcl-pair-before.json) retains
the failing seed and the manual reduction to zero.

### Paired children, counted draws and composition

These commands use the workers and family arrays from the previous section.
Build the two .NET workers in Release configuration first. Keep worker
arguments last for `differential.py`. The initial V campaign has a saved
reduction that a corrected worker cannot generate again.

```bash
cs="dotnet $b/csharp/Check/bin/Release/net8.0/Check.dll"
fs="dotnet $b/fsharp/Check/bin/Release/net8.0/Check.dll"
net=(--worker csharp "$cs" --worker fsharp "$fs")
python differential.py "${pairs[@]}" --vary-budget --cases 12 --seed 1452611 --out /tmp/blood-pairs.json --worker "$bl"
python differential.py "${pairs[@]}" --vary-budget --cases 12 --seed 1452612 --out /tmp/clever-pairs.json --worker "$cl"
python differential.py "${nine[@]}" --vary-budget --cases 12 --seed 1452613 --out /tmp/csharp-streams.json --worker dotnet "$b/csharp/Check/bin/Release/net8.0/Check.dll"
python differential.py "${nine[@]}" --vary-budget --cases 12 --seed 1452614 --out /tmp/fsharp-streams.json --worker dotnet "$b/fsharp/Check/bin/Release/net8.0/Check.dll"

peers=(reports/{blood-pairs,clever-pairs,child-limits,branch-blocks-shrink}.json)
python report_matrix.py "${peers[@]}" "${four[@]}" --worker racket "$rk" --out /tmp/paired-ports-matrix.json
python recheck.py "${peers[@]}" --replay-only --check-fixed --exact-blob --worker "$bl" --worker "$cl" \
  --worker "$sb" --worker "$v" --record /tmp/paired-ports-strict.json --ids blood clever sbcl v
managed=(reports/{csharp-streams,fsharp-streams,stream-mutations,branch-blocks-before,branch-blocks,branch-probe}.json)
python clone_prefix.py "${net[@]}" --out /tmp/clone-prefix-dotnet.json
python report_matrix.py "${managed[@]}" "${net[@]}" --worker racket "$rk" --worker go "$go" --out /tmp/dotnet-streams-matrix.json
python recheck.py "${managed[@]}" --replay-only --check-fixed --exact-blob --worker "$cs" --worker "$fs" \
  --record /tmp/dotnet-streams-strict.json --ids csharp fsharp
python report_matrix.py reports/child-limits.json "${net[@]}" --out /tmp/dotnet-limits.json

counts=()
for f in counted-{draws,filter,filter-window,zero,one,two,three,three-wide,four,five,six,seven,eight,nine,ten,exact-length,continuation} sized-draws; do
  counts+=(--family "$f")
done
python differential.py "${counts[@]}" --vary-budget --cases 24 --seed 1452615 --out /tmp/first-counted.json --worker "$v"
python differential.py "${counts[@]}" --vary-budget --cases 40 --seed 1452616 --out /tmp/v-counted.json --worker "$v"
wide=("${duo[@]}" --worker racket "$rk" --worker go "$go")
python report_matrix.py reports/{v-counted-before,v-counted}.json "${wide[@]}" --out /tmp/v-counted-matrix.json
python recheck.py reports/{v-counted-before,v-counted}.json --replay-only --check-fixed --exact-blob \
  --worker "$v" --worker "$sb" --worker "$rk" --record /tmp/v-counted-strict.json --ids v sbcl racket
python count_mutations.py
python report_matrix.py reports/count-mutations.json "${wide[@]}" --out /tmp/count-mutations-matrix.json

shapes=()
for f in product branch records mixed-records nested nested-limits tuple-copies affine-copies nested-alias-paths alias-branches unique set unique-precision unique-pressure; do
  shapes+=(--family "$f")
done
python differential.py "${shapes[@]}" --vary-budget --cases 24 --seed 1452621 --out /tmp/v-shapes.json --worker "$v"
python differential.py "${shapes[@]}" --family palette --family flags --budget 48 --cases 24 --seed 1452622 --out /tmp/v-shapes-long.json --worker "$v"
python report_matrix.py reports/{v-shapes,v-shapes-long}.json "${wide[@]}" --out /tmp/v-shapes-matrix.json
```

For the full [copy comparison](reports/count-mutations-matrix.json)
use the 31 worker IDs from that report. The short command checks four.
The [standalone test](test_counted_replay.py) also checks the Rust
replay verdict on tapes with the original element after a count change.

For the paired .NET reducers at 1f21fab use the same 17 families and
worker variables as above. The 36 child limits also serve as the
[pre-fix comparison](reports/dotnet-pairs-before-matrix.json).

```bash
python differential.py "${pairs[@]}" --vary-budget --cases 12 --seed 1452641 --out /tmp/csharp-pairs.json --worker dotnet "$b/csharp/Check/bin/Release/net8.0/Check.dll"
python differential.py "${pairs[@]}" --vary-budget --cases 12 --seed 1452642 --out /tmp/fsharp-pairs.json --worker dotnet "$b/fsharp/Check/bin/Release/net8.0/Check.dll"
programs=(reports/{csharp-pairs,fsharp-pairs,child-limits,branch-blocks-shrink}.json)
python report_matrix.py "${programs[@]}" "${net[@]}" "${duo[@]}" --worker racket "$rk" --out /tmp/dotnet-pairs-matrix.json
python recheck.py "${programs[@]}" --replay-only --check-fixed --exact-blob --worker "$cs" --worker "$fs" --record /tmp/dotnet-pairs-strict.json --ids csharp fsharp
```

For V address generation, reuse the four workers in `wide` above.

```bash
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --family uuid --vary-budget --cases 64 --seed 1452643 --out /tmp/v-address.json --worker "$v"
python report_matrix.py reports/v-address.json "${wide[@]}" --out /tmp/v-address-matrix.json
```

### Passing replay of paired child draws

Run from `properties/` after building the workers. These commands use
four paths. For all 29, append the remaining IDs from the
[comparison](reports/child-limits-expanded-matrix.json) and their
corresponding worker commands to the two arrays in the same order.

```bash
python child_limits.py
b=../implementations
ids=(clojure clojure-adapted julia nim)
commands=("$b/clojure/worker.sh" "$b/clojure/adapted/worker.sh" "julia --project=$b/julia $b/julia/worker.jl" "$b/nim/build/worker")
generation=()
replay=()
for i in "${!ids[@]}"; do
  generation+=(--worker "${ids[i]}" "${commands[i]}")
  replay+=(--worker "${commands[i]}")
done
python report_matrix.py reports/child-limits.json "${generation[@]}" --out /tmp/child-limits-expanded-matrix.json
python recheck.py reports/child-limits.json --replay-only --check-fixed --exact-blob "${replay[@]}" \
  --record /tmp/child-limits-expanded-strict.json --ids "${ids[@]}"
```

At d464bc3 the full 29-path replay command reproduced [144 errors](reports/child-limits-pass-errors.json).
Use `--replay-only` to reproduce them at that revision. The combined
`--replay --check-fixed` command only began checking the full passing
stream callback in 50ee668. The same tape must still be consumed after
the predicate changes, even if the public runner signals non-reproduction.

### Counted sequences and binary32 rounding

Run in `properties/` with the worker variables and `counts` array from
[paired children](#paired-children-counted-draws-and-composition). The
counted comparisons use hegeltest 0.6.1 with libhegel 0.53.8 at 1c340c2.

```bash
python differential.py "${counts[@]}" --vary-budget --cases 12 --seed 1452661 --out /tmp/blood-counted.json --worker "$bl"
python differential.py "${counts[@]}" --vary-budget --cases 12 --seed 1452662 --out /tmp/clever-counted.json --worker "$cl"
counted=(reports/{blood-counted,clever-counted,count-mutations}.json)
python report_matrix.py "${counted[@]}" "${four[@]}" --worker racket "$rk" --out /tmp/new-counted-matrix.json
python recheck.py "${counted[@]}" --replay-only --check-fixed --exact-blob --worker "$bl" --worker "$cl" --worker "$v" \
  --record /tmp/new-counted-strict.json --ids blood clever v
```

For floats, the first campaign varies budgets, the second spends 64
draws per program. The comparison adds 384 singleton endpoints and
340 saved cases. Replay compares the consumed tape after changing its
envelope and also rejects a missing word.

```bash
floats=()
for f in float32 float64 float-{bounds,adjacent,extremes,fraction,normal-seam,subnormal,zero}; do
  floats+=(--family "$f")
done
python differential.py "${floats[@]}" --vary-budget --cases 64 --seed 1452663 --out /tmp/v-floats.json --worker "$v"
python differential.py "${floats[@]}" --budget 64 --cases 36 --seed 1452664 --out /tmp/v-floats-long.json --worker "$v"
floatcases=(reports/{v-floats,v-floats-long,float-endpoints,float-rank-before,float-zero-before,float-zero-neighbor}.json)
python report_matrix.py "${floatcases[@]}" "${wide[@]}" --out /tmp/v-floats-matrix.json
python address_replay.py reports/v-floats.json "${wide[@]}" --out /tmp/v-floats-replay.json
python float_bounds.py "${wide[@]}" --out /tmp/v-floats-bounds.json
rubies=(--worker ruby "ruby --disable-gems $b/ruby/worker.rb" --worker ruby-meganemura-adapted "ruby --disable-gems $b/ruby/meganemura-adapted/worker.rb")
python float_rounding.py "${rubies[@]}" --out /tmp/float-rounding.json
python report_matrix.py "${floatcases[@]:0:3}" "${rubies[@]}" --out /tmp/ruby-rounding-matrix.json
python -m unittest test_float_bounds
```

The rounding command shows the two affected paths. Add the other
29 worker IDs and commands from the [full rerun](reports/float-rounding.json).
At 1c340c2 the same probes reproduce [four wrong projections](reports/float-rounding-before.json).
At f04ba26 all 31 paths preserve each raw word and return its expected
projection. An excluded domain must give an error without an event.
This control cannot establish why a worker rejected that request.

### Tree positions and integer leaves across native ports

Run in `properties/` with Bash and the versions in the implementation
guides. These checks use hegeltest 0.6.1 over libhegel 0.53.8. Four
families vary the depth, capacity, budget and sign of leaves. A separate
generator places the leaf interval near signed 32-bit and 64-bit limits
and around the limit for consecutive binary64 integers.

```bash
b=../implementations
bl=$b/blood/worker
cl=$b/clever/worker
v=$b/v/build/worker
trees=(--family tree --family tree-budgets --family tree-capacity --family tree-limits)
python differential.py "${trees[@]}" --vary-budget --cases 32 --seed 1452671 --out /tmp/blood-trees.json --worker "$bl"
python differential.py "${trees[@]}" --vary-budget --cases 32 --seed 1452672 --out /tmp/clever-trees.json --worker "$cl"
python differential.py "${trees[@]}" --vary-budget --cases 64 --seed 1452673 --out /tmp/v-trees.json --worker "$v"
python tree_integers.py --worker "$bl" --cases 96 --seed 14526711 --out /tmp/blood-tree-integers.json
python tree_integers.py --worker "$cl" --cases 64 --seed 1452679 --out /tmp/clever-tree-integers.json
python tree_integers.py --worker "$v" --cases 96 --seed 1452674 --out /tmp/v-tree-integers.json
ports=(--worker v "$v" --worker blood "$bl" --worker clever "$cl")
fresh=(reports/{blood,clever,v}-{trees,tree-integers}.json)
python report_matrix.py "${fresh[@]}" "${ports[@]}" --worker racket "$rk" --worker go "$go" --out /tmp/tree-new-matrix.json
history=($(python -c 'import json; print(*("reports/"+s for n in ["tree-all-history","tree-signed-matrix"] for s in json.load(open("reports/"+n+".json"))["sources"]))'))
python report_matrix.py "${history[@]}" "${ports[@]}" --out /tmp/tree-new-history.json
python report_matrix.py reports/v-tree-integers.json "${ports[@]}" --out /tmp/tree-ports-matrix.json
python tree_replay.py reports/v-tree-integers.json --worker "$v" --worker "$bl" --worker "$cl" \
  --record /tmp/tree-ports-replay.json --ids v blood clever
python tree_positions.py "${ports[@]}" --out /tmp/tree-positions.json
python -m unittest test_tree_replay
```

The last three campaigns above show a subset. For the published
[comparison](reports/tree-ports-matrix.json), [replay](reports/tree-ports-replay.json)
and [position edits](reports/tree-positions.json), include the other 30
workers using the same IDs as the ranked matrix. Supply commands and IDs
in matching order to `tree_replay.py`. It checks decoded records in both
envelopes. Compression output can differ.

For the position edits, seed 1 with a two-leaf cap generates a pair.
Seed 4 with a one-leaf cap starts a pair, reaches the limit, then draws a
single leaf. Replacing the forced branch of that abandoned second child
must leave the full history intact. Replacing the following ordinary
decision with an integer must fail. The oracle checks the public replay
result, while the expected choices and consumed tape come from the
original generation callback.

To check V's separate address replay implementation, run

```bash
python address_replay.py reports/{v-address,ipv4-prefixes}.json --worker v "$v" --jobs 2 --out /tmp/v-address-replay.json
python address_bounds.py --worker v "$v" --out /tmp/v-address-bounds.json
```

### Nested generators and list probe order

From `properties/` use Bash with hegeltest 0.6.1 and libhegel 0.53.8.
Build the native workers using their guides. These runs used Blood
0.0.19, Clever 0.4.0, V 0.5.3 and Go 1.26.12. Set `go` to the Go
worker built from `implementations/go/cmd/worker`.

```bash
b=../implementations
bl=$b/blood/worker
cl=$b/clever/worker
v=$b/v/build/worker
rk="racket $b/racket/worker.rkt"
sb=$b/sbcl/worker.sh
py="python $b/python/worker.py"
ports=(--worker blood "$bl" --worker clever "$cl" --worker v "$v")
python matrix.py "${ports[@]}" --out /tmp/ranked.json

shapes=()
for f in product branch records mixed-records nested nested-limits tuple-copies affine-copies nested-alias-paths alias-branches unique set unique-precision unique-pressure; do
  shapes+=(--family "$f")
done
python differential.py "${shapes[@]}" --vary-budget --cases 24 --seed 1452681 --out /tmp/blood-shapes.json --worker "$bl"
python differential.py "${shapes[@]}" --family palette --family flags --budget 48 --cases 24 --seed 14526811 --out /tmp/blood-shapes-long.json --worker "$bl"
python differential.py "${shapes[@]}" --vary-budget --cases 24 --seed 1452682 --out /tmp/clever-shapes.json --worker "$cl"
python report_matrix.py reports/{blood-shapes,blood-shapes-long,clever-shapes,v-shapes,v-shapes-long}.json "${ports[@]}" \
  --worker racket "$rk" --worker go "$go" --out /tmp/new-shapes-matrix.json

lists=()
for f in sum sum-{pairs,wide-pairs,byte-boundaries,triplets,span,required-triples,required-four,nonempty,min-two,continuation} fixed-pair-{sum,bytes,wide}; do
  lists+=(--family "$f")
done
for seed in 1452683 1452684; do
  python differential.py "${lists[@]}" --vary-budget --cases 24 --seed "$seed" --out "/tmp/v-lists-$seed.json" --worker "$v"
done
vl=(reports/{v-lists-before,v-lists,list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,list-minima-extra,list-extra-boundary,list-minima-seams,fixed-pair-wide,pair-limit,pair-cache,nim-redistribution-before}.json)
python report_matrix.py "${vl[@]}" --worker v "$v" --worker sbcl "$sb" --worker racket "$rk" \
  --worker go "$go" --worker python "$py" --out /tmp/v-lists-matrix.json
```

The first seed produced one mismatch in 336 generated programs.
Hegel took 4,359 attempts to reduce it. Keep the [original report](reports/v-lists-before.json)
when rechecking. A fixed worker no longer triggers that reduction.
The second seed contributed 336 more programs. With the smaller witness
and 413 saved cases the comparison covers 1,086 histories. The 1,776
structured programs include 720 saved V cases and 1,056 new cases.

Each worker also checked exact failure blobs and changed predicates.
The other 409 programs produced no failure to replay.

```bash
python recheck.py "${vl[@]}" --replay-only --check-fixed --exact-blob \
  --worker "$v" --worker "$rk" --worker "$sb" --worker "$go" --worker "$py" \
  --record /tmp/v-lists-strict.json --ids v racket sbcl go python
```

To repeat [the two-witness comparison](reports/pair-order-matrix.json),
run `python report_matrix.py reports/pair-order.json --out /tmp/pair-order.json`
with one `--worker ID COMMAND` per ranked path. The examples are the
reduced input followed by the original. At 530b8be, 18 paths matched both,
eight differed on the reduction, five differed on both, and Blood and
Clever did not support list shrinking. Every divergent path first
differed at trace index 33.

### Fixed-pair order after sorting

An improving sort must move up the pass schedule independently of
zero probes and interrupted deletions. To exercise that path,
[pair_order.py](pair_order.py) takes ten upper bounds around small-value
and byte boundaries. For each bound it asks for sums two below the bound,
at the bound, one above and three above. It searches a separate range of
seeds until the first accepted shrink reverses two descending positive
values. The 40 saved cases span budgets 1, 3, 8 and 16. Nine of the cases
also reach two interrupted deletions. The rest check that cached prefixes
suppress unnecessary callbacks.

For a threshold `t` and upper bound `h`, the first element must be at
least `max(0, t-h)` because the second cannot exceed `h`. The generator
checks this lower bound and the smallest possible second element
`min(t, h)` independently of the observed shrink order. This calculation
assumes two zero-based integers and a monotone sum threshold.

Run from `properties/` with hegeltest 0.6.1 and libhegel 0.53.8.

```bash
b=../implementations
python pair_order.py > /tmp/pair-order-seams.json
cmp /tmp/pair-order-seams.json reports/pair-order-seams.json
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide \
  --vary-budget --cases 48 --seed 1452691 --out /tmp/pair-order-fresh.json \
  --worker ruby --disable-gems ../implementations/ruby/worker.rb
cases=(reports/{pair-order,pair-order-seams,pair-order-fresh,pair-cache,pair-limit}.json)
python report_matrix.py "${cases[@]}" --out /tmp/pair-order-matrix.json \
  --worker nim "$b/nim/build/worker" --worker ruby "ruby --disable-gems $b/ruby/worker.rb"
python recheck.py "${cases[@]}" --replay-only --check-fixed --exact-blob \
  --worker "$b/nim/build/worker" --worker "ruby --disable-gems $b/ruby/worker.rb" \
  --record /tmp/pair-order-strict.json --ids nim ruby
```

The two-worker commands illustrate the protocol. For the published
comparison, select the worker IDs in [the original comparison](reports/pair-order-matrix.json)
by their results on the two witnesses. Repeat both commands for the 18
workers matching both examples and the 13 with differences. Keep the
worker commands in the same order as their IDs for strict replay. Blood
and Clever returned unsupported errors on both examples and are excluded.

Each cohort runs the same 205 inputs. These comprise the two witnesses,
40 targeted sorts, 144 Hegel-generated programs (48 per family), ten
cache checks and nine probes of the 500-improvement cap. The report
hashes cover all five source files. The Ruby campaign and targeted sort
report both regenerated byte for byte.

### Closed failure intervals on integer pairs

The opt-in [fixed-pair-window](https://yrashk.com/aufheben/properties.html#fixed-pair-window)
family draws two integers from zero through a common maximum. It fails
when their sum falls inside an inclusive interval. The interval leaves a
passing sum on either side. Seed `15305450054214981733`, budget 1, maximum
2 and failure interval [1, 1] yield [1, 1]. Its sum is 2, so the first
callback passes. See [F219](https://yrashk.com/aufheben/findings.html#F219).

Run in Bash from `properties/` with hegeltest 0.6.1 and libhegel 0.53.8.
Build Blood 0.0.19 and Clever 0.4.0 as in their guides.

```bash
b=../implementations
bl=$b/blood/worker
cl=$b/clever/worker
rk="racket $b/racket/worker.rkt"
python differential.py --family fixed-pair-window --vary-budget --cases 96 --seed 1452701 --out /tmp/pair-window.json --worker $rk
python differential.py --family fixed-pair-window --vary-budget --cases 24 --seed 1452705 --out /tmp/blood-window.json --worker "$bl"
python differential.py --family fixed-pair-window --vary-budget --cases 24 --seed 1452706 --out /tmp/clever-window.json --worker "$cl"
windows=(reports/{pair-window,blood-window,clever-window}.json)
python report_matrix.py "${windows[@]}" --worker racket "$rk" --worker cpp "$b/cpp/build/check" --out /tmp/windows.json
python recheck.py "${windows[@]}" --replay-only --check-fixed --check-upper --exact-blob \
  --worker "$rk" --worker "$b/cpp/build/check" --record /tmp/windows-strict.json --ids racket cpp
python differential.py --replay reports/cpp-window-before.json --worker "$b/cpp/build/check"
python differential.py --replay-all reports/cpp-window-before.json --worker "$b/cpp/build/check"
```

To reproduce the full comparison, expand each worker list above to
match the IDs in the saved reports. The [initial comparison](reports/window-peers-matrix.json)
covers 31 paths. The [follow-up](reports/window-fixed-matrix.json)
reruns the four that differed or rejected the request. Blood and Clever
also ran these programs in the larger comparison below.
The [29-path replay report](reports/window-peers-strict.json) and
[four repaired paths](reports/window-fixed-strict.json) cover all 33
workers. For each of the 96 failures, replay the blob, raise the lower
threshold above the recorded sum, then separately set the failure interval
to [0, sum − 1]. Each edit must produce a passing callback with the very
same choices and blob. The remaining 48 histories had no failure blob.

```bash
pairs=(--family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide --family fixed-pair-window)
python differential.py "${pairs[@]}" --vary-budget --cases 32 --seed 1452707 --out /tmp/blood-fixed-pairs.json --worker "$bl"
python differential.py "${pairs[@]}" --vary-budget --cases 32 --seed 1452708 --out /tmp/clever-fixed-pairs.json --worker "$cl"
history=(reports/{pair-order,pair-order-seams,pair-order-fresh,pair-cache,pair-limit}.json)
inputs=("${history[@]}" "${windows[@]}" reports/{blood-fixed-pairs,clever-fixed-pairs}.json)
python report_matrix.py "${inputs[@]}" --worker blood "$bl" --worker clever "$cl" --out /tmp/new-pair-order-matrix.json
python recheck.py "${inputs[@]}" --replay-only --check-fixed --exact-blob \
  --worker "$bl" --worker "$cl" --record /tmp/new-pair-order-strict.json --ids blood clever
```

The two new reducers matched [605 histories](reports/new-pair-order-matrix.json)
each. These include the earlier 205 cases, 144 window cases and 256
additional generated programs. Each passed [337 exact replays and 337 raised thresholds](reports/new-pair-order-strict.json).
The remaining 268 histories had no failure to replay.

### Closed failure intervals on variable-length lists

For `sum-window`, an example fails exactly when its sum lies between
`fail_at` and `fail_through`, inclusive. The generator varies the minimum
length from zero to four, allows one to four more elements, and chooses
a reachable interval with room for an overshoot. A deletion may pass
below the lower bound. A redistribution may preserve the sum while
changing the choice tape. Both affect subsequent shrink attempts.

From this directory, use the same worker triples as for `matrix.py`.
Here `peers` holds the 31 paths other than Blood and Clever, which run
the same cases in the larger list comparison below.

```bash
python differential.py --family sum-window --cases 96 --vary-budget --seed 1452712 \
  --out /tmp/sum-window.json --worker racket ../implementations/racket/worker.rkt
python report_matrix.py reports/sum-window.json "${peers[@]}" --out /tmp/sum-window-matrix.json
commands=()
ids=()
for ((i=0; i<${#peers[@]}; i+=3)); do
  ids+=("${peers[i+1]}")
  commands+=(--worker "${peers[i+2]}")
done
python recheck.py reports/sum-window.json --replay-only --exact-blob --check-fixed --check-upper \
  "${commands[@]}" --record /tmp/sum-window-strict.json --ids "${ids[@]}"
```

The [96 histories](reports/sum-window-matrix.json) include 69 failures.
Each [replay](reports/sum-window-strict.json) checks the original blob
and applies the two independent predicate changes described above.
Seed 8259400368433740188 at budget 10 visits every sum from 5 through 9
for the interval [6, 8]. The regression test changes the verdict at 6
and 9 and marks an interrupted attempt accepted. The oracle rejects
all three corruptions.

Blood 0.0.19 and Clever 0.4.0 use independent seeds for the same twelve
families. Their [576 fresh histories](reports/list-window-peers-matrix.json)
also matched V, SBCL, Go and Racket. Use the worker variables from the
preceding examples.

```bash
families=()
for f in sum sum-{pairs,wide-pairs,byte-boundaries,triplets,span,required-triples,required-four,nonempty,min-two,continuation,window}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 24 --vary-budget --seed 1452713 --out /tmp/blood-lists.json --worker "$bl"
python differential.py "${families[@]}" --cases 24 --vary-budget --seed 1452714 --out /tmp/clever-lists.json --worker "$cl"
fresh=(reports/{blood-lists,clever-lists}.json)
python report_matrix.py "${fresh[@]}" --worker v "$v" --worker sbcl "$sb" --worker racket "$rk" --worker go "$go" --out /tmp/list-window-peers-matrix.json
history=(reports/{v-lists-before,v-lists,list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,list-minima-extra,list-extra-boundary,list-minima-seams,fixed-pair-wide,pair-limit,pair-cache,nim-redistribution-before}.json)
inputs=("${history[@]}" reports/sum-window.json "${fresh[@]}")
python report_matrix.py "${inputs[@]}" --worker blood "$bl" --worker clever "$cl" --out /tmp/new-lists-matrix.json
python recheck.py "${inputs[@]}" --replay-only --exact-blob --check-fixed --check-upper \
  --worker "$bl" --worker "$cl" --record /tmp/new-lists-strict.json --ids blood clever
python list_replay.py --worker "$bl" --worker "$cl" --record /tmp/new-list-tapes.json --ids blood clever
```

Each new path matched [1,758 histories](reports/new-lists-matrix.json).
The [strict comparison](reports/new-lists-strict.json) includes 1,126
replays, 1,126 changed thresholds and 101 upper-bound changes per worker.
The other 632 histories had no failure blob.

### Forced list replay

The [original Blood and Clever tape checks](reports/new-list-tapes.json)
used the expectation from revision 988ea22. Reproduce that historical
`list_replay.py` run with the script at that revision. One of its seven
focused checks incorrectly required rejection of a stop at a forced slot.
The corrected script checks for a passing callback under the raised
threshold. Both workers rejected that input at that revision.

For F220, hold the predicate fixed. The pinned oracle reproduces the same
failure with either initial flag. The [33 original measurements](reports/list-forced-before.json)
all rejected the changed flag. The first [Racket follow-up](reports/list-forced-racket.json)
now returns the canonical event and blob. Racket also passed the
[117 corrected checks](reports/list-tapes-racket.json).

```bash
# all contains the --worker ID COMMAND triples used for matrix.py.
python list_forced.py "${all[@]}" --out /tmp/list-forced.json
rk='racket ../implementations/racket/worker.rkt'
python list_forced.py --worker racket "$rk" --out /tmp/list-forced-racket.json
python list_replay.py --worker "$rk" --record /tmp/list-tapes-racket.json --ids racket
```

The [expanded comparison](reports/list-markers-first.json) uses 21
tapes. The initial forced flag takes three values. At the length cap the
last flag takes the same three values or is omitted. Five negative cases
require rejection of invalid ordinary flags or elements. The pinned
oracle reports `DidNotReproduce` on these five cases. The worker checks
also compare every choice and the decoded canonical blob.

At ef4a6a5, twelve paths passed all 21 probes, plus
[117 replay checks each](reports/list-markers-first-replay.json). The
other 21 paths rejected 14 valid altered tapes each. Shrink candidates
retain their original interruption rules. Filling a forced stop during
a deletion trial can silently remove expected interrupted callbacks.

```bash
python list_markers.py "${all[@]}" --out /tmp/list-markers.json
# Supply --worker COMMAND pairs and corresponding IDs for the repaired paths.
python list_replay.py "${commands[@]}" --record /tmp/list-marker-replay.json --ids "${ids[@]}"
```

The [follow-up](reports/list-markers-after.json) compares the same 21
requests on every path. To exercise generation and shrinking independently
of replay, the [cut regressions](reports/list-marker-cuts-matrix.json)
compare three histories, including all interruptions. The [fresh
sample](reports/list-marker-fresh-matrix.json) adds 48 programs from a
different seed with varying budgets. Regenerate the fresh input from this
directory with the native Go worker in `$go`.

```bash
python differential.py --family sum-window --family sum-required-triples \
  --family sum-continuation --cases 16 --vary-budget --seed 1452721 \
  --out /tmp/list-marker-fresh.json --worker "$go"
for stem in list-marker-cuts list-marker-fresh; do
  python report_matrix.py "reports/$stem.json" "${all[@]}" --out "/tmp/$stem-matrix.json"
done
```

| Seed | Budget | Length | Element | Fail at sum | Callbacks | Interrupted |
| --- | ---: | --- | --- | ---: | ---: | ---: |
| 7 | 8 | 0–2 | 0–6 | 10 | 63 | 9 |
| 1451875 | 1 | 3–4 | 0–2 | 1 | 58 | 41 |
| 1451875 | 1 | 3–4 | 0–2 | 2 | 63 | 47 |

For an exact failing replay the worker returns the canonical consumed
tape. When the threshold rises past the recorded sum, the callback must
pass on that same tape. Omitting the threshold entirely is a separate
protocol error (F165). The standalone C++ worker regressed on that last
case and returned a passing callback. The adapted C++ worker rejected
it. The [shared C++ checks](../implementations/cpp/test_list_replay.sh)
now cover both the missing threshold and the altered forced flag.


All 33 paths passed the [21 marker probes](reports/list-markers-after.json),
[117 replay checks](reports/list-markers-after-replay.json), three cut
regressions and 48 fresh histories. The 117 checks include 55 original
failures, 55 raised thresholds on the same tapes and seven focused
requests. The other 59 histories produced no failure tape. The
reproduction commands above use the same worker paths as the native
matrix. For the full run, build the command and ID arrays from the
same triples to preserve their order.

```bash
commands=()
ids=()
for ((i=0; i<${#all[@]}; i+=3)); do
  ids+=("${all[i+1]}")
  commands+=(--worker "${all[i+2]}")
done
python list_replay.py "${commands[@]}" --record /tmp/list-markers-after-replay.json --ids "${ids[@]}"
```

### Four native stream workers

From this directory, after building each checker as described in its guide,
run the following in Bash with the pinned Python environment. The family
order is read from the campaign for byte-stable regeneration. The generator
uses the family name, seed and test budget, independently of recorded outputs.

```bash
b=../implementations
hs=$(cd "$b/haskell" && cabal list-bin exe:check)
ids=(odin zig haskell lean)
bins=("$b/odin/build/check" "$b/zig/zig-out/bin/worker" "$hs" "$b/lean/.lake/build/bin/checker")
four=()
cmd=()
for i in "${!ids[@]}"; do
  id=${ids[i]}
  four+=(--worker "$id" "${bins[i]}")
  cmd+=(--worker "${bins[i]}")
  report=reports/$id-clones.json
  read -ra options < <(python - "$report" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print("--seed", d["seed"], "--cases", d["cases"],
      *[item for batch in d["batches"] for item in ("--family", batch["family"])])
PY
)
  python differential.py "${options[@]}" --vary-budget --out "/tmp/$id-clones.json" --worker "${bins[i]}"
done
python stream_witnesses.py > /tmp/stream-witnesses.json
cmp /tmp/stream-witnesses.json reports/stream-witnesses-29.json
histories=(reports/{haskell,lean,odin,zig}-clones.json
  reports/{stream-witnesses,stream-mutations,clone-pair-window}.json
  reports/{child-limits,branch-blocks-before,branch-blocks,branch-probe,branch-blocks-shrink}.json)
python report_matrix.py "${histories[@]}" "${four[@]}" --out /tmp/stream-ports-matrix.json
python report_matrix.py reports/{haskell,lean,odin,zig}-clones.json --worker racket "racket $b/racket/worker.rkt" --out /tmp/stream-racket-matrix.json
python recheck.py "${histories[@]}" --replay-only --check-fixed --exact-blob "${cmd[@]}" \
  --record /tmp/stream-ports-strict.json --ids "${ids[@]}"
python clone_prefix.py "${four[@]}" --out /tmp/clone-prefix-four.json
python clone_replay.py reports/odin-clones.json "${cmd[@]}"
python matrix.py "${four[@]}" --out /tmp/four-ranked.json
```

Haskell (1452554), Lean (1452731) and Zig (1453112) each used 24
cases per family. Odin (1452752) used 16. In addition to these 2,288
histories, each worker receives 24 saved reductions, 36 schedule mutations,
256 pair windows and 454 child tape probes. Historical inputs may repeat.
Each worker also matched all 42 [prefix probes](reports/clone-prefix-four.json).
Editing the Odin campaign's failure tapes exercised 292 cases each of
exhaustion, integer as child, missing sibling, child as integer and wrong
type, plus 163 widened bounds, 163 excluded values, 104 rescheduled
draws and 144 incompatible first draws per worker.

## Rattle evidence

See the [experimental port](../implementations/rattle/README.md) for
the compiler pin, worker and standalone verifier. Use only the native
Bazel executable for worker ID `rattle`. The supplementary rustc harness
strips contracts and must stay outside the ranked matrix. For a native
sample after a checked build, run from this directory with the pinned
Python oracle environment active.

```sh
python matrix.py --out /tmp/rattle-native.json \
  --worker rattle ../implementations/rattle/bazel-bin/worker/worker
```

Review the input triples, worker revision, unsupported requests and
differing events before merging evidence. The matrix measures sampled
trace agreement. It does not assess proofs.

The [native comparison](reports/rattle-native.json) used fadd92d,
hegeltest 0.6.1 and libhegel 0.53.8. Reproduce its 608 inputs with

```sh
python differential.py --seed 13767128339819841347 --vary-budget --cases 32 \
  --family boolean --family integer --family dependent --family list --family flags \
  --family palette --family product --family branch --family records --family nested \
  --family weighted --family threshold --family even --family mapped --family mapped-even \
  --family sparse --family window --family divisible --family exhausted \
  --out /tmp/rattle-fresh.json --worker ../implementations/rattle/bazel-bin/worker/worker
```

At 285c778 the [signed interval campaign](reports/rattle-wide.json) matched
224 fresh programs. The oracle and worker compared complete generation
and shrink traces and final results including failure blobs. Reproduce with

```sh
python differential.py --seed 738516930041 --cases 32 --vary-budget \
  --family unsigned-threshold --family sparse-threshold --family divisible-window \
  --family offset-threshold --family negative-window --family crossing-window \
  --family descending-map --out /tmp/rattle-wide.json \
  --worker ../implementations/rattle/bazel-bin/worker/worker
```

### Closed interval replay law

[interval_replay.py](interval_replay.py) reuses seven named differential
generators. Its score is the drawn or mapped integer, the leading count,
the list sum or the sum of child draws. Hold the failure tape fixed and
move a closed interval over its score. The singleton and both inclusive
endpoints must fail. Intervals strictly below and above must pass. Every
response must preserve the choices, draws and exact envelope. Passing
edits are checked against the reference's DidNotReproduce outcome.
The law supplements the separate generation, shrinking and replay checks.

Use the 33-path Bash array from the scalar tape comparison. Select one
subset with e.g. `--family clone-sibling-window` or omit it for all seven.

```bash
python interval_replay.py --seed 1462929 --cases 24 "${all[@]}" --out /tmp/interval-replay.json
python interval_replay.py --worker rattle-compat ../implementations/rattle/compat-worker.sh --out /tmp/interval-compat.json
python -m unittest test_interval_replay
```

At 4f3d39e, 98 of 168 inputs produced failures. Each of the
[33 native paths](reports/interval-replay.json) matched all 490 edits.
The [Rattle compatibility build](reports/interval-compat.json) compiled
with rustc 1.100.1 matched 185 and returned errors on 305. This run
omits native contract checks and is excluded from rankings.

At 888666c the [native Rattle build](reports/rattle-interval-four.json) matched
all 255 edits for the four scalar, affine and list shapes selected below.
Counted and clone shapes were outside this run. The separate
[signed campaign](reports/rattle-signed.json) matched all 240 programs.

```sh
worker=../implementations/rattle/bazel-bin/worker/worker
python interval_replay.py --family window --family mapped-window \
  --family fixed-pair-window --family sum-window \
  --worker rattle "$worker" --out /tmp/rattle-interval.json
python differential.py --seed 99831234209 --cases 24 --vary-budget \
  --family integer-tails --family integer-tag-window --family integer-byte-window \
  --family signed-endpoints --family dependent-compact --family int32-window \
  --family integer-int63 --family shifted-divisible --family wide --family shifted-window \
  --out /tmp/rattle-signed.json --worker "$worker"

### First comparisons for Ada, Dart, Fortran, Lira, Logtalk and SWI-Prolog

Follow each package guide to build the worker. The following runs the
ranked sample without changing historical campaigns. Logtalk dispatches
the same protocol on SWI-Prolog. The two rows exercise one sampler.

```bash
b=../implementations
python matrix.py --worker ada "$b/ada/build/worker" --worker dart "dart $b/dart/worker.dart" \
  --worker fortran "$b/fortran/build/worker" --worker lira "$b/lira/build/worker" \
  --worker prolog "$b/prolog/worker.sh" --worker logtalk "$b/logtalk/worker.sh" --out /tmp/six.json
python differential.py --family integer --family boolean --vary-budget --seed 1462931 --cases 160 \
  --out /tmp/dart.json --worker dart "$b/dart/worker.dart"
python differential.py --family boolean --vary-budget --seed 1462930 --cases 160 \
  --out /tmp/lira.json --worker "$b/lira/build/worker"
```

### Counted Rattle comparisons

At 61929ea the native [matrix](reports/matrix.json) matched all six
examples in 72 families, including all 18 counted and sized families.
The [generation comparison](reports/rattle-counted-generation.json)
at c59d477 and [shrink comparison](reports/rattle-counted-shrink.json)
at 61929ea matched 96 and 180 fresh cases respectively.

```sh
worker=../implementations/rattle/bazel-bin/worker/worker
python differential.py --seed 76122038 --cases 32 --vary-budget \
  --family counted-draws --family sized-draws --family counted-filter \
  --out /tmp/count-generation.json --worker "$worker"
python differential.py --seed 740983239 --cases 12 --vary-budget \
  --family counted-zero --family counted-one --family counted-two \
  --family counted-three --family counted-three-wide --family counted-four \
  --family counted-five --family counted-six --family counted-seven \
  --family counted-eight --family counted-nine --family counted-ten \
  --family counted-continuation --family counted-exact-length \
  --family counted-filter-window --out /tmp/count-shrink.json --worker "$worker"
```

### Nine language rechecks

Build each worker from its implementation guide. This Bash example
assumes the Dart VM, SWI-Prolog, Logtalk, Pharo and Racket are configured.
Set `PHARO` and `PHARO_IMAGE` as described in the Smalltalk guide.
The last comparison includes the minimized low-byte Boolean discrepancy.

```bash
b=../implementations
new=()
for w in ada cobol fortran lira pascal; do
  new+=(--worker "$w" "$b/$w/build/worker")
done
logic=()
for w in prolog logtalk smalltalk; do
  logic+=(--worker "$w" "$b/$w/worker.sh")
done
new+=("${logic[@]}" --worker dart "dart $b/dart/worker.dart" --worker racket "racket $b/racket/worker.rkt")
python matrix.py "${new[@]}" --out /tmp/new-ranked.json
python report_matrix.py reports/{ada-fresh,pascal-before,pascal-tail-before,pascal-fresh}.json \
  --worker ada "$b/ada/build/worker" --worker pascal "$b/pascal/build/worker" --out /tmp/ada-pascal.json
python report_matrix.py reports/{prolog,logtalk,smalltalk}-logic.json "${logic[@]}" --out /tmp/logic.json
python differential.py --family boolean --vary-budget --cases 32 --seed 1463302 \
  --out /tmp/boolean-initial.json --worker "$b/lira/build/worker"
python report_matrix.py reports/{lira-boolean-before,boolean-initial}.json "${new[@]}" --out /tmp/boolean-ports.json
```

Use the saved batch order when regenerating the 21-family campaigns.
The seeds for SWI-Prolog, Logtalk and Pharo are 1463041, 1463042 and
1463043 respectively, with 12 varied-budget cases per family. A repaired
worker should have fewer findings. Preserve the original reductions.

### Rattle sum windows and vector shrinking

At 0fbd20c the native worker matched 539 of 1,020 matrix requests,
including all six examples in 88 families. The [vector campaign](reports/rattle-vectors.json)
matched 256 fresh histories including exact final results.

```sh
python differential.py --seed 83772005168 --cases 16 --vary-budget \
  --family sum --family sum-triplets --family sum-pairs --family sum-wide-pairs \
  --family sum-required-triples --family sum-byte-boundaries --family fixed-pair-sum \
  --family fixed-pair-bytes --family fixed-pair-wide --family sum-span \
  --family sum-required-four --family sum-nonempty --family sum-min-two \
  --family sum-continuation --family fixed-pair-window --family sum-window \
  --out /tmp/rattle-vectors.json --worker ../implementations/rattle/bazel-bin/worker/worker
```

### Find the probability that changes a draw

The [Boolean law](boolean_boundaries.py) searches ordered binary64 values
at a fixed seed and budget. The last callback must flip at two adjacent
probabilities. Every callback must stay monotone. The other subsets
compare endpoints with their nearest neighbors and fair draws with
explicit half weights. The unit tests also check the draw after a forced
prefix and reject a rounded decision pair.

From this directory run the following with any built worker. Replace
the worker arguments with "${new[@]}" from the nine-language recheck
to compare those ports and Racket.

```bash
python -m unittest test_boolean_boundaries
python boolean_boundaries.py --seed 1464091 --count 16 --out /tmp/original
python boolean_boundaries.py --seed 1464191 --count 32 --out /tmp/fresh
python report_matrix.py reports/boolean-{decision,endpoints,fair}.json \
  reports/boolean-{decision,endpoints,fair}-fresh.json \
  --worker lira ../implementations/lira/build/worker --out /tmp/decisions.json
```

The two generated directories use the same filenames. The second set
has a `-fresh` suffix in the repository to keep both sets addressable.

### Rattle stream reductions

The native [stream comparison](reports/rattle-streams.json) at 43ec678
matched 128 fresh programs. The [leaf and sibling campaign](reports/rattle-leaves.json)
at df26c66 matched 240 more including interrupted probes and accepted
reductions. Reproduce with the pinned oracle and the native worker.

```sh
worker=../implementations/rattle/bazel-bin/worker/worker
python differential.py --seed 32266773355 --cases 32 --vary-budget \
  --family clone-streams --family clone-failures --family clone-idle-chain \
  --family clone-interleaved --out /tmp/rattle-streams.json --worker "$worker"
python differential.py --seed 120491718815 --cases 16 --vary-budget \
  --family clone-shrink --family clone-window --family clone-siblings \
  --family clone-sibling-window --family clone-pair --family clone-pair-nested \
  --family clone-pair-positive --family clone-pair-negative --family clone-pair-window \
  --family clone-pair-above --family clone-pair-below --family clone-pair-limits \
  --family clone-sibling-bounds --family clone-pair-limit-window --family clone-pair-transfer \
  --out /tmp/rattle-leaves.json --worker "$worker"
```

At df26c66 the [native Rattle comparison](reports/rattle-interval.json)
matched all 490 edits over all seven interval shapes, including exact
choice nodes, final verdicts and blob strings. Reproduce with

```sh
python interval_replay.py --worker rattle ../implementations/rattle/bazel-bin/worker/worker \
  --out /tmp/rattle-interval.json
```

### Rattle selection and tree campaigns

After the [duplicate-stop fix](../implementations/rattle/witnesses/duplicate-stop-before.json)
at d430045 the [selection sample](reports/rattle-selection.json) matched
all 208 programs. The [tree sample](reports/rattle-tree.json) matched 96
programs at 0337e9c. Both used varied budgets.

```sh
worker=../implementations/rattle/bazel-bin/worker/worker
python differential.py --seed 7124400308 --cases 16 --vary-budget \
  --family permutation --family subsequence --family dict --family unique \
  --family set --family flatmap --family filter --family discard \
  --family unique-pressure --family repeated-populations --family filter-boundaries \
  --family dict-capacity --family unique-precision --out /tmp/rattle-selection.json --worker "$worker"
python differential.py --seed 12421369109 --cases 24 --vary-budget \
  --family tree --family tree-budgets --family tree-limits --family tree-capacity \
  --out /tmp/rattle-tree.json --worker "$worker"
```

### Follow a Boolean through a tuple

[Boolean streams](boolean_streams.py) uses Hegel to choose the seed,
budget, prefix length, suffix length, grouping and probability. Each
schedule yields four programs. Compare these within the first ten
callbacks, before the runner can copy earlier choices.

| Inserted fields | What must stay the same |
| --- | --- |
| None | The control tuple records each fair choice in order |
| Forced false and true | Erasing the two nodes recovers the control tape |
| One fair Boolean | Removing the last node recovers the control tape |
| One interior probability | The suffix matches the extra fair draw, even at the smallest positive weight |

The validator also reconstructs the nested values from every choice.
A visible schedule is one where skipping a word changes a later field.
The longer comparison uses the same seeds and shapes with budget 24.
It checks exact traces independently because additional fields change
which positions are eligible for copy proposals.

```bash
python -m unittest test_boolean_streams
python boolean_streams.py --seed 1465061 --count 48 --out /tmp/products
python report_matrix.py /tmp/products/boolean-{stream,copy}-{plain,forced,fair,weighted}.json \
  --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/tuple-results.json
```

Use a different seed to generate new programs. Keep the file order shown
above when comparing witness indices. See the [short run](reports/boolean-stream-before.json),
[copy regression](reports/boolean-copy-before.json), [combined comparison](reports/boolean-stream-matrix.json)
and [retested paths](reports/boolean-stream-recheck.json).

### Native Rattle strings and floating point

The [sized campaign](reports/rattle-sized.json) at b425cd8 matched all
160 varied-budget inputs. The [float campaign](reports/rattle-float.json)
at 5f6bf8a matched 216, including the raw binary64 choice and the
width-rounded result. Reproduce from this directory with the native worker.

```sh
worker=../implementations/rattle/bazel-bin/worker/worker
python differential.py --seed 291008746 --cases 16 --vary-budget --family binary --family text --family alphabet --family unicode --family string-boundaries --family unicode-seams --family byte-lengths --family character-filters --family byte-plateau --family alphabet-order --out /tmp/rattle-sized.json --worker "$worker"
python differential.py --seed 661273109 --cases 24 --vary-budget --family float32 --family float64 --family float-bounds --family float-adjacent --family float-subnormal --family float-fraction --family float-extremes --family float-zero --family float-normal-seam --out /tmp/rattle-float.json --worker "$worker"
```

After e6c1e18 the native Rattle path also matched all 192 shared
budget-24 Boolean copy programs and the 256 fresh boundary programs.
Before the correction 48 copy inputs differed. The regression in
`forced_and_fair_share_the_copy_group` reduces this to two forced
false flags followed by a fair flag at seed 4 and budget 11. The last
flag in the eleventh draw should be false.

The [rounding](reports/rattle-float-rounding.json) and
[changed bounds](reports/rattle-float-bounds.json) reports preserve
separate revision metadata for the native run. Each probe checks the
exact replay and requires rejection under new bounds.

```sh
python float_rounding.py --worker rattle "$worker" --out /tmp/rattle-rounding.json
python float_bounds.py --worker rattle "$worker" --out /tmp/rattle-bounds.json
```

### Native Rattle networks and wider integers

At 2487399 the [varied-budget comparison](reports/rattle-addresses.json)
matched all 192 inputs. These include address and UUID draws, unsigned
bounds, adjacent large list elements and dependent interval changes.
The native verifier matched all 739 generation cases and 198 failure
replays in 13 files. The six-per-family sample matched 935 requests
across 155 complete families, with 85 unsupported and no differences.

```sh
python differential.py --seed 822560914 --cases 16 --vary-budget --family unsigned64 --family ipv4 --family ipv6 --family uuid --family dependent-unsigned --family ipv4-boundaries --family dependent-span --family integer-upper-seam --family list-precision --family signed-wide-tail --family dependent-pool --family integer-seam --out /tmp/rattle-addresses.json --worker ../implementations/rattle/bazel-bin/worker/worker
```

### Which choices can be copied together?

[Boolean blocks](boolean_blocks.py) changes the grouping of a tape while
keeping every probability, seed and budget fixed. Hegel chooses two or
three repeated blocks of two to four fields. Each starts with a fair draw
or an explicit weight of one half. Later fields can differ, including
forced endpoints. These labels determine which subtrees may be copied
as a whole.

* **Flat** uses one tuple containing every field in order.
* **Grouped** wraps each block in a tuple.
* **Nested** also wraps the tail of every block in its own tuple.

The first ten tapes must agree across shapes. At each shape, separate
runs with budgets ten and eleven must agree with the corresponding
prefixes of a longer run. The oracle reconstructs every callback's nested
value from the flat choices and checks the forced fields. Each saved
`first_difference_from_flat` is a one-based callback number. A null value
means grouping made no observable difference on that schedule.

From this directory, compare the same endpoint programs and fresh runs
against a built worker. The example uses Lira.

```bash
python -m unittest test_boolean_blocks
python boolean_blocks.py --seed 1465921 --count 32 --out /tmp/blocks
python boolean_blocks.py --seed 1466022 --count 16 --long --out /tmp/blocks
python report_matrix.py /tmp/blocks/boolean-{block,long}-{flat,grouped,nested}.json \
  --worker lira ../implementations/lira/build/worker --out /tmp/blocks/lira.json
```

The [initial block report](reports/boolean-block-matrix.json) covers 35
paths. The [recheck](reports/boolean-block-recheck.json) covers seven
repairs and the seven newly supported paths. To repeat it, pass
`reports/boolean-{stream,copy}-{plain,forced,fair,weighted}.json` before
`reports/boolean-block-{flat,grouped,nested}.json`. Keep the
[long runs](reports/boolean-long-matrix.json) separate so a worker cannot
earn credit for rechecking the same inputs.

### Rattle catalog recheck

The native worker at 0a7a6454 uses checked multi-byte operations, match
scanning, token encoding, checksum and pass ordering. See the
[proof scope](../implementations/rattle/MAINTENANCE.md#multi-byte-divisibility)
for the models, negative controls and remaining assumptions. The [matrix](reports/matrix.json)
matched 1,020 requests. The [supplemental run](reports/rattle-supplemental.json)
matched 962 requests from 13 schedules, including translated dependent
intervals, long tapes, open floats and branch blocks. These do not add
ranked families.

| Seed | Inputs per family | Histories matched | Failures replayed |
| --- | ---: | ---: | ---: |
| [609123481](reports/rattle-sweep-609123481.json) | 16 | 2,720 | 942 |
| [274517005](reports/rattle-sweep-274517005.json) | 32 | 5,440 | 1,936 |
| [4918637](reports/rattle-sweep-4918637.json) | 32 | 5,440 | 1,912 |
| [915900493](reports/rattle-sweep-915900493.json) | 64 | 10,880 | 3,864 |
| **Total** | **144** | **24,480** | **8,654** |

Each campaign uses hegeltest 0.6.1 and libhegel 0.53.8. Replays run
in a second worker and must recover the final event and exact blob.
Counts are requests, which can repeat across seeds. Reproduce the
four rows from this directory with the native binary.

```sh
worker=../implementations/rattle/bazel-bin/worker/worker
for run in 609123481:16 274517005:32 4918637:32 915900493:64; do
  python ../implementations/rattle/check_campaign.py --worker "$worker" \
    --seed "${run%:*}" --count "${run#*:}" --out "/tmp/rattle-sweep-${run%:*}.json"
done
```

#### Earlier catalog measurements

With the native worker at a80675d and hegeltest 0.6.1 / libhegel 0.53.8,
the [shared sample](reports/matrix.json) matched all 1,020 inputs. Four
separate campaigns exercised every family, including the experimental
ones. Each starts another worker for replay, sends the oracle blob and
requires both the exact final event and the same encoded blob.

| Seed | Inputs per family | Histories matched | Failures replayed |
| --- | ---: | ---: | ---: |
| [607019554](reports/rattle-catalog.json) | 16 | 2,720 | 936 |
| [795610342](reports/rattle-catalog-extra.json) | 24 | 4,080 | 1,406 |
| [1013621233](reports/rattle-catalog-tail.json) | 32 | 5,440 | 1,926 |
| [387713849](reports/rattle-catalog-48.json) | 48 | 8,160 | 2,862 |
| **Total** | **120** | **20,400** | **7,130** |

The first three reports are identical to the 5fe2e39 measurements.
The first two also match cb9d0cd. The
[initial third run](reports/rattle-catalog-before.json) at b73a1aa
found one different proposal at index 238 in `sum-window`. The
[reduced case](../implementations/rattle/witnesses/sum-window-before.json)
reproduced natively at index 170. The correction at d7e92b5 passed this
reduction and 384 further varied-budget replays across `sum-window`,
`sum-required-four` and `sum-span` at seed 1187158.

Counts describe requests. Different campaigns can generate the same
program. To reproduce with the pinned dependencies from this directory,
build the [native worker](../implementations/rattle/MAINTENANCE.md#native-build-to-reproduce)
and run the following commands.

```sh
worker=../implementations/rattle/bazel-bin/worker/worker
python ../implementations/rattle/check_campaign.py --worker "$worker" --seed 607019554 --count 16 --out /tmp/rattle-catalog.json
python ../implementations/rattle/check_campaign.py --worker "$worker" --seed 795610342 --count 24 --out /tmp/rattle-catalog-extra.json
python ../implementations/rattle/check_campaign.py --worker "$worker" --seed 1013621233 --count 32 --out /tmp/rattle-catalog-tail.json
python ../implementations/rattle/check_campaign.py --worker "$worker" --seed 387713849 --count 48 --out /tmp/rattle-catalog-48.json
python differential.py --replay ../implementations/rattle/witnesses/sum-window-before.json --worker "$worker"
```

The [supplemental comparison](reports/rattle-branch-float.json) at
a80675d matched 418 branch histories and 256 floating histories.
The [branch recheck](reports/rattle-branch-blocks.json) at 5be0104
isolates the compression fix. The [earlier discrepancy](../implementations/rattle/witnesses/branch-block-before.json)
shows the exact wire difference even when inflation gives identical
choices. These eight reports run separately in native CI and add no
ranked families.

```sh
python report_matrix.py reports/float-open-{closed,lower,upper,both}.json \
  reports/{branch-blocks-before,branch-blocks,branch-probe,branch-blocks-shrink}.json \
  --worker rattle "$worker" --out /tmp/rattle-branch-float.json
```

The [large integer campaign](reports/rattle-large.json) at a32b253
matched 216 programs. The [wide child reducer campaign](reports/rattle-siblings.json)
at cb9d0cd matched another 192. Integer origins and restored proposals
retain all bytes while the reducer searches over bounded distances.
Child ordering follows tape ownership even when callback order is reversed.

```sh
python differential.py --seed 197412064 --cases 24 --vary-budget --family integer-i128-seam --family i128-failure --family signed-cardinality --family bigint --family clone-cancellation --family wide-offset-failure --family replay-block-width --family replay-block-pattern --family wide-residue --out /tmp/rattle-large.json --worker "$worker"
python differential.py --seed 311279817 --cases 32 --vary-budget --family clone-pair-wide --family clone-pair-primitive --family clone-offset-window --family clone-sibling-offsets --family clone-unsigned-seam --family clone-sibling-seams --out /tmp/rattle-siblings.json --worker "$worker"
```

### What happens when a copied integer does not fit?

[Mixed blocks](mixed_blocks.py) gives two pairs different integer ranges.
With seed 1, each pair begins with a fair Boolean. The first number must
lie in 33–36 and the second in 65–68. The tenth case draws
`[[false, 35], [true, 68]]`. On case eleven, the first pair replaces
the second. The number 35 cannot be reused. The reference picks 66,
one step from the simplest legal choice. Moving the destination to
−68 through −65 produces −66. A clamp would give 65 or −65.

Hegel varies the seed, budget, bounds and probability together. The four
layouts share each schedule. Positive and negative destinations contain
the same number of values and no interior landmarks. Fresh random draws
through case ten must have the same offset from each lower endpoint.
Reversing each pair puts incompatible bounds first, guarding the copy.
Nesting adds another flag and another place to copy a group. Every layout
is compared with the full reference trace. Only the paired sign check
makes a separate prediction about a changed offset on case eleven.

Run from this directory with the oracle environment active. The second
command writes all four layouts. To reproduce the second sample use
seed 1467109 and count 16 in a separate directory.

```bash
python -m unittest test_mixed_blocks
python mixed_blocks.py --seed 1467011 --count 32 --out /tmp/mixed
python report_matrix.py /tmp/mixed/mixed-block-{positive,negative,reversed,nested}.json \
  --worker dart 'dart ../implementations/dart/worker.dart' --out /tmp/mixed/dart.json
```

The [first 35 paths](reports/mixed-block-matrix.json) and
[seven more](reports/mixed-block-new.json) split the first comparison.
The [second comparison](reports/mixed-next-matrix.json) uses fresh inputs.
The tests regenerate both sets and reject replacing the unit step by a clamp.

### Supplemental Rattle comparisons

At b73a1aa the native worker matched the [Boolean stream and block](reports/boolean-rattle.json)
inputs and both [initial](reports/mixed-block-rattle.json) and
[fresh](reports/mixed-next-rattle.json) mixed layouts. The website checks
the ordered inputs against the historical samples before showing the
Rattle rows. These supplemental tables do not affect the ranked sample.

```bash
worker=../implementations/rattle/bazel-bin/worker/worker
python report_matrix.py reports/boolean-{stream,copy}-{plain,forced,fair,weighted}.json \
  reports/boolean-{block,long}-{flat,grouped,nested}.json --worker rattle "$worker" --out /tmp/boolean-rattle.json
for group in block next; do
  python report_matrix.py reports/mixed-"$group"-{positive,negative,reversed,nested}.json \
    --worker rattle "$worker" --out "/tmp/mixed-$group-rattle.json"
done
```

The first native V1 decoder pass at cc4340b differed on 570 of 584
inputs. The single Boolean tape `AAEAAAABAg==` uses byte 2 for true.
The decoder also rejected valid first streams with trailing bytes.
After 04fbb5e all 584 matched. The [worker notes](../implementations/rattle/MAINTENANCE.md#v1-boolean-replay)
give the remaining suffix limit. This command regenerates the inputs.

```sh
python decoder_campaign.py --seed 5611006 --cases 16 --worker "$worker"
python integer_decoder.py --seed 5611006 --cases 16 --worker "$worker"
python mixed_campaign.py --seed 5611006 --cases 16 --worker "$worker"
```

The native [address comparison](reports/rattle-address-law.json)
at 5fe2e39 matched 288 histories across the nine UUID, network, family
selector and primitive controls added on master. Reproduce from this
directory with the same worker.

```bash
python report_matrix.py reports/address-law-{pair,plain,version,nullable,gate,network,interval,mixed,family}.json \
  --worker rattle "$worker" --out /tmp/rattle-address-law.json
```

### Which address choices survive a change of representation?

[Address laws](address_laws.py) runs nine programs with the same seed and
budget. A UUID and a tuple both draw two unsigned 64-bit words. The first
ten tapes agree, then the tuple may copy an individual word. Changing the
UUID version must change only the formatted bits. The nullable UUID starts
with a Boolean at probability 0.1 and consumes no words on a nil result.
An IPv4 prefix draws from its full inclusive integer interval. A mixed IP
address begins with a family selector drawn from zero through one.

The oracle reconstructs the callback from the raw choices. A second check
compares corresponding tapes and applies the UUID masks independently.
The tests perturb choice metadata and the formatted version. All 33
schedules that reached case eleven exposed a tuple copy at that case.

From this directory, use the pinned Python environment and a Dart SDK.

```bash
python -m unittest test_address_laws test_addresses
python address_laws.py --seed 1468201 --count 32 --out /tmp/addresses-first
python address_laws.py --seed 1468307 --count 16 --out /tmp/addresses-next
python report_matrix.py /tmp/addresses-first/address-law-*.json \
  --worker dart 'dart ../implementations/dart/worker.dart' --out /tmp/dart-addresses.json
```

To compare both saved batches in their original order, use
`reports/address-{law,next}-{pair,plain,version,nullable,gate,network,interval,mixed,family}.json`.
The [first comparison](reports/address-controls.json) retains the original
V failures. The [fresh controls](reports/address-new-controls.json) cover
the other 30 paths. The [combined recheck](reports/address-controls-recheck.json)
covers V and five more paths. [Rattle](reports/rattle-address-law.json)
ran only the first batch. The [Blood replay check](reports/blood-addresses-replay.json)
uses [192 different inputs](reports/blood-addresses-fresh.json).

### When do open float bounds change the tape?

Take two steps above 1 in binary32. If you exclude both ends, just one
value fits. [Run this example in Dart](../implementations/dart/examples/interval.dart).
Now move each bound one step inward and include it. The property should
get the same value and the recording should describe the same domain.

[The interval law](float_open.py) compares all four ways to spell the
interval. Set `lo_open` or `hi_open` to exclude that endpoint. Each step
uses the requested width. Excluding the largest subnormal can also
change the smallest nonzero magnitude in the choice metadata. Comparing
only the callback misses that change.

From this directory with the oracle environment active and Dart on PATH,
generate the two sets of schedules and compare a native worker.

```bash
out=$(mktemp -d)
python float_open.py --seed 1469123 --count 64 --out "$out"
python float_open.py --seed 1469217 --count 48 --edges --out "$out"
python float_nan.py "$out/float-nan-payloads.json"
inputs=("$out"/float-{open,edge}-{closed,lower,upper,both}.json)
worker=(--worker dart 'dart ../implementations/dart/worker.dart')
python report_matrix.py "${inputs[@]}" "${worker[@]}" --out "$out/generation.json"
python address_replay.py "$out/float-nan-payloads.json" "${inputs[@]}" \
  "${worker[@]}" --out "$out/replay.json"
python float_bounds.py "${worker[@]}" --out "$out/bounds.json"
python float_rounding.py "${worker[@]}" --out "$out/rounding.json"
```

The first comparison checks full generation histories. Replay takes one
unshrunk failure per input, checks both tape envelopes and removes the
required choice. The last two commands inject specific patterns and
repeat with a domain that excludes the choice. In their reports, an empty
object for a worker means every probe passed.

Why check NaNs separately? Two NaNs can look identical when printed.
[The seed search](float_nan.py) retains all 39 one-draw NaN seeds below
2048 and tests each at both widths. Seed 84 exposed a lost payload in
Clever. Compare the [original values](reports/float-nan-before.json)
with the [corrected run](reports/float-nan-recheck.json).

### Can a recorded number round into an interval it falls outside?

Yes. At width 32, the next value above 1 is `1.0000001192092896`.
The binary64 choice immediately below it rounds up to that same number.
Set `lo_open` on a lower bound of 1 and try replaying each choice.
The first allowed number still works. The number immediately below it
must fail before rounding.

```bash
python float_open_replay.py --worker dart 'dart ../implementations/dart/worker.dart' \
  --out /tmp/changed-float-domain.json
python -m unittest test_float_open.OpenFloats.test_open_bound_replay
```

[The 72 probes](reports/float-open-change.json) exercise both bounds,
signs and widths around the smallest subnormal, the smallest normal
and 1. Each first requires a successful replay and then a rejection.
Twelve pairs distinguish checking the raw value from checking its
projection. The tests also simulate a worker that rejects everything.
[Rattle's compatibility run](reports/float-open-change-compat.json)
uses `../implementations/rattle/compat-worker.sh` and skips contracts.

### When can the third integer have only one possible value?

[Choose a meeting time in Dart](../implementations/dart/examples/between.dart).
The first two draws set the bounds for the third. At seed
`15755400384261513943` with endpoints in −100 through 94, the tenth case
is `[16, -4, -3]`. The next case is `[16, 16, 16]`. Check the bounds on the
last choice. Reusing the old interval would still allow the value 16.

[The schedule check](dependent_schedule.py) selects an observed collapse
from each of six generated families. It compares full traces across
budgets and treats a one-case run separately. The collapse is observable.
The trace alone cannot tell us whether copying or chance produced it.

```bash
python dependent_schedule.py /tmp/dependent-schedule.json
python -m unittest test_dependent_schedule
python report_matrix.py reports/dependent-meetings.json reports/whole-word-intervals.json \
  /tmp/dependent-schedule.json --worker dart 'dart ../implementations/dart/worker.dart' \
  --out /tmp/meeting-recheck.json
```

### Reproduce the Fortran rounding difference

The [reduction](reports/fortran-rounding.json) keeps the interval but
changes the seed and reduces the budget to one. The control below replaces
the native exponential calculation with the system function in a temporary
copy. On x86-64 Linux with GNU Fortran 14.2 this reproduced both differences.
Other math libraries may round differently.

```bash
control=$(mktemp -d)
cp ../implementations/fortran/{Makefile,*.f90} "$control"
patch -d "$control" -p1 < fortran-system-expm1.patch
make -C "$control"
make -C ../implementations/fortran
python report_matrix.py reports/fortran-rounding.json \
  --worker system "$control/build/worker" \
  --worker fortran ../implementations/fortran/build/worker --out "$control/comparison.json"
```

### Do large integers keep their positions when you move the bounds?

[Run the Dart example](../implementations/dart/examples/offsets.dart). Start the
same 257-value interval at 2²⁰⁰ and at 2⁵⁰⁰. At seed 688 the first four
offsets in a 12-case run are 0, 132, 105 and 50.

[The translation law](translated_integers.py) keeps the sign, width, seed
and budget fixed. Every endpoint is farther from zero than 2¹²⁸. This
keeps the intervals on the arbitrary-precision sampling path, outside
the preferred small integers and powers of two. Translating an interval
across zero or into signed 128-bit range need not preserve the offsets.

Run both schedules in Bash from this directory with the pinned Python
oracle and Dart on PATH.

```bash
out=$(mktemp -d)
python translated_integers.py --seed 1471009 --count 40 --out "$out"
python translated_integers.py --seed 1471013 --count 96 --out "$out/next"
for file in "$out"/next/translate-*.json; do
  cp "$file" "$out/shift-${file##*/translate-}"
done
python report_matrix.py "$out"/{translate,shift}-{integer,dependent}-{near,far}.json \
  --worker dart 'dart ../implementations/dart/worker.dart' --out "$out/results.json"
python -m unittest test_translated_integers
```

Each schedule has four histories, one scalar and one dependent program
at each distance. A dependent program draws two endpoints and then an
integer between them. The tests mutate the recorded interval separately
from the chosen offsets. A legal draw can still be a wrong draw.

The [additional Zig probes](reports/zig-extra.json) use a separate
deterministic grid of 60 dependent programs, including intervals crossing
zero through 2⁴⁰⁹⁶. Their comparison keeps the [development build](reports/zig-extra-matrix.json)
separate from [eight other implementations](reports/translated-crossing.json).
See also the [unmodified binding checks](../baselines/README.md#compare-the-same-positions-in-very-large-intervals).

### Replay a wide integer after editing a property

Imagine raising an alarm threshold. Yesterday’s reading is still legal, even
if it no longer triggers the alarm. Now raise the minimum legal reading past
that value. Replay must stop before the callback. Try the
[Dart example](../implementations/dart/examples/README.md#replay-one-integer-after-changing-the-property)
to see the difference between a recorded choice and a verdict.

From this directory, with the pinned oracle and Dart on PATH, run

```sh
python wide_replay.py --worker dart 'dart ../implementations/dart/worker.dart' --out /tmp/dart-wide.json
python scalar_matrix.py --seed 1452225 --cases 16 --worker dart 'dart ../implementations/dart/worker.dart' --out /tmp/dart-scalar.json
python -m unittest test_wide_replay
```

The wide test takes only the program and seed from each of the 40 near and
40 far single-integer translation examples. It sets the failure threshold to
the lower bound and generates one failure without shrinking. For each new
recording it checks five ways to reproduce, two changes that should pass and
three invalid inputs. The Python frontend raises `DidNotReproduce` for both
changed predicates and incompatible bounds. We independently require a passing
event for the former and an error without an event for the latter. Truncation
raises `InvalidArgument` in Python. If the original fails to replay, invalid
inputs stay untested so blanket rejection earns no credit.

Read `workers.dart.groups` for the breakdown. A first discrepancy at index 41
comes from far example 1, counting from zero. The separate scalar test covers
smaller values, repaired predicates and malformed recordings.

### Validate a choice the callback no longer reads

From `properties/`, after [building the Pascal worker](../implementations/pascal/MAINTENANCE.md#build-and-check), run

```sh
python wide_replay.py --suffix --worker pascal ../implementations/pascal/build/worker --out /tmp/pascal-tail.json
```

Each history begins with an unchanged recording. We then add a second
choice containing a nested list. The last field stores two raw code points,
including a surrogate. The decoder should check the length even when the
property never asks for the field. We remove the last byte and then change
only the outer count. The same incomplete bytes switch from a declared
choice (invalid) to trailing data (ignored). Both envelopes must agree.

The six mutations and original control form a separate subset. Its result
does not add points to the original ten checks. Both subsets compare the
returned recording with the single consumed choice.

### Check the end of a compressed recording

After [building the Ada worker](../implementations/ada/MAINTENANCE.md#build-and-check),
run from `properties/`

```sh
python wide_replay.py --streams --worker ada ../implementations/ada/build/worker --out /tmp/ada-streams.json
python -m unittest test_wide_replay
```

The control always uses a zlib envelope. Append a byte, then separately
append a compressed recording of zero. Neither edit should change the first
reading. Delete the last byte of the original checksum or flip one bit and
the reference raises `InvalidArgument`. A worker must return an error
without an event. These two rejection checks stay untested if the compressed
control fails. The other two subsets use the default mode and `--suffix`.
Keep the three scores separate because the controls overlap.

### Flip the legacy integer tag

Build the [Fortran worker](../implementations/fortran/examples/README.md#read-the-same-byte-two-ways)
with `make -C implementations/fortran test` from the repository root. Then
run from `properties/`

```sh
python legacy_sign.py --worker fortran ../implementations/fortran/build/worker --out /tmp/fortran-sign.json
python -m unittest test_legacy_sign
```

Hegel generates 32 words and compression flags at seed 1473001. For each of
8, 16, 32, 64 and 128 bits, set the high bit and keep the remaining low
bits. Include the minimum signed and maximum unsigned patterns explicitly.
Deduplicate by width, bytes and compression before trying both tags.
Each signed and unsigned pair must differ by exactly two to the power of
the width. Both members must return the minimal signed V1 encoding.

Each report stores the decimal word, tag, width and compression flag.
Pass one example to `legacy_sign.probes` to regenerate its five requests.
The two invalid requests stay untested if the legacy control fails.
The first comparison on b5da38d used the original 12-word schedule
before deduplication. The expanded run retains all its distinct cases.

### Validate an unused legacy integer

After `make -C implementations/cobol test`, run from `properties/`

```sh
python legacy_sign.py --suffix --worker cobol ../implementations/cobol/build/worker --out /tmp/cobol-tail.json
python legacy_sign.py --worker cobol ../implementations/cobol/build/worker --out /tmp/cobol-sign.json
python -m unittest test_legacy_sign
```

For each of the same 274 schedules, replay a legacy integer and append
a second record with the opposite sign tag. The callback reads only the
first choice. A valid second record leaves the output unchanged. Remove
its final byte or give it width tag 11 and the decoder must reject the
recording. Changing just the count to one puts that invalid tag beyond
the declared list, so the first value should replay again. These tests
share the single-record control with the signedness subset. Their scores
stay separate.

### Check the type of the next choice

After [building Lira](../implementations/lira/examples/README.md#run-the-example),
run from `properties/`

```sh
python choice_kind.py --worker lira ../implementations/lira/build/worker --out /tmp/lira-kind.json
python choice_kind.py --envelope raw --worker lira ../implementations/lira/build/worker --out /tmp/lira-raw.json
python -m unittest test_choice_kind
```

Try `--envelope compressed` for the other half. In each case the property
asks for one integer. Put a Boolean, float, byte sequence, string or clone
after that integer. The original failure must reproduce and return only
the consumed integer. Swap the order or omit the integer and replay must
reject the recording before the callback. This distinguishes checking
the next record from scanning the tape for a later match.

The reference raises `DidNotReproduce` for an incompatible choice.
An implementation that cannot replay the integer control receives no
credit for rejecting the other type. The control overlaps the scalar
suite, so this comparison stays separate from the ranked sample.

## Does a copied number keep its formula?

Run the [mapped tuple check](mapped_products.py) from this directory.
Each schedule keeps the seed, budget and tuple layout fixed. Start with
plain integers, wrap two in identity maps, give them different formulas,
then replace those formulas with constants. The last three runs must
produce identical raw choices. Compare the plain run separately because
adding the wrapper can change the structure available for copying.

```sh
python mapped_products.py --out /tmp/maps
python mapped_products.py --seed 1473077 --count 16 --prefix mapped-fresh --out /tmp/maps
python report_matrix.py /tmp/maps/mapped-{first,fresh}-*.json \
  --worker lira ../implementations/lira/build/worker --out /tmp/lira-maps.json
python -m unittest test_mapped_products
```

Build the [Lira worker](../implementations/lira/README.md) first or
substitute your own. Pass just one file to isolate a variant. For example,
`mapped-first-constant.json` tests whether a worker still records a choice
whose value cannot affect the callback. The regression test regenerates
both samples and checks the worked example on callback 11.

## Replay a shrunk pair under different formulas

[The replay check](mapped_replay.py) generates flat and nested pairs with
positive and negative scales. The reference shrinks each failing pair.
We check its raw minimum independently and hash the full callback history,
including unreported confirmations. Each worker receives the recording
and a new program. Tuple bounds are JSON arrays compared lexicographically.
An empty lower bound includes every tuple.

```sh
python mapped_replay.py --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --worker dart 'dart ../implementations/dart/worker.dart' --out /tmp/pairs.json
python -m unittest test_mapped_replay
```

A pass requires a complete final event with the new values and the original
raw tape. A short recording must fail to decode or exhaust before completing
the callback. That rejection counts only after the complete recording works.
A worker returns a single event. The public Python runner separately checks
the four-attempt replay limit.

## Shrink a pair before replaying it

Run `python pair_shrink.py --out /tmp/pair-shrink.json` to compare both
native Python paths and the isolated original wheel with the pinned
reference. Run `python -m unittest test_pair_shrink` to verify saved
histories, negative controls and the off-grid threshold.

The [generator](pair_shrink.py) varies the two formulas independently,
leaves one field plain or nests it, and chooses bounds, seed and budget
together. Reachable thresholds use the first nonzero step of the second
field. This deliberately tests failures the shrinker can reach. The
separate seed 42 test moves the threshold between two odd prices and
checks exactly which candidates the shrinker misses.

The harness compares all callbacks and final results before hashing the
reference trace. Every native failure has to replay its own blob twice,
first under the original predicate and then with the first threshold
raised above the saved price. The original wheel is a same-input baseline
for generation and shrinking. It uses the same engine as the oracle.

## Swap unequal fields and replay with tighter bounds

The [unequal pair campaign](unequal_pairs.py) reuses the signed pair
generator. Both domains start at zero. The second upper bound alternates
between one third of the first, rounded down, and three times the first.
The two schedules use seeds 1473601 and 1473727. Identical requests count
once. Run from this directory with Dart on the path.

```sh
python unequal_pairs.py --dart "$(command -v dart)" --out /tmp/unequal-pairs.json
python -m unittest test_unequal_pairs
```

The Python engine and public frontend must match the reference history
including interrupted draws and cached outcomes. The unmodified wheel
runs the same programs in isolation. Dart participates in replay only.
Compare the exact recording and event under the original predicate, a
passing threshold and two singleton domains. Exclude each quantity in turn
and require refusal. Programs without failures have no replay score.

CI regenerates the reference and Python results, checks the Dart report
and exercises the replay edits against the reference on four witnesses.
Use the command above to rerun Dart locally.

## Compare the bytes returned after replay

Run from this directory. Add more worker IDs and commands after the first
`--worker` argument to compare other implementations on the same inputs.

```sh
python recording_widths.py --worker python 'python -S ../implementations/python/worker.py' --out /tmp/widths.json
python recording_widths.py --distances --worker dart 'dart ../implementations/dart/worker.dart' --out /tmp/distances.json
python -m unittest test_recording_widths
```

[The generator](recording_widths.py) reuses the 375 distinct singleton
integers in the earlier short, long and reduced tape samples. It adds 65
boundary cases and two Hegel campaigns with seeds 1474319 and 1474481.
When two inputs describe the same integer, keep the first. Replaying a
fixed recording does not use the generation seed.

For each integer the harness derives its minimal signed width, checks
the reference payload and replays the opposite encoding with the
reference. It sends both forms to each worker. Compare the final callback,
then the decoded choices and finally the Base64 string. A single result
per integer records the most serious difference across the two attempts.
An error takes precedence over a wrong event or payload, which takes
precedence over a difference confined to the envelope.

The separate distance checks repeat a 15-byte marker across a gap. They
exercise the DEFLATE distance codes immediately below and above 385,
513 and 769 bytes and a 999-byte distance in a 1,024-byte body.

### Decimal length and signed width

Run `python recording_widths.py --decimal --worker clever ../implementations/clever/worker --out /tmp/decimal.json`
after building the [Clever worker](../implementations/clever/README.md).
For each exponent in 1022, 1023, 1024 and 2441, replay both signs of
10 raised to that exponent and of its predecessor. These 16 inputs
separate the cost of a sign in decimal from the signed binary width.
The last four fill a 1,024-byte body. The
[previous Clever run](reports/recording-widths-decimal-before.json)
and [cross-language run](reports/recording-widths-decimal.json)
share a digest. Score this subset separately from the 597 width checks.

### Odin limb boundaries

The decimal run exposed a partial-byte read on a 63-bit limb boundary.
Check both endpoints of signed ranges at each boundary and one bit to
either side. This is a separate stress test of the repaired writer.
Run from `properties` after building the [Odin checker](../implementations/odin/README.md).

```sh
python - <<'PY'
from recording_widths import measure, probes, summary

def signs():
    for limbs in range(3, 129):
        for shift in (-1, 0, 1):
            n = limbs * 63 + shift
            for x in (-(1 << n), (1 << n) - 1):
                program = dict(kind='integer', lo=x, hi=x, fail_at=x)
                yield 'limbs', dict(program=program, budget=1, seed=0)

rows = list(probes(signs()))
print(summary(rows))
result = measure('../implementations/odin/build/check', rows)['limbs']
assert result['exact'] == 756, result
PY
```

Odin at `a7d4f5f` matched all 756. The sample digest was
`1493b99abf36c7e8af72129922010a1246cce6c74e2bf861782ffd90d2c8138f`.
The subset includes widths already tested elsewhere. It adds no ranked points.

### Signed distance and sign extension

From this directory run the subset against a built worker.

```sh
python recording_widths.py --signed-distances --worker nim ../implementations/nim/build/worker --out /tmp/signs.json
```

[The law](recording_widths.py) repeats a 14-byte marker at distances
256, 257, 384, 385, 512, 513, 768, 769 and 999. For each distance, use
both 7f and 80 as the high byte, then also replay the bitwise complement
of each integer. Increasing the high byte past 7f adds a sign byte. That
byte matches the first byte after the earlier marker, extending the copy
from 14 to 15 bytes. The [CI test](test_recording_widths.py) checks the
actual copy length and distance in the Python encoder, checks its output
byte for byte against Rust, and independently checks the sign bytes and
complement relation. [Try a sparse marker in Nim](../implementations/nim/examples/README.md#why-does-the-sign-need-its-own-byte).

The [original 42 paths](reports/recording-widths-signed-before.json)
and [ten rechecks](reports/recording-widths-extended-signed-distances.json)
use the same 36 cases. Each worker must read both raw and compressed forms.
These cases are disjoint from the 597 width and seven distance cases.
The reports remain supplemental and do not contribute to the ranking.

### When compression breaks even

Run the complete single-integer comparison from `properties`. Replace
`--suite` with `--compression-edges` to run only the 40 size comparisons.

```sh
python recording_widths.py --suite --worker pascal ../implementations/pascal/build/worker --out /tmp/pascal-replay.json
python -m unittest test_recording_widths
```

For a 47-byte body, increase the number of low zero bytes from five to
nine. Fill the remaining space with successive bytes of a fixed arithmetic
sequence and keep the high byte equal to one. The compressed size goes
from 49 to 45 bytes. Seven zeros give a tie and eight save a byte. The
writer keeps the raw form on a tie. Invert the integer and repeat, then
try 48, 64 and 301 bytes to exercise dynamic code tables. The
[negative control](test_recording_widths.py) deliberately saves a
compressed tie. Its callback and choices match, but exact replay fails.

The [combined run](reports/recording-widths-suite.json) uses one process
per path. It replays the 597 width cases, seven long matches, 16 decimal
boundaries, 36 paired sign and distance cases, and 40 compression decisions.
Each of the 696 distinct integers appears twice, once in each input form.
CI checks the ordered sample digest, every subset total and both Python
implementations on the width cases. It reruns the combined sample on the
Python engine. See the [earlier edge results](reports/recording-widths-edges-before.json)
for the six workers that previously always wrote raw recordings.

To repeat the separate generated check on a built worker, use this command.
It intentionally keeps one input also present in the combined sample.
The other 63 are new. The check has no effect on rankings.

```sh
python - <<'PY'
from recording_widths import generated, measure, probes
rows = list(probes(('holdout', case) for case in generated(719391472, 64)))
result = measure('../implementations/lira/build/worker', rows)['holdout']
assert result['exact'] == 64, result
PY
```

### Replay after raising the threshold

Use `--raised-edges` in place of `--suite` to reuse the 40 compression
boundary inputs under a different predicate. For each singleton value
`x`, change `fail_at` from `x` to `x + 1`. Both encodings must give
`DidNotReproduce` on the pinned reference. The worker protocol also
requires one passing callback with the original choices and the same
canonical recording. The [raised results](reports/recording-widths-raised.json)
measure this additional behavior separately from the distinct input count.

### Replay a shorter shopping list

Suppose a recording holds prices `[2, 3, 7]`. A property that reads two prices
and fails at a sum of five should return a failure recording of `[2, 3]`.
A Boolean in the third slot is harmless until a property tries to read it
as an integer. An empty list consumes no choices.

From `properties/` with the pinned oracle installed, start with one worker.

```sh
python -m unittest test_list_prefix
python list_prefix.py --worker prolog ../implementations/prolog/worker.sh --out /tmp/main.json
python list_prefix.py --fresh --worker prolog ../implementations/prolog/worker.sh --out /tmp/fresh.json
python long_list_recording.py --worker prolog ../implementations/prolog/worker.sh --out /tmp/signed.json
```

Repeat `--worker NAME COMMAND` to compare more paths. Check the group counts
in each report. An unsupported full replay leaves the negative controls
untested for that input form. The reference replay exposes a failure or
a failure to reproduce. The worker protocol also requires a passing callback
when the predicate changes. A separate reference run writes the consumed
choices as singleton integers so we can check the returned bytes independently.
The signed example checks a single 64-item recording and distinguishes
a changed callback from different compression of identical choices.

### Replay signed lists across a compression boundary

A reader can recover the right numbers and still produce a different recording.
To isolate that distinction, [signed_lists.py](signed_lists.py) checks the
callback first, then the uncompressed choices, then the exact bytes.
Run a single witness or all 171 requests from this directory.

```sh
worker='../implementations/sbcl/worker.sh'
python signed_lists.py --worker sbcl "$worker" --group reduced --change raised --out /tmp/reduced.json
python signed_lists.py --worker sbcl "$worker" --out /tmp/signed.json
python signed_lists.py --worker sbcl "$worker" --seed 8423129 --out /tmp/alternate.json
```

Choose a group with `--group`.

| Group | What it tests |
| --- | --- |
| `original` | The 64 integer choices from seed 713414. |
| `reduced` | Keep 31 choices after deleting contiguous chunks of 16, 8, 4, 2 and 1 while retaining the header discrepancy. |
| `delete` | Remove each of those 31 choices in turn. This checks local minimality under single deletions. |
| `generated` | Hegel chooses the signed width, list length and values together. Widths range from 8 to 32 bits and lengths from 16 to 96. |

Each list runs three ways. With `--change saved`, the sum equals the failure
threshold. With `raised`, the threshold increases by one so the check passes.
With `suffix`, append an unread zero to the raw recording and keep the
original threshold. All three should return the same canonical bytes.
The reference replay checks the verdict and failing draws. An independent
sum and choice model supplies the expected callback, and the pinned writer
encodes the consumed values.

A report's `first` indices refer to its zero-based `examples` array.
For example, index 43 of the [default run](reports/signed-lists.json)
uses nine-bit integers. A `replay:envelope` difference means the callback
and decoded choices matched. A `replay:error` means the worker refused
the request. Check these categories even when the command exits successfully.

### Replay a different number of signed readings

Run the signed comparison from `properties/` with the pinned reference environment.
Each worker starts once and processes the old and new checks in order.

```sh
python signed_battery.py --worker blood ../implementations/blood/worker --out /tmp/battery.json
python signed_prefix.py --worker blood ../implementations/blood/worker --out /tmp/prefix.json
python -m unittest test_list_prefix
```

The [combined runner](signed_battery.py) starts with the exact 64-item failure,
including its original threshold. For seeds 8423121 and 8423129 it runs
[signed lists](signed_lists.py) alongside [prefix replay](signed_prefix.py).
The prefix check appends the lowest representable signed value of the chosen
width. Hegel draws a cut position with the next seed, reduced modulo the
original length. Each callback takes its bounds from the values it reads,
including zero in the legal interval.

| Change | Read | Expected result |
| --- | --- | --- |
| `extended` | Everything, including the new negative endpoint | Fail at the inclusive upper limit |
| `restore` | The original readings | Fail and discard the endpoint |
| `cut` | A shorter prefix, possibly empty | Fail and save just those choices |
| `outside` | The same prefix | Pass with the upper limit lowered by one |

For each request the test independently checks the sum window, draws,
choice constraints, decoded tape and canonical bytes. A failing reference
replay supplies the draws. A passing worker must expose its callback even
though the reference reports that the failure did not reproduce.

The last three checks use a 36-item reduction from the first prefix batch.
The [report](reports/signed-battery.json) stores the cuts in input order.
Pair them with the signed examples in [batch A](reports/signed-lists-recheck.json)
or [batch B](reports/signed-lists-alternate.json). First-difference indices
use the combined case list, starting at zero. Subtract the batch's `start`
to find its local example. Each group records counts per change.
The 802 requests include repeated controls and overlapping lists.

## Can a saved stop become a required entry?

Run from this directory with the pinned oracle environment. Replace the
worker argument to check another implementation. Only this driver loads
the Rust reference.

```sh
for seed in 8423141 8423149; do
  python variable_markers.py --seed "$seed" --worker sbcl ../implementations/sbcl/worker.sh --out "/tmp/markers-$seed.json"
done
python marker_sizes.py --worker sbcl ../implementations/sbcl/worker.sh --out /tmp/sizes.json
```

Each seed generates 24 signed lists. Read the full list, replace forced
markers, omit the forced end, stop early, move the failure window by one,
then raise the minimum to read past that stop. A missing optional marker,
a mistyped optional marker and a Boolean element must fail to replay.
Test each change with raw and compressed input. A valid replay must
return the exact saved bytes, including when it passes. The invalid cases
earn no credit when the valid control fails.

The size check uses 96 and 102 entries. It holds the number of entries
constant while moving the encoded body through 1,023 to 1,026 bytes.
A second read drops one entry and saves the shorter list. Compare the
[first run](reports/marker-sizes.json) and [six reruns](reports/marker-sizes-recheck.json)
by worker and input hash. Each key gives the entry count and original
body size. An envelope difference means the decoded tape matched.

## How many entries fit in the same space?

For a marked list with *n* entries the body contains six fixed bytes,
eight bytes per entry and the signed integer payloads. That gives two
ways to reach exactly 1,158 bytes.

| Entries | Bytes per integer | Calculation |
| ---: | ---: | --- |
| 96 | 4 | 6 + 96 × 12 |
| 128 | 1 | 6 + 128 × 9 |

Run all four subsets against one worker from this directory.

```sh
python marker_sizes.py --battery --worker zig ../implementations/zig/zig-out/bin/worker --out /tmp/marker-battery.json
```

| Subset | Run separately | Requests |
| --- | --- | ---: |
| Original size checks | Omit `--battery` | 16 |
| Zero lists on either side of the old limits | `--reduced-counts` | 4 |
| Fixed byte sizes with generated signed values | `--equal-size-seed 8423151` | 36 |
| Repeat with fresh values and rotation | `--equal-size-seed 8423159` | 36 |

The last two subsets read every entry, reduce the maximum by one,
raise the minimum and then move the upper failure limit. Changing the
minimum changes the forced flags even if the numbers stay the same.
The last edit changes only the verdict. The 16 earlier requests appear
once in the combined [report](reports/marker-battery.json).

## How far back can a recording copy?

A repeated sequence may compress in more than one way. To verify the
actual distance, [the oracle](marker_distances.py) reads the dynamic
Huffman codes in Rust's single DEFLATE block. It checks that the stream
contains a back-reference at the intended distance. A separate byte count
checks the position of the repeated sequence in the decoded choices.

```sh
python marker_sizes.py --distances 8423161 --worker typescript 'node ../implementations/typescript/dist/worker.js' --out /tmp/distance.json
python marker_sizes.py --extended --worker typescript 'node ../implementations/typescript/dist/worker.js' --out /tmp/extended.json
```

The first command covers one seed. The second includes the earlier 92
checks and two batches of 36 from seeds 8423161 and 8423169. Each batch
uses three Hegel-generated four-integer patterns. The second occurrence
starts 1,023, 1,024, 1,025 or 1,404 bytes after the first. Each recording
is read in full, shortened by four entries and read in full again with
a higher failure threshold. The shortened output must lose the distant
copy. Only the verdict may change on the last read relative to the first.

The [initial results](reports/marker-distance-before.json) and
[current comparison](reports/marker-extended.json) use the same first
seed. The hash covers the full requests and expected responses. This
test does not cover multi-block streams or the entire DEFLATE window.

## Can a discarded reading come back?

A saved list ends with a stop. When you shorten it and save the result,
that new stop belongs to the recording. Raising the limit again should
keep the shorter list. Requiring a missing reading should reject the
replay. Starting over with the original must still work after the error.

```sh
python marker_chain.py --seed 8423171 --worker lean ../implementations/lean/.lake/build/bin/checker --out /tmp/chain.json
python marker_sizes.py --extended --worker lean ../implementations/lean/.lake/build/bin/checker --out /tmp/sizes.json
```

The [chain](marker_chain.py) starts with 12 recordings from three
Hegel-generated patterns at four distances. Six inputs are compressed.
The first marker says to stop even though one reading is mandatory.
The reader must correct that marker when it saves the list.

| Step | Input | What to look for |
| --- | --- | --- |
| Restore | Original | Read the first value despite its stop |
| Cut | Output of Restore | Remove the final four values |
| Reopen | Output of Cut | Keep the shorter list, turn the forced stop into an ordinary stop and pass |
| One | Output of Reopen | Save a single reading without compression |
| Reopen one | Output of One | Allow three, still read one and pass |
| Missing | Output of Reopen one | Reject a minimum of two |
| Restart | Original | Recover the full list on the same worker |

A different encoding of the right choices counts as a difference.
The next step still uses those bytes. A wrong event, damaged tape or
missing response cannot supply the next step, so dependent steps are
marked untested. A worker that exits without replying aborts the run.
The final step always starts again from the original recording.

[Before repair](reports/marker-chain-before.json) · [All paths](reports/marker-chain.json)
· [Earlier checks rerun](reports/marker-recheck.json)

## Does changing units change the smallest failure?

With seed 42 the third raw reading is 61. The sensor displays
`7 − 2 × 61 = −115`. The failing raw interval [10, 100] becomes
[−193, −13]. The first two readings pass in either system. The third
starts a search that ends at 10, displayed as −13. Both runs must
save `AAEAAAAACgEAAAAK`.

[affine_history.py](affine_history.py) generates the range, seed,
budget and map together. It chooses a failure interval containing the
last draw, excluding every preceding draw and zero, with room for at
least one improvement. It checks the nearest endpoint independently.
Every callback must survive projection with its original choices and
acceptance flag. A one-draw budget cut must give the exact passing
prefix. Replay must fail, then pass with a changed predicate on the
same bytes. The two campaigns share the sensor example. The five
stages are diagnostics and add no ranking points.

From this directory with the pinned Python oracle and Pharo configured,
run the two batches and the saved regressions.

```sh
worker=../implementations/smalltalk/worker.sh
for seed in 8423181 8423189; do
  python affine_history.py --seed "$seed" --worker smalltalk "$worker" --out "/tmp/units-$seed.json"
done
python -m unittest test_list_prefix.ListPrefix.test_affine_history
for name in retries-before list-before survey-before; do
  python differential.py --worker "$worker" --replay-all "reports/pharo-$name.json"
done
python tree_integers.py --worker "$worker" --seed 8423182 --cases 96 --out /tmp/trees.json
python tree_integers.py --worker "$worker" --seed 8423182 --cases 8 --control --out /tmp/trees-control.json
```

Use repeated `--worker NAME COMMAND` arguments to compare paths.
[Before](reports/affine-history-before.json) · [Same programs](reports/affine-history.json)
· [Fresh programs](reports/affine-history-fresh.json) · [Pharo walkthrough](../implementations/smalltalk/examples/README.md#shrink-a-reading-after-changing-units)

### What does a successful Pharo run cover?

Run `./test.sh` in [the Pharo directory](../implementations/smalltalk).
The verifier compares every frozen callback and replays each failure.
Additional runs use hegeltest 0.6.1 and libhegel 0.53.8 as the oracle.
The saved inputs include the individual seeds and budgets.

| Sample | What to inspect |
| --- | --- |
| [First 44 families](reports/pharo-core-8423183.json) and [fresh seed](reports/pharo-core-8423190.json) | 528 histories per run through UUID generation |
| [Scalar](reports/pharo-scalar.json) and [list](reports/pharo-list.json) | 240 histories each, including rejected shrink attempts |
| [Tree](reports/pharo-tree.json) and [negative control](reports/pharo-tree-control.json) | 96 histories, then eight probes that flip a forced flag only when a discarded branch exists. Three differences detected |
| [Retry regressions](reports/pharo-retries-before.json) and [list regressions](reports/pharo-list-before.json) | Recheck the six minimized cases with `--replay`, or all 128 inputs with `--replay-all` |
| [Wider survey](reports/pharo-survey-before.json) | First 117 families through clone-window, captured during development. Includes the first 44 families and the retry regressions above |

Samples overlap. Keep the original failures visible when rerunning
these inputs. The wider survey includes requests the worker cannot run.

The [survey recheck](reports/pharo-survey-recheck.json) matched 1,284
of 1,404 inputs. Expect 120 worker errors in ten families. The original
survey stopped in the clone families. The saved comparison uses only
the first 117 complete batches.

### Where does a copied stream resume?

Imagine drawing a number, copying the generator and drawing once on
each branch. The next numbers reveal whether both branches inherited
the same state. Interleaving draws, adding a failure window and then
shrinking the failure also tests the order of callbacks.

The [original 24 examples](reports/stream-witnesses.json) remain the
input to the historical stream comparison. The [expanded set](reports/stream-witnesses-28.json)
adds four reduced requests from the Pharo survey. The current collector
also includes the [F99 witness](#closing-interrupted-child-spans-f99). To rerun the [expanded comparison](reports/stream-28.json)
for one path, use the command below. Add more workers to compare paths.

```sh
python report_matrix.py reports/stream-witnesses-28.json \
  --worker smalltalk ../implementations/smalltalk/worker.sh --out /tmp/stream-28.json
```

## When do two different failures shrink to the same pair?

[Run the example in Pharo](../implementations/smalltalk/examples/README.md#can-two-different-failures-shrink-to-the-same-pair).
The fifth roll is six and seven. It fails a ten-or-more check but
passes a ten-or-eleven check. The sixth roll is eight and three.
Both searches reduce to one and nine.

[pair_windows.py](pair_windows.py) first generates a stream of pairs
and chooses a budget. It requires a final total that has never occurred
before and a previous total above it. It then picks a failure interval
around that final total that excludes **every** earlier total. Widening
just the upper limit must turn a previous overshoot into a failure.
The narrow rule must pass on the shorter budget with the exact same
prefix. Compare the complete shrink histories separately.

For digits between zero and `hi` and lower sum limit `start`, the smallest
possible first digit is `max(0, start − hi)`. The second is
`min(hi, start)`. Check the raw tape against these values, reopen it
under the wider rule, then raise the lower limit by one. The tape must
now pass. Tests also swap histories, flip an acceptance decision and
return a stale replay verdict to verify that each fault is detected.

From this directory with Pharo configured, run the following commands.
Repeat `--worker NAME COMMAND` to include more implementations.

```bash
w=../implementations/smalltalk/worker.sh
for seed in 8423191 8423192; do
  python pair_windows.py --seed "$seed" --worker smalltalk "$w" --out "/tmp/pairs-$seed.json"
done
python survey_recheck.py reports/pharo-survey-before.json --worker "$w" --out /tmp/survey.json
python differential.py --family character-filters --seed 319527 --cases 128 --vary-budget \
  --out /tmp/characters.json --worker "$w"
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide \
  --family fixed-pair-window --seed 1493191 --cases 32 --vary-budget --out /tmp/fixed.json --worker "$w"
readarray -t history < <(python -c 'import json
for name in json.load(open("reports/new-pair-order-matrix.json"))["sources"]:
    print("reports/" + name)')
python report_matrix.py "${history[@]}" --worker smalltalk "$w" --out /tmp/pharo-pairs.json
python recheck.py "${history[@]}" --replay-only --check-fixed --exact-blob \
  --worker "$w" --record /tmp/pharo-strict.json --ids smalltalk
```

[Earlier Pharo result](reports/pair-windows-before.json) ·
[First batch](reports/pair-windows.json) · [Second batch](reports/pair-windows-fresh.json).
Two of the 13 examples recur across batches. These are supplemental
checks with no ranking points.

The [historical pair inputs](reports/pharo-pairs-matrix.json) and
[replay results](reports/pharo-pairs-strict.json) cover the same 605
cases used for Blood and Clever. The [fresh pairs](reports/pharo-fixed-pairs.json)
and [character filters](reports/pharo-characters.json) use 128 inputs each.
The [latest Pharo survey](reports/pharo-survey-pairs.json) repeats the
same 1,404 inputs as the earlier recheck. Each family lists counts and
the first example of each discrepancy category.

## When does a reading become a count?

Start with four numbers, `[2, 1, 5, 10]`. Read them as a fixed list.
Now take the first number as a count. Only two more choices are needed.
The new recording holds `[2, 1, 5]`. With a shared allowance of ten,
each element can reach five. Reduce the allowance to nine and five no
longer fits. Try the same recording in [Pharo](../implementations/smalltalk/examples/README.md#when-is-a-reading-a-count).

[count_chain.py](count_chain.py) generates a count, a maximum per
element and a position that must attain it. The shared allowance equals
their product. This guarantees that subtracting one invalidates a
previously legal element, even when all other values are zero.
The callback also changes from one list to several draws and back.
Each step consumes the worker's own recording. The [shared replay loop](marker_chain.py)
marks dependent steps untested if the preceding recording is missing.
Restarting with the original recording independently checks recovery.

The two batches contain 30 distinct sequences across 32 runs. Each
includes the four-number example. A run checks eight stages. None
contribute ranking points. CI regenerates the inputs and oracle results,
checks report digests and deliberately corrupts a bound, a verdict,
a returned prefix and two refusals.

| Batch | Initial | After Java and TypeScript | After 14 more repairs |
| --- | --- | --- | --- |
| 8423201 | [18 of 42](reports/count-chain-initial.json) | [20 of 42](reports/count-chain.json) | [34 of 42](reports/count-chain-wide.json) |
| 8423204 | [18 of 42](reports/count-chain-fresh-initial.json) | [20 of 42](reports/count-chain-fresh.json) | [34 of 42](reports/count-chain-wide-fresh.json) |

[The original Pharo and Python check](reports/count-chain-before.json)
predates counted replay in Pharo. [count_bound.py](count_bound.py)
isolates the maximum by holding the saved count at zero. Hegel shrinks
the maximum while preserving the replay error. See [the reduced inputs](reports/count-bound.json)
and finding F269. Try small recordings under larger maxima in
[Java](../implementations/java/examples/README.md#can-two-items-fit-under-a-limit-of-256)
and [TypeScript](../implementations/typescript/examples/README.md#why-does-66-work-when-65-fails).

```bash
w=../implementations/smalltalk/worker.sh
for seed in 8423201 8423204; do
  python count_chain.py --seed "$seed" --out "/tmp/count-$seed.json" \
    --worker smalltalk "$w" --worker java ../implementations/java/worker.sh \
    --worker typescript 'node ../implementations/typescript/dist/worker.js'
done
python count_bound.py --worker smalltalk "$w" --out /tmp/count-bound.json
python -m unittest test_list_prefix.ListPrefix.test_count_chain_reports \
  test_list_prefix.ListPrefix.test_count_chain_mutations
```

### Recheck the Pharo workers

Use the pinned Python environment and [Pharo launcher](../implementations/smalltalk/MAINTENANCE.md#running-the-port).
From this directory, run the commands below. The survey and the ranking
use different input sets. The saved campaigns overlap with those sets.

```bash
w=../implementations/smalltalk/worker.sh
python survey_recheck.py reports/pharo-survey-before.json --worker "$w" --out /tmp/pharo-survey.json
python matrix.py --worker smalltalk "$w" --out /tmp/pharo-ranked.json
python counted_replay.py reports/counted-replay.json --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker "$w"
python clone_prefix.py --worker smalltalk "$w" --out /tmp/pharo-prefix.json
python report_matrix.py reports/{stream-witnesses-28,stream-mutations}.json \
  --worker smalltalk "$w" --out /tmp/pharo-streams.json
for group in streams streams-more siblings clone-pairs count-minima count-shrink counted; do
  python differential.py --replay-all "reports/pharo-$group.json" --worker "$w"
done
python recheck.py reports/pharo-{streams,streams-more,siblings,clone-pairs}.json \
  --replay-only --check-fixed --exact-blob --worker "$w"
```

| Evidence | What matched |
| --- | --- |
| [Survey](reports/pharo-survey-streams.json) | 1,404 original inputs across 117 families |
| [Counted generation](reports/pharo-counted.json), [reductions](reports/pharo-count-shrink.json), [minima](reports/pharo-count-minima.json) | 192 generation cases and 240 shrinking cases |
| [Original counts](reports/pharo-counted-strict.json), [reduced counts](reports/pharo-counted-shrunk-strict.json) | 128 original recordings, 64 reduced histories and their edited replays |
| [Clones](reports/pharo-streams.json), [second run](reports/pharo-streams-more.json), [replay](reports/pharo-streams-strict.json) | 256 histories and 164 recordings with both predicates |
| [Sibling branches](reports/pharo-siblings.json), [pairs](reports/pharo-clone-pairs.json), [replay](reports/pharo-children-strict.json) | 352 histories and 250 recordings with both predicates |
| [Changed schedules](reports/pharo-clone-prefix.json), [historical inputs](reports/pharo-stream-matrix.json) | 42 prefix checks, 28 reduced cases and 36 mutations |

### Which floating-point value is replayed?

The worker checks the raw choice against the current domain before
rounding it for the callback. [Try a halfway value in Pharo](../implementations/smalltalk/examples/README.md#why-does-a-replay-of-one-fail-a-limit-of-one).
The earlier worker rejected [36 boundary probes](reports/pharo-float-bounds-before.json)
and [66 rounding probes](reports/pharo-float-rounding-before.json).
The [boundary](reports/pharo-float-bounds.json), [rounding](reports/pharo-float-rounding.json)
and [72 endpoint](reports/pharo-float-open.json) checks now match.
Each also changes the domain to exclude the original choice.

```sh
w=../implementations/smalltalk/worker.sh
for probe in float_bounds float_rounding float_open_replay; do
  python "$probe.py" --worker smalltalk "$w" --out "/tmp/$probe.json"
done
```

### Can a short recording outlive the generation limit?

Read `[2, 1, 33, 66]` as a count followed by two readings. The first replay
must save only `[2, 1, 33]`. If the readings share a maximum of 66, both fit.
At 65 the allowance per reading falls to 32. The last reading must now fail.
Try the [C++ callback](../implementations/cpp/examples/README.md#why-does-changing-the-maximum-break-replay)
or the [OCaml example](../implementations/ocaml/examples/README.md#why-does-changing-the-maximum-break-replay).

[count_limits.py](count_limits.py) keeps one reading exactly at the division
boundary. It varies the count from 2 to 12 and samples maxima near 65,
1,024, 32,768, 65,536 and 2³⁰. A fixed example reaches 2³¹ − 1.
Each batch uses five anchors and the first 15 distinct new examples from
24 Hegel cases. The [first](reports/count-limits.json) and
[second](reports/count-limits-fresh.json) batches contain 34 distinct
inputs in total. Both matched all nine steps on 34 of 42 paths.

1. Read the count and discard the spare value.
2. Share the maximum across the readings.
3. Round the maximum down to a multiple of the count. Each reading still fits.
4. Raise the failure threshold above the count. Require a passing callback.
5. Allow one less than the rounded maximum per reading. All readings fit.
6. Share that smaller maximum. Stop at the first excluded reading.
7. Reopen the original recording with the original shared maximum.
8. Read a fixed list that drops the last required reading.
9. Ask for the counted sequence again. Reject the incomplete recording.

The Python reference raises `DidNotReproduce` for both a passing replay and
an interrupted draw. We inspect the choices consumed on every callback
and check whether the draw returned. The portable comparison checks one
final event, its constraints and the saved bytes for successful reads.
For an invalid recording it requires a worker error after a positive
control. Error wording and frontend retry counts are outside this comparison.
Failed prerequisites leave dependent steps untested. These overlapping
checks add no ranking points.

```bash
for seed in 8423211 8423212; do
  python count_limits.py --seed "$seed" --out "/tmp/limits-$seed.json" \
    --worker smalltalk ../implementations/smalltalk/worker.sh
done
python -m unittest test_list_prefix.ListPrefix.test_count_limits_reports \
  test_list_prefix.ListPrefix.test_count_limits_mutations
```

The [14 reduced failures](reports/count-bound-initial.json) and
[repeat run](reports/count-bound-current.json) use identical zero-count
inputs. Each repaired path also passed the [128 original recordings](reports/wide-count-strict.json)
and [64 reduced histories](reports/wide-count-shrunk-strict.json), including
changed predicates, damaged tapes and the removed-predicate regressions.

### Can adding a reading invalidate an earlier one?

Start with `[2, 1, 5, 0]` and a shared maximum of ten. The count is two.
Both readings fit, so the worker saves `[2, 1, 5]`. Now change only the
count in the **original** recording to three. The spare zero supplies
the last reading, but five exceeds the new limit of three.

[count_edit.py](count_edit.py) checks both interpretations. Each case
narrows the failure window, reopens the edited recording without sharing,
extends the window to include the new count, increases the shared maximum
until the largest reading fits exactly, then restores the original maximum.
The final draw must stop at the first excluded reading. The Python check
inspects the prefix on every attempt. The worker must return an error.
Steps after a missing recording remain untested until the explicit edit.

Both [seed 8423221](reports/count-edit.json) and
[seed 8423222](reports/count-edit-fresh.json) matched all six steps on
42 paths. There are 28 distinct inputs across 32 runs. The eight new
paths also matched the original [count](reports/count-chain-eight.json)
and [division](reports/count-limits-eight.json) batches and the second
[count](reports/count-chain-eight-fresh.json) and
[division](reports/count-limits-eight-fresh.json) batches.
Each batch uses the original seed and request digest. The site keeps
the earlier measurements for the other 34 paths. The
[128 original](reports/count-eight-strict.json) and
[64 reduced](reports/count-eight-shrunk-strict.json) replay checks
include modified recordings and predicates. They exercise replay only.
None of these overlapping comparisons increase the ranked property count.

### How many readings fit in a recording?

[count_capacity.py](count_capacity.py) holds the maximum at 1,024 and
sets every reading to one. Even the longest input fits the shared
allowance. The reference writer produces the input, then the reference
reader must accept it. We check the event, choice bounds, decoded tape
and exact envelope separately.

| Path | Last exact count before expansion | First refusal before expansion |
| --- | ---: | ---: |
| Lira | 127 | 128 |
| COBOL | 128 | 129 |
| Ada, Fortran, Logtalk, SWI-Prolog | 254 | 255 |
| Dart, Free Pascal | 1,024 | None in this sample |

Compare the [original](reports/count-capacity.json) and
[intermediate](reports/count-capacity-current.json) results with the
[expanded run](reports/count-capacity-expanded.json). All eight paths
now match all ten sampled lengths, including 1,024. The 584th
reading moved the body past 4,096 bytes. Both Dart and Free Pascal
now compress up to 8,192 bytes. The native tests also repeat a group
of 24 readings at a distance of 7,000 bytes.

Run these commands from `properties/` with Dart on the path.

```bash
w='dart ../implementations/dart/worker.dart'
for seed in 8423221 8423222; do
  python count_edit.py --seed "$seed" --worker dart "$w" --out "/tmp/edit-$seed.json"
done
python count_capacity.py --worker dart "$w" --out /tmp/capacity.json
python counted_replay.py reports/counted-replay.json --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_edited_count_controls \
  test_list_prefix.ListPrefix.test_counted_eight_reports
```

### Do long recordings survive a change of limits?

A one-byte reading of 127 becomes two bytes at 128 because the high bit
would otherwise mark a negative number. [count_span.py](count_span.py)
mixes both widths. Hegel selects a length, a repeated pattern, its
starting position and how many readings need the extra byte. Five fixed
cases cover count transitions and an 8,192-byte body. Five more come
from each seed.

Each recording goes through the same five steps.

| Step | Change | Observable consequence |
| --- | --- | --- |
| Restore | Share a budget equal to count × largest reading | The largest reading fits exactly. Save the entire sequence. |
| Raise | Fail only at a higher count | Pass with the same choices and bytes. |
| Narrow | Subtract one from the shared budget | Stop at the first occurrence of the largest reading. |
| Restart | Change the original count to one and keep all readings on the tape | Return only the count and first reading. |
| Trim | Lower the maximum as far as both remaining choices allow | Reopen the worker’s own short recording. |

The reference checks how far the callback progressed on every passing
or interrupted attempt. An incompatible worker replay must return an
error. We compare exact choice bounds and failure strings on completed
attempts. If only the compression differs, the next step uses the
worker’s bytes. A missing or incorrect payload leaves dependent steps
untested until restart. Negative controls exercise all three outcomes.

[count_distance.py](count_distance.py) applies these steps to two fixed
recordings. The first and last reading are 65,600. They begin 5,579 or
8,171 bytes apart. Their distance exercises DEFLATE codes 24 and 25.
[Save the larger example in Python](../implementations/python/examples/README.md#will-saving-the-same-readings-produce-the-same-bytes)
or [Racket](../implementations/racket/examples/README.md#will-saving-the-same-readings-produce-the-same-bytes).

Run from `properties/` with the pinned oracle environment.

```bash
w='python -S ../implementations/python/worker.py'
for seed in 8423231 8423232; do
  python count_span.py --worker python "$w" --seed "$seed" --out "/tmp/span-$seed.json"
done
python count_distance.py --worker python "$w" --out /tmp/distance.json
python -m unittest test_list_prefix.ListPrefix.test_count_span_controls \
  test_list_prefix.ListPrefix.test_count_span_reports \
  test_list_prefix.ListPrefix.test_count_capacity_expansion
```

The [eight new paths](reports/count-span-before.json) and
[other 34 paths](reports/count-span-other.json) originally matched every
step on four paths. Thirty had compression differences alone, seven
refused valid recordings, and Pharo did both. Compare the [repeat](reports/count-span.json),
[fresh seed](reports/count-span-fresh.json) and [distance witnesses](reports/count-distance.json).
All 42 paths matched all three runs at 831279a. The two seeded batches
share six cases, giving 14 distinct inputs. These comparisons contribute
no ranking points.
The eight recently added readers also passed the [original](reports/count-expanded-strict.json)
and [reduced](reports/count-expanded-shrunk-strict.json) recording suites.

### What changes after ten passing samples?

Run [the schedule law](count_schedule.py) against a worker. From this directory,
with the pinned oracle installed and Dart on your path, try the following.

```sh
w='dart ../implementations/dart/worker.dart'
for seed in 8423241 8423242; do
  python count_schedule.py --seed "$seed" --worker dart "$w" --out "/tmp/schedule-$seed.json"
done
python recheck.py reports/pharo-counted.json --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_count_schedule_reports \
  test_list_prefix.ListPrefix.test_count_schedule_controls
```

Follow the [Dart example](../implementations/dart/examples/readings.dart) to see why
a valid count and valid elements alone are insufficient. For seed 0 and
maximum 8 the tenth tape is `[4, 3, 7, 8, 2]`. The next count grows to
eight. The final new reading must be 3. Substituting 4 in both the value
and its choice node passes the independent bounds check and fails the
trace comparison. Other controls change a bound and remove the rejection
that should trigger a health check.

For each of three fixed examples and eight Hegel-generated combinations,
run both ordinary and shared element bounds with three passing budgets.
The first random child must agree across budgets. A budget above ten
must retain the ten-pass history, including rejections. The two ways
of bounding elements must agree on the counts through ten passes or
the filter stop. The remaining choices may differ between programs.
Compare each complete history independently against the pinned reference.

The [before run](reports/count-schedule-before.json) measures eight workers
at 941f2bb. The [first run](reports/count-schedule.json) and
[fresh seed](reports/count-schedule-fresh.json) use a2f281b. Each includes
66 histories. The three fixed examples contribute 18 shared histories,
leaving 114 distinct requests. These overlap the ranked `counted-draws`,
`sized-draws` and `counted-filter` families. Run `matrix.py` separately
to measure those families. This law does not exercise failure thresholds
or shrinking.

### Why does a shrink attempt stop at sixteen readings?

Start with a recording containing only the count zero. Raising the count
to 16 needs 16 extra choices. Raising it to 17 needs one more than the
[reference probe allows](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/index_passes.rs#L265-L270).
The latter attempt stops before the property can accept or reject the
sample. The limit applies to this extension of the current tape.
Ordinary generation can supply all 17 readings.

Run [the comparison](count_empty.py) with a built worker. Substitute any
worker command, or repeat `--worker ID COMMAND` for more paths. The second
command takes the command alone.

```sh
w=../implementations/lira/build/worker
for seed in 8423251 8423252; do
  python count_empty.py --seed "$seed" --worker lira "$w" --out "/tmp/empty-$seed.json"
done
python recheck.py reports/rust-counted.json reports/sbcl-counted.json \
  reports/counted-zero-fresh.json --family counted-zero --family counted-continuation \
  --replay --exact-blob --check-fixed --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_empty_count_histories \
  test_list_prefix.ListPrefix.test_empty_count_controls
```

| Subset | What changes | What to inspect |
| --- | --- | --- |
| `random` | Ask for one case and fail on any count | A nonempty start may require several accepted reductions. |
| `only-zero` | Narrow the same failure window to zero | A positive first count now passes immediately. |
| `empty` | Increase the budget and restore the full window | Zero fails first. Check the five repeats and each endpoint probe. |
| `filtered` | Fail only at zero and require divisibility | A complete probe can change verdict. Its choices and the interrupted attempts stay identical. |

Compare [the eight earlier paths](reports/count-empty-before.json),
[the same requests](reports/count-empty.json) and
[a second seed](reports/count-empty-fresh.json). Each batch has eight
fixed cases and eight generated cases, each run four ways. Both windows
coincide at maximum zero in the one-case run. Across the two batches
there are 95 distinct requests. These checks add no points to the matrix.

For the historical replay check, all eight workers matched 304 programs,
191 byte-exact failure replays and 191 changed predicates at d687b26.
The Lira filter regression has a [two-command example](../implementations/lira/examples/README.md#does-an-empty-sample-count-as-a-pair).

### Is a zero reading the same as no readings?

Use [the one-reading comparison](count_single.py) to see why a reducer
must track the first reading and its bounds. Start with seed 2, budget 2,
maximum 4 and a failure interval from 1 through 4. The empty sample
passes. Both ways of bounding the readings produce the failure
`[2, 0, 0]`. Both reduce to `[1, 0]`.

| Limit | What happens when the count grows | Interrupted attempts |
| --- | --- | ---: |
| Each reading can reach four | The first reading keeps its original range. | 6 |
| The readings share four units | Changing the count narrows the range and triggers fresh draws. | 96 |

For this example the extra attempts come in six rounds. In each round
the runner tries counts 2, 3 and 4. Each attempt has room for just the
count and one reading. The [pinned Rust loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mutation.rs#L89-L112)
stops after five consecutive interruptions per count. Try
[the Dart example](../implementations/dart/examples/single.dart) to count them.

Run the comparison from this directory after building a worker.

```sh
w=../implementations/lira/build/worker
for seed in 8423261 8423262; do
  python count_single.py --seed "$seed" --worker lira "$w" --out "/tmp/single-$seed.json"
done
python recheck.py reports/counted-one.json reports/counted-one-single.json \
  reports/counted-one-before.json --replay --exact-blob --check-fixed --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_single_count_histories \
  test_list_prefix.ListPrefix.test_single_count_controls
```

The `any-fixed` and `any-shared` subsets fail on every positive count.
The `exact-fixed` and `exact-shared` subsets fail only at one. With seed 1,
maximum 10 and budget 24 the latter two agree through the tenth pass.
The fixed run passes all 24 cases. The shared run fails at callback 12.

Compare [the eight earlier paths](reports/count-single-before.json),
[the same requests](reports/count-single.json) and
[the second seed](reports/count-single-fresh.json). Four fixed examples
repeat across the two batches. Each example runs four ways, so the 96
comparisons cover 80 distinct requests. The ranked `counted-one` sample
remains separate. No extra points are awarded for these checks.

### Did one reading pass, or did the filter skip it?

[The pair comparison](count_pairs.py) checks the order of filtering,
property evaluation and shrinking. Start with seed 1, a maximum of four
readings and a budget of eight passing examples. The first failing sample
is `[2, 3, 4]`. Its first number is the count. Try keeping the reading of
3 and dropping the reading of 4.

| Subset | Accepted counts | Failure interval | What happens to the single reading |
| --- | --- | --- | --- |
| `plain` | All | 2–4 | The property sees it and passes. |
| `even` | Even | 2–4 | The filter rejects it. |
| `lower` | Even | 1–4 | The filter still rejects it, leaving the entire history unchanged. |
| `excluded` | Even | 1 only | The filter rules out every possible failure. |

For this seed, the first two singleton probes both use `[1, 3]`.
One reuses the original prefix, the other draws a fresh reading that
happens to match. Dropping the duplicate hides a real callback. The
[pinned shrinker](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/coarse.rs#L84-L102)
makes three fresh attempts after the prefix. The controls delete one
attempt, swap a rejection for a pass and remove an acceptance marker.

Run the comparison from this directory after building a worker.

```sh
w=../implementations/lira/build/worker
for seed in 8423271 8423272; do
  python count_pairs.py --seed "$seed" --worker lira "$w" --out "/tmp/pairs-$seed.json"
done
python recheck.py reports/counted-two*.json reports/counted-filter-window*.json \
  --replay --exact-blob --check-fixed --worker "$w"
for n in 1 2; do
  python counted_replay.py reports/counted-replay-shrunk.json \
    --history-minimum "$n" --worker "$w"
done
python -m unittest test_list_prefix.ListPrefix.test_pair_count_histories \
  test_list_prefix.ListPrefix.test_pair_count_controls \
  test_list_prefix.ListPrefix.test_pair_replay_evidence
```

Compare [the eight earlier paths](reports/count-pairs-before.json),
[the same requests](reports/count-pairs.json) and
[the second seed](reports/count-pairs-fresh.json). Each batch uses four
fixed and eight generated examples under four rules. Across both batches
there are 80 distinct requests. The comparison overlaps the ranked
`counted-two` and `counted-filter-window` families and adds no points.

The [one-reading](reports/count-pairs-replay-1.json) and
[two-reading](reports/count-pairs-replay-2.json) reports use the same
recording edits. Only their full generation and shrink histories differ.

### Which threes can disappear?

A packet starts with the number of readings that follow. With seed 275,
a single case and a maximum of ten, the first packet is `[3, 7, 3, 3]`.
Suppose only packets with exactly three readings fail.

| Rule | First failure | Try two readings | First improvement | Callbacks |
| --- | --- | --- | --- | ---: |
| Any count | `[3, 7, 3, 3]` | Pass | `[3, 7, 0, 0]` | 110 |
| Multiples of three | `[3, 7, 3, 3]` | Reject | `[3, 7, 0, 0]` | 110 |
| Multiples of three, shared limit | `[3, 2, 1, 1]` | Reject | `[3, 2, 0, 0]` | 388 |

Every rule reaches `[3, 0, 0, 0]`. The first 3 has to stay. Watch the
two equal measurements change together in [Dart](../implementations/dart/examples/groups.dart).

[The comparison](count_groups.py) fixes one opening failure at each
length from three through ten. Hegel also generates seeds, maxima,
failure windows, divisors and case budgets. Each program runs with
three rules. The filtered window starts just above the previous multiple
so that the minimum failing count stays the same. A shared limit bounds
each reading by the maximum divided by the current count, rounded down.

Run from this directory with a built worker.

```sh
w=../implementations/lira/build/worker
for seed in 8423281 8423282; do
  python count_groups.py --seed "$seed" --worker lira "$w" --out "/tmp/groups-$seed.json"
done
python recheck.py reports/count-groups-before.json \
  --replay-only --exact-blob --check-fixed --worker "$w"
python recheck.py reports/counted-three-starts.json \
  --replay --exact-blob --check-fixed --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_group_count_histories \
  test_list_prefix.ListPrefix.test_group_exact_replay \
  test_list_prefix.ListPrefix.test_group_count_controls \
  test_list_prefix.ListPrefix.test_pair_replay_evidence
```

Compare the [original eight paths](reports/count-groups-before.json),
[the same requests](reports/count-groups.json), [a second seed](reports/count-groups-fresh.json)
and [saved histories and replay edits](reports/count-groups-replay.json).
The two batches share 24 fixed requests and cover 72 distinct inputs.
These checks supplement the ranked length families without extra points.
They cover failures determined by count alone. A rule that depends on
the sum of the readings could require a different minimum.

The [strict replay report](reports/count-groups-exact.json) uses the
first batch. All eight paths replayed each of its 41 failing tapes, then
passed with the failure interval moved below the count. Both callbacks
had to return the original bytes. Seven inputs produced no failure.

### Does the count belong in the total?

Use `kind: "counted-sum"` for a replay whose filter and failure window
depend on the sum of the readings. Use `"counted"` to test length.
The same recording can exercise both. For example, run this in a built
checkout from `properties/`.

```sh
python -S ../implementations/python/worker.py <<'END'
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"sized":true,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
END
```

The tape contains `[2, 3, 4, 8]`. The count selects 3 and 4. Together
they reach the threshold of seven. The worker saves `[2, 3, 4]`. Try
changing the threshold to eight to get a pass with the same recording.
A divisor of two rejects the odd total. A rejected replay returns an error.

[The executable comparison](count_totals.py) starts with a length check
and passes each worker’s saved bytes to the next step. It changes the
predicate, moves both ends of the window, recalculates the per-item
bounds and applies two filters. After rejection it reopens the original
tape. Empty and all-zero packets distinguish zero from a missing value.

```sh
for seed in 8423291 8423292; do
  python count_totals.py --seed "$seed" \
    --worker python "python -S ../implementations/python/worker.py" \
    --worker python-frontend "python -S ../implementations/python/frontend_worker.py" \
    --out "/tmp/totals-$seed.json"
done
python -m unittest test_list_prefix.ListPrefix.test_count_totals_controls \
  test_list_prefix.ListPrefix.test_count_totals_reports
```

Compare the [before report](reports/count-totals-before.json),
[first run](reports/count-totals.json) and [fresh seed](reports/count-totals-fresh.json).
Each batch has four fixed packets and twelve generated by Hegel.
Together they cover 26 distinct inputs. When a worker cannot return a
valid recording, later steps depending on it are untested. The restart
still runs. This replay check adds no ranking points. Generating and
shrinking new failures by total are separate capabilities.

### Which packet first crosses the limit?

Set `shrink` to `false` inside a `counted-sum` program to preserve the
first failing packet. Try this from `properties/` with the native Python
engine. Change `fail_at` to 11 and remove `fail_through` for the second run.

```sh
python -S ../implementations/python/worker.py <<'END'
{"program":{"kind":"counted-sum","lo":0,"hi":5,"sized":false,"fail_at":10,"fail_through":10,"shrink":false},"seed":42,"budget":16}
END
```

| Failure rule | First failure | Readings | Total |
| --- | ---: | --- | ---: |
| Exactly ten | Packet 11 | 4, 1, 1, 3, 1 | 10 |
| At least eleven | Packet 8 | 5, 5, 2, 0 | 12 |

The earlier packet passes the exact-ten rule. The runner continues
until it can copy a reading from packet ten. Replacing its zero with
one raises the total from nine to ten.

[The schedule comparison](total_schedule.py) first scans with an
unreachable threshold. For each shape it picks an exact total,
preferring one first seen after ten passes, then tests an open-ended
window starting one higher. Changing the predicate must preserve every
choice before and including the first failure. Four unreported
confirmations and a final callback follow. No shrink attempts occur.

```sh
w="python -S ../implementations/python/worker.py"
for seed in 8423301 8423302; do
  python total_schedule.py --seed "$seed" --worker python "$w" --out "/tmp/total-$seed.json"
done
python recheck.py reports/total-schedule.json reports/total-schedule-fresh.json \
  --replay-only --exact-blob --check-fixed --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_total_schedule_controls \
  test_list_prefix.ListPrefix.test_total_schedule_reports
```

Compare [before](reports/total-schedule-before.json), [after](reports/total-schedule.json)
and [a fresh seed](reports/total-schedule-fresh.json). The
[replay report](reports/total-schedule-replay.json) checks each failing
packet twice. The second replay moves the window above the recorded sum.
The same bytes must now produce a passing callback. The 88 nonfailing
runs have no saved failure to replay.

### Why keep searching after reaching zero?

An empty packet is the smallest possible failure for the rule “the
total must be positive”. The runner still probes neighboring counts.
What happens if it draws a count and then runs out of input?

Try the [two reduced examples](reports/total-empty-witnesses.json)
from this directory. They use seed zero, a maximum of three and budgets
of one and two. The first starts from three readings. The second starts
empty. Both reach a probe with the tape `[2]`. The count was available,
but neither reading was. The callback must report `interrupted` and
keep the count.

```sh
w="python -S ../implementations/python/worker.py"
python recheck.py reports/total-empty-witnesses.json --worker "$w" \
  --replay --exact-blob --check-fixed
for seed in 8423311 8423312; do
  python total_empty.py --seed "$seed" --worker python "$w" --out "/tmp/empty-$seed.json"
done
python recheck.py reports/total-empty.json reports/total-empty-fresh.json \
  --replay-only --exact-blob --check-fixed --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_total_empty_controls \
  test_list_prefix.ListPrefix.test_total_empty_witnesses \
  test_list_prefix.ListPrefix.test_total_empty_reports
```

[The sum comparison](total_empty.py) reuses the parameters and probe
checks from [the length comparison](count_empty.py). With an empty start
the three predicates below must produce identical draws, choice nodes
and acceptance flags. Only the verdict can change.

| Subset | Failure rule | What it checks |
| --- | --- | --- |
| `empty` | Any total | Even a failing probe may leave the best tape unchanged |
| `exact` | Zero only | A positive reading can turn a failure into a pass |
| `filtered` | Zero only, after divisibility filtering | A rejected packet still consumed its readings |
| `random` | Any total, one case | A random nonempty start can reach zero by changing the count |

With `shrink: true` the first failing packet gets five confirmations.
Only complete packets can pass, fail or be rejected. A probe whose
count exceeds its continuation allowance keeps its partial readings.
The comparison covers maxima through 65 with an empty start and ten
with a random start. It leaves positive minimum totals open.

Compare [before](reports/total-empty-before.json), [after](reports/total-empty.json),
[a fresh seed](reports/total-empty-fresh.json) and [exact replay](reports/total-empty-replay.json).
The 128 runs end with the same empty tape. Replaying each under the
rule “fail at exactly one” must pass.

### Which reading broke the silence?

A disconnected meter should report only zeros. With seed 42, a limit of
two and a budget of 16, the first packet with a signal has readings
`[1, 0]`. The count is stored first, so its tape is `[2, 1, 0]`.
Follow the search in [Dart](../implementations/dart/examples/signal.dart) or
[Python](../implementations/python/examples/README.md#which-reading-broke-the-silence).

| Proposed tape | Fail above zero | Fail only at one | Why keep or discard it? |
| --- | --- | --- | --- |
| `[0]` | Pass | Pass | Empty packets have no signal |
| `[1, 1]` | Fail | Fail | Keep the shorter packet |
| `[1, 0]` | Pass | Pass | The remaining reading went silent |
| `[2, 1, 0]` | Fail | Fail | Restoring the original packet adds a reading |
| `[1, 2]` | Fail | Pass | Increasing the reading cannot improve the minimum |

[The unit comparison](total_unit.py) draws seeds, limits, budgets and
sharing rules with Hegel. Starting at each seed, a generation-only scan
selects the first run whose first failure begins with a reading of one.
This selects a specific reduction path before any worker is consulted.
Each program runs twice with shrinking enabled. The second rule caps
the failure window at the original sum. Both must generate the same
packets as the scan and accept the same shorter tape. When the first
packet already contains just one reading, no improvement is accepted.

With a shared limit, changing the count changes the allowed range of
the next draw. A repair may consume a new reading and still run out of
input. The check counts these attempts separately from complete probes
and verifies their partial tapes, bounds and verdicts.

```sh
w="python -S ../implementations/python/worker.py"
for seed in 8423321 8423322; do
  python total_unit.py --seed "$seed" --worker python "$w" --out "/tmp/unit-$seed.json"
done
python recheck.py reports/total-unit.json reports/total-unit-fresh.json \
  --replay-only --exact-blob --check-fixed --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_total_unit_controls \
  test_list_prefix.ListPrefix.test_total_unit_reports
```

Compare [before](reports/total-unit-before.json), [after](reports/total-unit.json),
[a fresh seed](reports/total-unit-fresh.json) and [exact replay](reports/total-unit-replay.json).
This subset covers unfiltered programs with maxima through ten. Seed
275, budget one and maximum ten start at `[3, 7, 3, 3]`. Reducing that
first reading is a separate capability outside this comparison.

To isolate a single rule, use `--family positive` or `--family bounded`.
For example, run only the capped window with its replay control.

```sh
python recheck.py reports/total-unit.json --family bounded --replay \
  --exact-blob --check-fixed --worker "python -S ../implementations/python/worker.py"
```

### Can seven shrink to one?

Keep the meter rule “all readings must be zero”. This time a packet
can start with any positive reading. Watch the first two improvements
in [Dart](../implementations/dart/examples/shorten.dart) or compare both phase
settings in [Python](../implementations/python/examples/README.md#can-seven-shrink-to-one).

| Seed | Starting tape | First improvement | Attempts at `[7]` | Last improvement |
| ---: | --- | --- | ---: | --- |
| 275 | `[3, 7, 3, 3]` | `[1, 7]` | Two | `[1, 1]` |
| 8423675 | `[7, 7, 3, 1, 9, 3, 4, 0]` | `[1, 7]` | None | `[1, 1]` |

Both examples use a budget of one and fixed limits from zero through
ten. The same two improvements can hide a difference between searches.
Deleting the count from `[1, 7]` leaves just `[7]`. The callback asks
for seven readings and has no choices left. The second run already
knows from its original packet that a choice must follow the seven.
The first run discovers the missing input twice.
[The reference cache](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/exec_cache.rs#L3-L7)
explains why interrupted attempts never establish a verdict.

[The larger-reading subset](total_lower.py) shares the
[unit comparison](total_unit.py) and selects first readings above one.
It verifies the five confirmations, the deletion attempts and the
second sweep after the remaining reading improves. As before, we
compare an open failure window with one capped at the initial sum.
[The value comparison](total_values.py) checks every first reading
from two through ten against a matching count and a different count.
Only the pinned runner selects the inputs.

```sh
w="python -S ../implementations/python/worker.py"
for seed in 8423331 8423332; do
  python total_lower.py --seed "$seed" --worker python "$w" --out "/tmp/lower-$seed.json"
done
python total_values.py --worker python "$w" --out /tmp/values.json
python recheck.py reports/total-lower.json reports/total-lower-fresh.json \
  reports/total-values.json --replay-only --exact-blob --check-fixed --worker "$w"
python -m unittest test_list_prefix.ListPrefix.test_total_lower_controls \
  test_list_prefix.ListPrefix.test_total_lower_reports test_list_prefix.ListPrefix.test_total_values_report
```

Compare [before](reports/total-lower-before.json), [after](reports/total-lower.json),
[a fresh seed](reports/total-lower-fresh.json), [every value](reports/total-values.json)
and [replays](reports/total-lower-replay.json). The checks add no
ranking points. If the first reading is zero, shortening to it alone
loses the failure. That path remains open.

### When does a filtered run finish?

Use a built worker from this directory. The first command checks all five
subsets. The second isolates a run that passes after just two valid examples.

```sh
python filter_budget.py --worker c ../implementations/c/build/worker --out /tmp/filter.json
python filter_budget.py --subset partial --worker c ../implementations/c/build/worker --out /tmp/partial.json
python -m unittest test_filter_budget
```

Choose `nine-valid`, `ten-valid`, `none-valid`, `partial` or `generated`.
Each program runs with budgets 11, 10, 9 and 1, with filter suppression both
on and off. Budget one skips the initial deterministic draw. Compare its
random prefix against the longer run starting at the second attempt.
Use `--seed 935511` to replace the six generated programs while retaining
the four fixed ones. The tests regenerate both batches, verify the oracle
trace hashes and perturb the settings, verdicts, trace lengths and results.

### Which integer does the filter see?

[affine_filter.py](affine_filter.py) and [filter_budget.py](filter_budget.py)
share the same verifier for raw choices, callback values, rejection and stopping.
For a divisor d greater than one, replacing a mapped value y by d − y preserves
divisibility. Replacing it by y + 1 must change at least one verdict in each
schedule. The scheduler checks both settings for excessive filtering.

```sh
python affine_filter.py --worker c ../implementations/c/build/worker --out /tmp/affine.json
python affine_filter.py --seed 935511 --subset generated --worker dart 'dart ../implementations/dart/worker.dart' --out /tmp/generated.json
python -m unittest test_affine_filter test_filter_budget
```

Use `--subset constant` for many choices mapping to a single value,
`noncoprime` for a negative multiplier sharing a factor with the divisor,
`one-case` for the random start and `generated` for varying widths,
coefficients, seeds, budgets and divisors. The tests deliberately swap
raw and mapped values and filter on the raw value to check detection.

### Replay after changing a formula

[projection_replay.py](projection_replay.py) reuses the Hegel-generated
schedules from [mapped pair replay](mapped_replay.py) and the tape
comparison from [wide integer replay](wide_replay.py). From properties,
run these commands with a built C worker.

```sh
python projection_replay.py --worker c ../implementations/c/build/worker --out /tmp/projections.json
python projection_replay.py --seed 1473217 --subset rejected --worker c ../implementations/c/build/worker --out /tmp/filter-replay.json
python -m unittest test_projection_replay
```

The reference shrinks ten failures per seed. It checks the final choice,
callback value and signed integer payload and records a digest of the
entire trace. Replay checks a single worker event and the decoded bytes it
consumed. The reference separately checks all four retries on a miss.

| Subset | Change | Required result |
| --- | --- | --- |
| original | Keep the formula and bounds | Fail at the threshold |
| filtered | Reverse the slope and map the saved choice to four | Fail on the accepted multiple |
| raised | Move the failure window to 5…6 | Pass |
| lowered | Move it to 2…3 | Pass |
| constant | Return four for every input | Fail and keep the raw choice |
| rejected | Map to five and fail at five, still requiring multiples of four | Reject before the assertion |
| singleton | Restrict the source to its recorded integer | Fail under the new constraints |
| excluded | Restrict the source to four | Reject the incompatible recording |

Use `--subset` with any name above. The filtered control accompanies
every subset. A missed control leaves negative probes untested.

### Does an unread record have to be complete?

Run the same mapped callback with a sign-extended integer and an unread
nested group. The group contains a Boolean, an integer and two code points.
The pinned [V1 decoder](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L382-L478)
validates every declared record. Removing one byte prevents any callback.
Decrementing the count leaves those damaged bytes outside the recording
and restores both outcomes. The returned tape must contain only the
consumed integer in canonical form.

```sh
python projection_replay.py --tails --seed 1473413 --worker c ../implementations/c/build/worker --out /tmp/tails.json
python projection_replay.py --tails --seed 1473517 --subset short_child --worker c ../implementations/c/build/worker --out /tmp/short.json
python -m unittest test_projection_replay
```

The six subsets are filtered, complete_child, complete_child_pass,
short_child, undeclared_child and undeclared_child_pass. The archived
before run used filtered as its control. C, Kotlin and Lua rejected both
kinds of declared child, so their short_child responses alone cannot
establish validation. The runner now requires complete_child to match
before scoring short_child. The repeat and fresh batches passed both
controls. Compare full histories across these runs. This extends the
projection replay law without adding another rank or baseline search.

### Can another zlib stream complete a choice?

```sh
python projection_replay.py --frames --seed 1473611 --worker c ../implementations/c/build/worker --out /tmp/frames.json
python projection_replay.py --frames --seed 1473721 --subset split_record --worker c ../implementations/c/build/worker --out /tmp/split.json
python -m unittest test_projection_replay test_wide_replay
```

This extends the [wide integer envelope checks](wide_replay.py) to a
mapped failure with a filter, a changed predicate and an optional unread
clone. The schedule's Boolean selects the nested body. The envelope
always uses zlib. The pinned [decoder](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/blob.rs#L193-L203)
uses the first stream. Check single, extra_byte, second_stream and
bad_second with both the original window and the shifted window
(append _pass). In bad_first, missing_checksum and split_record, no
callback may run on the reference. Workers must return an error after
matching the single control. In split_record each half compresses
correctly and joining their outputs would restore the recording.

CI regenerates the six batches across all three projection modes.
It compares search digests and verifies identical event and tape
expectations wherever the same program and recording recur. The union
covers 323 requests and 55 histories. This does not change ranked scores
or measure the native search that would have produced those recordings.

### Filter before shrinking a changed formula

[Filtered histories](filtered_history.py) extend [the change of units
check](affine_history.py) through rejection during generation and
reduction. Hegel generates signed windows and budgets. Keep a history
only if a valid case fails after at least two passes, a reduction succeeds
and both generation and shrinking see rejected values. Enumerate the
domain to verify the closest legal failure. An odd multiplier and an
even shift preserve the accepted choices. Reverse the window for a
negative multiplier. The shortened run must stop immediately after the
last valid pass, even when more rejected draws precede the failure.

```sh
python filtered_history.py --worker c ../implementations/c/build/worker --out /tmp/history.json
python filtered_history.py --seed 1473923 --worker c ../implementations/c/build/worker --out /tmp/fresh.json
python filtered_history.py --subset negative_short --worker c ../implementations/c/build/worker --out /tmp/short.json
python -m unittest test_filtered_history
```

Each batch contains 12 histories. The nine independent steps are base,
positive_short, positive, positive_replay, positive_repair, negative_short,
negative, negative_replay and negative_repair. The repair step moves
the failure interval beyond the recorded value. A subset report keeps
the digest of the whole schedule for comparison. The matrix and original
bindings use separate evidence. For an original worker, follow the
[baseline setup](../baselines/README.md) and pass
`--matrix properties/reports/filtered-history.json` to baselines/sample.py
from the repository root. The 60 initial inputs include the shortened runs.
Only the 36 failing searches have an unchanged replay. The original adapters
do not attempt the repaired window.

### Stacked Python replay

The [python-stacked-replay law](stacked_replay.py) compares two isolated
runs of [one public callback](../baselines/python_replay.py). The original
uses the pinned wheel with `-I`. The native run uses `-S` and the checkout.
For each filtered history, pair its actual shrink blob with a saved zero.
Change the affine map, schedule exceptions independently for each reading
and vary the generation budget. Predict every visit, the surviving exception
types, arguments, notes, order and reproducer calls. Require agreement with
this prediction before using the original as the differential reference.

| Subset | Required path |
| --- | --- |
| F278 | Singleton zero, immediate KeyError, no new reproduction hint |
| last | Reject, pass, reject, fail on the fourth visit, then fail immediately on zero |
| reverse | Start with zero, pass once, fail, then fail on the saved minimum |
| survivor | Exhaust four alternating passes and rejects, then reject and fail on zero |
| fixed | Four passes on zero and four rejects on the other recording |
| silent | Both fail immediately with print_blob disabled |

Run from this directory with the pinned oracle environment.

```sh
python stacked_replay.py --subset survivor
python stacked_replay.py
python stacked_replay.py --seed 1474199
python -m unittest test_stacked_replay test_filtered_history test_mapped_replay
```

The [before report](reports/stacked-replay-before.json) preserves the
first mismatch per affected subset at 652958c4. The [same inputs](reports/stacked-replay.json)
and [fresh seed](reports/stacked-replay-fresh.json) share F278. Each
digest covers ordered programs and both response streams. The 121 distinct
current requests count once, outside the worker matrix. The pinned
[replay loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L372-L408)
and [exception annotation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L435-L477)
apply to every subset. See the [core retry loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L233-L276)
and the [stacked decorator tests](../implementations/python/tests/test_runner.py#L158-L207).
This law covers supplied V1 recordings. It does not measure discovery of
multiple origins, formatted tracebacks or worker-level choice metadata.

### Python replay divergence

[python-replay-divergence](replay_divergence.py) generates stream paths
up to three levels deep, sibling ordinals, integer bounds, cut positions,
seeds and budgets. Save a real V1 recording with the pinned generator,
then change the callback. One integer precedes the clones at each level
so the stream ordinal differs from the position in the parent's tape.
Predict the prefix from the original draws and the first mismatch from
the new program. Compare completed draws, clone returns, the exception
outcome and every output line through the [public driver](../baselines/python_replay.py)
in separate original and native processes.

| Stable subset | Required observation |
| --- | --- |
| F279 | The saved zero used as a Boolean reports position zero once |
| F280 | A clone over the saved zero returns before an immediate KeyError |
| exhausted | An extra draw at the end determines the warning even if a later attempt stops earlier |
| bounds | A rejected visit precedes the first incompatible interval |
| kind | Boolean replaces integer before a later overrun |
| clone_draw | The child cannot draw after the clone misses |
| clone_parent | The parent cannot continue drawing either |
| clone_return | A callback that returns after cloning still leaves a mismatch |
| clone_fail | A user exception after cloning ends replay on the first visit |
| retry | A fourth-visit failure cancels warnings from earlier visits |
| quiet | The exhausted schedule emits no warning at quiet verbosity |
| compatible | Alternating rejection and success uses all four attempts without a warning |

The pinned [retry and output code](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L233-L343)
applies to every row. The clone subsets also exercise [stream creation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L2522-L2569)
and [choice resolution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3527-L3555).
Run from this directory in the pinned oracle environment.

```sh
python replay_divergence.py --subset clone_parent
python replay_divergence.py
python replay_divergence.py --seed 1475117
python -m unittest test_replay_divergence test_stacked_replay
```

The [before report](reports/replay-divergence-before.json) uses the native
package at f02e953c and preserves the first witness in each affected subset.
The [repaired batch](reports/replay-divergence.json) and [fresh batch](reports/replay-divergence-fresh.json)
share two minimal regressions and all ten schedules of the initial shape.
They cover 232 distinct requests. The digest includes programs and both
response streams. No scores from the stacked exception law or the worker
matrix are added. This comparison checks sequential callbacks. Concurrent
ordering, graph replay, forced draws and errors in the output sink remain
outside these results.

### Filtered distances from a nonzero endpoint

The [anchored-history law](anchored_history.py) draws a positive origin,
width, divisor, failure threshold, seed and case budget. For each shape
draw in the positive interval and its negative reflection. Map the raw
choice to distance from the legal endpoint closest to zero. Reject
nonmultiples before testing the failure threshold. Require both a rejected
candidate and an accepted reduction on every search.

| Stable subset | Constraint |
| --- | --- |
| `lower`, `upper` | Search from the lower positive or upper negative endpoint |
| `lower_53`, `upper_53` | Move the interval away from zero by 2⁵³ |
| `lower_60`, `upper_60` | Repeat at 2⁶⁰ and require identical distance histories to the corresponding 2⁵³ search |
| Append `_replay` to any search ID | Consume the final recording and reproduce the failure |
| Append `_repair` to any search ID | Raise the threshold one past the minimum and require a passing event with the same blob |

The oracle checks the raw integer and its bounds, all five confirmation
calls, the candidate cache, adoption, and the smallest failing multiple by
enumeration. Exact comparisons also cover the order of rejected attempts,
the final event and the recording bytes. See the pinned [narrow distribution
fallback](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L379-L393),
[integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L143-L345)
and [anchor tests](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/tests/embedded/native/shrinker_integers_tests.rs).
The endpoint follows from the interval. The tests do not set a custom
shrink target.

From this directory, after building the C and Java workers and installing
the oracle dependencies, Lua 5.4 and dkjson, run the following commands.
Use seed 1476137 for the second batch.

```sh
python anchored_history.py --seed 1476001 --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker c ../implementations/c/build/worker --worker java 'sh ../implementations/java/worker.sh' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' --out ../.venv/anchors.json
python anchored_history.py --subset upper_60_repair --worker lua 'lua ../implementations/lua/worker.lua' --out ../.venv/repair.json
python recording_widths.py --scalar-edges --worker lua 'lua ../implementations/lua/worker.lua' --out ../.venv/edges.json
python -m unittest test_anchored_history
```

The [old Lua worker](reports/anchored-history-before.json) at 1eba3c0c
could replay both predicates but could not run these failing searches.
The [recheck](reports/anchored-history.json) and [fresh seed](reports/anchored-history-fresh.json)
share one shape and cover 558 distinct requests per measured path.
F281 and F282 have [minimal regressions](../implementations/lua/compare.py).
The separate [scalar envelope check](recording_widths.py#L76-L86) tests
signed powers of two from 2⁴⁸ through 2⁶² and both neighbors. Each
`scalar-positive` or `scalar-negative` case must match both envelopes
for one credit. Run either side with `--scalar-edges positive` or
`--scalar-edges negative`. F283 preserves the first mismatches in the [before
report](reports/lua-scalar-edges-before.json) and the [repair](reports/lua-scalar-edges.json).
None of these supplemental counts enter the ranked matrix.

## List schedules

[List schedule](list_schedule.py) crosses the required prefix with
random continuation, invalid sums and changed replay bounds. See the
pinned [length calculation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L268-L281),
[coin threshold](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1396-L1410)
and [choice repair](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3528).
Each generated history reaches the upper bound and rejects at least
one sum. The first ten prefixes agree before copy attempts begin.
Every callback, choice and verdict is compared through the full budget.

| Subset of list-schedule | Constraint |
|---|---|
| fixed | Draw the required integers without Boolean markers |
| variable | Force required markers without advancing the random stream |
| filtered | Suppress filter health checks and count only accepted sums |
| full | Replay the maximum length and fail at its sum |
| cut | Lower both bounds and replace a true marker with a forced stop |
| reopen | Replay the shorter blob under the initial bounds |
| repair | Raise the threshold by one on that same blob |
| omit | Supply no terminal slot at the new maximum |

Run from properties with the pinned oracle and built workers. Add
`--subset omit` or another ID to score just that step. Use
`--seed 1477119` for the second batch.

```sh
python list_schedule.py --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --worker c ../implementations/c/build/worker \
  --worker java 'sh ../implementations/java/worker.sh' --out /tmp/list-schedule.json
python -m unittest test_list_schedule
```

[Before](reports/list-schedule-before.json) and [intermediate](reports/list-schedule-raw.json)
use seed 1477001. The latter measured uncommitted Java filter and Lua
list changes on 9ec89000 before compound compression. The [recheck](reports/list-schedule.json)
and [fresh batch](reports/list-schedule-fresh.json) share eight requests.
F284–F287 distinguish Java rejection, Lua encoding, zero-width spans and
counted sweeps. The [earlier differences](reports/list-matrix-regressions.json)
retain matrix indices, seeds and first differing fields. These checks
supplement the fixed-prefix and variable-marker laws. No scores are pooled.

## List exhaustion

[List exhaustion](list_exhaustion.py) combines the list schedule's choice
validator with the pinned [rejection limits](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L169-L179)
and [health check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L653-L668).
Draw at least one positive integer. Set the divisor one above the
maximum possible sum. Each history uses the same element bounds, list
bounds, seed and valid-case budget under three settings.

| Law | Subset | Required observation |
|---|---|---|
| list-exhaustion | health | Stop at rejection 50 with filter_too_much |
| list-exhaustion | exhaust | Preserve the first 50 callbacks and stop unsatisfiable at 459 |
| list-exhaustion | release | Switch to divisor one and fill the budget, retaining the first ten choices or the shorter available prefix |
| list-precision-filter | accept | Pass all eleven draws for each of the six matrix precision shapes |
| list-precision-filter | thirds | Check divisibility of the mathematical sum before any machine integer conversion |

[Precision filters](list_precision_filter.py) reuse the indexed shapes
and XOR the matrix seeds with the campaign seed. They use the same
[marker and sum validation](list_schedule.py) and preserve the original
matrix budgets in the input descriptions. The executed budget is 11.
Use the five worker arguments from [list schedules](#list-schedules)
with either command. Select a named step with --subset.

```sh
python list_exhaustion.py --worker c ../implementations/c/build/worker --out /tmp/exhaust.json
python list_precision_filter.py --worker c ../implementations/c/build/worker --out /tmp/precision.json
python -m unittest test_list_exhaustion
```

Exhaustion seeds 1478001 and 1478149 share one three-step history.
See [before](reports/list-exhaustion-before.json), [recheck](reports/list-exhaustion.json)
and [fresh](reports/list-exhaustion-fresh.json). Precision seeds 0
and 1478161 have disjoint requests. See [before](reports/list-precision-filter-before.json),
[after C](reports/list-precision-filter-c.json), [second seed after C](reports/list-precision-filter-c-fresh.json),
[after Lua](reports/list-precision-filter.json) and [fresh](reports/list-precision-filter-fresh.json).
F288–F291 preserve the separate failures. The new laws leave the
fixed-prefix, variable-marker, scalar and list schedule checks intact.

## Dependent interval histories

[The law](dependent_history.py) draws two integer endpoints, then a third
integer inside their inclusive interval. It varies the outer bounds across
the small-pool cutoff and near ±2⁵³, the seed, a divisor and the valid
budget. It selects histories where the interval collapses between calls
ten and eleven and the third draw changes. This is an observable condition.
A trace alone cannot establish the internal source of a repeated value.

The pinned [span selection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3680)
and [proposal repair](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3528-L3554)
motivate these checks. [Independent constraints](oracle.py) include both
endpoint draws and the sorted dynamic interval, even when it is a singleton.
Replay expectations use the pinned writer on singleton tuples and check
the actual callback on each resulting blob.

| Subset | Parent | Constraint |
|---|---|---|
| before_copy | dependent-history | Ten valid cases match the longer prefix |
| copy | dependent-history | Case eleven has equal endpoints and a new third value |
| filtered | dependent-history | Filter the third value, preserve the first ten choice tapes and replace rejected cases |
| original | dependent-history | Replay the tenth triple and fail at its third value |
| reverse | dependent-history | Exchange the endpoints, preserving the third interval |
| repair | dependent-history | Raise the threshold on the same recording by one |
| collapsed | dependent-history | Replay the singleton with fresh choice constraints |
| stale | dependent-public | Retain the previous third value after collapse and stop each attempt before returning it |

The [public comparison](dependent_public.py) also runs the first seven
subsets using [one callback](../baselines/python_replay.py) under the
original and native imports. It compares draw sequences and termination,
including four attempts on a replay miss. The worker checks independently
compare choice metadata, full generation traces and canonical recordings.
Use --subset with either script. Run from properties with the pinned
oracle installed and native workers built.

```sh
python dependent_history.py --worker c ../implementations/c/build/worker \
  --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker java 'sh ../implementations/java/worker.sh' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --out /tmp/dependent-history.json
python dependent_public.py
python -m unittest test_dependent_history test_dependent_schedule
```

Use seed 1479001 (default) and --seed 1479137. Compare
[before](reports/dependent-history-before.json), [recheck](reports/dependent-history.json)
and [fresh](reports/dependent-history-fresh.json). The [public](reports/dependent-public.json)
[reports](reports/dependent-public-fresh.json) overlap with the worker
inputs and are scored separately. F292–F294 retain the predicate, replay
and unsigned cases. The [prior schedule](dependent_schedule.py) remains
independently runnable and exercises budgets including one and two.

For the [C mutation control](reports/dependent-history-control.json),
disable the five proposals in a temporary source file. The ten short
prefixes and forty replays still match. Every longer and filtered history
diverges at a choice node. This control contributes no native score.
Run from properties using the same compiler and json-c setup as the C worker.

```sh
cd ../implementations/c
sed 's/attempts = 5;/attempts = 0;/' hegel.c > build/no-copy.c
cc -O2 -I. -std=c11 -ffp-contract=off worker.c build/no-copy.c -ljson-c -lm -lz -o build/no-copy
cd ../../properties
python dependent_history.py --worker c-no-copy ../implementations/c/build/no-copy --out /tmp/no-copy.json
```

## Unsigned and wide intervals

The [unsigned law](unsigned_history.py) and [translated tails](wide_interval_history.py)
extend the dependent history and scalar shrink checks. They retain separate
scores. The pinned sampler uses [landmarks](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L285-L318),
[a narrow-window fallback](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L367-L397)
and [bounded integer draws](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1042-L1102).
The generated programs vary spans, seeds and budgets together. Trace comparison
includes rejected and adopted attempts, choice constraints and tagged integers.

| Parent | Independently runnable subset IDs | Required observation |
|---|---|---|
| unsigned-history | cross, cross_replay | Endpoints straddle 2⁶³ and the chosen value is on the high side. Replay that triple. |
| unsigned-history | upper, upper_replay | Translate the outer interval to end at 2⁶⁴ − 1 and replay the last triple. |
| unsigned-history | search, replay, repair | Require shrink rejection and adoption, check canonical bytes and raise the threshold on the same minimum. |
| wide-interval-history | positive, negative | Compare random offsets before copying, excluding the initial simplest draw when present. |
| wide-interval-history | positive_replay, negative_replay | Reproduce the first random triple and fail at its last value. |
| wide-interval-history | positive_repair, negative_repair | Exclude that value from the failure window, lowering the ceiling at the signed maximum. |

From properties, use either script and add e.g. `--subset negative_repair`
to the wide law. The defaults are 1480001 and 1480301. Repeat with
`--seed 1480157` and `--seed 1480477` respectively. For separate Racket
reports use only `--worker racket 'racket ../implementations/racket/worker.rkt'`.

```sh
python unsigned_history.py --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --worker c ../implementations/c/build/worker --worker java 'sh ../implementations/java/worker.sh' \
  --out /tmp/unsigned.json
python wide_interval_history.py --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/tails.json
python -m unittest test_unsigned_history
```

[Unsigned before](reports/unsigned-history-before.json), [after](reports/unsigned-history.json)
and [fresh](reports/unsigned-history-fresh.json) cover 132 distinct requests
across 140 executions per path after repair. [Tails before](reports/wide-interval-history-before.json),
[after](reports/wide-interval-history.json) and [fresh](reports/wide-interval-history-fresh.json)
cover 138 across 144. See F294–F297 for limitations and reduced programs.
The [control](reports/wide-interval-history-control.json) narrows the C
product width to 64 bits. Three traces on each side change while all
48 replay checks still pass. No control enters the score.

```sh
cd ../implementations/c
sed 's/product(s, n, /product(s, (u64)n, /g' hegel.c >build/short-width.c
cc -I. -std=c11 -O2 -ffp-contract=off build/short-width.c worker.c -ljson-c -lm -lz -o build/short-width
cd ../../properties
python wide_interval_history.py --worker c-short-width ../implementations/c/build/short-width --out /tmp/control.json
```

## Signed cardinality across a dependent interval

[cardinality-history](cardinality_history.py) complements the existing
signed-cardinality family. The pinned [sampler dispatch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L866-L888)
selects by endpoint representation. Even the F297 two-value interval uses
[large-integer sampling](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1104-L1256).
Vary cardinality near powers of two, the number below the seam, seed and
budget. Reflect with −x − 1 to preserve signed width. Keep only shapes
where both signs reach a crossing. Validate all dynamic constraints and
budget completion, then replay the actual crossing triple.

| Subsets of cardinality-history | Independent constraint |
|---|---|
| positive, negative | The endpoints straddle the signed limit and the last value lies beyond it. |
| positive_replay, negative_replay | Reproduce the selected triple at an inclusive failure threshold. |
| positive_repair, negative_repair | Raise the threshold by one, preserving the choices and V1 recording. |

Use the same worker arguments as unsigned-history and add Racket, or
run any one worker. Omit the subset for all six steps. Compare
[before](reports/cardinality-history-before.json), [same inputs](reports/cardinality-history.json)
and [fresh](reports/cardinality-history-fresh.json). Seeds 1481001 and
1481137 give 144 executions and 138 distinct requests per path.
The [low-byte control](reports/cardinality-history-control.json) changes
18 generated traces and zero replays. Keep controls outside the score.

```sh
python cardinality_history.py --seed 1481137 --subset negative_repair \
  --worker c ../implementations/c/build/worker --out /tmp/cross.json
cd ../implementations/c
cp hegel.c build/low-byte.c
sed 's/word(s) >> 32/word(s) >> 0/' big.inc >build/big.inc
cc -I. -O2 -ffp-contract=off -std=c11 worker.c build/low-byte.c -ljson-c -lm -lz -o build/low-byte
cd ../../properties
python cardinality_history.py --worker c-low-byte ../implementations/c/build/low-byte --out /tmp/control.json
```

## Shrinking from a large origin

[distant-history](distant_history.py) supplies a second layout to the
[anchored search law](anchored_history.py). The pinned [integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L164-L228)
probe distances from a clamped origin. Each generated program must reach
both an adopted change and a rejected shrink candidate. Compare all
normalized callbacks across the two widths for each sign, including five
confirmations, cache behavior and the final verdict. Independently check
that the V1 recording holds the unprojected choice. The earlier 18
anchored subsets keep their own seeds and scores.

| Subsets of distant-history | Required observation |
|---|---|
| lower_128, lower_190 | Measure from a positive lower bound and reduce to the first failing multiple. |
| upper_128, upper_190 | Reflect the interval and measure from its negative upper bound. |
| Append _replay to any of the four IDs | Reproduce the failure at the recorded minimum. |
| Append _repair to any of the four IDs | Raise the threshold by one and pass on the same recording. |

Use the six worker arguments from cardinality-history, or run one path
as below. Omit --subset for all twelve steps. Seeds 1481301 and 1481437
cover 372 distinct requests across 384 executions per path. See F298
and F299, the [before](reports/distant-history-before.json),
[after](reports/distant-history.json) and [fresh](reports/distant-history-fresh.json)
reports and the [narrow origin control](reports/distant-history-control.json).
In the control all 32 lower searches diverge at a shrink verdict and all
32 upper searches at a choice node. The 128 replay requests still match.

```sh
python distant_history.py --seed 1481437 --subset upper_190_repair \
  --worker c ../implementations/c/build/worker --out /tmp/upper.json
cd ../implementations/c
mkdir -p build/mutant
cp hegel.c build/mutant/
sed 's/wide origin;/distance origin;/' scalar.inc >build/mutant/scalar.inc
cc -I. -O2 -ffp-contract=off -std=c11 worker.c build/mutant/hegel.c -ljson-c -lm -lz -o build/narrow-origin
cd ../../properties
python distant_history.py --worker c-narrow-origin ../implementations/c/build/narrow-origin --out /tmp/narrow.json
```

## Copying a count

[Count copy histories](count_copy_history.py) and [late totals](count_total_history.py)
extend the existing [count](count_schedule.py) and [sum](total_schedule.py)
schedules. Both use the pinned [generation gate](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L716-L721),
[copy attempts and cache](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3709)
and [first failure check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L2867-L2929).
Both run with shrinking disabled. Each event must have exactly the
declared number of readings and the constraints reconstructed from that
count. A sum excludes the count itself. The observable copy witness is
a changed count equal to an earlier reading, with every surviving reading
unchanged. An extended packet must include a nonzero new reading. Values
alone cannot identify the internal source of a copy. The disabled copy
control checks which histories depend on that schedule.

| Parent | Subset IDs | Observation |
|---|---|---|
| count-copy-history | grow_prefix, trim_prefix | Stop after ten valid cases. |
| count-copy-history | grow_extended, trim_extended | Extend the budget and check the transition at callback eleven. |
| count-copy-history | grow_sized, trim_sized | Divide the maximum by the new count, using one for an empty packet. |
| count-copy-history | grow_filtered, trim_filtered | Reject some early totals, preserve the first ten choice traces and replace rejected cases. |
| count-copy-history | grow_replay, trim_replay | Fail on the selected sum. A shortened packet must drop unread choices when written again. |
| count-copy-history | grow_repair, trim_repair | Raise the threshold by one on the same input tape. |
| count-total-history | scan, stop | Identify a new total after ten passes. Stop one valid case before its first occurrence. |
| count-total-history | fail | Fail on exactly that sum and preserve the entire preceding history. Check four confirmations and a final recorded callback. |
| count-total-history | replay, repair | Reproduce the first failure and then raise the threshold above every possible total. |

Seeds 1482001 and 1482167 pair each growth campaign with a trimming
campaign at the next seed. See [before](reports/count-copy-history-before.json),
[after](reports/count-copy-history.json), [fresh limits](reports/count-copy-history-limits.json)
and [repaired fresh](reports/count-copy-history-fresh.json). Late totals
use 1482401 and 1482537. See [before](reports/count-total-history-before.json),
[after](reports/count-total-history.json) and [fresh](reports/count-total-history-fresh.json).
F300–F302 retain the witnesses. Use either script with the same six
workers or run one subset as shown. Set GSON_JAR as in the Kotlin
maintenance notes. Use the pinned Python environment for the producer.

```sh
python count_copy_history.py --seed 1482001 \
  --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
  --worker racket 'racket ../implementations/racket/worker.rkt' \
  --worker java 'sh ../implementations/java/worker.sh' --out /tmp/copy.json
python count_total_history.py --seed 1482537 --subset fail \
  --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/total.json
python -m unittest test_count_histories
```

The [Kotlin controls](reports/count-copy-history-control.json) disable
the five copy attempts or use the JVM compressor for every recording.
The first changes 35 generated histories. The second changes four replay
envelopes while preserving their decoded choices. The [Lua control](reports/count-total-history-control.json)
omits one confirmation and changes all eight failure histories. The
controls have no native score. Use temporary sources to reproduce them.

```sh
cd ../implementations/kotlin
mkdir -p build/no-copy build/jdk
sed 's/^        repeat(5) {$/        repeat(0) {/' Aufheben.kt >build/no-copy/Aufheben.kt
sed '/if (raw.size() <= 8192) return/d' Aufheben.kt >build/jdk/Aufheben.kt
for name in no-copy jdk; do
  kotlinc "build/$name/Aufheben.kt" Worker.kt -cp "$GSON_JAR" -include-runtime -d "build/$name.jar"
done
cd ../../properties
python count_copy_history.py --out /tmp/control.json \
  --worker kotlin-no-copy "java -cp ../implementations/kotlin/build/no-copy.jar:$GSON_JAR aufheben.WorkerKt" \
  --worker kotlin-jdk "java -cp ../implementations/kotlin/build/jdk.jar:$GSON_JAR aufheben.WorkerKt"
dir=$(mktemp -d)
cp ../implementations/lua/*.lua "$dir/"
sed 's/for i = 1, 5 do/for i = 2, 5 do/' ../implementations/lua/protocol.lua >"$dir/protocol.lua"
python count_total_history.py --worker lua-short "lua $dir/worker.lua" --out /tmp/short.json
```

### Nested marker alignment

[nested-marker-history](nested_marker_history.py) exercises the pinned
[byte threshold](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1392-L1409),
[forced slots](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3420-L3440)
and [proposal repair](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3528-L3555).
Draw two to four rows and a trailing integer. Require a full first row
and an early stop in another row in the first ten calls. The row minimum
varies from one to three, the extra capacity from one to three and the
symmetric integer bound ranges over 3, 128, 129 and 32768.

| Subset | Required observation |
| --- | --- |
| prefix | Ten callbacks with reconstructed marker types, forced flags and constraints |
| extended | Same ten calls followed by the rest of an 11–21 case schedule |
| nested | Replay a separately serialized full tuple including the trailing integer |
| replace | Overwrite the first forced continuation with false and its forced stop with −1, preserve sibling values and normalize the recording |
| project | Replay the first row alone at its exact failure sum |
| repair | Pass on the same recording with the threshold raised by one |

Explicit oracle replay exposes callback values. The expected final nodes
come from the generation trace and are checked against the shape. The
recording is built independently from the rows and checked against a
forced scalar recording. The first [witness](reports/nested-marker-history-before.json)
uses seed 0, budget 11 and rows [−1, 3] and [3] followed by 119.
The [same inputs](reports/nested-marker-history.json) and
[fresh batch](reports/nested-marker-history-fresh.json) contain 114 distinct
requests in 120 executions per path. Select one step with `--subset replace`
or omit that flag for all six.

```sh
python nested_marker_history.py --seed 1483001 --out /tmp/nested.json \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
  --worker racket 'racket ../implementations/racket/worker.rkt' \
  --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker java 'sh ../implementations/java/worker.sh' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'
python -m unittest test_nested_marker_history
```

Repeat with seed 1483149. The [mutation](reports/nested-marker-history-control.json)
uses the high byte for continuation. It changes all twenty generation
traces and leaves the forty replay checks intact on seed 1483001.

```sh
cd ../implementations/kotlin
mkdir -p build/marker
sed 's/(word() and 255L)/((word() ushr 56) and 255L)/' Aufheben.kt >build/marker/Aufheben.kt
kotlinc build/marker/Aufheben.kt Worker.kt -cp "$GSON_JAR" -include-runtime -d build/marker.jar
cd ../../properties
python nested_marker_history.py --out /tmp/high-byte.json \
  --worker kotlin-high-byte "java -cp ../implementations/kotlin/build/marker.jar:$GSON_JAR aufheben.WorkerKt"
```

### Signed ties after filtering

[signed-tie-history](signed_tie_history.py) combines the pinned
[sign pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L142-L162),
[distance search](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L164-L310)
and [two-sided probes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L320-L341).
For distance d in 1–5, keep odd multiples of d by filtering a reading
k(x + d) for divisibility by 2d|k|. Vary the interval, seed, magnitude
of k and valid-case budget (1–15). The first valid draw fails. The
[filtered history](filtered_history.py) separately checks earlier passes
and a cutoff one valid case short.

| Subset | Constraint and observable |
| --- | --- |
| positive | Positive scale. Start below −d, reject zero, accept the reflected choice, reach d |
| negative | Negate every reading, preserve each choice, verdict, acceptance flag and recording |
| exclude | On the negative scale fail only for nonnegative readings. Reach −d |
| replay | Decode the recorded d, fail and retain the tape |
| repair | Run that recording under the narrower predicate and pass |
| opposite | Decode the new −d recording and fail |

Enumerate the entire small domain independently, ordering by absolute
value and preferring the positive sign on ties. Require both signs of
the minimum to be tried. Detect duplicate shrink callbacks and incorrect
acceptance even if the result is right. Seed 140218, budget 10, bounds
−137 through 140, d = 4 and k = 7 start at −92. The
[original worker comparison](reports/signed-tie-history-before.json)
records the unsupported Kotlin searches. The [rerun](reports/signed-tie-history.json)
and [fresh batch](reports/signed-tie-history-fresh.json) cover 144 distinct
requests per path. The public Python comparisons use the same inputs
in isolated processes, checking callback order, exception arguments
and the four attempts on a repaired recording.

```sh
python signed_tie_history.py --seed 1484001 --out /tmp/ties.json \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
  --worker java 'sh ../implementations/java/worker.sh' \
  --worker racket 'racket ../implementations/racket/worker.rkt' \
  --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'
python signed_tie_public.py --seed 1484001
python -m unittest test_signed_tie_history
```

Repeat both campaigns with seed 1484153. Add `--subset exclude` to
either command to isolate one named step. The [control](reports/signed-tie-history-control.json)
changes the sign preference for equal magnitudes. All 36 searches differ
and all 36 replays still match.

```sh
cd ../implementations/kotlin
mkdir -p build/tie
sed 's/abs()\*two - if (x > zero)/abs()*two - if (x < zero)/' Aufheben.kt >build/tie/Aufheben.kt
kotlinc build/tie/Aufheben.kt Worker.kt -cp "$GSON_JAR" -include-runtime -d build/tie.jar
cd ../../properties
python signed_tie_history.py --out /tmp/control.json \
  --worker kotlin-negative "java -cp ../implementations/kotlin/build/tie.jar:$GSON_JAR aufheben.WorkerKt"
```

### List transfers and exhausted shrink prefixes

The pinned [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3345-L3374)
distinguishes cached executions, strict prefixes and probes with extra slots.
A [forced choice](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3420-L3449)
can finish a recorded list when replay has no next marker. The distinction
is visible before the callback receives a list. Both laws use the
[sequence and sum assertions](oracle.py) to check complete and partial
choice nodes, phases, verdicts, improvements and confirmations.

| Parent law | Subset IDs | Required observation |
| --- | --- | --- |
| [list-transfer-history](list_transfer_history.py) | pair, grow | Same failing pair and minimum. Preserve interruptions for fixed length two and minimum two with maximum 3–5. Require an extension beyond two during shrinking |
| list-transfer-history | pair_replay, grow_replay | Decode two distinct recordings to the same minimum |
| list-transfer-history | pair_repair, grow_repair | Move both ends of the failure window up by one. Both recordings pass |
| [list-cap-history](list_cap_history.py) | interrupt | Run until a shrink attempt uses two slots per element at maximum length but has no stop. No list reaches the predicate |
| list-cap-history | complete, repair | Encode the partial choices without a stop. Require replay to supply the forced stop, fail at the exact sum and pass one higher |

The transfer generator chooses nonnegative elements up to h and a lower
failure threshold t with h < t < 2h. The least pair is [t − h, h].
Seed 1 with h = 7, window 9–12 and budget 16 first fails on [4, 6].
Two interruptions for the fixed pair become 38 at maximum three. The
[control](reports/list-transfer-history-control.json) suppresses repeated
equal-length partial paths. It changes all eight growing searches while
preserving the fixed pairs and replays.

The cap generator varies required length, maximum 2–4, element bounds,
threshold, seed and budget. The [reduced regression](reports/kotlin-list-shrink-1485187-intermediate.json)
at seed 6018027440425668119 and budget eight interrupts after true, 1,
true, 0. The [intermediate implementation](reports/list-cap-history-control.json)
prematurely supplied false on all eight searches. The same four choices
replayed as a blob give [1, 0]. [F306](../docs/findings.json) preserves
this distinction.

Run from properties after worker setup. Select any step by adding
`--subset` and its ID to either command. Replace the seed with 1485127
for transfer and 1485289 for cap to repeat the fresh campaigns.

```sh
for spec in 'transfer 1485001' 'cap 1485211'; do
  set -- $spec
  python "list_${1}_history.py" --seed "$2" --out "/tmp/$1.json" \
    --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
    --worker java 'sh ../implementations/java/worker.sh' \
    --worker racket 'racket ../implementations/racket/worker.rkt' \
    --worker lua 'lua ../implementations/lua/worker.lua' \
    --worker python 'python -S ../implementations/python/worker.py' \
    --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'
  python list_shrink_public.py "$1" --seed "$2"
done
python -m unittest test_list_shrink_history
```

Reproduce the controls with the Kotlin toolchain. Removing the budget
guard recreates the intermediate implementation's cap behavior.

```sh
cd ../implementations/kotlin
mkdir -p build/partial build/early
sed 's/it.size > prefix.size/it.size >= prefix.size/' Aufheben.kt >build/partial/Aufheben.kt
sed '/if (forced && shrinking && choices.size == saved!!.size) throw MissingChoice()/d' Aufheben.kt >build/early/Aufheben.kt
for name in partial early; do
  kotlinc "build/$name/Aufheben.kt" Worker.kt -cp "$GSON_JAR" -include-runtime -d "build/$name.jar"
done
cd ../../properties
python list_transfer_history.py --out /tmp/partial.json \
  --worker kotlin-partial "java -cp ../implementations/kotlin/build/partial.jar:$GSON_JAR aufheben.WorkerKt"
python list_cap_history.py --out /tmp/early.json \
  --worker kotlin-early "java -cp ../implementations/kotlin/build/early.jar:$GSON_JAR aufheben.WorkerKt"
```

### Filtering during list transfer

[filtered-transfer-history](filtered_transfer_history.py) extends the
[list transfer law](#list-transfers-and-exhausted-shrink-prefixes).
Check rejection against the pinned [generation loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L633-L665)
and [bounded shrink probes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3345-L3374).
Choose a maximum length of 3–5, an element bound h from 4, 5, 7, 8,
9 and 12, a divisor d from 2–4, a seed and a valid-case budget of
4–20. Require at least two elements. Let t be the first multiple of d
above h. Keep only totals divisible by d.

| Subset | Required observation |
| --- | --- |
| exact | Fail at t. The first failure has more than two elements. Observe a rejected generated list and an accepted shortening |
| widen | Fail from t − d + 1 through t + d − 1. Reject an attempted sum inside that interval. Preserve the complete trace and recording |
| replay | Decode the minimum under the wider predicate and reproduce the failure |
| repair | Raise the lower limit to t + 1 and pass on the same bytes |

Only t can survive the filter inside either window. Enumerate all pairs
in choice order to check the minimum independently. Validate the marker
flags and interrupted prefixes, the rejection order and each accepted
improvement. Seed zero, budget ten, h = 7, d = 3 and maximum four
start with a failure on [4, 3, 0, 2]. Callback index 17 rejects
[4, 3, 0, 0]. The minimum is [2, 7]. The [control](reports/filtered-transfer-history-control.json)
puts the window before the filter. It changes four generation verdicts,
three shrink verdicts and one acceptance flag as the first differences.
The narrow window and both replay subsets still match.

From properties after worker setup, run both commands with seed
1486001 and then 1486127. Select one step with `--subset widen` or
any other ID above. The public comparison counts repeated inputs once
within each batch. It uses isolated original and native Python imports.

```sh
python filtered_transfer_history.py --seed 1486001 --out /tmp/filtered-transfer.json \
  --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
  --worker racket 'racket ../implementations/racket/worker.rkt' \
  --worker java 'sh ../implementations/java/worker.sh'
python list_shrink_public.py filtered --seed 1486001
python -m unittest test_filtered_transfer_history
dir=$(mktemp -d)
cp ../implementations/lua/*.lua "$dir/"
sed '/^    if residue ~= 0/i\    if p.fail_at and p.fail_through and sum >= p.fail_at and sum <= p.fail_through then return false end' \
  ../implementations/lua/protocol.lua >"$dir/protocol.lua"
python filtered_transfer_history.py --worker lua-first "lua $dir/worker.lua" --out /tmp/first.json
```

### Filtered pair budgets and redistribution

[pair-filter-history](pair_filter_history.py) combines the fixed-pair
window and filtered history laws. Check the pinned [valid budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L633-L665),
[prefix handling](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3345-L3374)
and [coupled reductions](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L357-L465).
Draw pairs in [0, h] with h from 5, 7, 9, 16, 127, 128, 255,
256 and 32768. Vary a 32-bit seed, budget 4–10 and divisor d from
2–5. Require a new final total t divisible by d, at least three
divisible sums, at least one rejection and room to transfer one unit
from left to right. Let v count divisible sums.

| Subset ID | Required observation |
| --- | --- |
| raw | Fail exactly at t on the last draw. Finish at [t − min(t, h), min(t, h)] |
| short | Keep divisible sums. Pass at v − 1 valid cases with the exact callback prefix |
| filtered | Fail at v. Relabel indivisible sums as rejects in generation and shrinking. Preserve attempts, acceptance, interruptions, minimum and recording |
| replay | Reproduce t from the actual recording |
| repair | Fail only at t + d. The saved pair passes |

Seed zero, h = 9, d = 2 and budget eight yield totals 0, 9, 8, 8, 13,
11, 6 and 16. The minimum [7, 9] encodes as
`AAIAAAAACgEAAAAHAAoBAAAACQ==`. In a separate C build omit the call to
`pair_balance(s)` in pass 7 of pair.inc. The [control](reports/pair-filter-history-control.json)
changes the acceptance flag at index 29 in this witness. It changes
nine raw and nine filtered searches and preserves all short and replay
runs. See the [before](reports/pair-filter-history-before.json),
[after](reports/pair-filter-history.json) and [fresh](reports/pair-filter-history-fresh.json)
reports. The [public](reports/list-pair-public.json) and
[fresh public](reports/list-pair-public-fresh.json) reports measure
original and native Python callbacks and outcomes separately.

From properties/ use either seed 1487001 or 1487129. Substitute any
subset ID or omit the option for the whole law.

```sh
python pair_filter_history.py --seed 1487001 --subset filtered --worker c ../implementations/c/build/worker --out pair-run.json
python list_shrink_public.py pair --seed 1487001 --subset filtered
python -m unittest test_pair_filter_history
```

### Health checks during filtered pair searches

[pair-health-history](pair_health_history.py) extends the
[filtered pair law](#filtered-pair-budgets-and-redistribution) and keeps the
scalar filter checks separate. The pinned runner checks
[50 discards before ten valid cases](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L652-L671)
and independently enforces an [invalid budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L1328-L1340).
Vary h from 63, 100, 127, 128, 255 and 256, target t from h+1 to
2h−2, 32-bit seed and valid budget 2–10. Draw two integers in [0,h].
Keep multiples of t and fail at t. Require an actual health stop,
later failure, accepted transfer and exhaustion in the companion run.

| Subset ID | Required observation |
| --- | --- |
| strict | Stop at the fiftieth rejection with filter_too_much |
| late | Suppress that check. Keep the exact strict prefix, reach t and shrink to [t−h,h] |
| partial | Change divisor to 2h+1. Preserve the prefix. With v valid pairs, pass on rejection 459+100v before reaching the valid budget |
| empty | Raise the lower bound to one. All 459 attempts reject and the run is unsatisfiable |
| replay | Restore the default health check and reproduce the late failure from its bytes |
| repair | Raise the target to t+1 and pass on the same recording |
| blocked | Draw one to 2–5 integers in [1,d+1] with d from 2–5. Add four to the budget. Reject a sum strictly between d and 2d even when it falls in the failure interval |

Seed zero with h=127, t=149 and budget nine reaches [94,55] at
callback 76. The minimum records as `AAIAAAAACgEAAAAWAAoBAAAAfw==`.
The default check stops at callback 51. The [control](reports/pair-health-history-control.json)
changes the C health cutoff to 49 and the invalid budget comparison
from > to >=. Strict, partial and empty stop one call early on all
six examples. The other four subsets remain exact.

[pair-filter-edges](pair_filter_edges.py) tests the same rejection order
on signed lists of length 1–3 in [−6,6]. For d in 2,3,5,7 and k from
−2 to 1, `inside` fails only strictly between kd and (k+1)d.
The `left` and `right` subsets include one endpoint. The oracle fails
on 12 left and 10 right requests. C and Java still report unsupported
on all 16 requests per endpoint. See [before](reports/pair-filter-edges-before.json)
and [after](reports/pair-filter-edges.json).

Run from properties/ with any named subset, or omit the selector.
For the health history use seeds 1488001 and 1488127.

```sh
python pair_health_history.py --seed 1488001 --subset strict --worker c ../implementations/c/build/worker --out strict.json
python list_shrink_public.py health --seed 1488001 --subset strict
python pair_filter_edges.py --subset inside --worker java 'sh ../implementations/java/worker.sh' --out inside.json
python -m unittest test_pair_health_history test_pair_filter_history
```

### Signed singleton lists and scalar replay

[singleton-history](singleton_history.py) wraps one integer in a fixed
list. The pinned Python 0.6.1 list generator
(`hegel/generators/collections.py` lines 165–214 and 221–266) calls
the [collection driver](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L432-L437).
There is no continuation choice at fixed length one. The
[integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L187-L345)
can try both signs at a given distance. Compare both shapes through
generation, five confirmations, every attempt, the final draw and its
recording. The shared oracle also checks the scalar projection on
fixed singleton lists outside these campaigns.

Generate intervals crossing zero, divisors 2–5, signed cutoffs with
magnitudes from 1 to 32767, seeds and budgets 3–16. Keep multiples
of the divisor. Fail on the side away from zero, including the cutoff.
The main subset requires generation and shrink rejections and an
accepted reduction to the nearest permitted multiple. Seed 0, bounds
[−100,100], divisor 2 and cutoff −9 reduce −32 to −10. Both recordings
are `AAEAAAAACgEAAAD2`.

| Subset ID | Required observation |
| --- | --- |
| scalar | Check the integer predicate, rejection order and each accepted decrease in magnitude |
| single | Wrap every draw and preserve the exact scalar choices, acceptance decisions and bytes |
| unbox | Reopen the list recording as a scalar |
| box | Reopen the scalar recording as a list |
| repair | Move the failure boundary one unit beyond the observed value and pass on the scalar recording |
| nearer | In [singleton-stalled](singleton_stalled.py), record the nearest admissible multiple in a singleton domain and reproduce failure under the wider list constraints |

The stalled subset selects searches whose recorded result has greater
magnitude than the nearest failing multiple. It scores all six steps.
Seed 134, budget 9, bounds [−723,941], cutoff 127 and divisor 3
produce 483. The nearer recording for 129 also fails. Keep this
observation distinct from the cases that reach the endpoint.

Run from properties/ with seeds 1489001 and 1489127. Omit the subset
selector to measure all steps. The controls insert forced true and
false flags around the singleton integer in the Python reducer's
`nodes` function. This changes every singleton search on the first
seed in [both](reports/singleton-history-control.json)
[groups](reports/singleton-stalled-control.json), preserving scalar
searches and explicit replays.

```sh
python singleton_history.py --subset single --worker c ../implementations/c/build/worker --out single.json
python singleton_stalled.py --subset nearer --worker racket 'racket ../implementations/racket/worker.rkt' --out nearer.json
python list_shrink_public.py singleton --seed 1489001
python list_shrink_public.py stalled --seed 1489001
python -m unittest test_singleton_history
```

The optional differential families use the scalar parent's Hegel
stream, seed salt and budget. Only the list wrapper changes. Repeat
with 1489397 for the second batch.

```sh
python differential.py --seed 1489187 --vary-budget --cases 16 \
  --family singleton-crossing-window --family singleton-negative-window \
  --family singleton-divisible-window --family singleton-shifted-window \
  --out wrapped.json --worker python -S ../implementations/python/worker.py
python report_matrix.py reports/singleton-crossing-before.json \
  --worker python 'python -S ../implementations/python/worker.py' --out reduced.json
```

### Signed pairs and filtered windows

The supplemental parent [signed-pair-history](signed_pair_history.py#L9-L60)
specializes [pair-filter-history](pair_filter_history.py#L39-L112) to two
integers with equal bounds spanning zero. In the pinned
[integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L357-L465),
redistribution can preserve a sum even as one component grows. Compare
coordinates lexicographically by magnitude, positive first on ties.
For a novel last sum t divisible by d, the expected right component is
t clamped to the input interval. The left gets the remainder.

| Subset | Required observation |
| --- | --- |
| raw | The first failure is the final generated pair. Check accepted moves and decoded recording. |
| short | One fewer valid draw stops at the preceding accepted generation. |
| filtered | Reject nonmultiples during generation and shrinking. Preserve the complete sequence of choices. |
| wide | Widen failure by d−1 on each side. Require a rejected sum inside the new interval and identical attempts. |
| replay | Replay the actual recording against the exact sum. |
| repair | Move failure to t+d and require the same draws to pass. |

From this directory, omit the subset argument to run every step.
Use seed 1490127 for the second batch.

```sh
python signed_pair_history.py --seed 1490001 --subset wide --out wide.json \
  --worker python 'python -S ../implementations/python/worker.py'
python list_shrink_public.py signed --seed 1490001 > public.json
python differential.py --seed 1490187 --cases 24 --vary-budget \
  --family pair-crossing-window --family pair-divisible-window \
  --out sweep.json --worker python -S ../implementations/python/worker.py
python -m unittest test_signed_pair_history
```

The two sweep families use the scalar parents' streams with a fixed pair
wrapper. [F312](../docs/findings.json) records the zero probe regression.
The [control](reports/signed-pair-history-control.json) returns immediately
from Python's transfer pass for signed lists. It changes nine of ten
traces in each of raw, filtered and wide. The [prior zero-based
law](reports/pair-filter-history.json) remains independently runnable.

### Filter removal on signed pairs

[signed-pair-relax](signed_pair_relax.py#L10-L41) starts at the wide
step of signed-pair-history. The parent window contains one multiple t
of d. Keep the bounds, seed and original generation budget. Check four
subsets separately on seeds 1490001 and 1490127.

* `relax` removes divisibility. Check every completed callback and require
  the nearest endpoint to zero, with the right coordinate clamped and
  the recorded bytes decoded independently.
* `replay` reproduces that nearer failure.
* `refilter` uses the same blob and restores divisibility. The request
  includes `observe_rejection: true` to ask the worker for the rejected
  callback, choices and re-encoded blob. A generic error earns no match.
* `repair` removes divisibility and restores the original singleton
  failure interval. The same recording must pass.

Original Python exposes the same four attempts and DidNotReproduce on
the last two replay variants. Distinguish these public observations from
the internal callback verdict implied by the sum. The [control](reports/signed-pair-relax-control.json)
changes reject to pass in the Lua worker and fails all ten refilter checks.

```sh
python signed_pair_relax.py --seed 1490001 --subset refilter --out refilter.json \
  --worker lua 'lua ../implementations/lua/worker.lua'
python list_shrink_public.py relax --seed 1490127
python -m unittest test_signed_pair_history
```

The independent [inspection regressions](reports/signed-pair-inspection.json)
exercise [sign replacement](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L142-L165)
and [stalled individual search](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211).
Use the pair sweep command above with 32 cases and seeds 1491187 and
1491397. Replay [the saved reduction](reports/lua-signed-1491187.json)
as well as the generated inputs with `report_matrix.py`.

### Signed pair pass order

[signed-pair-passes](signed_pair_passes.py#L10-L85) uses two seed and
bound pools from small filtered searches. Hegel samples domains without
replacement in each pool and draws budgets and both window edges. For
divisor d the only eligible failing sums are d and 2d. Each accepted
move and its successor are checked against the realized search history.
A final failure alone cannot establish which passes ran.

| Subset | Required path | Pinned source |
| --- | --- | --- |
| sign | An accepted flip from [−x, y] to [x, y] immediately precedes acceptance of [x−1, y−1]. | [sign flip](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L142-L165), [offset](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L91-L101) |
| inspect | After bisection, reject [x+1, y] for negative x before accepting [x+1, y−1]. | [individual search](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211) |
| replay | The inspection search records [0, d]. Require its actual blob to fail at exactly d. | [replay construction](pair_filter_history.py#L105-L112) |
| repair | Keep the same choices and move the exact target to 2d. Require a pass. | [changed predicate](pair_filter_history.py#L105-L112) |

Run from this directory. Omit the subset flag for all four steps.
Use seeds 1492001 and 1492127 for the law and 1492187 and 1492397 for
the two scalar-parent streams wrapped in fixed pairs.

```sh
python signed_pair_passes.py --seed 1492001 --subset sign --out sign.json \
  --worker python 'python -S ../implementations/python/worker.py'
python list_shrink_public.py passes --seed 1492127
python differential.py --seed 1492187 --vary-budget --cases 32 \
  --family pair-crossing-window --family pair-divisible-window \
  --out sweep.json --worker python -S ../implementations/python/worker.py
python -m unittest test_signed_pair_history
```

In separate copies of the Python reducer, delay offset lowering until
the scheduled pass or omit the individual inspection pass. These
[controls](reports/signed-pair-passes-control.json) changed one sign
trace and six inspection traces respectively. The other five sign
histories had the same observable traces with the delayed offset.
[Recheck sources](reports/signed-pair-pass-recheck.json) include the
original discoveries, category reductions and single-pass experiment.

### Signed pair precision

[signed-pair-precision](signed_pair_precision.py#L9-L66) specializes
[pair-filter-history](pair_filter_history.py#L39-L112) to opposite signs
and a novel total t that changes when converted to binary64. Hegel varies
the two bounds, seed, generation limit, stopping point and divisor. The
pinned [redistribution pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L363-L400)
works in integers. Since the original values have opposite signs, the
sum fits in one slot. Check the minimum [0, t] and decode the tape.

| Subset | Observable requirement |
| --- | --- |
| raw | The first failure is the selected pair and transfer preserves the exact total. |
| rounded | Replay against the nearest binary64 integer target and require a pass with unchanged choices. |
| short | With divisibility enabled, stop one valid draw before failure. |
| filtered | Restore the last valid draw. Keep all attempts, including rejections and interruptions. |
| replay | Replay the actual blob against the exact target and require failure. |
| repair | Move the target by one divisor and require a pass. |

From this directory, omit `--subset` for all six steps. Use seeds
1493001 and 1493127 for the two batches. The separate pair sweeps use
1493187 and 1493397.

```sh
python signed_pair_precision.py --seed 1493001 --subset rounded \
  --worker c ../implementations/c/build/worker --out rounded.json
python list_shrink_public.py precision --seed 1493127
python differential.py --seed 1493187 --vary-budget --cases 40 \
  --family pair-crossing-window --family pair-divisible-window \
  --out sweep.json --worker ../implementations/c/build/worker
python -m unittest test_signed_pair_history.SignedPrecision
```

[Control](reports/signed-pair-precision-control.json) in a separate C
build, cast the sum in `pair_balance` to `double` and back to `distance`.
Each full search subset lost four acceptance flags and two choice-node
matches. Short searches and all replay subsets still matched.

## Filter parity beyond binary64 precision

The [precision extension](filtered_precision_history.py) of
[filtered history](filtered_history.py) keeps the original small-offset
checks independently runnable. Hegel draws a symmetric interval, seed,
window, offset parity, odd scale and budget together. Translate by
±(2⁵⁵+6). The [pinned integer reducer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L187-L340)
works on the raw choice. The
[pinned gap and divisor tests](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/tests/embedded/native/shrinker_integers_tests.rs#L197-L240)
motivate checking the accepted distances even when a displayed value
loses its last bit if rounded. The base trace is an invariant here
and receives no second score.

Use either `positive` or `negative` as the scale prefix. Each ID below
belongs to `filtered-precision-history` and selects one request per
program via `--subset`. For example use `negative_reject` for the
reversed scale and the changed filter.

| Stable IDs | Required observation |
| --- | --- |
| positive_short, negative_short | Stop after the penultimate valid reading despite rejections. |
| positive, negative | Preserve every raw node and verdict, five confirmations and the blob. Require accepted and rejected shrink attempts and verify the minimum by enumeration. |
| positive_replay, negative_replay | Decode the saved raw integer and fail in the displayed interval. |
| positive_reject, negative_reject | Increase offset and both limits by one. The odd reading stays inside but must be rejected before the predicate. |
| positive_repair, negative_repair | Keep the even reading and move the interval beyond it. Require a pass. |

The first witness at seed 2135 draws from −38 through 38. With scale
one and offset 36028797018963975, four valid cases pass and five expose
a failure. Tape `AAEAAAAACgEAAAAD` records 3. Replaying after the one-unit
change produces 36028797018963979. See [before](reports/filtered-precision-history-before.json),
[rerun](reports/filtered-precision-history.json), [fresh](reports/filtered-precision-history-fresh.json)
and [raw parity mutation](reports/filtered-precision-history-control.json).
The [public Python comparison](filtered_precision_public.py) checks
callback sequences and exception arguments on the same inputs. A worker
reports one replay event. The public runner retries four times on either
miss. [First](reports/filtered-precision-public.json) and
[fresh](reports/filtered-precision-public-fresh.json) comparisons are separate
from native worker scores.

From this directory after building the worker run

```sh
python filtered_precision_history.py --worker cobol ../implementations/cobol/build/worker --out /tmp/history.json
python filtered_precision_history.py --seed 1494127 --subset negative_reject --worker cobol ../implementations/cobol/build/worker --out /tmp/reject.json
python filtered_precision_public.py --seed 1494127
python -m unittest test_filtered_history
```

To reproduce the control from implementations/cobol, compile a separate worker.

```sh
sed 's/function mod(ah-projected, divisor)/function mod(ah-value, divisor)/' worker.cob >/tmp/raw-parity.cob
cobc -free -x -o /tmp/raw-parity /tmp/raw-parity.cob -lz
cd ../../properties
python filtered_precision_history.py --worker raw-parity /tmp/raw-parity --out /tmp/control.json
```

## First diffuse integer and following tuple draw

The pinned [large constants](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L287-L318)
start at 65535 on the positive side. The
[wide sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1030-L1101)
passes the probability of an empty category to the next category.
Use a lower bound above 32767 to exclude the curated values. Keep
the span at least 256 even when the maximum drops from 65535 to
65534. An endpoint selection would track the maximum. Instead require
the peer's corresponding raw draw to land below 65531. The
[scalar law](diffuse_history.py) uses the count of all generation
callbacks, including rejected readings, to identify that draw.

At seed 300891, bounds 57344 through 65535, the tenth callback reaches
65535. With maximum 65534 it gives 63262. With the constant present
and offset one, discard odd readings and fail at 64519 through 65536.
Five valid cases reach the failure. The minimum raw choice 64519
uses a third byte to preserve its sign in `AAEAAAAACgMAAAAH/AA=`.
The law checks the bytes directly as well as replay and the independently
enumerated minimum.

| Parent | Stable subset IDs | Constraints and observations |
| --- | --- | --- |
| diffuse-history | absent | Remove the constant, accept every raw draw and stop at the same callback index. |
| diffuse-history | positive_short, negative_short, positive, negative | Apply the [precision law](#filter-parity-beyond-binary64-precision) to the same shifted and reversed intervals. Only full runs must hit 65535, accept a reduction and reject a shrink probe. |
| diffuse-history | positive_replay, negative_replay, positive_reject, negative_reject, positive_repair, negative_repair | Preserve the three-byte integer through failure, parity rejection inside the window and a repaired predicate. |
| diffuse-tuple | following, nested | Draw another integer after selecting 65535. Nest and map the first leaf while preserving both choice nodes and the second draw. |

The [tuple law](diffuse_tuple.py) includes seed four, budget one,
bounds 65000 through 65535 followed by 0 through 123. Expect
[65535, 71]. The [two controls](reports/diffuse-tuple-control.json)
distinguish a truncated first value (−1) from skipping the index draw
and changing only the second value (47). The minimal storage
regression is a singleton tuple fixed at 32768, seed zero and
budget one. See the [native checks](../implementations/cobol/Makefile).
The [scalar control](reports/diffuse-history-control.json) instead
omits the diffuse category entirely. In a temporary copy of the COBOL
sources, change `ah-max = 65535` to `ah-max > 65535` in the diffuse
branch for this control. For the skip control remove only the
`perform ah-random-index` inside that branch. For the truncation
control use the tuple-data.cpy from 36e1624b. Rebuild each variant
separately and supply its executable as the worker.

Run from properties with the worker built. Omit `--subset` for all
steps and repeat with seeds 1495123 and 1495537 respectively.

```sh
python diffuse_history.py --seed 1495001 --subset positive_reject --worker cobol ../implementations/cobol/build/worker --out /tmp/rejection.json
python diffuse_tuple.py --seed 1495501 --subset nested --worker cobol ../implementations/cobol/build/worker --out /tmp/nested.json
python filtered_precision_public.py --diffuse --seed 1495001
python -m unittest test_filtered_history.DiffuseHistory
```

| Comparison | Earlier | Same inputs | Fresh seed |
| --- | --- | --- | --- |
| Native scalar | [Before](reports/diffuse-history-before.json) | [Recheck](reports/diffuse-history.json) | [Fresh](reports/diffuse-history-fresh.json) |
| Native tuple | [Before](reports/diffuse-tuple-before.json) | [Recheck](reports/diffuse-tuple.json) | [Fresh](reports/diffuse-tuple-fresh.json) |
| Original and native Python scalar calls | — | [Callbacks](reports/diffuse-public.json) | [Fresh](reports/diffuse-public-fresh.json) |

## Whole-block transfers with forced flags

[diffuse-copy](diffuse_copy.py) extends the [first diffuse draw](#first-diffuse-integer-and-following-tuple-draw)
to two blocks of three choices. The pinned [span selector](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3707)
compares the leading constraints, constructs a candidate and skips a
previously seen tape. The receiving generator
[forces its Boolean](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3420-L3440)
and [repairs its integer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3543-L3553).
Hegel varies bounds, scales, offsets, seeds and budgets. Keep schedules
where the tenth tape has exactly one leading 65535 and the eleventh
has two, with the receiving tail changed to its first valid neighbor.
Both directions occur. Recompute the displayed tuple independently
from each tape. These conditions constrain observations. The targeted
mutations test the underlying choices separately.

| Stable subset of diffuse-copy | Constraint |
| --- | --- |
| cut | Stop at ten valid cases and check the entire prefix. |
| copy | Preserve both imposed flags while copying a raw 65535. The tail changes to 1 or twice the width plus one. Continue to the generated budget. |
| constant | Zero both scales to hide the transferred value. Preserve every raw choice. |
| flat | Remove the inner tuple wrappers. Keep the first ten tapes and require a different eleventh tape. |

At seed 1496002 and budget 20 the tenth raw tape is
`[65535,true,23,65369,false,254]`. On the next call the second block
becomes `[65535,false,175]`. The [earlier comparison](reports/diffuse-copy-before.json)
records 174 in Kotlin and an unsupported request in C. Removing
the maps and flags, narrowing the domains and stopping at eleven
preserves the Kotlin integer discrepancy at seed one. The
[reduction](reports/product-copy-minimum.json) and [recheck](reports/product-copy-minimum-recheck.json)
retain the differing node and values. A saved recording remains subject
to strict bounds checks.

[Same seed](reports/diffuse-copy.json) · [Fresh inputs](reports/diffuse-copy-fresh.json)
· [Controls](reports/diffuse-copy-control.json) · [Python public calls](reports/diffuse-copy-public.json)
· [Fresh public calls](reports/diffuse-copy-public-fresh.json)

From properties with both workers built and GSON_JAR set run

```sh
python diffuse_copy.py --worker c ../implementations/c/build/worker --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/copy.json
python diffuse_copy.py --seed 1496133 --subset constant --worker c ../implementations/c/build/worker --out /tmp/constant.json
python diffuse_copy_public.py --seed 1496133 --subset constant
python -m unittest test_diffuse_copy
```

For the two controls build separate copies of the C worker.
In the product branch of `draw` in hegel.c, omit the two steps
away from the clamped center for `center`. For `unforced` keep those
steps and omit the assignment for a forced probability. Run the
first seed with both binaries. Each control changes all ten transfers
in each nested full-budget subset. The first difference is at a
different choice index. Both controls preserve cut and flat.

## Forced positions in transferred products

[forced-product](forced_product.py#L45-L84) replays case eleven from
[diffuse-copy](#whole-block-transfers-with-forced-flags). The pinned
[Boolean branch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3422-L3445)
records a forced node without resolving the stored value. The same
position can contain an integer, an opposite Boolean or no record.
The following ordinary choice still needs a record at its own index.
See F318 for the one-slot witness and
[executable controls](test_forced_product.py#L13-L25).

| Stable subset of forced-product | Constraint and observation |
| --- | --- |
| original | Replay both transferred blocks with their original affine maps and flags |
| swap | Reverse probabilities zero and one, retaining the four raw integers |
| retype | Put −129 and 32768 in those forced positions, require the same result as swap |
| cut | Drop the final generator, keep all six source records, emit five |
| extend | Use only four records with the cut program, require identical output to cut |
| exact | Fail on the singleton interval at the updated nested value |
| repair | Start at the empty tuple, lower the last upper coordinate by one, require pass |
| longer | Append an empty tuple to the lower bound, require pass on the proper prefix |

The [writer check](forced_product.py#L13-L42) uses singleton draws
and verifies each decoded record independently. The pinned public
replay reports callback values without a new failure blob. Worker
expectations include the reconstructed nodes and canonical envelope.
The [before](reports/forced-product-before.json), [rerun](reports/forced-product.json)
and [fresh](reports/forced-product-fresh.json) reports index the generated
rows from zero. The [public comparison](reports/forced-product-public.json)
and [fresh comparison](reports/forced-product-public-fresh.json) use those
same requests. Keep the [mapped recheck](reports/forced-product-mapped.json)
separate. It preserves all 29 histories and compares decoded recordings
including compressed input. Short tape credit requires successful full replay.

From properties with the workers built run

```sh
python forced_product.py --worker c ../implementations/c/build/worker --out /tmp/forced.json
python forced_product.py --seed 1497133 --subset extend --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/extend.json
python diffuse_copy_public.py --forced --seed 1497133 --subset repair
python mapped_replay.py --worker java 'sh ../implementations/java/worker.sh' --out /tmp/mapped.json
python -m unittest test_forced_product
```

For the [C controls](reports/forced-product-control.json) compile two
independent workers. In hegel.c remove the forced exception from the
replay limit check for short. In tuple.inc return zero when the left
tuple ends before the right for prefix. At seed 1497001 short errors
only on extend and prefix changes only the longer verdict. Each mutation
misses ten requests.

## Adjacent forced flags across ordinary choices

[flag-runs](flag_runs.py#L27-L59) extends [forced-product](#forced-positions-in-transferred-products)
with repeated positions on both sides of an ordinary weighted Boolean
and a mapped integer. Hegel varies the run length from two through eight,
nesting, stored bit, integer, bounds, coefficient and ordinary probability.
The campaign seed also shifts the mapped output. The pinned
[forced branch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3422-L3445)
still [charges the draw budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3453-L3463).
An ordinary choice [stops on exhaustion](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3528-L3559).
Use the [same writer and projection check](forced_product.py#L13-L42).
Every event must have exactly two ordinary nodes between the runs.

| Stable subset of flag-runs | Constraint and expected outcome |
| --- | --- |
| replace | Replace the initial integers with flags, replay both runs, fail at the exact mapped tuple |
| append | Remove all records after the integer, require the same event and canonical bytes as replace |
| inside | Use the short recording and lower the mapped upper coordinate by one, require pass |
| prefix | Shorten the upper tuple by one item, require pass |
| longer | Extend the lower tuple by one empty tuple, require pass |

[Initial four subsets](reports/flag-runs-initial.json) ·
[Initial mutations](reports/flag-runs-escape.json) ·
[Before repair](reports/flag-runs-before.json) ·
[Same inputs](reports/flag-runs.json) · [Fresh seed](reports/flag-runs-fresh.json) ·
[Expanded controls](reports/flag-runs-control.json) ·
[Public calls](reports/flag-runs-public.json) · [Fresh calls](reports/flag-runs-public-fresh.json)

The first four subsets missed the prefix mutation in F319. In separate
copies of the COBOL worker, change the shorter draw result from −1 to zero
in tuple-replay.cpy for prefix and stop the forced extension loop in
recordings.cpy when rec-taken reaches rec-needed minus one for short.
Compile each with `cobc -free -x -o build/worker worker.cob -lz`.
The first mutation changes all twelve longer verdicts. The second still
breaks all twelve append and twelve inside recordings.
[test_flag_runs.py](test_flag_runs.py) reconstructs the four-step digest
from the five-step histories. Only the expanded set contributes observations.

From properties run

```sh
python flag_runs.py --worker cobol ../implementations/cobol/build/worker --out /tmp/flags.json
python flag_runs.py --seed 1498133 --subset longer --worker cobol ../implementations/cobol/build/worker --out /tmp/longer.json
python diffuse_copy_public.py --flag-runs --seed 1498133 --subset append
python -m unittest test_flag_runs
```

### Missing or mistyped ordinary slots

[flag-errors](flag_errors.py#L16-L53) edits the replace step of flag-runs.
Keep the same predicate and [ordinary resolution path](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3489-L3559).
The pinned callback must stop even when instructed to fail unconditionally.
The worker must first return the complete event and canonical bytes, then
report an error without an event. Error text and divergence offsets are
outside this comparison. The control reuses replace and earns no extra credit.

| Stable subset of flag-errors | Edit immediately after the initial run |
| --- | --- |
| missing-bit | End before the ordinary flag |
| missing-int | End after that flag |
| integer-as-bit | Substitute integer zero for the flag, retain the raw integer |
| bit-as-int | Retain the flag, substitute true for the integer |

[First seed](reports/flag-errors.json) · [Fresh seed](reports/flag-errors-fresh.json) ·
[Controls](reports/flag-errors-control.json). The COBOL worker at b4c1d282
fails every complete control. At a3dfadba allow tag zero as well as one
in the B branch of rec-product-choice and rebuild. Only integer-as-bit
is accepted in all twelve cases. F319 supplies a separate verdict check.

From properties after building COBOL run

```sh
python flag_errors.py --seed 1498133 --subset missing-int --worker cobol ../implementations/cobol/build/worker --out /tmp/short.json
python -m unittest check_cobol_products
```

## Wide affine tuples with forced runs

[wide-flag-runs](wide_flag_runs.py) reuses [flag-runs](#adjacent-forced-flags-across-ordinary-choices).
The same [forced branch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3422-L3445)
and [replay resolution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3528-L3559)
supply raw choices. Check the [mapped callback and predicate](reference.py#L103-L131)
against independent integer arithmetic. Public Python calls receive
decoded integers. Workers use decimal tags at magnitudes of at least 2^63.

Use a repeating schedule of exponents 53, 63, 64, 127, 200 and 63.
Let M be two to that power. Multiply the selected scale magnitude by
two and add one to get K. Replace zero raw inputs with one plus the
campaign seed modulo 255 to expose multiplication. Set the offset to
the target minus the scaled raw choice. Only the coefficient, offset,
bounds and presence of the forced tail vary within each history.
All five projections must produce the same canonical recording.

| Stable subset of wide-flag-runs | Target and constraint |
| --- | --- |
| below | M−1 at scale K, full tape, fail at equality |
| positive | M at scale K, omit the final forced run, fail at equality |
| negative | −M at scale −K, same omission, fail at equality |
| neighbor | Keep the negative map and lower the upper bound by one, require pass |
| cancel | Multiply by K(M+1), add the cancelling offset, require pass one above the upper bound |

[Before](reports/wide-flag-runs-before.json) · [After](reports/wide-flag-runs.json) ·
[Fresh](reports/wide-flag-runs-fresh.json) · [Lua repair](reports/lua-wide-flag-runs.json) ·
[Fresh Lua](reports/lua-wide-flag-runs-fresh.json) ·
[Public comparison](reports/wide-flag-runs-public.json) ·
[Fresh public comparison](reports/wide-flag-runs-public-fresh.json).

F320 separates three [one-slot regressions](wide_flag_minimum.py)
using the same seed-zero recording. Overflow crosses the positive tag
boundary. Neighbor separates consecutive negative integers beyond
binary64 precision. Cancel maps 1 to zero with opposite coefficients
of magnitude 2^63. See the [worker results](reports/wide-flag-minimum.json).
For the [two controls](reports/wide-flag-runs-control.json), build separate
copies of the TypeScript worker. In productOrder convert the compared
integers to Number for rounded. For narrow apply BigInt.asIntN(64, scale)
only to the multiplier before evaluating the map. [CI](test_wide_flag_runs.py)
checks all histories and both defect categories.

From properties with the workers built and GSON_JAR set run

```sh
python wide_flag_runs.py --worker go /tmp/go-worker --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/wide.json
python wide_flag_runs.py --seed 1499133 --subset cancel --worker typescript 'node ../implementations/typescript/dist/worker.js' --out /tmp/cancel.json
python wide_flag_minimum.py --subset overflow --worker go /tmp/go-worker --out /tmp/overflow.json
python diffuse_copy_public.py --wide-flags --seed 1499133 --subset neighbor
python -m unittest test_wide_flag_runs
```

### Lua landmark regression

F321 extends the [signed pool probes](#signed-32-bit-landmarks).
The pinned sampler [deduplicates its union](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L507-L528)
before [sampling narrow intervals](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L911-L990).
The [reduction](reports/lua-pool-minimum.json) needs one interior
candidate. The [comparison](reports/lua-wide-pools.json) includes the
old Lua worker at 3b0e18ca and the repaired worker at b6fafcca.
Generation inputs 80 and 81 coincide. Count 790 distinct requests
among the 791 rows. Keep the [96 fresh requests](reports/lua-pool-fresh.json)
separate.

### Live replay drift

[check_wide_flags.py](check_wide_flags.py) checks both wide seeds against
the exact per-subset scores and [zero-based failure positions](reports/wide-flag-positions.json).
An empty worker entry means every replay matched. An unexpected repair
also requires a report update. Run from properties after building a
worker, for example
`python check_wide_flags.py --worker cobol ../implementations/cobol/build/worker`.
Exports require all ten paths. Both Python paths, C and COBOL run live in CI.

The additional Go and TypeScript reports cover
[forced product](reports/go-ts-forced-product.json) and its
[fresh seed](reports/go-ts-forced-product-fresh.json),
[adjacent runs](reports/go-ts-flag-runs.json) and their
[fresh seed](reports/go-ts-flag-runs-fresh.json), and
[ordinary slot errors](reports/go-ts-flag-errors.json) and their
[fresh seed](reports/go-ts-flag-errors-fresh.json). Use the parent
commands with `--worker go /tmp/go-worker` and
`--worker typescript 'node ../implementations/typescript/dist/worker.js'`.

## Signed cancellation in forced runs

[projection-edges](projection_edges.py#L9-L30) specializes
[wide-flag-runs](#wide-affine-tuples-with-forced-runs) using the same
[pinned forced choice](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3422-L3445)
and [ordinary replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3528-L3559)
branches. [Programs](flag_runs.py#L27-L62) retain an ordinary Boolean
and integer between two forced runs. At raw value x choose a signed
scale K with leading bit B in {255, 256, 511, 1024} and offset T−Kx.
Use −32768, the largest center retaining the generated upper radius
below 65536, or a generated nonzero integer. Replay stale slots on a
full tape or extend a short one. [Check the actual callback](forced_product.py#L29-L43),
the [inclusive predicate](reference.py#L103-L131), raw choices and
the identical canonical bytes across all six replays.

| Stable subset under projection-edges | Target T | Tape and expected result |
| --- | --- | --- |
| zero | 0 | Full, fail at equality |
| borrow | −1 | Short, pass above −2 |
| plain | 2^63−1 | Short, fail with a plain integer |
| tag | −2^63 | Short, fail with a decimal tag |
| cross | 2^63 | Short, pass above the largest plain integer |
| carry | −2^B | Full, fail with a negative tag |
| release | K(raw−x) | Generate without a predicate, require a draw away from x |

[Before](reports/projection-edges-before.json) ·
[Seed 1500011](reports/projection-edges.json) ·
[Seed 1500187](reports/projection-edges-fresh.json) ·
[Python public callbacks](reports/projection-edges-public.json) ·
[Fresh callbacks](reports/projection-edges-public-fresh.json).
The public checks run the same inputs on the unmodified original and
native Python frontend. They add no worker inputs. The
[generation companion](projection_generation.py#L10-L35) varies budgets
and checks [148](reports/projection-release-1500011.json) and
[140](reports/projection-release-1500187.json) callbacks per worker.

F322 uses [one raw slot](projection_minimum.py#L9-L21) with seed zero.
The [decimal and binary](reports/projection-minimum.json) subsets isolate
old parser limits at 10^17 and 2^191. Negative and positive cancel
512-digit coefficients to −1 and 1. Rebuild separate copies for the
[mutations](reports/projection-edges-control.json). In C projection.inc
set carry to sum/10. In COBOL display-integer use rec-order > 0.
The [tests](test_projection_edges.py) check each distinct fault and
preserve [earlier positions](reports/wide-flag-positions-before.json).
The wide-flag-runs updates use [C](reports/c-wide-flag-runs.json),
[fresh C](reports/c-wide-flag-runs-fresh.json),
[COBOL](reports/cobol-wide-flag-runs.json) and
[fresh COBOL](reports/cobol-wide-flag-runs-fresh.json).

From properties after building the workers run

```sh
python projection_edges.py --subset borrow --seed 1500187 --worker c ../implementations/c/build/worker --out /tmp/borrow.json
python projection_minimum.py --subset decimal --worker cobol ../implementations/cobol/build/worker --out /tmp/decimal.json
python projection_generation.py --subset release --worker c ../implementations/c/build/worker --out /tmp/release.json
python diffuse_copy_public.py --projection-edges --seed 1500011 --subset cross
python check_projection.py --worker ../implementations/cobol/build/worker
python -m unittest test_projection_edges test_wide_flag_runs
python differential.py --seed 1500271 --vary-budget --cases 32 --family affine-copies --family tuple-copies --family shifted-divisible --out /tmp/generation.json --worker ../implementations/c/build/worker
python report_matrix.py reports/{projection-generation,wide-flag-generation,forced-1497187,forced-1497397}.json --worker c ../implementations/c/build/worker --worker cobol ../implementations/cobol/build/worker --out /tmp/side.json
```

The [generation sample](reports/projection-generation.json) adds 96
inputs to the [side comparison](reports/projection-side.json).
Rows 176 and 177 repeat the same unsupported COBOL scalar request.
Count that request once in cumulative totals.

[Live C and COBOL checks](check_projection.py) repeat both edge seeds,
both generation schedules and the four reductions. The scale and
offset limit controls append one digit to each 512-digit operand in
turn for both signs. Each worker must match the neighboring valid
control before its explicit refusal is credited. These four refusals
are capability checks outside the advertised range. They contribute
no successful portable replays.

The [original Python release comparison](reports/projection-release-public.json)
and [fresh run](reports/projection-release-public-fresh.json) use those
same generation inputs. Run
`python diffuse_copy_public.py --projection-release --seed 1500187`.

## Shifted filtered intervals

[shifted-filter](shifted_filter.py#L9-L43) specializes
[filtered-history](filtered_history.py#L35-L93) at both signs of
2^16, 2^31, 2^52, 2^53, 2^55 and 2^62. Move the window within a
span of 31, 127, 255, 256, 257 or 4095. The [pinned width switch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L908-L979)
changes the landmark pool. The [integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L187-L340)
work in distances from the clamped origin. Each history must reject
during generation and reduction and adopt at least one improvement.
Exhaustively enumerate the interval to check the closest legal failure.
The short budget counts only valid cases. Opposite signs of the same
odd scale and an even shift preserve parity and raw tapes.

| Stable subset of shifted-filter | Required observation |
| --- | --- |
| base | Filter the translated integer and fail in an inclusive window |
| positive_short, negative_short | Remove the last valid case and check the complete passing prefix |
| positive, negative | Compare all attempts, acceptance flags, final result and V1 bytes after changing units |
| positive_replay, negative_replay | Reproduce the final failure with the stored raw choice |
| positive_repair, negative_repair | Move the failure interval beyond the mapped value and require pass |

[Before](reports/shifted-filter-before.json) ·
[Seed 1501001](reports/shifted-filter.json) ·
[Seed 1501187](reports/shifted-filter-fresh.json) ·
[Original Python](reports/shifted-filter-public.json) ·
[Fresh Python](reports/shifted-filter-public-fresh.json).
The [mutants](reports/shifted-filter-control.json) use separate
GnuCOBOL 3.2.0 builds of b03319b8. Insert an extra ah-step before
ah-uniform-product reads its low word. The extra draw changes 40 traces.
In save-inputs.cpy replace the initial input by its residue modulo
65536. This changes 36 final blobs with every callback intact.

[shifted-limits](shifted_limits.py#L10-L43) reduces the worker errors
to below and above at −32769 and 65536. Minimum and maximum reach
both signed endpoints. Rank requires a shrink to 4611686018427387905.
Affine isolates the old 18-character replay limit. Capacity indexes
the last of 98,304 slots. Each ID also has a _replay failure and
_repair pass. See the [21 results](reports/shifted-limits.json).
The [live test](check_shifted.py) checks refusal of one more value and
both out-of-range endpoints separately from the portable results.

F323 uses [signed-conversion](signed_conversion.py#L10-L54) and
[before and after results](reports/signed-conversion.json). Generate
and shrink compare integer verdicts against their _identity maps.
Each also has _replay and _repair checks. Reject retains the divisor
seven witness at seed 8. The generic shrinker hit its slow-progress
limit on the old worker. The reduced idle and residue checks use one
valid case at seeds 1 and 2. They isolate a non-adopted failure and a
rejected attempt with the same first differing verdict field. The
[96 inputs](reports/shifted-generation-fixed.json) and
[all original failure positions](reports/signed-conversion-positions.json)
remain distinct from these reductions.

From properties with the COBOL worker built run

```sh
python shifted_filter.py --seed 1501187 --subset negative_repair --worker cobol ../implementations/cobol/build/worker --out /tmp/repair.json
python filtered_precision_public.py --shifted --seed 1501001 --subset positive
python shifted_limits.py --subset capacity --worker cobol ../implementations/cobol/build/worker --out /tmp/limit.json
python signed_conversion.py --subset residue --worker cobol ../implementations/cobol/build/worker --out /tmp/residue.json
python check_shifted.py --worker ../implementations/cobol/build/worker
python check_signed_conversion.py --worker ../implementations/cobol/build/worker
python differential.py --seed 1501351 --cases 48 --vary-budget --family shifted-divisible --family int32-window --out /tmp/generated.json --worker ../implementations/cobol/build/worker
python recheck.py reports/{shifted-generation-fixed,projection-generation,wide-flag-generation}.json --worker ../implementations/cobol/build/worker --replay-only --check-fixed --exact-blob --record /tmp/replayed.json --ids cobol
python report_matrix.py reports/{projection-generation,wide-flag-generation,forced-1497187,forced-1497397,landmark-pools,shifted-generation-fixed}.json --worker cobol ../implementations/cobol/build/worker --out /tmp/side.json
python report_matrix.py reports/{shifted-divisible,shifted-divisible-order-before,shifted-divisible-verified,shifted-window}.json --worker cobol ../implementations/cobol/build/worker --out /tmp/history.json
```

## Signed distribution windows

[shifted-tail](shifted_tail.py#L8-L35) checks the
[pinned CDF cutoff](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L364-L394)
near ±2^47. The positive_short and negative_short intervals span
1023 and have probability near 2.1e−14. positive_long and negative_long
span 65535 with probability near 1.3e−12. This brackets the 1e−13
fallback when the sampler takes its distribution branch. Individual
draws may use landmarks. F324 reduces the positive discrepancy to
seed zero and budget one. The negative Kotlin witness at seed 15483723
also needs only one case. [Earlier positions](reports/shifted-tail-positions-before.json)
and [current positions](reports/shifted-tail-positions.json) include
the two older shifted-window probes at zero-based indices 50 and 85.

[Seed 1501471](reports/shifted-tail.json) ·
[Seed 1501633](reports/shifted-tail-fresh.json) ·
[Kotlin](reports/kotlin-shifted-tail.json) ·
[Fresh Kotlin](reports/kotlin-shifted-tail-fresh.json) ·
[Public calls](reports/shifted-tail-public.json) ·
[Fresh public calls](reports/shifted-tail-public-fresh.json).
Count the four repeated seed-zero requests once. The driver now
accepts a missing filter and failure window on a scalar generation
request. Both Python APIs returned normally on all 92 distinct inputs.

[tail-sweep](tail_sweep.py#L8-L36) varies bounds and budgets at
exponents 32 through 52. Positive and negative are separate subsets.
[Seed 1501777](reports/tail-sweep-1501777.json) and
[seed 1501973](reports/tail-sweep-1501973.json) share two requests.
The older Kotlin control used e03bad96. [All divergent positions](reports/tail-sweep-positions.json)
are indexed within each seed and sign. A new difference or an unexpected
repair requires a fresh report. The [drift checks](test_shifted_filter.py)
retain the earlier evidence.

```sh
python shifted_tail.py --seed 1501633 --subset negative_long --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/tail.json
python diffuse_copy_public.py --shifted-tail --seed 1501471
python tail_sweep.py --seed 1501973 --subset positive --worker cobol ../implementations/cobol/build/worker --out /tmp/sweep.json
python check_shifted_tail.py --worker cobol ../implementations/cobol/build/worker --worker kotlin 'sh ../implementations/kotlin/worker.sh'
python check_shifted_tail.py --sweep --worker cobol ../implementations/cobol/build/worker
python -m unittest test_shifted_filter
```

### Signed sampling cutoff

[cdf-window](cdf_window.py#L26-L73) extends
[affine-history](affine_history.py#L44-L73) with the
[pinned distribution switch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L345-L395).
Each seed schedules both signs at each exponent from 44 through 50.
Hegel varies the origin, distance from the estimated cutoff, stream,
budget, failure width and affine coefficients together. The estimate
only selects intervals. A translation to magnitude above 2^61 checks
the sampler via offsets. The last inverse draw must distinguish the
two streams and be interior. No previous value may fail.

| Subset IDs within cdf-window | Required observation |
| --- | --- |
| uniform, translated | Identical offsets below mass 10⁻¹³, including an interior choice |
| control, raw | Larger span, different last offset, accepted shrink to the endpoint closest to zero |
| short, mapped | One fewer case passes, full affine run preserves raw choices and recording |
| replay, repair | Same bytes, same mapped value, opposite verdict after moving the failure interval |

[Before](reports/cdf-window-before.json) at 34464aa9 COBOL matched
70 of 112. [Same inputs](reports/cdf-window.json) and
[fresh seed](reports/cdf-window-fresh.json) at 1676f8e4 each matched
112 on all ten workers. The [controls](reports/cdf-window-control.json)
change the cutoff to 10⁻¹² (uniform), 10⁻¹⁴ (inverse) or truncate in
[tail-round](../implementations/cobol/tail.cpy#L5-L14). They miss
42, 14 and 42 respectively. [Python callbacks](reports/cdf-window-public.json)
and [fresh callbacks](reports/cdf-window-public-fresh.json) compare
the original and native public calls on these same inputs. A miss
retries four times. Count each of the 224 requests once.

F325 reduces the first negative schedule to seed zero, one case and
no predicate. [cdf-boundary](cdf_boundary.py#L8-L19) keeps the upper
endpoint at −2^44. The subsets below, last_uniform and first_inverse
use 516, 517 and 518 values. Append _control for the same span at
−2^61. [All six](reports/cdf-boundary.json) are additional requests.
The before worker is 34464aa9. This regression measures a specific
transition and does not assume a universal width.

Run from properties with hegeltest 0.6.1 and libhegel 0.53.8. Omit
the subset option to run a whole law. The archive uses report_matrix.py
with the ten sources in [start order](reports/cobol-cdf-history.json).

```sh
python cdf_window.py --seed 1502107 --subset raw --worker cobol ../implementations/cobol/build/worker --out /tmp/raw.json
python cdf_boundary.py --subset last_uniform --worker cobol ../implementations/cobol/build/worker --out /tmp/boundary.json
python filtered_precision_public.py --cutoff --seed 1502281 --subset repair
python differential.py --seed 1502417 --vary-budget --cases 48 --family shifted-window --family shifted-divisible --out /tmp/fresh.json --worker ../implementations/cobol/build/worker
python recheck.py reports/cdf-fresh.json --worker ../implementations/cobol/build/worker --replay-only --check-fixed --exact-blob --ids cobol --record /tmp/replay.json
sh check_cdf_mutations.sh
python -m unittest test_cdf_window
```

The [C++](reports/cpp-cdf-window.json) and [adapted C++](reports/cpp-adapted-cdf-window.json)
reruns add two frontend paths with one shared C++ engine. Both matched
the [second seed](reports/cpp-cdf-window-fresh.json)
([adapted](reports/cpp-adapted-cdf-window-fresh.json)) and
[boundary](reports/cpp-cdf-boundary.json)
([adapted](reports/cpp-adapted-cdf-boundary.json)).
With GCC 14.2 run `sh ../implementations/cpp/test.sh` and
`sh ../implementations/cpp/adapted/test.sh` from properties. Each
verified 739 corpus runs, 25,261 calls and 198 replays. The adaptation
also ran 18 upstream cases. Use the worker arguments
`--worker cpp ../implementations/cpp/build/check` and
`--worker cpp-adapted ../implementations/cpp/build/adapted-worker`.

### Intersecting integer filters

[joint-filter](joint_filter.py#L9-L86) extends
[filtered-history](filtered_history.py) to two simultaneous assumptions.
For an odd divisor d, an even multiple of d is a multiple of 2d.
Mapping x to mx+c preserves this set when m is coprime to 2d and c
is a multiple of 2d. Reverse the endpoints when m is negative.
The [pinned shrink passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mod.rs#L734-L836)
work on the [underlying distance](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L164-L345).
Each sign and both crossing and one-sided bounds occur in each campaign.
The generator requires examples that distinguish each omitted assumption,
a rejected shrink and an accepted shrink. It sets the budget to the
number of valid callbacks through the first failure.

| Subsets of joint-filter | Independent check |
| --- | --- |
| combined, generate | Divisor 2d with a failure window, then both assumptions without the failure. All generated choices persist. |
| split_short, split | Separate parity and divisibility. Stop after the preceding valid call or continue to the full failure. |
| mapped_short, mapped | Transform values and endpoints together. Preserve raw choice nodes, rejection order, accepted attempts and recording. |
| replay, repair | Reuse the same tape with the original and a disjoint failure interval. |

The [before run](reports/joint-filter-before.json) at 9eadb6e9 preserved
60 unsupported requests, 12 differing verdicts and 24 matching replays
in Fortran. At c4019ed3 [the same inputs](reports/joint-filter.json)
and [fresh inputs](reports/joint-filter-fresh.json) matched on both Python
paths, C, both C++ paths and Fortran. The 192 distinct requests count
once across workers. [Public Python](reports/joint-filter-public.json)
and [fresh calls](reports/joint-filter-public-fresh.json) compare the
same inputs through the original and native APIs. The driver now honors
both parity and health check suppression. A replay miss takes four calls.

F326 starts with seed 7713 and a disagreement at −464. The reduced
[joint-boundary](joint_boundary.py#L8-L27) regression keeps seed zero,
budget one and the singleton 2. The even, divisible and both subsets
use 2, 3 and 6. Append _suppressed to disable the filter health check.
The [six controls](reports/joint-boundary.json) distinguish 50 rejections
from 459 and one valid case. The before executable is from 9eadb6e9.
[Three mutations](reports/joint-filter-control.json) in the Fortran
failure path omit parity, omit divisibility or hide accepted attempts.
They miss 40, 58 and 36 requests respectively. Their failures overlap.

Use hegeltest 0.6.1 and libhegel 0.53.8. From properties after building
the Fortran worker, omit the subset flag to repeat a complete campaign.

```sh
python joint_filter.py --seed 1502603 --subset mapped --worker fortran ../implementations/fortran/build/worker --out /tmp/mapped.json
python joint_boundary.py --subset even_suppressed --worker fortran ../implementations/fortran/build/worker --out /tmp/exhaustion.json
python filtered_precision_public.py --joint --seed 1502791 --subset repair
FORTRAN_WORKER=../implementations/fortran/build/worker python -m unittest test_joint_filter
sh check_joint_mutations.sh
python differential.py --seed 1502957 --vary-budget --cases 32 --family shifted-window --family shifted-divisible --family divisible-window --family mapped-window --out /tmp/fortran.json --worker ../implementations/fortran/build/worker
python recheck.py reports/fortran-scalar-fresh.json --worker ../implementations/fortran/build/worker --replay-only --check-fixed --exact-blob --record /tmp/replay.json --ids fortran
```

### Shifted residues and wide projections

[residue-filter](residue_filter.py#L8-L13) and
[residue-wide](residue_wide.py#L9-L32) reuse the
[joint-filter generator](joint_filter.py#L9-L49) and
[history checks](joint_filter.py#L51-L93). For odd d choose an odd r
between 1 and 2d−1 other than d. Set y = x−r and require an even y
divisible by d. Every admissible raw x now fails both assumptions.
The generator requires a witness distinguishing each individual
assumption during generation and both accepted and rejected shrink
attempts. It changes units to my+c where m is coprime to 2d and c is
a multiple of 2d. Endpoints reverse for negative m. Check that all
choice nodes still describe x, including the final event. The
[pinned integer search](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L187-L345)
works on raw distances from the clamped target.

| Parent | Stable subset IDs | Required observation |
| --- | --- | --- |
| residue-filter | combined, generate | One divisor with a failure window, then separate assumptions with the failure removed |
| residue-filter | split_short, split | One valid case short, then a failure with the same raw history |
| residue-filter, residue-wide | mapped_short, mapped | Same valid prefix followed by the projected failure and shrink schedule |
| residue-filter, residue-wide | replay, repair | Canonical raw recording, then the same recording outside the changed window |
| residue-boundary | negative or positive, then inside, edge or outside | Singleton 2⁶² in magnitude, multiplied by two and moved by at most one. Append _replay or _repair for the saved choice. |

The wide variant chooses a large signed multiplier while keeping the
composed offset representable. Both the final value and a rejected
shrink must require a decimal tag. Only the four changed requests per
history are scored. The [boundary law](residue_boundary.py#L8-L37)
checks that the three projections on each side share one recording.
Use underscores between name components, for example positive_edge_replay.

At 90277f29 [Pascal](reports/residue-filter-before.json) matched 12
generation controls, refused 60 failure windows and returned 24 replay
errors. Pascal and [both C++ paths](reports/residue-wide-before.json)
refused all 48 wide requests. At 12cd3462 seven workers matched
[the same inputs](reports/residue-filter.json), [fresh inputs](reports/residue-filter-fresh.json),
[wide](reports/residue-wide.json), [fresh wide](reports/residue-wide-fresh.json)
and the [18 boundary checks](reports/residue-boundary.json).
This gives 306 distinct requests across the three laws. C++ shares
one engine across its two interfaces. The public Python rows compare
callbacks and outcomes on the same ordinary and wide requests
([first](reports/residue-filter-public.json), [fresh](reports/residue-filter-public-fresh.json),
[first wide](reports/residue-wide-public.json), [fresh wide](reports/residue-wide-public-fresh.json)).
The [Pascal controls](reports/residue-wide-control.json) lose 24 generation
verdicts when filtering the raw value, 12 blobs when recording the
projection and 12 acceptance flags when hiding successful reductions.
These intersections do not count as additional coverage.
The [mutation script](check_residue_mutations.sh) now changes the decimal
filter inside Evaluate and converts the projected decimal to a TWide
for the tape mutation. Free Pascal 3.2.2 reproduced the same control
report. The script rejects substitutions that leave the worker unchanged.

Run from properties with hegeltest 0.6.1 and libhegel 0.53.8.
Omit the subset flag for the entire law. The [CI job](../.github/workflows/residue.yml)
builds and runs all three repaired paths.

```sh
python residue_filter.py --seed 1503103 --subset split --worker pascal ../implementations/pascal/build/worker --out /tmp/split.json
python residue_wide.py --seed 1503299 --subset repair --worker cpp ../implementations/cpp/build/check --out /tmp/repair.json
python residue_boundary.py --subset positive_edge_replay --worker cpp-adapted ../implementations/cpp/build/adapted-worker --out /tmp/edge.json
python filtered_precision_public.py --residue --seed 1503103
python filtered_precision_public.py --wide --seed 1503299
python -m unittest test_residue_filter
sh check_residue_mutations.sh
python differential.py --seed 1503427 --vary-budget --cases 32 --family shifted-window --family shifted-divisible --family divisible-window --family mapped-window --out /tmp/fresh.json --worker ../implementations/pascal/build/worker
python recheck.py reports/pascal-scalar-fresh.json --worker ../implementations/pascal/build/worker --worker ../implementations/cpp/build/check --worker ../implementations/cpp/build/adapted-worker --replay-only --check-fixed --exact-blob --record /tmp/replay.json --ids pascal cpp cpp-adapted
```

### Cancellation inside a filtered scalar search

The [pinned integer search](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L187-L345)
works on the raw choice. The [cancel-filter law](cancel_filter.py#L9-L40)
extends [joint-filter](joint_filter.py#L9-L95). For each shifted program,
take the reduced image x and even divisor d. Choose a signed factor m of
magnitude 1 modulo d near 2^129, 2^191, 2^256 or 2^511. Map y to
m·y + (t − m·x), with t in {−d, 0, d}. Order the new window endpoints
after mapping. This preserves both assumptions and the failing choices.
The projection of x must be t, even though each cancelling term exceeds
the signed 128-bit range. Rejected draws must exceed that range in both
generation and shrink. The original joint-filter controls remain unscored
in this extension.

| Stable subset of cancel-filter | Required observation |
| --- | --- |
| mapped_short | Stop at the final valid pass before failure. Rejections consume no valid budget. |
| mapped | Compare every projected draw, choice, verdict, acceptance flag and raw blob. |
| replay | Reproduce t with the same source choice. |
| repair | Move both window endpoints beyond the old upper endpoint and pass on the same tape. |

[Before](reports/cancel-filter-before.json), Ada refused both generation
subsets. [Seed 1503601](reports/cancel-filter.json) and [seed 1503757](reports/cancel-filter-fresh.json)
give 96 distinct requests. Ada, both Python paths and both C++ paths
each matched 96. C matched 24. Pascal and Fortran matched zero. Refusals
remain split by generation and replay. The [original Python comparison](reports/cancel-filter-public.json)
and [second seed](reports/cancel-filter-public-fresh.json) reuse these
inputs. [Three Ada mutations](reports/cancel-filter-control.json) expose
24 wrong verdicts from testing raw values, 12 wrong blobs from saving the
first failure and 12 missing acceptances. They contribute no additional
requests. [F328](../docs/findings.json) has a separate one-choice
[regression](test_ada_recordings.py#L13-L44) at 2^6432.

Run from properties with hegeltest 0.6.1 and libhegel 0.53.8 after
[building Ada](../implementations/ada/MAINTENANCE.md). Omit --subset
for all four steps.

```sh
worker=../implementations/ada/build/worker
python cancel_filter.py --seed 1503601 --subset mapped --worker ada "$worker" --out /tmp/cancel.json
python filtered_precision_public.py --cancel --seed 1503757
ADA_WORKER="$worker" python -m unittest test_cancel_filter test_ada_recordings
sh check_cancel_mutations.sh
python differential.py --seed 1503889 --vary-budget --cases 32 --family shifted-window --family shifted-divisible --family divisible-window --family mapped-window --out /tmp/ada.json --worker "$worker"
python recheck.py reports/ada-scalar-fresh.json --worker "$worker" --replay-only --check-fixed --exact-blob --record /tmp/ada-replay.json --ids ada
```

### Scalar cancellation boundaries

The [cancel-boundary](cancel_boundary.py#L8-L52) subsets hold the raw
choice at −3 or 3 while varying one source of width at a time. They
extend [cancel-filter](cancel_filter.py#L9-L40) and retain its
[raw-choice search contract](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L187-L345).
The singleton has five confirmation calls and no shrink attempts.
Generation, replay and a window translated by one must retain one blob
per sign. The generated parent law separately requires accepted and
rejected shrink attempts.

Prefix the following names with negative_ or positive_. Use the bare
combination for generation or append _replay or _repair. All 48 requests
are distinct. The unit is the first multiple of 2(2¹²⁷−1) above 10⁵¹¹.

| Shape | Constraint |
| --- | --- |
| small | Map to zero and require parity and divisibility by three. |
| divisor | Change only the divisor to 2¹²⁷−1. Keep it for the following five shapes. |
| cancel | Multiply by one unit and cancel exactly with the offset. |
| carry | Subtract nine signed units from twelve, crossing back below 513 digits. |
| image | Remove the offset and expose the 513-digit result. |
| scale | Increase the coefficient to ten units. |
| offset | Cancel twelve signed units with a 513-digit offset. |
| limb | Use 2¹⁹¹−1 as both divisor and factor of the scale. |

[Before](reports/cancel-boundary-before.json), C matched 12 and standalone
C++ matched six. [After](reports/cancel-boundary.json), C, both C++
workers, Ada and both Python workers each matched 48. Fortran matched
12 and Pascal six. See F329 for the C++ validation difference. The
[Python public comparison](reports/cancel-boundary-public.json) matched
48 on these same programs. A [wrapping remainder](reports/cancel-boundary-control.json)
changes both limb generation verdicts and fails all four limb replays.
The [CI job](../.github/workflows/residue.yml) builds the mutation.

C and standalone C++ each matched 48 on both generated reruns
[1503601](reports/wide-cancel-filter.json) and
[1503757](reports/wide-cancel-filter-fresh.json). The earlier 24 of 96
for C remains available above. The same inputs count once.

From properties with hegeltest 0.6.1 and libhegel 0.53.8, use GCC 14
with 192-bit support for the C worker. Omit --subset for all shapes.

```sh
export CANCEL_C=../implementations/c/build/worker
export CANCEL_CPP=../implementations/cpp/build/check
python cancel_boundary.py --subset negative_limb_repair --worker c "$CANCEL_C" --worker cpp "$CANCEL_CPP" --out /tmp/limb.json
python filtered_precision_public.py --boundary --seed 0
python -m unittest test_cancel_filter
sh check_cancel_width.sh
python differential.py --seed 1504163 --vary-budget --cases 32 --family shifted-window --family shifted-divisible --family divisible-window --family mapped-window --out /tmp/c-wide.json --worker "$CANCEL_C"
python recheck.py reports/c-wide-fresh.json --worker "$CANCEL_C" --worker "$CANCEL_CPP" --replay-only --check-fixed --exact-blob --record /tmp/c-wide-replay.json --ids c cpp
```

### Health checks on wide projections

[projected-health](projected_health.py#L8-L78) composes the
[joint assumptions](joint_filter.py#L51-L94) with wide arithmetic.
The pinned runner checks [50 rejections before ten valid cases](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L652-L671)
and applies an independent [invalid-case budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L1328-L1340).
[reference.py](reference.py#L116-L167) captures the projected callback,
filter result, raw choice constraints and terminal exception.

For an odd divisor d, multiply signed raw choices by a signed multiple of
2d. The chosen signs make the image positive. Exclude the closest endpoint
from the failure window and require a successful reduction to the next
choice. Translate the window and projection together. Each blocked stream
must draw values inside the failure window, while the rejecting assumption
must prevent failure. The programs vary interval, scale, seed and budget.
The two saved campaigns used 67-, 127- and 191-bit divisors. The 173-bit
option was available but did not occur.

| Subset | Required observation |
| --- | --- |
| open | Both filters admit the projection. Observe an accepted shrink and the expected minimum. |
| replay, repair | Replay the raw tape. Raising only the lower endpoint by one changes failure to pass. |
| odd_strict, odd_empty | Add d. Every image remains divisible and fails parity. |
| residue_strict, residue_empty | Add two. Every image remains even and fails divisibility. |

Each strict history has 50 rejections and a filter health check. Each
empty history suppresses it and runs out after 459 rejections. Both
translations must retain the same underlying choices, including the
strict prefix. [Before](reports/projected-health-before.json) Pascal
and Fortran each refused 28 requests. [Seed 1504301](reports/projected-health.json)
and [seed 1504417](reports/projected-health-fresh.json) cover 56 distinct
requests. Seven paths matched all 56. Fortran refused all 56. The
[original and native Python comparison](reports/projected-health-public.json)
and [second seed](reports/projected-health-public-fresh.json) use the
same requests. The [driver](../baselines/python_replay.py#L180-L212)
now captures both termination exceptions for scalar properties.

[Pascal mutations](reports/projected-health-control.json) omit parity,
omit divisibility or ignore suppression. Each loses eight requests.
These controls overlap. F330 retains the [one-choice divisor regression](cancel_boundary.py#L14-L47)
under negative_divisor, negative_divisor_replay and negative_divisor_repair.

With hegeltest 0.6.1 and libhegel 0.53.8, run from properties after
[building Pascal](../implementations/pascal/MAINTENANCE.md). Omit
--subset for all steps. [CI](../.github/workflows/residue.yml) checks
the scores, rebuilds the mutations and reruns the original cancellation
histories on the new worker.

```sh
export PROJECTED_PASCAL=../implementations/pascal/build/worker
python projected_health.py --seed 1504301 --subset odd_strict --worker pascal "$PROJECTED_PASCAL" --out /tmp/odd.json
python filtered_precision_public.py --health --seed 1504417
python -m unittest test_projected_health
sh check_projected_mutations.sh
python differential.py --seed 1504529 --vary-budget --cases 32 --family shifted-window --family shifted-divisible --family divisible-window --family mapped-window --out /tmp/decimal.json --worker "$PROJECTED_PASCAL"
python recheck.py reports/pascal-decimal-fresh.json --worker "$PROJECTED_PASCAL" --replay-only --check-fixed --exact-blob --record /tmp/decimal-replay.json --ids pascal
```

### Removing a scalar failure predicate

[projected-release](projected_release.py#L8-L53) reuses the programs and
459-choice streams from [projected-health](projected_health.py#L8-L78).
It checks the pinned [health check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L652-L671)
and [invalid budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L1328-L1340)
when there is no failure predicate. Let x be the current raw choice,
a the first choice and d the original positive odd divisor.

| Subset | Required trace |
| --- | --- |
| odd_strict, residue_strict | Removing the unreachable window preserves all 50 rejections and the health check. |
| odd_empty, residue_empty | Suppression preserves all 459 rejections and exhaustion. |
| generate | Remove the reachable window and admit each choice up to the valid budget. |
| parity | Change the multiplier by d. Shift the image so exactly the opposite parity to a passes. |
| divisor | Multiply by 2d, shift by 2d times (1 − a mod 3) and test divisibility by 3d. |

For the final three subsets predict each verdict independently by
testing whether x − a + 1 is divisible by 1, 2 or 3 respectively.
Compare the entire raw prefix through the last valid callback. Both
selective paths require a rejection. The parent law still exercises
failure reduction and replay on the same starting programs.

[Before repair](reports/projected-release-before.json) Fortran refused
all 28 requests. C refused one divisor at index 2. [Seed 1504301](reports/projected-release.json)
and [seed 1504417](reports/projected-release-fresh.json) now match on
all eight tested native paths. [Python public calls](reports/projected-release-public.json)
and [second seed](reports/projected-release-public-fresh.json) reuse those
56 requests. The [Fortran controls](reports/projected-release-control.json)
omit parity or divisibility across the shared generation path. Each loses
12 requests. The [failure-only mutations](reports/joint-filter-control.json)
retain their original scores and first differences.

[divisor-edge](divisor_edge.py#L8-L43) isolates F331 at seed zero and
budget one. Join zero, negative or positive with 127 or 191 and inside
or outside using underscores. Inside uses 2^bits − 1 and outside uses
2^bits. The zero case holds the map fixed. Both signs multiply ±1 by
the divisor. Append _replay to reproduce, _repair to move both failure
endpoints by one or _strict to move the projection too and require
50 rejections. [Earlier workers](reports/divisor-edge-before.json)
matched 4 of 48 in Fortran and 36 in C. [Current workers](reports/divisor-edge.json)
match all 48. [Public Python](reports/divisor-edge-public.json) checks
the same calls and outcomes. The [CI job](../.github/workflows/fortran.yml)
reruns the live workers and both sets of mutations.

From properties with hegeltest 0.6.1 and libhegel 0.53.8, omit --subset
to run each complete law.

```sh
export RELEASE_FORTRAN=../implementations/fortran/build/worker
export RELEASE_C=../implementations/c/build/worker
python projected_release.py --seed 1504301 --subset divisor --worker fortran "$RELEASE_FORTRAN" --worker c "$RELEASE_C" --out /tmp/divisor.json
python divisor_edge.py --subset zero_191_outside_repair --worker c "$RELEASE_C" --out /tmp/edge.json
python filtered_precision_public.py --release --seed 1504417
python filtered_precision_public.py --edge --seed 0
python -m unittest test_projected_release
sh check_joint_mutations.sh
python differential.py --seed 1504699 --vary-budget --cases 32 --family shifted-window --family shifted-divisible --family divisible-window --family mapped-window --out /tmp/release.json --worker "$RELEASE_FORTRAN"
python recheck.py reports/release-fresh.json --worker "$RELEASE_FORTRAN" --worker "$RELEASE_C" --replay-only --check-fixed --exact-blob --record /tmp/replay.json --ids fortran c
```

## Masked distance

The pinned [integer pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L164-L228)
tries clearing high bits of a distance. The [upstream test](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/tests/embedded/native/shrinker_integers_tests.rs#L85-L99)
starts from a supplied node with low byte 119. The portable API generates
a first choice and clamps the zero target to the nearest endpoint.
It cannot select a custom interior target here.

[masked-distance](masked_distance.py#L8-L86) generates a sign, origin,
width, mask size and inner seed. Use the first raw distance modulo 2ᵏ as
a nonzero residue. Require at least two set bits above the mask.
Subtract the residue and reject nonmultiples of 2ᵏ. The remaining values
fail. The smallest failing distance must equal the residue. Check raw
bounds, projected arguments, choice constraints, rejection, adoption and
the final recording. Multiply by −(2¹⁹³ + 1) and reverse the window.
This odd multiplier must preserve every raw attempt and the saved bytes.

| Stable subset under masked-distance | Constraint and witness | Reports |
|---|---|---|
| mask, reverse | k from 4 to 12, spans 2²⁰ through 2³⁶ perturbed by up to five, origins near zero, 2⁵³ or 2⁶⁰, budget one | [before](reports/masked-distance-before.json), [1505101](reports/masked-distance.json), [1505257](reports/masked-distance-fresh.json) |
| mask_replay, reverse_replay | Feed each actual blob back through the same map, expect failure at zero | [Python callbacks](reports/masked-distance-public.json), [second seed](reports/masked-distance-public-fresh.json) |
| mask_repair, reverse_repair | Change the window to [1, 2ᵏ], expect a miss | [public driver](masked_public.py), same native reports |
| [masked-compact](masked_compact.py), all six steps | Same origin strata, k through 8 and spans 2¹⁴ through 2¹⁶ perturbed by up to five | [before](reports/masked-compact-before.json), [first](reports/masked-compact.json), [fresh](reports/masked-compact-fresh.json) |
| masked-byte, all six steps | Outer seed 0, inner seed 1036, [0, 2³⁰], distance 204663 to 119 | [before](reports/masked-byte-before.json), [current](reports/masked-byte.json), [mutations](reports/masked-byte-control.json) |
| [masked-boundary](masked_boundary.py), seed 70 | Remove the filter, map and shrink. Compare direct and expanded spans 98303 and 98304. Compare centered and tail origins 2²⁰−1 and 2²⁰, tail_direct, widest span 2³⁷ and beyond by one. Separately test positive and negative signed 64-bit endpoints with 512 and 513 digits, replay and repair | [each boundary](reports/masked-boundary.json), earlier binary at 8da27154 |

The 198 distinct generated and fixed requests exclude the 19 boundary
requests. The public Python comparison uses the same inputs with
hegeltest 0.6.1 and libhegel 0.53.8 and the isolated native frontend.
It scores callbacks and outcomes separately. F332 tracks the refusal.
The controls remove the mask or ignore the cache key. Both miss the
generation trace in both projections and match the four replay requests.
The regression protects the order of attempts even when replay succeeds.
The CI check keeps every individual refusal in the denominator.

From this directory with the native worker built, run any named step
with `--subset`, or omit it for every step.

```sh
worker=../implementations/cobol/build/worker
python masked_distance.py --seed 1505101 --subset reverse --worker cobol "$worker" --out /tmp/reverse.json
python masked_compact.py --seed 1505257 --worker cobol "$worker" --out /tmp/compact.json
python masked_distance.py --seed 0 --worker cobol "$worker" --out /tmp/byte.json
python masked_boundary.py --subset positive_512_repair --worker cobol "$worker" --out /tmp/endpoint.json
python masked_public.py --compact --seed 1505257
sh check_masked_mutations.sh
MASKED_COBOL="$worker" MASKED_RACKET="racket ../implementations/racket/worker.rkt" python -m unittest test_masked_distance
python differential.py --seed 1505423 --vary-budget --cases 32 --family shifted-window --family shifted-divisible --family divisible-window --family mapped-window --out /tmp/masked.json --worker "$worker"
python recheck.py reports/masked-fresh.json --worker "$worker" --replay-only --check-fixed --exact-blob --record /tmp/replay.json --ids cobol
```

## Distant cutoff and integer shrink

The [cdf-window generator](cdf_window.py#L26-L79) now accepts a starting
exponent. Its original 44–50 band retains both input and result digests.
[cdf-distant](cdf_distant.py) covers 53–59 on both signs. The pinned
[window sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L366-L394)
switches to uniform integers below mass 10⁻¹³. Require both translated
windows to be below the cutoff. In the upper-mass window the final
interior draw must differ from the translated one and be representable
in binary64. The accepted minimum must be unrepresentable in binary64.
This checks that integer shrinking leaves the sampling grid.

The eight stable subsets share the parent cdf-window schedule. Compare
uniform and translated offsets, use control to check the larger translated
span, and compare raw, short and mapped under a signed affine change
and a budget reduced by one. Replay and repair require the same blob
under the original and changed predicates. F333 preserves the first
prefix difference at row 7. The [stride mutation](reports/cdf-distant-control.json)
makes 14 shrink traces diverge. Restoring unconditional uniform sampling
for the far tail changes 41 generation traces on the same seed.
Neither defect changes the replay outcomes.

| Seed | Earlier native | Current native | Original and native Python |
|---|---|---|---|
| 1506101 | [before](reports/cdf-distant-before.json) | [current](reports/cdf-distant.json) | [callbacks](reports/cdf-distant-public.json) |
| 1506257 | [before](reports/cdf-distant-before-fresh.json) | [current](reports/cdf-distant-fresh.json) | [callbacks](reports/cdf-distant-public-fresh.json) |

The [first masked repair](reports/masked-distance-intermediate.json)
and [its second seed](reports/masked-distance-intermediate-fresh.json)
retain separate refusal scores. The fixed worker matched both sets of
previously refused inputs. They remain part of masked-distance.

```sh
worker=../implementations/cobol/build/worker
python cdf_distant.py --seed 1506101 --subset raw --worker cobol "$worker" --out /tmp/raw.json
python filtered_precision_public.py --distant --seed 1506257
MASKED_COBOL="$worker" python -m unittest test_cdf_distant test_cdf_window test_masked_distance
sh check_distant_mutations.sh
```

## Giant integer translation

[giant-translation](giant_translation.py#L15-L81) applies the
[affine-history checks](affine_history.py#L44-L71) to pairs of signed
intervals. The pinned [big integer sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1104-L1256)
clamps the shrink target to the interval. Its middle category samples
a magnitude width and fills its low bits from little-endian random bytes.
Place both intervals beyond the interesting values and the diffuse powers.
Changing the origin must preserve every attempted distance, phase, verdict
and acceptance flag. Check the raw choice constraints as well as the
affine callback. Translation changes the raw recording. Changing only
the projection must preserve that recording.

| Subset IDs | Constraints and checks |
|---|---|
| near_raw, far_raw | Both signs, near 2¹⁶⁰ and near 2ᵏ for k in 190, 191, 255, 511, 1024, 1086. Require an interior last draw, accepted shrink and closest failing integer. |
| near_short, far_short | Remove the final valid callback from budgets 3–10. The mapped prefix must pass. |
| near_mapped, far_mapped | Cancel the origin with a signed offset. Transform both limits with the scale and require the same raw attempts. |
| near_replay, far_replay | Reproduce the failure from the recorded raw integer. |
| near_repair, far_repair | Move the interval past the mapped failure. Require a passing replay event and exact recording. |
| span | Widen the interval to 2ᵏ⁻¹ choices. Require an interior offset of at least 2²⁴, excluding endpoint neighbors. |
| [giant-boundary](giant_boundary.py), seed 0 | Combine low/high, 192/1088 and inside/outside with an optional _replay or _repair suffix. Each singleton tests a signed limit or the next excluded value. The high repair moves the threshold beyond its input width. |

The two generated seeds have 132 requests each, with 253 distinct inputs
between them. The boundary adds 24 distinct requests. F334 records
high_192_inside_repair. Compare worker scores within each subset.
The original and native Python API comparisons check callbacks and
exception arguments. The public callback scores overlap the worker inputs.

| Seed | Earlier workers | Current workers | Python APIs |
|---|---|---|---|
| 1507101 | [before](reports/giant-translation-before.json) | [current](reports/giant-translation.json) | [public](reports/giant-translation-public.json) |
| 1507257 | [before](reports/giant-translation-before-fresh.json) | [current](reports/giant-translation-fresh.json) | [public](reports/giant-translation-public-fresh.json) |
| 0 | [before](reports/giant-boundary-before.json) | [current](reports/giant-boundary.json) | [public](reports/giant-boundary-public.json) |

The [two C controls](reports/giant-translation-control.json) select the
wrong byte of a random word or retain redundant sign bytes. The first
changes 84 generation traces. The second changes 44 generated blobs and
44 consumed tapes. Two far origins already require the full width.
Run these commands with GCC 14 and json-c after building the worker.

```sh
worker=../implementations/c/build/worker
python giant_translation.py --seed 1507101 --subset far_raw --worker c "$worker" --out /tmp/translated.json
python giant_boundary.py --subset high_1088_inside_repair --worker c "$worker" --out /tmp/limit.json
python masked_public.py --giant --seed 1507257
python masked_public.py --giant-edge --seed 0
GIANT_C="$worker" python -m unittest test_giant_translation
sh check_giant_mutations.sh
python differential.py --seed 1507321 --vary-budget --cases 48 --family bigint --family wide-offset-failure --family wide-residue --family replay-block-width --family replay-block-pattern --out /tmp/giant.json --worker "$worker"
python recheck.py reports/giant-fresh.json --worker "$worker" --replay-only --exact-blob --check-fixed --record /tmp/replayed.json --ids c
```

## Wide tuple transfers

[giant-copy](giant_copy.py) checks the pinned [span copy operation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3709)
with [integer sampling](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1104-L1256).
Hegel varies the sign-stratified interval origin near powers from 62 to
1024, width, slope, nesting, inner seed and budget. Require two unequal
pairs at callback ten and a complete pair transfer at eleven with opposite
forced flags preserved. This selects observable transfers, without
estimating how often the engine attempts them.

| Subset IDs under giant-copy | Required observation |
|---|---|
| identity, mapped | Check each projection independently, then require identical raw choices, constraints and forced slots across maps. |
| short | Budget ten gives the exact mapped prefix. |
| replay, repair, longer | Rebuild the typed recording from callback eleven. Equality fails, raising the last field or extending the bound passes. Require the consumed tape in all three. |
| cancel, inclusive, excluded (seed 0, F335) | One affine field cancels to zero. Cover zero and both sides of the signed lower, signed upper and unsigned upper limits. Replay with upper bounds zero and minus one. |

| Seed | Before | Current | Original and native Python callbacks |
|---|---|---|---|
| 1508101 | [before](reports/giant-copy-before.json) | [current](reports/giant-copy.json) | [public](reports/giant-copy-public.json) |
| 1508257 | [before](reports/giant-copy-before-fresh.json) | [current](reports/giant-copy-fresh.json) | [public](reports/giant-copy-public-fresh.json) |
| 0 | [before](reports/giant-copy-edge-before.json) | [current](reports/giant-copy-edge.json) | [public](reports/giant-copy-edge-public.json) |

The [mutation report](reports/giant-copy-control.json) detects narrowing
in 13 of 16 histories for each generated subset. Ignoring tuple length
breaks only longer, in all 16 histories. The translation tests retain
the previous C++ results for [1507101](reports/giant-translation-intermediate.json)
and [1507257](reports/giant-translation-intermediate-fresh.json).
Build both C++ workers with their test scripts first. Run from properties
with hegeltest 0.6.1 and libhegel 0.53.8.

```sh
export GIANT_CPP=../implementations/cpp/build/check
export GIANT_CPP_ADAPTED=../implementations/cpp/build/adapted-worker
python giant_copy.py --seed 1508101 --subset longer --worker cpp "$GIANT_CPP" --out /tmp/longer.json
python giant_copy.py --seed 0 --subset excluded --worker cpp-adapted "$GIANT_CPP_ADAPTED" --out /tmp/excluded.json
python diffuse_copy_public.py --giant-copy --seed 1508257
python -m unittest test_giant_translation test_giant_copy
sh check_giant_copy_mutations.sh
python differential.py --seed 1508423 --vary-budget --cases 32 --family bigint --family wide-offset-failure --family wide-residue --family mapped-window --family tuple-copies --out /tmp/streams.json --worker "$GIANT_CPP"
python recheck.py reports/giant-copy-streams.json --worker "$GIANT_CPP" --worker "$GIANT_CPP_ADAPTED" --replay-only --exact-blob --check-fixed --record /tmp/replay.json --ids cpp cpp-adapted
```

## Nested prefix replay

[inner-prefix](inner_prefix.py) combines the pinned [forced Boolean path](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3422-L3452)
with [ordinary replay indexing](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3489-L3538).
Hegel varies run length, flag probability, nesting, source integer,
interval and map. Cancel a scale near 2⁶⁴ or 2²⁵⁵ to a known signed
output. Compare the raw choice at each position, the projected tuple,
the verdict and canonical bytes. The replay subsets have no search
budget. Separate generation runs vary the budget.

| Stable subset under inner-prefix | Constraint and witness |
|---|---|
| overwrite | Start with integers at forced Boolean positions and reverse the stored tail. Verify the following ordinary Boolean and integer. |
| extend | Stop the recording after the ordinary integer. Restore every forced tail position. |
| discard | Append two extra choices. Require the same consumed tape as overwrite and extend. |
| inside | The inner draw extends a lower bound and precedes an extended upper bound. The outer siblings order the other way. |
| below, above | Collapse the window onto the longer or shorter inner bound. Both replays must pass. |
| opposite, integer, empty, aligned (seed 0, F336) | A single forced false replaces true or an integer, fills a missing position or preserves false. |
| repair (seed 0) | Keep the saved true and raise the failure threshold to true. The callback sees false and passes. |

| Seed | Before | Current | Python original and native |
|---|---|---|---|
| 1509101 | [before](reports/inner-prefix-before.json) | [current](reports/inner-prefix.json) | [public](reports/inner-prefix-public.json) |
| 1509257 | [before](reports/inner-prefix-before-fresh.json) | [current](reports/inner-prefix-fresh.json) | [public](reports/inner-prefix-public-fresh.json) |
| 0 | [before](reports/inner-prefix-edge-before.json) | [current](reports/inner-prefix-edge.json) | [public](reports/inner-prefix-edge-public.json) |

The [controls](reports/inner-prefix-control.json) replace Ada's tuple
length comparison with equality or return the input blob. The former
changes all twelve inside and twelve below verdicts. Above remains a
pass because ignoring length also puts the draw outside that window.
The latter changes all 72 returned tapes. The [drift tests](test_inner_prefix.py)
verify both patterns and bind the three updated workers to existing
program hashes for 877 distinct requests. Files named
`inner-<earlier law>[-fresh].json` retain separate scores for each
original subset. Only giant-copy already included these workers.

Build Ada and both C++ workers first. Run from properties with
hegeltest 0.6.1 and libhegel 0.53.8.

```sh
export ADA_WORKER=../implementations/ada/build/worker
export GIANT_CPP=../implementations/cpp/build/check
export GIANT_CPP_ADAPTED=../implementations/cpp/build/adapted-worker
python inner_prefix.py --seed 0 --subset empty --worker ada "$ADA_WORKER" --out /tmp/empty.json
python inner_prefix.py --seed 1509257 --subset inside --worker cpp "$GIANT_CPP" --out /tmp/inside.json
python diffuse_copy_public.py --inner-prefix --seed 1509101
python -m unittest test_inner_prefix
sh check_inner_mutations.sh
python differential.py --seed 1509423 --vary-budget --cases 40 --family tuple-copies --family affine-copies --family mapped-window --family mapped-even --family descending-map --out /tmp/inner.json --worker "$ADA_WORKER"
python recheck.py reports/inner-streams.json --worker "$ADA_WORKER" --worker "$GIANT_CPP" --worker "$GIANT_CPP_ADAPTED" --replay-only --exact-blob --check-fixed --record /tmp/inner-replay.json --ids ada cpp cpp-adapted
```

## Forcing and releasing a Boolean

[flag-release](flag_release.py) follows the pinned
[forced Boolean path](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3422-L3452)
and [replay indexing](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3489-L3538).
Start with a run of forced flags. Generate one ordinary Boolean, an
affine integer, another ordinary Boolean and a final forced flag. Vary
the run length, nesting, weights, integer bounds, slope, seed and budget.
A change to the first ordinary flag must preserve the positions and raw
values of all other fields. Both directions occur on each seed.

| Stable subset | Required observation |
|---|---|
| generate | Check every callback and the last raw tape at budget 3 plus the run length. The slope is near 2¹²⁹. |
| original | Replay with both bounds equal to the generated tuple. |
| force | Set the probability to the endpoint opposite the saved Boolean. Require a forced node and rewritten recording. |
| short | Remove the final forced slot too. Restore it and produce the same bytes as force. |
| release | Restore the ordinary probability. The rewritten Boolean persists and loses its forced status. |
| stale | Keep the release predicate but supply the original tape. Require a passing event. |
| repair | Keep the rewritten tape but move the failure window back to the original value. Require a passing event. |

F337 reduces the transition to a one-field tuple at seed zero.
The [chain driver](flag_chain.py) takes the bytes actually returned by
force or short and supplies them to release and repair. It checks both
events and exact bytes. A parent refusal scores as a failed chain.
These chains reuse existing requests and do not enlarge the denominator.

| Seed | Earlier workers | Current workers | Returned bytes | Python original and native |
|---|---|---|---|---|
| 1510101 | [before](reports/flag-release-before.json) | [current](reports/flag-release.json) | [chains](reports/flag-chain.json) | [public](reports/flag-release-public.json) |
| 1510257 | [before](reports/flag-release-before-fresh.json) | [current](reports/flag-release-fresh.json) | [chains](reports/flag-chain-fresh.json) | [public](reports/flag-release-public-fresh.json) |
| 0 | [before](reports/flag-release-edge-before.json) | [current](reports/flag-release-edge.json) | [chain](reports/flag-chain-edge.json) | [public](reports/flag-release-edge-public.json) |

The [Pascal controls](reports/flag-release-control.json) echo the old
recording or drop the upper endpoint. The former breaks every force
and short recording. The latter changes six stale and six repair
verdicts, depending on which direction the flag moved. Run from properties
with hegeltest 0.6.1, libhegel 0.53.8 and Free Pascal 3.2.2 after building
the Pascal worker.

```sh
export RESIDUE_PASCAL=../implementations/pascal/build/worker
python flag_release.py --seed 0 --subset stale --worker pascal "$RESIDUE_PASCAL" --out /tmp/stale.json
python flag_chain.py --seed 1510257 --subset short --worker pascal "$RESIDUE_PASCAL" --out /tmp/chain.json
python diffuse_copy_public.py --flag-release --seed 1510101
python -m unittest test_flag_release test_inner_prefix
sh check_flag_release.sh
python differential.py --seed 1510423 --vary-budget --cases 40 --family tuple-copies --family affine-copies --family mapped-window --family mapped-even --family descending-map --out /tmp/streams.json --worker "$RESIDUE_PASCAL"
python recheck.py reports/flag-release-streams.json reports/inner-streams.json --worker "$RESIDUE_PASCAL" --replay-only --exact-blob --check-fixed --record /tmp/replays.json --ids pascal
```

## Retyping a choice without changing its numeric value

[typed-slot](typed_slot.py) reuses the generated programs of
[flag-release](flag_release.py) at the same seeds. The pinned
[Boolean implementation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3422-L3452)
records a forced value without consulting the old slot. The next ordinary
draw uses the [current number of nodes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3489-L3538).
Check the public draw type, every raw choice and its constraints, the
verdict and the exact V1 bytes. An integer and a Boolean can compare
equal in Python even when their encodings differ.

| Stable subset | Required observation |
|---|---|
| integer | Replace the selected generator with an integer in [0, 1] and supply the matching integer record. |
| replace | Force false over zero or true over one. Preserve all neighboring choices. Change the type of the draw and the saved record. |
| repair | Keep the forced generator and original integer tape. Move the failure window to the opposite flag and require a passing event. |
| ordinary | Release the forced probability and read the new Boolean tape. This is the parent law's stale check. |
| append | Also omit the final forced slot. Require the same complete recording as replace. |

F338 uses seed zero and a single field, so there is no separate final
slot to omit. At seeds 1511101 and 1511257 the generation budget depends
on the number of leading flags. The histories exercise both bit values
and both tuple layouts. The [drift tests](test_typed_slot.py) count 124
distinct requests including 25 shared with the parent, leaving 99 additions.

| Seed | Earlier workers | Current workers | Original and native Python |
|---|---|---|---|
| 1511101 | [before](reports/typed-slot-before.json) | [current](reports/typed-slot.json) | [public](reports/typed-slot-public.json) |
| 1511257 | [before](reports/typed-slot-before-fresh.json) | [current](reports/typed-slot-fresh.json) | [public](reports/typed-slot-public-fresh.json) |
| 0 | [before](reports/typed-slot-before-edge.json) | [current](reports/typed-slot-edge.json) | [public](reports/typed-slot-public-edge.json) |

The [Fortran mutations](reports/typed-slot-control.json) emit a number
for each forced Boolean draw or retain an old integer record if its value
equals the forced bit. These changes cause 60 event differences and
36 recording differences respectively. The unedited integer and ordinary
subsets remain exact under the recording mutation.

Run from properties after building the Fortran worker with GNU Fortran
14.2.0 and installing hegeltest 0.6.1 with libhegel 0.53.8.

```sh
export FORTRAN_WORKER=../implementations/fortran/build/worker
python typed_slot.py --seed 0 --subset replace --worker fortran "$FORTRAN_WORKER" --out /tmp/replace.json
python typed_slot.py --seed 1511257 --subset append --worker fortran "$FORTRAN_WORKER" --out /tmp/append.json
python diffuse_copy_public.py --typed-slot --seed 1511101
python -m unittest test_typed_slot test_flag_release test_inner_prefix
sh check_typed_slot.sh
python differential.py --seed 1511423 --vary-budget --cases 40 --family tuple-copies --family affine-copies --family mapped-window --family mapped-even --family descending-map --out /tmp/streams.json --worker "$FORTRAN_WORKER"
python recheck.py reports/typed-slot-streams.json reports/flag-release-streams.json reports/inner-streams.json --worker "$FORTRAN_WORKER" --replay-only --exact-blob --check-fixed --record /tmp/replay.json --ids fortran
```

## Width switch

[width_switch.py](width_switch.py) applies the [pinned bound dispatch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L866-L884)
to the leading field of a product. The signed range of **both bounds**
decides which [sampling algorithm](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1042-L1256)
runs. A small distance alone cannot identify it.

| Subset under width-switch | Required observation |
|---|---|
| touch | An interval of difference 31, 255, 256, 257, 4097 or 65537 ends at either signed limit. Check the mapped distance, forced flag and independent integer tail. |
| cross | Move outward one unit. Require a different interior distance at a matching callback index. Below 256 also require a different tail there. |
| replay | Replay that raw triple through the original affine map. Equality with the displayed threshold must fail. |
| repair | Increase only the final threshold field by one. The same tape must pass. |
| far | Translate cross to a center of magnitude 2^191, 2^511 or 2^1024. Require identical distances and tails throughout. |

The two seeds give 120 distinct requests. Hegel varies scale, nesting,
inner seed and budget of 6–9 trials. No copy round is assumed here.
[giant_copy.py](giant_copy.py) separately requires that transition.
F339 keeps the Kotlin scalar regression at seed 42. Seed zero of
giant-copy keeps the singleton 2^63 and its signed neighbors.

| Seed | Earlier workers | Updated workers | Original and native Python |
|---|---|---|---|
| 1512101 | [before](reports/width-switch-before.json) | [current](reports/width-switch.json) | [public](reports/width-switch-public.json) |
| 1512257 | [before](reports/width-switch-before-fresh.json) | [current](reports/width-switch-fresh.json) | [public](reports/width-switch-public-fresh.json) |

The [mutations](reports/width-switch-control.json) switch early on
127-bit bounds or take the byte from the wrong half of the random word.
Dispatch loses all twelve touch checks. Byte loses all twelve cross and
all twelve far checks. Both still replay every saved tape.

Use hegeltest 0.6.1 and libhegel 0.53.8 in properties after the
[Kotlin build](../implementations/kotlin/MAINTENANCE.md). Keep GSON_JAR
absolute. Omit `--subset` to score all five steps.

```sh
export KOTLIN_WORKER=../implementations/kotlin/worker.sh
python width_switch.py --seed 1512101 --subset cross --worker kotlin "$KOTLIN_WORKER" --out /tmp/cross.json
python diffuse_copy_public.py --width-switch --seed 1512257 --subset repair
python -m unittest test_width_switch test_giant_copy test_giant_translation
sh check_width_switch.sh
python differential.py --seed 1512423 --vary-budget --cases 32 --family bigint --family wide-offset-failure --family wide-residue --family mapped-window --family tuple-copies --out /tmp/streams.json --worker "$KOTLIN_WORKER"
python report_matrix.py reports/width-switch-streams.json reports/giant-copy-streams.json reports/giant-fresh.json --worker kotlin "$KOTLIN_WORKER" --out /tmp/same.json
python recheck.py reports/width-switch-streams.json reports/giant-copy-streams.json reports/giant-fresh.json --worker "$KOTLIN_WORKER" --replay-only --exact-blob --check-fixed --record /tmp/replay.json --ids kotlin
```

## Dynamic integer widths

[dependent-switch](dependent_switch.py) specializes
[dependent-history](#dependent-interval-histories). It uses the same
[seven probes](dependent_history.py) with two parents drawn from a range
crossing a signed 64-bit or 128-bit limit. The [pinned sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L866-L884)
checks both bounds on each call. The 64-bit limit also exercises the
[tagged integer encoding](reference.py). Before callback eleven each
history needs two nonconstant derived intervals, one fitting the signed
width and one exceeding it.

| Stable subset | Additional condition |
|---|---|
| before_copy | Ten callbacks reach both sides of the dynamic bound check. |
| copy | The [copy schedule](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3680) collapses distinct endpoints and changes the last draw at callback eleven. |
| filtered | At least one fresh callback distinguishes testing the first draw from testing the last. Divisors are 2, 3 or 5. Only passes count toward the budget of 11–21. |
| original, reverse | Replay the tenth triple in both endpoint orders. Check the sorted third interval and the exact recording in each order. |
| repair | Change only the failure threshold on the original tape. |
| collapsed | Require the singleton bounds from the copied callback. |
| stale | In the [public Python comparison](dependent_public.py) each of four attempts must stop after two values when the third is outside the singleton. |

Seed zero runs F340 separately. With a budget of one, require two
callbacks, a rejection then a pass. Replay the accepted triple through
the original and repaired thresholds. The adjacent intervals end at
zero, 2^63 and 2^127, with inner seeds 7, 7 and 64.

| Seed | Before | After | Original and native Python |
|---|---|---|---|
| 1513101 | [workers](reports/dependent-switch-before.json) | [workers](reports/dependent-switch.json) | [callbacks](reports/dependent-switch-public.json) |
| 1513257 | [workers](reports/dependent-switch-before-fresh.json) | [workers](reports/dependent-switch-fresh.json) | [callbacks](reports/dependent-switch-public-fresh.json) |
| 0 | [workers](reports/dependent-switch-before-edge.json) | [workers](reports/dependent-switch-edge.json) | [callbacks](reports/dependent-switch-public-edge.json) |

The [Kotlin mutations](reports/dependent-switch-control.json) change
which draw is filtered or reuse the outer bounds for a singleton.
The former loses eight filtered traces. The latter loses 24 generation
traces and eight collapsed replays. The other subsets stay exact.

Run from properties with hegeltest 0.6.1 and libhegel 0.53.8 after
the [Kotlin](../implementations/kotlin/MAINTENANCE.md) and both
[C++ builds](../implementations/cpp/MAINTENANCE.md). Keep GSON_JAR absolute.

```sh
export KOTLIN_WORKER=../implementations/kotlin/worker.sh
export CPP_WORKER=../implementations/cpp/build/check
export CPP_ADAPTED_WORKER=../implementations/cpp/build/adapted-worker
python dependent_switch.py --seed 0 --subset filtered --worker cpp "$CPP_WORKER" --out /tmp/filtered.json
python dependent_switch.py --seed 1513101 --worker kotlin "$KOTLIN_WORKER" --worker cpp "$CPP_WORKER" --worker cpp-adapted "$CPP_ADAPTED_WORKER" --out /tmp/switch.json
python dependent_public.py --switch --seed 1513257 --subset stale
python -m unittest test_dependent_history test_dependent_switch
sh check_dependent_switch.sh
python differential.py --family dependent --family dependent-unsigned --family dependent-pool --family dependent-span --family dependent-edges --family dependent-compact --cases 32 --vary-budget --seed 1513423 --out /tmp/streams.json --worker "$KOTLIN_WORKER"
python report_matrix.py reports/dependent-switch-streams.json reports/dependent-meetings.json reports/whole-word-intervals.json reports/dependent-schedule.json reports/c-dependent-1479251.json --worker kotlin "$KOTLIN_WORKER" --worker cpp "$CPP_WORKER" --worker cpp-adapted "$CPP_ADAPTED_WORKER" --out /tmp/same.json
```

## Dependent health checks

[dependent-health](dependent_health.py) combines the
[dependent interval histories](#dependent-interval-histories) with
[filter-budget](filter_budget.py). A callback draws two endpoints
and a third integer between them. Only the third faces the divisibility
test. The generated range crosses zero, −2^53 or 2^63. Change the
width, divisor, inner seed and accepted budget together.

The [pinned check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L653-L667)
runs on rejections while fewer than ten cases have passed.
[Only valid fresh callbacks can start a copy round](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L715-L721).
The [invalid budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L1326-L1340)
is independent of suppression. Each callback must satisfy
[the sorted dynamic constraints](oracle.py) and the expected verdict.

| Subset | Required observation |
|---|---|
| suppressed | Reach 13–19 passes. Require a rejection after pass ten and a donor with unequal endpoints followed by a collapsed triple whose third value changed. |
| checked | Enable the check on the same stream. Three histories per seed stop on rejection 50. Three reach ten passes first and complete the full run. |
| nine | Stop on the ninth pass of the suppressed trace. |
| ten | Stop on the tenth pass, before the first copy round. |

Seed zero separately scores checked and suppressed at budget 11.
The range [1, 2] with divisor three accepts nothing. The range [1, 10000]
with divisor 10000 accepts one case. Checked stops at rejection 50 for
both. Suppressed finishes after 459 and 560 callbacks respectively.
Zero valid cases must be unsatisfiable. One valid case gives a pass
despite the remaining budget.

| Seed | Before | After | Original and native Python |
|---|---|---|---|
| 1514101 | [workers](reports/dependent-health-before.json) | [workers](reports/dependent-health.json) | [callbacks](reports/dependent-health-public.json) |
| 1514257 | [workers](reports/dependent-health-before-fresh.json) | [workers](reports/dependent-health-fresh.json) | [callbacks](reports/dependent-health-public-fresh.json) |
| 0 | [workers](reports/dependent-health-before-edge.json) | [workers](reports/dependent-health-edge.json) | [callbacks](reports/dependent-health-public-edge.json) |

The [generation controls](reports/dependent-health-control.json) delay
the check by one rejection in Ada or allow rejected Pascal donors.
The delay loses three checked traces. The donor fault changes nine
choice sequences and leaves the nine and ten subsets intact.
The [exhaustion controls](reports/dependent-health-control-edge.json)
catch one extra rejection in checked and one missing rejection in
suppressed.

Run in properties with hegeltest 0.6.1 and libhegel 0.53.8 after the
[Ada](../implementations/ada/MAINTENANCE.md) and
[Pascal](../implementations/pascal/MAINTENANCE.md) builds.

```sh
export ADA_WORKER=../implementations/ada/build/worker
export PASCAL_WORKER=../implementations/pascal/build/worker
python dependent_health.py --seed 1514101 --worker ada "$ADA_WORKER" --worker pascal "$PASCAL_WORKER" --out /tmp/health.json
python dependent_health.py --seed 0 --subset suppressed --worker ada "$ADA_WORKER" --out /tmp/exhaustion.json
python dependent_public.py --health --seed 1514257 --subset checked
python -m unittest test_dependent_health test_dependent_switch test_dependent_history test_ada_recordings
sh check_dependent_health.sh
python differential.py --family dependent --family dependent-unsigned --family dependent-pool --family dependent-span --family dependent-edges --family dependent-compact --cases 32 --vary-budget --seed 1514423 --out /tmp/streams.json --worker "$ADA_WORKER"
python report_matrix.py reports/dependent-health-streams.json reports/dependent-switch-streams.json reports/dependent-meetings.json reports/whole-word-intervals.json reports/dependent-schedule.json reports/c-dependent-1479251.json --worker ada "$ADA_WORKER" --worker pascal "$PASCAL_WORKER" --out /tmp/same.json
```

## Dependent failure search

[dependent-failure](dependent_failure.py) adds point failures to
[dependent intervals](dependent_history.py). It keeps all earlier
generation, copy, health and stale recording checks. The original Python
comparison uses hegeltest 0.6.1 with libhegel 0.53.8. The seed selects
four Hegel-generated histories around zero, −2^63, 2^63 and 2^127.
Vary width, divisor, inner seed and budget. Select a previously unseen
accepted third draw after rejection. Seed 0 selects F342, the adjacent
interval [−1, 0] with inner seed 7 and budget one.

| Stable subset of dependent-failure | Constraint and observation |
|---|---|
| filtered | Use the [accepted budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L653-L667). Check every verdict and the sorted dynamic bounds. |
| search | Preserve generation up to the point failure. Check five silent confirmations, [shrink callbacks](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L1845-L1918), interrupted prefixes and strict descent on adoption. Expect the nearest endpoint to zero, then the failing value twice. |
| replay | [Replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/replay.rs#L44-L56) the canonical triple. Check the failure and exact tagged choices. |
| repair | Move both inclusive thresholds up one from the third draw. The callback passes. |
| suffix | Append the high and low bounds. Return the exact consumed prefix. |
| below | Move both thresholds down one. A missing upper check would still fail. |

| Seed | Earlier workers | Rerun | Isolated original and native Python |
|---|---|---|---|
| 1515101 | [before](reports/dependent-failure-before.json) | [after](reports/dependent-failure.json) | [callbacks](reports/dependent-failure-public.json) |
| 1515257 | [before](reports/dependent-failure-before-fresh.json) | [after](reports/dependent-failure-fresh.json) | [callbacks](reports/dependent-failure-public-fresh.json) |
| 0 | [before](reports/dependent-failure-before-edge.json) | [after](reports/dependent-failure-edge.json) | [callbacks](reports/dependent-failure-public-edge.json) |

The [saved inputs](reports/dependent-failure-history.json) include
adoptions, attempt counts and full trace digests. These 54 requests are
distinct within this law. The [strict recheck](reports/dependent-failure-replay.json)
uses the same nine recordings. Public API reports count callback sequences
separately. The public reproducer tries an edited nonfailure four times.
The [endpoint mutation](reports/dependent-failure-control.json) misses
every failing replay. Returning the entire input tape loses all four
suffix checks while ordinary replay stays exact.

Run from properties after building the Fortran worker. Omit
`--subset search` to score all six steps.

```sh
export FORTRAN_WORKER=../implementations/fortran/build/worker
python dependent_failure.py --seed 1515101 --subset search --worker fortran "$FORTRAN_WORKER" --out /tmp/search.json
python dependent_public.py --failure --seed 0 --subset repair
python dependent_failure_evidence.py > /tmp/histories.json
python recheck.py reports/dependent-failure-history.json --worker "$FORTRAN_WORKER" --replay-only --exact-blob --check-fixed --record /tmp/replay.json --ids fortran
python -m unittest test_dependent_failure
sh check_dependent_failure.sh
python differential.py --family dependent --family dependent-unsigned --family dependent-pool --family dependent-span --family dependent-edges --family dependent-compact --cases 32 --vary-budget --seed 1515423 --out /tmp/streams.json --worker "$FORTRAN_WORKER"
```

## Dependent filter replay

[dependent-gate](dependent_gate.py) extends
[dependent-failure](#dependent-failure-search) with observed rejections.
Choose an odd divisor d and an odd multiple x. Use x and x+d as
endpoints in either order. Change the outer bounds, signs, magnitudes,
divisor and trailing choices together. The three saved third values
x, x+1 and x+d distinguish the filters. The generated histories include
bounds near zero, ±2^63, ±2^127 and 2^192. Seed 0 selects F343 without
trailing choices.

| Stable subset | Third choice | Assertion and filters | Verdict |
|---|---|---|---|
| odd | x | Fail at x, require divisibility by d | Fail |
| parity | x | Add even parity to odd | Reject |
| even | x+1 | Fail at x+1, require even parity | Fail |
| divisor | x+1 | Add divisibility by d to even | Reject |
| joint | x+d | Fail at x+d, require both filters | Fail |
| repair | x+d | Move the joint failure down one | Pass |
| outside | x | Move the parity failure up one | Reject |

The worker request sets `observe_rejection` to true. Score the exact
consumed prefix, verdict and tagged nodes, including the sorted third
interval. Ordinary failure replay must refuse rejection. A missing or
out-of-bounds third choice still aborts [exact replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/replay.rs#L44-L56).
The [public comparison](../baselines/python_replay.py) records whether
each callback passed the assumptions. The [pinned V1 loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L249-L274)
stops after one failure and retries a nonfailure four times in total.
The passing and rejected cases both end in DidNotReproduce.

| Seed | Earlier workers | Same requests | Original and native Python |
|---|---|---|---|
| 1516101 | [before](reports/dependent-gate-before.json) | [after](reports/dependent-gate.json) | [callbacks](reports/dependent-gate-public.json) |
| 1516257 | [before](reports/dependent-gate-before-fresh.json) | [after](reports/dependent-gate-fresh.json) | [callbacks](reports/dependent-gate-public-fresh.json) |
| 0 | [before](reports/dependent-gate-before-edge.json) | [after](reports/dependent-gate-edge.json) | [callbacks](reports/dependent-gate-public-edge.json) |

[Disabling parity](reports/dependent-gate-control.json) changes parity
to fail and outside to pass. Disabling divisibility changes divisor to
fail. The [retained recordings](reports/dependent-gate-replay.json)
repeat F342’s nine failures under the original and edited predicates.
Run from properties with built workers. Omit `--subset` for all seven.

```sh
export ADA_WORKER=../implementations/ada/build/worker PASCAL_WORKER=../implementations/pascal/build/worker
export FORTRAN_WORKER=../implementations/fortran/build/worker
export GIANT_CPP=../implementations/cpp/build/check GIANT_CPP_ADAPTED=../implementations/cpp/build/adapted-worker
python dependent_gate.py --seed 1516101 --subset parity --worker fortran "$FORTRAN_WORKER" --out /tmp/gate.json
python dependent_public.py --gate --seed 0 --subset outside
python -m unittest test_dependent_gate
sh check_dependent_gate.sh
python recheck.py reports/dependent-failure-history.json --replay-only --exact-blob --check-fixed --record /tmp/gate-replay.json --ids ada pascal fortran cpp cpp-adapted --worker "$ADA_WORKER" --worker "$PASCAL_WORKER" --worker "$FORTRAN_WORKER" --worker "$GIANT_CPP" --worker "$GIANT_CPP_ADAPTED"
```

## Mixed-width dependent replay

[dependent-width](dependent_width.py) crosses the
[legacy reader and current writer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L327-L374)
with [exact V1 replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L249-L274).
Hegel chooses endpoints near opposite signed limits, the interior
integer, padding, suffix and compression. A signed 64- or 128-bit
endpoint meets an unsigned endpoint with its high bit set. The third
choice must fit the interval after ordering both endpoints. The oracle
checks tagged values and bounds and uses the pinned writer to obtain
the exact canonical prefix. Public comparisons run both Python APIs
on the same input and check every callback.

| Stable subset | Required observation |
|---|---|
| canonical | The current writer’s three choices fail at the interior value. |
| legacy | Fixed signed, unsigned and short signed records reproduce the same event. |
| extended | Extra sign bytes leave the event and canonical prefix unchanged. |
| reverse | Exchanging the first two draws preserves the sorted dynamic bounds. |
| high | Fail at the unsigned endpoint. Preserve its positive sign. |
| repair | Raise the point failure by one on the same high tape. |
| low | Fail at the negative endpoint. Preserve its sign. |

| Seed | Earlier workers | Rerun | Original and native Python |
|---|---|---|---|
| 1517101 | [before](reports/dependent-width-before.json) | [after](reports/dependent-width.json) | [callbacks](reports/dependent-width-public.json) |
| 1517257 | [before](reports/dependent-width-before-fresh.json) | [after](reports/dependent-width-fresh.json) | [callbacks](reports/dependent-width-public-fresh.json) |
| 0, F344 | [before](reports/dependent-width-before-edge.json) | [after](reports/dependent-width-edge.json) | [callbacks](reports/dependent-width-public-edge.json) |

One shared history and one shared canonical request leave 83 distinct
inputs in 91 rows. The [controls](reports/dependent-width-control.json)
misread unsigned choices as signed and independently add redundant
sign bytes to output. The first loses 30 of 42 steps. The second loses
all 42 despite preserving decoded integers. Live Lua checks also cover
unsigned 8-, 16- and 32-bit inner choices, truncation, unknown width
and a stale third value that fits the outer interval.

## Rounding dependent integers

[dependent-round](dependent_round.py) tests the
[distribution window](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L373-L392).
An odd integer with magnitude from 2^52 through 2^53 − 1 is exactly
representable. Adding 0.5 before floor can round up to the next even
integer. Hegel varies the sign, bounds, inner seed and valid budget.
Require an interior odd third draw and an odd endpoint, away from the
outer boundaries. The 50 requests are distinct within this law.

| Stable subset | Required observation |
|---|---|
| single | One valid case records the exact random triple. |
| scheduled | With 11–16 cases, the simplest triple precedes the same random triple. |
| filtered | Requiring parity changes that triple to rejection and preserves the valid budget. |
| replay | Fail exactly at the odd third choice. |
| repair | Raise both thresholds by one and pass on the same tape. |

| Seed | Earlier workers | Rerun | Original and native Python |
|---|---|---|---|
| 1518101 | [before](reports/dependent-round-before.json) | [after](reports/dependent-round.json) | [callbacks](reports/dependent-round-public.json) |
| 1518257 | [before](reports/dependent-round-before-fresh.json) | [after](reports/dependent-round-fresh.json) | [callbacks](reports/dependent-round-public-fresh.json) |
| 0, F345 | [before](reports/dependent-round-before-edge.json) | [after](reports/dependent-round-edge.json) | [callbacks](reports/dependent-round-public-edge.json) |

The [first discrepancy and reduction](reports/dependent-width-streams.json)
use seed 7531385872564201196. The reduction keeps the choice-node
difference with budget 31. The separate seed-zero case reproduces the
same rounding defect in one draw of a triple on each side of zero.
[The mutation script](check_dependent_width.sh) restores the old
rounding expression and checks the exact earlier signatures on all
three batches.

Run from properties after installing Lua 5.4 and dkjson. Omit
`--subset` to score every step of a law.

```sh
export LUA=lua5.4 LUA_WORKER='lua5.4 ../implementations/lua/worker.lua'
python dependent_width.py --seed 0 --subset legacy --worker lua "$LUA_WORKER" --out /tmp/width.json
python dependent_round.py --seed 1518101 --subset filtered --worker lua "$LUA_WORKER" --out /tmp/round.json
python dependent_public.py --width --seed 1517257
python dependent_public.py --rounding --seed 1518257
python -m unittest test_dependent_width test_dependent_round
sh check_dependent_width.sh
python differential.py --family dependent --family dependent-unsigned --family dependent-pool --family dependent-span --family dependent-edges --family dependent-compact --cases 12 --vary-budget --seed 1517423 --out /tmp/streams.json --worker lua5.4 ../implementations/lua/worker.lua
python report_matrix.py reports/dependent-width-streams.json reports/dependent-failure-streams.json reports/dependent-health-streams.json reports/dependent-switch-streams.json reports/dependent-meetings.json reports/whole-word-intervals.json reports/dependent-schedule.json reports/c-dependent-1479251.json --worker lua "$LUA_WORKER" --out /tmp/recheck.json
```

The retained Lua search errors in [primary](reports/lua-dependent-failure.json),
[fresh](reports/lua-dependent-failure-fresh.json) and
[edge](reports/lua-dependent-failure-edge.json) still report unsupported
shrink traces. The source location moved from protocol.lua line 181 to
178. The Lua 5.4.7 rerun preserved all nine errors and witness indices.

## Decimal dependent intervals

[dependent-decimal](dependent_decimal.py) exercises
[exact replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/replay.rs#L350-L358)
when only the third choice violates its constraints. The two parent
draws use a shared outer interval. Their values set the inclusive bounds
of the third draw. Hegel varies the left and right distances, parent
order and trailing choices around signed powers of ten with exponents
18, 19, 38, 39, 64, 128, 256 and 329. The second seed reverses the signs.
Seed zero keeps only −1, 0 and 1, without a suffix.

| Stable subset | Required observation |
|---|---|
| interior | Fail at the central value. Retain draw order, exact tagged integers, sorted bounds and canonical prefix. |
| repair | Raise the point failure one unit and pass on the identical recording. |
| collapse | Set both parent choices to the central value. Still consume the third integer. |
| below | Raise the lower parent to the center and move the third value down one. |
| above | Lower the upper parent to the center and move the third value up one. |
| singleton | Collapse both parents to the center and move the third choice up one. |

For each of the last three subsets the [worker check](affine_history.py)
first replays the same parents with a valid third choice. Require an
exact failing event and recording before crediting a stale replay error.
The stale response must contain an error and no event. A failed control
has a separate category. Each independently selected subset includes
its own controls. The [Python comparison](dependent_public.py) checks
one callback on failure. The [four V1 attempts](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L249-L274)
each return all three values after repair and only the two parents for
a stale recording.

| Seed | Earlier workers | Rerun | Original and native Python |
|---|---|---|---|
| 1519101 | [before](reports/dependent-decimal-before.json) | [after](reports/dependent-decimal.json) | [callbacks](reports/dependent-decimal-public.json) |
| 1519259 | [before](reports/dependent-decimal-before-fresh.json) | [after](reports/dependent-decimal-fresh.json) | [callbacks](reports/dependent-decimal-public-fresh.json) |
| 0, F346 | [before](reports/dependent-decimal-before-edge.json) | [after](reports/dependent-decimal-edge.json) | [callbacks](reports/dependent-decimal-public-edge.json) |

The [controls](reports/dependent-decimal-control.json) replace one
inner bound at a time with the original outer bound. Losing the lower
check accepts eight stale values. Losing the upper check accepts 16.
The 102 scored requests use 51 additional calls to check compatibility.
Seventeen repeat the collapse input. There are 136 distinct requests
including controls.

Run from properties after `make -B -C implementations/cobol test` at
the checkout root. Omit `--subset` to score all six steps.

```sh
export COBOL_WORKER=../implementations/cobol/build/worker
python dependent_decimal.py --seed 1519101 --subset above --worker cobol "$COBOL_WORKER" --out /tmp/above.json
python dependent_public.py --decimal --seed 0 --subset singleton
python -m unittest test_dependent_decimal
sh check_dependent_decimal.sh
python recheck.py reports/dependent-failure-history.json --replay-only --exact-blob --check-fixed --worker "$COBOL_WORKER" --ids cobol --record /tmp/replay.json
```

## Signed limits in dependent intervals

[dependent-sign](dependent_sign.py) is the binary profile of
[dependent-decimal](dependent_decimal.py#L11-L72). Keep the six
[subset IDs and constraints](#decimal-dependent-intervals) under each
profile. Both use the pinned [single-tape replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/replay.rs#L350-L358).
Here each center is the signed minimum or maximum for 128, 192, 1088
or 2048 bits. The outer interval straddles that limit. The generated
distance on either side is 1 to 255. Parent order and the suffix vary.
Seed zero retains F347 with reversed parents, unit distances and no
suffix. The third value fits the sampler even when a parent does not.

| Seed | Previous workers | Same inputs | Original and native Python |
|---|---|---|---|
| 1521101 | [before](reports/dependent-sign-before.json) | [after](reports/dependent-sign.json) | [callbacks](reports/dependent-sign-public.json) |
| 1521259 | [before](reports/dependent-sign-before-fresh.json) | [after](reports/dependent-sign-fresh.json) | [callbacks](reports/dependent-sign-public-fresh.json) |
| 0, F347 | [before](reports/dependent-sign-before-edge.json) | [after](reports/dependent-sign-edge.json) | [callbacks](reports/dependent-sign-public-edge.json) |

The [mutations](reports/dependent-sign-control.json) each miss 24/48 at
seed 1521101. Omitting the final carry changes negative values in all six
subsets. Dropping the extra sign byte leaves the draws intact and changes
the canonical tape in interior and repair, plus half the controls for
below and above. Collapse and singleton still match. The 102 scored
requests use 51 compatibility calls, including 17 repeated collapse
inputs. Count 136 distinct inputs with controls.

Run from properties after `make -B -C implementations/c test build/worker`
at the checkout root. Omit `--subset` to replay the entire batch.

```sh
export SIGN_C=../implementations/c/build/worker
python dependent_sign.py --seed 1521101 --subset repair --worker c "$SIGN_C" --out /tmp/repair.json
python dependent_public.py --sign --seed 0 --subset collapse
python -m unittest test_dependent_sign
sh check_dependent_sign.sh
python recheck.py reports/dependent-failure-history.json --replay-only --exact-blob --check-fixed --worker "$SIGN_C" --ids c --record /tmp/replay.json
```

## Wide divisors on dependent replay

[dependent-modulus](dependent_modulus.py) is a profile of the
[dependent filter law](dependent_gate.py#L30-L90). It keeps all seven
[original subset IDs](#dependent-filter-replay) and adds **retune**.
Replay the odd multiple x with exactly the same parents, failure window
and blob as **odd**, changing only the divisor d to d + 2. Reject before
the assertion. Compare the entire consumed prefix and the three tagged
nodes even on rejection. The public Python comparison checks the
[retry loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L249-L274)
and [assertion reachability](../baselines/python_replay.py#L215-L249).

Choose odd d with bit lengths 64, 65, 128, 192, 1087, 1088, 1536 and 2048.
Hegel varies the low digits, odd quotient, outer padding, order and tail.
The second seed switches signs. Since d and d + 2 are coprime and the
quotient has magnitude at most 127, retuning always changes the verdict.
F348 uses d = 2^1087 + 1, x = −d, reversed endpoints and no padding or
tail. Joint and repair then test zero. Parity and outside can reject
without division. Even sets the divisor to one. Only the remaining
subsets require the wide remainder. All 136 requests are distinct.

| Seed | Earlier workers | Same inputs | Public Python | COBOL after parser change |
|---|---|---|---|---|
| 1523101 | [before](reports/dependent-modulus-before.json) | [after](reports/dependent-modulus.json) | [callbacks](reports/dependent-modulus-public.json) | [rerun](reports/cobol-dependent-modulus.json) |
| 1523259 | [before](reports/dependent-modulus-before-fresh.json) | [after](reports/dependent-modulus-fresh.json) | [callbacks](reports/dependent-modulus-public-fresh.json) | [rerun](reports/cobol-dependent-modulus-fresh.json) |
| 0, F348 | [before](reports/dependent-modulus-before-edge.json) | [after](reports/dependent-modulus-edge.json) | [callbacks](reports/dependent-modulus-public-edge.json) | [rerun](reports/cobol-dependent-modulus-edge.json) |

[Ignoring oversized divisors in C](reports/dependent-modulus-control-c.json)
turns six rejections into failures. [Refusing zero in Lua](reports/dependent-modulus-control-lua.json)
turns a failure and a pass into rejections. [Stopping subtraction at equality in COBOL](reports/dependent-modulus-control-cobol.json)
rejects 24 valid multiples. The [strict replay](reports/dependent-modulus-replay.json)
checks all nine F342 blobs and their changed predicates on each of those
three workers. Keep the earlier small-divisor checks independently scored.

F349 extends the [affine boundary](divisor_edge.py) to twelve paths.
The [first rerun](reports/modulus-divisor-edge.json) exposed 24 COBOL
generation refusals alongside 24 exact replays. The [parser change](reports/cobol-divisor-edge.json)
also covers generation. On [projected release](projected_release.py)
four more workers ran both [original](reports/modulus-projected-release-before.json)
and [fresh](reports/modulus-projected-release-before-fresh.json) inputs.
COBOL initially refused all 56. The [first](reports/cobol-projected-release.json)
and [fresh](reports/cobol-projected-release-fresh.json) reruns include
health checks at 50 rejections and exhaustion at 459. These results
extend the earlier tables and count each path once.

From properties after building the C and COBOL workers and setting up Lua,
omit `--subset` for the full profile. The live tests also repeat the earlier
filter histories, the affine boundary and both projected release batches.

```sh
export MODULUS_C=../implementations/c/build/worker
export MODULUS_COBOL=../implementations/cobol/build/worker
export MODULUS_LUA='lua5.4 ../implementations/lua/worker.lua'
python dependent_modulus.py --seed 1523101 --subset retune --worker c "$MODULUS_C" --out /tmp/retune.json
python dependent_public.py --modulus --seed 0 --subset joint
python -m unittest test_dependent_modulus
for lang in c lua cobol; do LUA=lua5.4 sh check_dependent_modulus.sh "$lang"; done
python recheck.py reports/dependent-failure-history.json --replay-only --exact-blob --check-fixed --worker "$MODULUS_C" --worker "$MODULUS_LUA" --worker "$MODULUS_COBOL" --ids c lua cobol --record /tmp/recheck.json
```

## Wide list totals and replay order

Use the [local discovery skill](../.agents/skills/aufheben-property-discovery/SKILL.md)
and [catalog](../antithesis/scratchbook/property-catalog.md) to extend this surface.
The pinned [retry loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L249-L274)
makes four attempts on a miss. [Python callbacks](../baselines/python_replay.py#L106-L125)
observe whether each attempt passed the assumption. The
[health check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L653-L668)
and [generation loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L169-L179)
are separate observations. T denotes the exact signed prefix total, D its magnitude,
H an odd modulus of 1088, 1536 or 2048 bits. Prefixes have 2, 3, 4, 5, 8 or 11
elements near ±2⁶². The four-element prefix totals exactly ±2⁶⁴.

| Parent and stable IDs | Subsets and constraints | Reports |
|---|---|---|
| [list-total](list_total.py#L35-L72), F350 | window at T, multiple by D, repair at T+1, retune to D+1, oversized by H, cancel using reversed negations, marked and cut with [forced choices](variable_markers.py#L46-L63) | [before](reports/list-total-before.json), [1525101](reports/list-total.json), [1525259](reports/list-total-fresh.json), [zero](reports/list-total-edge.json) |
| [list-order](list_order.py), list-integrity | grouped and paired sum to zero, wide and zero cut to two choices, repair moves the zero window to one | [1527101](reports/list-order.json), [1527259](reports/list-order-fresh.json), [zero](reports/list-order-edge.json) |
| list-order, list-wildcard | stop and force use the same false marker at the end of the prefix. Only the minimum changes | [public](reports/list-order-public.json), [fresh](reports/list-order-public-fresh.json) |
| list-order, list-recovery | recover sends a short prefix between exact full replays in [one process](affine_history.py). No public callback score | [reversal control](reports/list-order-control-c.json) |
| [list-total-budget](list_total_budget.py), F351 | [health, exhaust, release](list_exhaustion.py#L27-L51) use singleton bounds, lengths 2, 3, 4, 7 and budgets 1–15. D+1 rejects 50 or 459 times. D fills the budget | [1526101](reports/list-total-budget.json), [1526259](reports/list-total-budget-fresh.json), [public](reports/list-total-budget-public.json) |

Seed zero fixes x = 2⁶². Replay [x,x,−x,−x] from
`AXicfcehDQAACAOwCQThKk7nNKaWzKyuBZqGbNj5HiicAk0=`.
Its two-choice prefix `AXicY2IAAi4OBjhwQOUBAAcgAKc=` is short for the original
program. The paired order [x,−x,x,−x] changes the cut verdict from reject to
fail. See [the public witness](reports/list-order-public-edge.json).
Reversing C values loses 46/48 histories' steps. Two equal-element prefixes
survive. Ignoring oversized C divisors loses [6/48](reports/list-total-control-c.json).
Dropping Lua carries loses [24/48](reports/list-total-control-lua.json).

From properties with built workers and pinned requirements, omit --subset
for the full law. Set `TOTAL_<PATH>` with capitals and underscores to compare
a live worker with the archive. The test always regenerates the oracle and
both Python callback histories.

```sh
export TOTAL_C=../implementations/c/build/worker
python list_total.py --seed 0 --subset retune --worker c "$TOTAL_C" --out /tmp/total.json
python list_order.py --seed 1527101 --subset recover --worker c "$TOTAL_C" --out /tmp/order.json
python list_total_budget.py --seed 1526259 --subset exhaust --worker c "$TOTAL_C" --out /tmp/budget.json
python list_shrink_public.py order --seed 0 --subset force
python list_shrink_public.py total --seed 1525101
python list_shrink_public.py total-budget --seed 1526101
python -m unittest test_list_total test_list_exhaustion
for mode in c lua order; do LUA=lua5.4 sh check_list_total.sh "$mode"; done
```

## List copy budgets

F352 extends the [generation laws](list_copy_budget.py#L8-L73) using two
[Antithesis discovery reviews](../antithesis/scratchbook/property-catalog.md#list-generation-at-6f639236).
The pinned [valid-case gate](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L716-L721)
and [span attempts](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3706)
determine when new cases may appear. Each shape draws adjacent signed
integers. For each prefix use single (budget one), ten, next (eleven),
extend (13–21) and shadow (same extended budget with an impossible divisor).
The shadow must reject exactly 50 times. Compare the choices to the accepting
run through its tenth valid case. A single-case run skips the simple first
draw. Every longer budget here must extend the shorter trace exactly.

| ID and subset prefix | Required observation | Boundary witness |
|---|---|---|
| [list-budget-wildcard](../antithesis/scratchbook/properties/list-budget-wildcard.md), pair- | Even totals require equal elements. Copying onto an equal value creates no callback. Require a rejected next draw differing from the shadow draw | Seed 1, two elements, lower bound 2⁶². The tenth valid pair is callback 23. Callback 24 has offsets 10 versus 11 |
| [list-budget-integrity](../antithesis/scratchbook/properties/list-budget-integrity.md), four- | Accept every sum. Two unseen one-slot edits of the same donor differ in two positions, then one repeats | Seed 0, four elements, lower bound 2⁶². Cases 10–13 have offsets 1100, 1000, 1110, 1000 |

[Pascal tests](../implementations/pascal/tests.pas#L6-L41) also assert the
copy flags. Elsewhere the comparison observes callbacks and exact nodes.
[Disabling copying](reports/list-copy-budget-control-disabled.json) and
[ignoring cached proposals](reports/list-copy-budget-control-uncached.json)
each lose next and extend for both shapes. Neither changes the six controls.
All scores are separate from matrix totals.

| Seed | Before | Rerun | Original and native Python callbacks |
|---|---|---|---|
| 0 | [10](reports/list-copy-budget-before-edge.json) | [10](reports/list-copy-budget-edge.json) | [10](reports/list-copy-budget-public-edge.json) |
| 1528101 | [20](reports/list-copy-budget-before.json) | [20](reports/list-copy-budget.json) | [20](reports/list-copy-budget-public.json) |
| 1528259 | [20](reports/list-copy-budget-before-fresh.json) | [20](reports/list-copy-budget-fresh.json) | [20](reports/list-copy-budget-public-fresh.json) |

From properties after building the Pascal worker, omit --subset for all ten steps.

```sh
export TOTAL_PASCAL=../implementations/pascal/build/worker
python list_copy_budget.py --seed 0 --subset pair-next --worker pascal "$TOTAL_PASCAL" --out /tmp/pair.json
python list_shrink_public.py copy-budget --seed 1528259 --subset four-extend
python -m unittest test_list_total test_list_schedule test_list_exhaustion
sh check_list_copy.sh
python differential.py --seed 1528337 --vary-budget --cases 128 --family list --family list-precision --family list-saturation --family list-boundaries --family fixed-vector-copies --out /tmp/pascal-lists.json --worker "$TOTAL_PASCAL"
```

## List health boundary

F353, [list-late-health](list_late_health.py), tests the
[pinned guard](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L653-L668)
inside [span mutation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3706).
Five pairs of inner seeds from a bounded scan use fixed sizes 3–5, radii
4–129 and divisors 5–7. Hegel varies budgets and stronger predicates.
[Gate and copies](../antithesis/scratchbook/properties/list-late-health.md)
compare the first 59 callbacks then require two distinct rejected edits.
Suppress repeats the longer run with the check off. Early and resume
straddle rejection fifty after nine valid cases. Tighten rejects enough
to stop before the copy gate. Exact nodes and cumulative verdicts are checked.

From properties after building the workers, use --subset with any step.

```sh
python list_late_health.py --seed 1529101 --subset copies --worker c ../implementations/c/build/worker --out /tmp/late.json
python list_shrink_public.py late-health --seed 1529259 --subset resume
python -m unittest test_list_total.Total.test_late_health
sh check_list_health.sh
```

[First](reports/list-late-health.json) and [fresh](reports/list-late-health-fresh.json)
batches share ten requests. [Python callbacks](reports/list-late-health-public.json)
and [fresh callbacks](reports/list-late-health-public-fresh.json) check reach independently.
Closing at nine or eleven loses five steps each. Stopping on a rejected
proposal loses fifteen. The controls change temporary C builds only.

## Public history laws

The [driver](../baselines/python_history.py) uses isolated Python 0.6.1
with libhegel 0.53.8 and a separate native process without site packages.
Each history gets a fresh temporary directory. The [model](public_history.py)
predicts callback order, observation arguments, exact choice nodes, phases,
outcomes, ordered exception types and values, and reproduction hints. It
ignores exception prose, timing, database filenames and tracebacks.
Run one subset with its prerequisites, or omit --subset for every step.

```sh
python public_history.py database --seed 1530101 --subset revive
python public_history.py origins --seed 1530259 --subset negative-lower-multiple
python -m unittest test_public_history
```

* F354, [database-reuse](../antithesis/scratchbook/properties/database-reuse.md).
  Store k at a singleton, replay aligned, replace at a narrower bound,
  isolate another key, revive k, repeat, clear and check empty. Primary and
  no-secondary omit the displaced entry. Recorded and repaired replay the
  saved hint after deletion. See [upstream reuse](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L420-L553).
  Hegel draws k from 2 to 4095, inner seeds and budgets 1–20.
* F355, [generated-origins](../antithesis/scratchbook/properties/generated-origins.md).
  Cross positive and negative adjacent endpoints, upper and lower first
  draws at seeds 0 and 3, and generate, single, multiple and collapse.
  Collapse uses one shared raise site. The [shrink loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L835-L867)
  can discover an additional origin. Compare [report ordering](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L1079-L1086)
  separately from callbacks. Budget one and continued generation avoid
  the time cutoff in stop-on-first multiple mode.

### Stateful pool retries and target search

The same [public history runner](public_history.py) drives the
[stateful witness](../antithesis/scratchbook/properties/stateful-boundary.md)
and [target witness](../antithesis/scratchbook/properties/target-search.md).
Each recorded batch uses four generated parameter sets. Exact comparisons
include observation nodes, including forced choices. Time and source
locations are excluded. These checks cover a single rule and a single
target label. No concurrency or time limit is involved.

| ID | Subsets | Independent condition |
|---|---|---|
| F356, pool | inside, after, exhaust | [Consuming filters](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L1029-L1081) try up to three distinct candidates. After rejection a second invocation drains the survivors. Require two invocations for one step, four size observations and conservation across returned and drained values. |
| F357, search | plain, climb, displace, reverse, delay, ceiling | [Target warm-up](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L159-L202) counts valid cases. Reject a recorded maximum or its first improvement. Check the best remaining score, upward and downward probes, phases and remaining generation budget. |

```sh
python public_history.py pool --seed 1531101 --subset after
python public_history.py search --seed 1531259 --subset reverse
python -m unittest test_public_history
```

The reusable pool mutation loses distinctness and conservation. A target
control promotes the rejected winner and violates the valid budget.

### Editing a generator after shrinking

The [edits law](public_history.py) builds raw and reduced recordings
independently, checks both against actual reproducer arguments, and feeds
the same bytes to the isolated Python processes. It compares the full
callback and phase event sequence, including interrupted callbacks. Direct
replay keeps four incomplete draws distinct from four completed misses.

| Stable IDs | Subset names and reach checks |
|---|---|
| [F358 sample](../antithesis/scratchbook/properties/weight-boundary.md) | sample-raw and sample-small save indices two and one behind equal integers. Append -same, -edit, -flip or -cut for unchanged, split, changed-predicate and shortened samples. This tests multiplicity, with no claim about arbitrary integer weights. |
| [F359 tree](../antithesis/scratchbook/properties/recursive-boundary.md) | tree-raw and tree-small require six and three Boolean nodes respectively. Append -same, -edit or -flip to replay with the same branch, unary branch or inverted trailing bit. Replacing the small tape with the raw tape must break both sample and tree edits. |
| [F360 text](../antithesis/scratchbook/properties/unicode-boundary.md) | category and alphabet check equivalent scalar sets, including a combining accent. Enumerate all strings of length at most two to verify the minimum. text-same, text-repair, text-length and text-exclude distinguish reproduction, changed predicate, length cap and missing scalar. Normalizing inside the callback hides the failure. |

```sh
python public_history.py edits --seed 1532101 --subset sample-small-cut
python public_history.py edits --seed 1532259 --subset tree-raw-flip
python public_history.py edits --subset text-repair
python -m unittest test_public_history
```

### Public visibility, persistence and precision

Each named step runs with its history. Use seeds 1533101 and 1533259.
The following links give pinned source spans and witnesses.

* [F361 visibility](../antithesis/scratchbook/properties/phase-visibility.md)
  crosses the eight visible phase masks with an explicit failure. Compare
  split origins, single reporting and replay of the actual hint.
* [F362 persistence](../antithesis/scratchbook/properties/origin-persistence.md)
  crosses carry, next and continue with store, reveal, narrow, restore,
  revive, clear and empty. Numeric sorting loses the carry witness.
* [F363 rounding](../antithesis/scratchbook/properties/float-boundary.md)
  crosses both tie directions with widths 32 and 64, generation alone,
  budgets 11 and 12, exact replay, miss and changed failure. Replay uses
  the independently encoded binary64 choice checked against the hint.
  Rounding every tie down loses the upper neighbor.

```sh
python public_history.py visibility --subset visible-none
python public_history.py persistence --subset continue-narrow --seed 1533259
python public_history.py rounding --subset up-32-probe
python -m unittest test_public_history
```

See [per-seed reports and limitations](../CONFORMANCE.md#phase-masks-database-order-and-float-targets).

### Rejection and accounting

Use seeds 1534101 and 1534259. The [comparison table](../CONFORMANCE.md#rejection-and-accounting)
links both reports for each law. Witnesses include source spans.

* [F364 accounting](../antithesis/scratchbook/properties/event-accounting.md)
  runs ordinary, early, reverse, collision and hidden. Compare the final
  per-label feature, both summary rows, invalid count and stop reason.
  Ignore timings. Only accepted samples enter the summary.
* [F365 health](../antithesis/scratchbook/properties/size-health.md)
  runs initial, large, filter and exhaust under successive suppressions.
  Compare one case, unbounded choices, at and beyond the span depth limit.
  Check data status on every abandonment without fixing Python stack depth.
* [F366 repeat](../antithesis/scratchbook/properties/repeated-steps.md)
  runs raw and shrink, then replays the checked recording under same,
  admit, late and higher. Generalize the flag witness to a balance k
  with threshold k+2. Even the smallest k exceeds one, so no single
  draw can trigger the failure from a zero balance.

```sh
python public_history.py accounting --subset collision
python public_history.py health --subset beyond --seed 1534259
python public_history.py repeat --subset late
python -m unittest test_public_history
```

### Collection consumption

The [collection reports](../CONFORMANCE.md#collection-consumption) compare
original and native Python on seeds 1535101 and 1535259. Each projection
program translates the domain, selects a starting corner of a two-bit
square and chooses raw or compressed tapes.

* [F367 unique keys](../antithesis/scratchbook/properties/unique-commit.md).
  The ab and ba subsets enforce uniqueness on each component. Compare
  joint, a and b. Minimal isolates one rejection, repair changes the
  predicate and short interrupts the suffix. A premature reservation
  prevents the last candidate from using both free components.
* [F368 dictionary](../antithesis/scratchbook/properties/dictionary-collision.md).
  Compare duplicate, edit, their -flip predicates, delete, cut and
  edit-cut. List-first and dict-first compose both collections on one
  recording. A seed-zero generation control captures and replays the
  duplicate tape on each path.
* [F369 iterator](../antithesis/scratchbook/properties/iterator-observation.md).
  Shrink a failure after mutating the first item. Replay the saved hint
  with same, immutable, higher, list and restart. Compare both scans,
  the live representation and the original observation separately.

```sh
python public_history.py projections --subset minimal
python public_history.py projections --subset dict-first --seed 1535259
python public_history.py iterator --subset restart
python -m unittest test_public_history
```

### Missing endpoints and score conversion

See [both batches](../CONFORMANCE.md#missing-endpoints-and-score-conversion)
for exact comparisons at 1536101 and 1536259. The witnesses link the
pinned generators and target optimizer.

* [F370 omitted](../antithesis/scratchbook/properties/omitted-bounds.md)
  moves a choice from the retry to the suffix. Zero, shift and early
  use the signed endpoint. Integer, down, exact and up test conversion
  of the parent-dependent bound. Each side has an explicit endpoint
  control. Hit and repair reach the assertion, interrupt stops earlier.
* [F371 scores](../antithesis/scratchbook/properties/number-conversion.md)
  compares below, tie, double and up with tied-replay and changed.
  Compute the winning score by rounding integer multiples with ties
  to even before selecting the earliest eligible maximum.
* [F372 scores](../antithesis/scratchbook/properties/giant-search.md)
  derives the rounding interval from the largest offset in a ten-draw
  prefix. Compare separate, flat, midpoint, unit, disqualify and overflow.
  Use remote-replay and reject with scoring, without-score and
  plain-reject without scoring. Inspect the exact raw node separately
  from the rounded argument in each observation.

```sh
python public_history.py omitted --subset zero-negative-hit
python public_history.py scores --subset tie --seed 1536259
python public_history.py scores --subset midpoint
python -m unittest test_public_history
```

### Target search at the upper bound

[F373 frontier](../antithesis/scratchbook/properties/target-frontier.md)
retains the five discovery seeds that broke assumptions in search and
scores. The interior subsets require room to improve and a unique
winner. The score subsets also require the intended failure to stay out
of the generation prefix. These constraints use only plain generation
before the comparison. See the [reports](../CONFORMANCE.md#target-search-at-the-upper-bound).

```sh
python public_history.py frontier --subset near-finish
python public_history.py frontier --subset reject-twice --seed 1538517
python -m unittest test_public_history.Histories.test_discovery_seeds
```

### Failure identity and confirmation

[Scores by seed](../CONFORMANCE.md#failure-identity-and-confirmation)
come from isolated Python drivers. The exception projection retains
group structure, leaf order, arguments and the observed context and
cause of the wrapper. It omits absolute paths, traceback text and group
messages. Only the class is compared for Flaky and DidNotReproduce.

* [F374 identity](../antithesis/scratchbook/properties/causal-origin.md)
  crosses starting endpoint with hidden, direct and masking causes.
  Same, reverse, wrap and repeat change group membership. Supplied
  recordings vary order, multiplicity and which failure is repaired.
  Captured needs both hints emitted in the same process.
* [F375–376 confirmation](../antithesis/scratchbook/properties/confirmation-identity.md)
  schedules changes by invocation number. Type and site each test
  calls two through seven. Quiet compares switches two through six.
  Ordinary replay uses the stable type-7 hint. The graph subsets give
  both paths the actual original graph, including on native generation
  error. Compare first, last, late, diverge and exhaust.
* [F377 signals](../antithesis/scratchbook/properties/group-control.md)
  compares mixed and nested failures with up to nine extra group layers.
  Original, reverse, reject and invalid replay the mixed hint with edited
  leaf membership or order.

```sh
python public_history.py identity --subset duplicate-fix-lower
python public_history.py confirmation --subset site-6
python public_history.py confirmation --subset graph-diverge --seed 1541259
python public_history.py signals --subset nested
python -m unittest test_public_history
```

### Graph replay paths

[Walks reports](../CONFORMANCE.md#graph-replay-paths) compare original
and native Python with the same edited requests. Use seeds 1542101 and
1542259. Prefix each subset with graph- or flat-. The save steps generate
seven sources in each format and check callback reach, format, observations
and repeated bytes. The original supplies the actual recordings for both
paths independently of native generation. Each attempt logs returned
clones, values in draw order and an end marker when the predicate runs.

| Finding | Edits and constraints |
| --- | --- |
| [F378 branches](../antithesis/scratchbook/properties/graph-branches.md) | bridge and apart paths check recombination and early stops. Numeric suffixes are span routes before translation. bridge-repair removes the failure. |
| [F379 ordinals](../antithesis/scratchbook/properties/graph-ordinal.md) | before, discard, between, other and nested edit the address of otherwise identical integer requests. |
| [F380 forced](../antithesis/scratchbook/properties/graph-forced.md) | insert, append, omit, flip, unforce, earlier and later vary forced flags around free draws. |
| [F381 clones](../antithesis/scratchbook/properties/graph-wildcard.md) | reorder, empty, unused and parent distinguish returning the clone handle from completing a child or parent draw. |

```sh
python public_history.py walks --subset graph-bridge-1246
python public_history.py walks --subset flat-discard --seed 1542259
python public_history.py walks --subset graph-later
python public_history.py walks --subset graph-parent
python -m unittest test_public_history
```

### Sequential machine replay

Use the [two report batches](../CONFORMANCE.md#sequential-machine-replay)
at seeds 1543101 and 1543259. All programs run on one thread. An
always-run invariant records the number of attempted rules, including
rejections. Capture the original failure recordings before replaying
them on both public APIs.

* [F382 rules](../antithesis/scratchbook/properties/rule-weights.md)
  compares weighted and reversed generation. Swap replays reversed
  weights. One removes a rule. Early, none and repair change the
  rejection schedule and predicate. Track suffix delivery separately
  from machine completion.
* [F383 rules](../antithesis/scratchbook/properties/rule-invariants.md)
  compares sampled and always. Append -same, -toggle, -first or -repair
  for same scheduling, switched scheduling, earlier failure or a pass.
* [F384 attempts](../antithesis/scratchbook/properties/rule-retries.md)
  compares before, at and never around the thousand-attempt limit. Fill,
  partial, early-cap and late-cap move the first success around ten times
  the requested step count. Extend, cut and reject reuse saved recordings.
  Append -repair to pass if the suffix can be drawn.

```sh
python public_history.py rules --subset swap
python public_history.py rules --subset sampled-toggle --seed 1543259
python public_history.py attempts --subset late-cap
python -m unittest test_public_history
```

### Listener lifetime histories

[F385–387](../antithesis/scratchbook/properties/listeners.md) use parent,
child, body, delivery and raise with -pass or -fail. The generated integer k
is the singleton draw. The input budget selects one to three cases by
cycling from one. The inner seed selects one to three local registrations
by its remainder modulo three plus one. Every failing predicate with a
saved recording gets a repaired replay. Compare the [first](reports/public-listeners.json)
and [fresh](reports/public-listeners-fresh.json) streams separately.

```sh
python public_history.py listeners --subset child-pass
python public_history.py listeners --seed 1544259 --subset raise-fail
python -m unittest test_public_history
```

[F388 nested replay](../antithesis/scratchbook/properties/listeners.md#nested-replay)
uses the same two seeds and budget mapping. Draw one to three consecutive
singletons from k, selected by the inner seed modulo three. The inner
test repeats that shape (same) or adds k+3 (longer). Choose generate,
final or summary for entry, then fail or pass inside. See the
[first](reports/public-reentrant.json) and [fresh](reports/public-reentrant-fresh.json)
results. Full histories include observer order and recording ownership.

```sh
python public_history.py reentrant --subset same-generate-fail
python public_history.py reentrant --seed 1544259 --subset longer-summary-pass
```

### Competing target labels

[F389–391](../antithesis/scratchbook/properties/competition.md) predict two
climbs from ten plain draws. The upper bound is 1000000+k−2. Select a
warm-up with room for five improving steps and no interfering neighbours.
Floor, refund and starve use 13 plus the generated budget modulo four.
Other budgets isolate the stated handoff or failure boundary. Replay
uses the verified original bytes on both sides. The [first](reports/public-competition.json)
and [fresh](reports/public-competition-fresh.json) reports share seed zero
at k=2. The drift tests also execute edited programs.

```sh
python public_history.py competition --subset transfer
python public_history.py competition --seed 1545259 --subset handoff-plain-repair
python -m unittest test_public_history
```

### Large target budgets

[F392–393](../antithesis/scratchbook/properties/cadence.md) compare every
generated choice to a plain stream and every targeted choice to an integer
step model. The center is 1234567890123456+k−2. Quarter uses 1600 plus
eight times the generated budget. Fixed neighbours isolate the two
boundaries. Reproduce the [first](reports/public-cadence.json) and
[fresh](reports/public-cadence-fresh.json) phase summaries with

```sh
python public_history.py cadence --subset quarter
python public_history.py cadence --seed 1546259 --subset reach
python -m unittest test_public_history
```

### Byte target arithmetic

[F394–395](../antithesis/scratchbook/properties/octets.md) use carry,
bounded, empty and padded with -replay, -repair and -short variants.
The first three choose a warm-up seed from the eight listed in the law
by k and budget, checking eligibility against plain generation. Padded
uses the generated inner seed. Budgets range from 14 through 20.
A null call marks entry before an interrupted draw. An empty string
records a completed draw of zero bytes. See the [first](reports/public-octets.json)
and [fresh](reports/public-octets-fresh.json) histories.

```sh
python public_history.py octets --subset carry
python public_history.py octets --seed 1547259 --subset empty-short
python -m unittest test_public_history
```

### Changing draw sequences in target search

[F396–398](../antithesis/scratchbook/properties/suffix.md) use the first
ten plain integers from [0,1000000+k−2] to locate a plateau. The new
integer range ends at k+7. The generated budget minus one modulo four
sets the number of trailing singleton draws. Select warm-ups with room
for the next probes and an incrementable suffix. The completed flags
mark passage through the assumption. Compare the [first](reports/public-suffix.json)
and [fresh](reports/public-suffix-fresh.json) batches separately.

```sh
python public_history.py suffix --subset reject
python public_history.py suffix --seed 1548261 --subset retype
python -m unittest test_public_history
```

### Shrinking alternating paths

[F399–400](../antithesis/scratchbook/properties/minima.md) alternate
shared or separate draw spans. The generated inner seed indexes a pool
of viable starting seeds. The integer k sets the left threshold and the
budget parameter varies the gap and span nesting. Generation uses one
case. Compare [first](reports/public-minima.json) and
[fresh](reports/public-minima-fresh.json) separately.

Use graph-shared or graph-apart, optionally followed by -bound, then
-save, -left, -right, -tighten, -shift or -repair. Flat controls use
flat-save, flat-left and flat-repair. The original graph is replayed
directly even when the native capture diverges.

```sh
python public_history.py minima --subset graph-apart-shift
python public_history.py minima --seed 1549259 --subset graph-shared-bound-left
python -m unittest test_public_history
```

### Recursive shrink and continuation

[F401–403](../antithesis/scratchbook/properties/spines.md) generate three
shrink histories, left, right and forced. The inner seed and k select a
seed from a screened set. The threshold is two or three and the case
budget is 45 plus the generated budget. Each orientation has eight
unscored replay edits. Branch counts include attempts that did not
return a value. The [first](reports/public-spines.json) and
[fresh](reports/public-spines-fresh.json) reports compare visible minima
and exact recordings within each shrink subset.

```sh
python public_history.py spines --subset forced
python public_history.py spines --seed 1550259 --subset left-filter
python -m unittest test_public_history
```

### Explicit grammar terminals

[F404–406](../antithesis/scratchbook/properties/grammar.md) use one valid
case with generation enabled. Fit varies prefix length, alphabet and
combining marks. Its eight inner seeds exercise both rejected cases
and retries within the saved case. Slots varies two to four terminals,
their integer ranges and registration order. It advances the generated
seed until the final terminal and continuation differ, checking up to
32 candidates. Compare the [first](reports/public-grammar.json) and
[fresh](reports/public-grammar-fresh.json) reports separately. The
plain-text control does not exercise grammar construction.

```sh
python public_history.py grammar --subset fit-compose
python public_history.py grammar --seed 1551259 --subset slots-remove
python -m unittest test_public_history
```

### Wall times and UTC precision

[F407–409](../antithesis/scratchbook/properties/clocks.md) use synthetic
transitions and fixed offsets. The integer k varies the date and jump
size. Five wall-time seeds select opposite fold and continuation bits.
The generated budget chooses hours, minutes or seconds. Aware bounds
span 59/60 of the chosen unit and use the generated seed with a budget
of at least three. Compare [first](reports/public-clocks.json) and
[fresh](reports/public-clocks-fresh.json) separately. Every row records
both the UTC conversion and the wall-clock round trip.

```sh
python public_history.py clocks --subset fold-fix
python public_history.py clocks --seed 1552259 --subset instant-miss
python -m unittest test_public_history
```

### Python function entries

Run `python history_surface.py` here with CPython 3.12 and the Pages requirements.
Each primary public history runs again with `sys.monitoring` on Python function
entry in separate original (-I) and native (-S) processes. The command first
checks the complete program and output digest for each law against its primary
report. It then compares the inventory, source spans and per-step entry sets
with [the index](reports/python-history-surface.json). Use `--write` after
reviewing drift. For example, look up `laws.grammar.subsets.fit[0]` in
`laws.grammar.profiles` to compare the functions reached on the first example.
Use the same step in [the primary report](reports/public-grammar.json) for outcomes.

The inventory includes exported Python functions in hegel, hegel.generators
and hegel.generators.temporal and public Python methods defined directly on
the Hegel classes exported there. Accessor names end in .get, .set or .delete.
It groups aliases by unwrapped code object. Constructors, private names, inherited
methods on subclasses, extension functions and other modules are outside scope.
An entry includes indirect calls, joined threads and calls that raise. A step
without a usable recording can have no entries. The index measures neither
arguments, multiplicity, nor success. Refresh seeds and other suites stay
separate. The Pages workflow reruns the comparison without writing.

### Registered types, deferred aliases and inference (F410–F412)

Run from this directory with the pinned Python environment.

```sh
python public_history.py registry --subset inner-cache
python public_history.py registry --subset repair
python public_history.py registry --seed 1553259 --subset pair-selector
python -m unittest test_public_history
```

The [law](public_history.py#L1946-L2009) replaces a singleton with a
constant of the same type and value. It varies the label access schedule,
failed factory calls, wrapper depth, integer bounds, predicate, seed and
budget. Check exact logs and recordings, then replay with changed inference.
The [primary](reports/public-registry.json) and [fresh](reports/public-registry-fresh.json)
reports each have 17 subsets and four examples. Native Python matches all
68 comparisons per batch. Both include the same smallest input. The
[entry index](reports/python-history-surface.json) covers the primary batch.
These are sequential Python frontend comparisons outside worker rankings.

### Selection identity, continuation and shrink order (F413–F415)

From this directory in the pinned Python environment run

```sh
python public_history.py picks --subset sorted
python public_history.py picks --subset variable
python public_history.py picks --seed 1554259 --subset equal-count
python -m unittest test_public_history
python history_surface.py
```

The [model and law](public_history.py#L2012-L2118) use bounded integer
draws to select a nonidentity permutation, then replay the actual recording.
Track each element by identity and reconstruct every original callback from
choice nodes, including confirmation and interrupted shrink attempts. The
[primary](reports/public-picks.json) and [fresh](reports/public-picks-fresh.json)
batches each have 20 matching subsets and three divergent shrink subsets
across four examples (80/92 exact). Both include the smallest example.
Two shrink controls fix the seed and change the equal element value.
Matching minima and recordings earn no additional credit. Public histories
stay separate from the worker selection checks and their ranking.

### Optional fields and observation collisions (F416–F418)

From the pinned Python environment in this directory run

```sh
python public_history.py fields --subset present-flip
python public_history.py fields --subset required-nested
python public_history.py fields --seed 1555259 --subset shrink
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2121-L2199) checks typed entries before
observation conversion and tests the presence bit separately from the
nullable value and suffix. It varies key type order, integer bounds,
dictionary depth, budgets and predicates. Keep the conditional absence
of a field separate from the loss of its key in a JSON observation.
The [primary](reports/public-fields.json) and
[fresh](reports/public-fields-fresh.json) batches each have 64/68 exact
comparisons across 17 subsets, including a common smallest input.
All four shrink traces differ even though the minima and blobs match.
The common observation loss is a pinned Python behavior, outside the
portable worker ranking.

### Set representatives and finite sampling (F419–F421)

Run here in the pinned Python environment.

```sh
python public_history.py representatives --subset exclude-hit
python public_history.py representatives --subset replace
python public_history.py representatives --seed 1556259 --subset opposite-sign
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2202-L2308) consumes positions from the
recording and uses a list to model first admission under Python equality.
Compare typed candidates, filter results, the returned collection type
and the next integer. The shrink schedule includes four partial draws.
The [primary](reports/public-representatives.json) and
[fresh](reports/public-representatives-fresh.json) batches each give
76/80 exact comparisons across 20 subsets. The smallest example overlaps.
The native shrink subset matches the final failures and recordings
but misses exact traces. These Python comparisons leave worker ranks
unchanged. Numeric set members are sorted in callbacks. The argument
order in observations is specific to the selected CPython inputs.

### Decorator snapshots and receiver binding (F422–F424)

Run here in the pinned Python environment.

```sh
python public_history.py wrappers --subset siblings
python public_history.py wrappers --subset insert
python public_history.py wrappers --seed 1557259 --subset keyword
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2311-L2375) wraps the same function at
different times, adds a recording inside a callback and varies predicates
across repeated calls. The pinned writer records three integers separately.
Test actual method and class method binding, signatures, explicit values,
callbacks, exception groups and observation titles. Timing text is excluded.
The [primary](reports/public-wrappers.json) and
[fresh](reports/public-wrappers-fresh.json) batches each show 60/60
exact comparisons over 15 subsets. Each has 60/60 matches when statistics
events are excluded. This diagnostic overlaps the exact comparison.
Both include a common boundary example. Neither changes worker scores.

### Decorated machines and settings recovery (F425–F427)

Run here with the pinned Python environment.

```sh
python public_history.py dispatch --subset rule
python public_history.py dispatch --subset shadow
python public_history.py dispatch --seed 1558259 --subset partial
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2378-L2460) replays an inherited rule as an
invariant through a decorated test, class, instance and built machine.
It checks the role in the exception notes as well as each callback.
A separate retry varies step limits from two through six, changes the
order of valid and invalid overrides and replays both recordings.
The [primary](reports/public-dispatch.json) and
[fresh](reports/public-dispatch-fresh.json) batches each contain four
examples across 21 subsets. Both include the same smallest example.
All 84 comparisons now match, up from the two validation controls (8/84). These sequential
Python comparisons do not affect worker ranks.

### Character and pattern replay (F428–F430)

Run here in the pinned Python environment.

```sh
python public_history.py patterns --subset byte-type
python public_history.py patterns --subset search
python public_history.py patterns --seed 1559259 --subset wide-byte
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2464-L2554) varies Latin-1 letters,
supplementary scalars, case, compiled flags, search mode, seed and budget.
Check raw scalar encodings, choice intervals, returned types and the
following integer. Python re independently determines acceptance for
the recorded inputs. The [primary](reports/public-patterns.json) and
[fresh](reports/public-patterns-fresh.json) batches each cover 25 subsets
and four examples including a common boundary example. Of 100 comparisons,
28 character and text replays match, eight character generation traces
differ and 64 regex cases error on the native frontend. Matching recordings
do not erase missing callbacks. No worker ranking changes.

### Signed temporal grids (F431–F433)

Run here with the pinned Python environment.

```sh
python public_history.py ticks --subset instant-shift
python public_history.py ticks --subset quarter_hours
python public_history.py ticks --seed 1560259 --subset wide-hit
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2557-L2649) uses integer ceiling and floor
division for inclusive bounds. Compare exact signed counts with integer
microseconds, changing the unit, instant origin, interval, predicate,
seed and budget. The [primary](reports/public-ticks.json) and
[fresh](reports/public-ticks-fresh.json) batches each contain four
examples over 26 subsets, sharing the smallest input. Three integer
replay controls match (12/104 comparisons). All 92 temporal comparisons
error in native Python before a value returns. No worker rank changes.

### Calendar adjustment and silent zones (F434–F436)

Run here in the pinned Python environment.

```sh
python public_history.py calendar --subset past-tie
python public_history.py calendar --subset minutes-hit
python public_history.py calendar --seed 1561259 --subset cap-first
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2652-L2732) selects leap years on both
sides of January 2000, enumerates the nearest allowed day and checks
the unadjusted position against the recording. It transfers date
choices into local time and varies whether a zone consumes a choice.
The [primary](reports/public-calendar.json) and
[fresh](reports/public-calendar-fresh.json) batches each cover 26
subsets across four examples with the same smallest example.
The invalid-weekday control matches on native Python (4/104).
All other comparisons error at a missing validator or DateOptions.
These results are outside the worker ranking.

### Rendering and failure ownership (F437–F439)

```sh
python public_history.py rendering --subset interrupt
python public_history.py rendering --subset recover
python public_history.py rendering --seed 1562259 --subset bare-fixed-miss
python -m unittest test_public_history
python history_surface.py
```

The [model](public_history.py#L2735-L2785) varies addition, budget and
four seeded digit pairs. It checks printer and map callbacks, arguments,
text, integer choices, failure notes and reproduction across 28 subsets.
The [primary](reports/public-rendering.json) and
[fresh](reports/public-rendering-fresh.json) batches each match native
Python on 112/112 comparisons, including a shared loss of reporting
after a caught printer exception. Each batch includes the same smallest
example. These public histories do not change worker scores.

### Alternative selection and rejection (F440–F442)

```sh
python public_history.py alternatives --subset shift
python public_history.py alternatives --subset no-data
python public_history.py alternatives --subset filter
python public_history.py alternatives --seed 1563259 --subset exhaust
python -m unittest test_public_history
python history_surface.py
```

The [law and verifier](public_history.py#L2791-L2869) vary the selected
branch, values and budget. Check branch callbacks, iterable consumption,
the returned generator's identity, recorded selector and suffix, then
change grouping and the failing predicate. For rejection runs the
verifier requires both binary choices, exact bounds, counts and status.
The differential checks every choice in order and full diagnostics.

The [primary](reports/public-alternatives.json) and
[fresh](reports/public-alternatives-fresh.json) reports each match
56/68 comparisons. All three divergent subsets match when excluding
terminal exceptions. Native Python returns normally after the single
no-data rejection. With wrapped branches the exception types agree
but their messages differ after 50 and 459 rejections. The reports share
a smallest example and remain separate from worker results.

### Public addresses and UUIDs (F443–F445)

```sh
python public_history.py addresses --subset words-consume
python public_history.py addresses --subset short-ip
python public_history.py addresses --seed 1564259 --subset widen
python public_history.py addresses --subset float-version
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2871-L2965) checks typed values, display,
version and exact choice nodes. It changes the nil flag consumer, version
bits and suffix predicate, then varies IP version and network bounds.
The [primary](reports/public-addresses.json) and
[fresh](reports/public-addresses-fresh.json) batches each match 108/112
comparisons across 28 subsets. They share the smallest example and
fixed seed 301 for the all-zero words. The only discrepancy here is the
TypeError message and missing note for version 1.0. The integer tape
for the family selector is produced separately by singleton draws.
Keep this public replay evidence separate from worker generation scores.

### Domain, email and URL boundaries (F446–F448)

```sh
python public_history.py internet --subset bare
python public_history.py internet --subset over-parts
python public_history.py internet --seed 1565259 --subset short-fragment
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L2968-L3071) starts with at least two
cases in the budget to exercise the simplest generated input. It
checks choice constraints, forced flags and decompressed records.
The differential includes the exact compressed blobs. Regression tests
replay each original recording with both predicates. Additional synthetic
recordings vary DNS label lengths, email sizes, ports, fragment flags
and suffixes. No network service participates.

The [primary](reports/public-internet.json) and
[fresh](reports/public-internet-fresh.json) batches share the smallest
example. Each scores 4/104 matches for native Python, all from invalid
domain length. The other 100 comparisons error at missing domain, email
or URL methods. These are three capability gaps across 25 subsets.
They do not affect worker scores.

### Calendar spans and zone names (F449–F451)

```sh
python public_history.py civil --subset minimum-cap
python public_history.py civil --subset sign-bit
python public_history.py civil --seed 1566269 --subset zone-omit
python -m unittest test_public_history
python history_surface.py
```

The [model](public_history.py#L3074-L3197) varies signed units, policy,
bounds and zone lists. It checks field order, both span representations,
callback prefixes and typed choices. Replays use the recorded zone name
and compare the key of a loaded zone. The default source needs UTC,
Etc/UTC and Europe/Paris available to Python's zoneinfo. Bundled-source
narrowing runs separately. No offset transitions are asserted here.

The [primary](reports/public-civil.json) and
[fresh](reports/public-civil-fresh.json) batches each match 12/128
comparisons, all for invalid input. The fresh seed exercises all four
inner seed pairs. Both batches include the smallest example. Native
Python errors in the other 29 subsets at missing SpanSpec, TimeZoneSpec
or ZoneSource.bundled. The first error can prevent reaching the second
draw. These results stay separate from worker scores.

### Zone source snapshots (F452–F454)

```sh
python public_history.py sources --subset snapshot-a
python public_history.py sources --subset stamp-restore
python public_history.py sources --seed 1567261 --subset repair
python public_history.py sources --subset links-exclude
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L3200-L3290) replaces the process default
inside each isolated test callback and restores it in a finally block.
It checks identities, version reporting, explicit overrides, invalid
setters, alias membership and data added after construction. It uses UTC
from zoneinfo, the pinned engine's bundled release 2026e and synthetic
fixed offsets. No concurrent mutation is assumed.

The [primary](reports/public-sources.json) and
[fresh](reports/public-sources-fresh.json) batches each match 24/144
comparisons on native Python. The six matching subsets cover source
identity and invalid replacement through generation and replay. The
remaining 30 subsets error on tzdb_version, add_zone, TimeZoneSpec or
ZonedSpec. Both runs include the smallest example. TimeZoneSpec also
blocks F451. There is no combined worker or capability score.

### Worker labels and shared pools (F455–F457)

```sh
python public_history.py workers --subset child-short
python public_history.py workers --subset caught
python public_history.py workers --seed 1568273 --subset maximum
python -m unittest test_public_history
python history_surface.py
```

The [model](public_history.py#L3296-L3409) schedules two clones and
their parent serially. Four inner seeds vary the first reader and
consumer. Compare each clone's nodes and spans, pool balance, naming,
output order and the recorded choices. Only the elapsed milliseconds
in worker prefixes are removed. Filter variants use constructed tapes.
Regression tests also replay original recordings directly.

The [primary](reports/public-workers.json) and
[fresh](reports/public-workers-fresh.json) batches each score 96/96
exact comparisons. Before the repair 76 errored and the other 20 differed in rendering. The batches share their smallest example. No simultaneous
thread execution, timing distribution or worker ranking is measured.

### Command-line replay and printer dispatch (F458–F460)

```sh
python public_history.py command --subset second
python public_history.py command --subset duplicate
python public_history.py command --seed 1569261 --subset bad-seed
python public_history.py command --subset outer
python -m unittest test_public_history
python history_surface.py
```

The [law](public_history.py#L3412-L3509) passes explicit argument lists
to the same decorated entry point in an isolated directory. A generated
settings budget is overridden by main's single-case semantics. Check
the emitted blob, changed predicates, each exception and its notes,
stdout, stderr and the next invocation without arguments. The original
must report engine 0.53.8 and the native path aufheben-python-dev.
Those identity checks are separate from the differential score.

The [primary](reports/public-command.json) and
[fresh](reports/public-command-fresh.json) batches each score 68/88.
All 20 errors are at native set_from_string, including an invalid
seed that should exit with status two. The smallest example overlaps.
These are Python public histories and do not extend worker rankings.

### Filtered documents (F461–F463)

Run with the pinned Python environment in this directory.

    python public_history.py layout
    python public_history.py layout --seed 1570260
    python public_history.py layout --subset direct
    python -m unittest test_public_history.Histories.test_layout_mutations

The [model](public_history.py#L3512-L3565) and
[driver](../baselines/python_history.py#L1594-L1627) vary the attempt
count, suffix, padding, depth, budget, predicate and available width.
Each of the [primary](reports/public-layout.json) and
[fresh](reports/public-layout-fresh.json) batches matches 12/60 steps.
Each subset has four cases. Seeds 0 through 9 also gave 12/60 each.
Keep these exploratory batches separate from the published scores.

* F461 covers generate, replay, accept-first-changed, accept-first-restored,
  missing-tail and exhaust. Seed zero, budget one, k=2 yields
  AAMAAAABAAEBAQA=. Accept false immediately to move the suffix from
  false to true. Removing the first choice instead changes the printed
  attempt index. Only exhaust matches throughout this group.
* F462 compares direct-early with descendant-early and abort-changed
  with abort-restored. Only direct-early matches. On the native path
  nested slots from rejected attempts can still report active after
  cancellation, even when the resulting document is empty.
* F463 covers direct, wrap-changed, wrap-restored, first-fit and
  first-early. Only first-early matches. A direct slot disabled after
  finish can change native output from (True, 1) on one line to
  (True, followed by 1late) on the next line at width nine.

The expanded entry index adds 47 bodies per path. Primary histories enter
125/147 original and 117/147 native bodies. The projection below compares
all 7,384 earlier per-path entry sets across 49 laws, including source
metadata and complete trace digests. It does not award conformance credit.

    git show 0d2d67a6:properties/reports/python-history-surface.json > /tmp/aufheben-previous.json
    python check_history_extension.py /tmp/aufheben-previous.json

### Settings profiles (F464–F466)

Run with the pinned Python environment from this directory.

    python public_history.py profiles
    python public_history.py profiles --seed 1571262
    python public_history.py profiles --subset quiet-replay
    python -m unittest test_public_history.Histories.test_profile_mutations

The [driver](../baselines/python_history.py#L1634-L1696) installs two
profiles in an isolated interpreter and uses a temporary working directory
for the default database. Each step reinstalls both names and resets the
default in a finally block. Run without host profile overrides.
The [model](public_history.py#L3568-L3612) predicts every callback,
observation, exception and note for the generated programs.

* F464 covers live, snapshot, seed-field, inherited, cli-child, cli-source
  and cli-fixed. For k=2, budget one and seed zero the live wrapper
  switches from seven to five. The derived two-case profile starts at
  zero. Running that profile through main gives one case starting at seven.
* F465 covers invalid and unknown. Failed changes leave the replacement
  active. Both include the known profile names in the diagnostic.
* F466 pairs disabled with quiet-replay, fixed-replay, child-replay
  and their three changed predicates. The direct generation control
  has no calls. Replay prints on every attempt, even with quiet output.
  The mutation test takes actual recordings from both calls to the live wrapper
  and exchanges them to turn four misses into a hit.

Both [primary](reports/public-profiles.json) and
[fresh](reports/public-profiles-fresh.json) score 64/64. Before the repair the four
unknown-name histories differed. Seeds 0 through 9 matched 60/64 each
in the earlier exploratory runs. The [entry index](reports/python-history-surface.json)
now reaches 128/147 original and 120/147 native bodies, including all
three profile methods. All 7,504 earlier per-path entry sets through
b3c0966b were retained. Entry is independent of a successful comparison.

### Observation metadata (F467–F469)

Run from this directory with the pinned Python environment.

    python public_history.py wire
    python public_history.py wire --seed 1572285
    python public_history.py wire --subset probe-changed
    python -m unittest test_public_history.Histories.test_wire_mutations

The [driver](../baselines/python_history.py#L1701-L1745) enables choice
logging. It compares the full sequence of serialized metadata objects
against local JSON Lines output. The [model](public_history.py#L3618-L3668)
checks local process fields by equality with the current process, checks
one assumption site and compares its counts, notes, status, phase, choice
nodes, spans, reproduction blobs and shrink records. It compares info
titles. Timing, path and traceback text are outside the cross-process
comparison. Each files vector holds the number of case rows, ordered
metadata equality, number of info rows and ordered title equality.

* F467 covers all and callback. Remove the file sink while retaining
  the listener. Rejected zero has one unsatisfied check and no blob.
* F468 covers raised, generation, shrinking and confirmation. Raising
  the threshold from one to two changes both the acceptance of one and
  the pass that tries two. An empty observation phase set retains the
  final case. Check that its shrink key is absent.
* F469 covers minimum, minimum-changed, probe-changed, probe-fixed and
  callback-replay. Seed zero at budget one starts at three. Replay the
  actual minimum and discarded probe at threshold two. Only the second
  still fails. Replay emits statistics alone on both paths.

Both [primary](reports/public-wire.json) and [fresh](reports/public-wire-fresh.json)
score 44/44 exact. The same_execution diagnostic matches 44/44 calls and
terminal outcomes per batch (exception type and ValueError arguments).
It earns no extra credit. Native Python writes JSON Lines and supplies
pass and candidate metadata for these scalar records. At the original measurement, primary histories
reach 129/147 original and 121/147 native Python bodies. All 7,632 earlier
per-path entry sets through ddadd856 were retained.

### Multiple failure partitions (F470–F472)

Run from this directory with the pinned CPython 3.12 environment.

    python public_history.py partitions
    python public_history.py partitions --seed 1573262
    python public_history.py partitions --subset duplicate
    python -m unittest test_public_history.Histories.test_partition_mutations

The [driver](../baselines/python_history.py#L1750-L1810) partitions
actual replay exceptions with split, subgroup and contextlib.suppress.
The [model](public_history.py#L3671-L3736) builds the expected tree from
the recording order. A leaf index denotes its position in the original
exception traversal. Repeated references in derived groups must retain
that index. Indices restart on each new run. The mutation test takes
recordings from two real settings-profile runs on each path.

* F470 covers alarm, ordinary, reverse, fix-alarm, fix-value and fix-both.
  Compare a one-member residue with the bare failure obtained after
  changing the predicate. Check the group message and added outer note.
* F471 covers nested, nested-only, duplicate, duplicate-only and
  missing-type. Check order and identity across up to two extra layers
  of groups. Duplicate inputs must still create distinct errors.
* F472 covers mixed, only-control and control-miss. The same rejection
  inside a group counts as a failure when joined by a value error.
  Alone it consumes four attempts on that recording.

Both [primary](reports/public-partitions.json) and
[fresh](reports/public-partitions-fresh.json) score 56/56. Exploratory
seeds 0 through 9 also matched. These results concern supplied recordings
and do not establish discovery or shrinking of multiple failures.
The primary entry index reaches 130/147 original and 122/147 native
bodies. All 7,720 earlier per-path entry sets through 99e72391 remain.

### Annual zone rules (F473–F475)

Run from this directory with the pinned Python environment.

    python public_history.py annual
    python public_history.py annual --seed 1574287
    python public_history.py annual --subset repair
    python -m unittest test_public_history.Histories.test_annual_mutations

The [driver](../baselines/python_history.py#L1815-L1866) builds a zone
from public settings, with no host time-zone files. The [model](public_history.py#L3739-L3804)
uses March 1 for Julian day 60, adds 59 days to January 1 for the
zero-based rule and counts back from November for the last weekday
of October. The generated digit sets the fold bit, inverted for the
paired run. Signed start clocks precede midnight and end clocks exceed
24 hours. Transition widths range from half an hour to one hour.

* F473 covers generate, julian, changed and invalid-{julian,zero,weekday,clock}.
  Replay AAEAAAAACgEAAAAH from k=2 and seed zero with one case. Changing
  from zero-based to Julian moves the negative shift a day later in
  2024. The fresh batch adds century years 2000 and 2100 together.
* F474 covers {start,end}-{before,lower,last,after}-{0,1}. Read the
  adjacent microseconds at both interval edges. Compare the UTC instant
  and the offset in force there with the choice of wall-time offset.
* F475 covers replace, repair and restore. Read the same name after
  duplicate transitions are rejected, after a valid replacement and
  after restoring the old rule. Check four misses on a repaired input.

Each [primary](reports/public-annual.json) and [fresh](reports/public-annual-fresh.json)
batch has 16/104 exact constructor checks and 88 errors. Exploratory
seeds 0 through 9 reproduced both counts. Native Python reaches the
public add_zone wrapper but its engine has no add_zone method. The
missing capability blocks all native resolve and offset_at checks here.
The mutation test extracts the real generated recording on the original
path. A matching blob from an AttributeError earns no credit.
The entry index reaches 135/147 original and 125/147 native Python
bodies. All 7,832 earlier per-path entry sets through 46b40733 remain.

### Lazy zone loading (F476–F478)

Run in the pinned Python environment from this directory.

    python public_history.py loading
    python public_history.py loading --seed 1575271
    python public_history.py loading --subset alias-error
    python -m unittest test_public_history.Histories.test_loading_mutations

The [driver](../baselines/python_history.py#L1871-L1953) records
loader keys, error causes, query results and oracle probes in order.
The [model](public_history.py#L3807-L3878) predicts which lookups
survive replacement and removal. Each attempt constructs its own source.
The mutation test replays each path's actual generated blob across all
steps. With seed zero and budget one this is AAEAAAAACgEAAAAH.

* F476 covers missing, missing-changed, repair-miss, cached,
  cached-changed, replace-cached and declared-fields. Compare a
  remembered miss with a declared name awaiting data. Change the
  failure predicate and install an explicit replacement.
* F477 covers alias, alias-error and direct-error. Check whether the
  alias or only its target is requested again. The first loader raises
  a known object so the test can check the cause by identity.
* F478 covers generate, version, version-changed, declared-oracle,
  declared-bytes, eager-oracle and eager-bytes. A synthetic TZif v2
  file and an oracle sampled in 2000 give the same fixed offset in
  1950 and 2050. The version control writes a temporary +VERSION file
  after source creation, changes it after first use and checks a new
  source. It restores the process zoneinfo path even on error.

Each [primary](reports/public-loading.json) and [fresh](reports/public-loading-fresh.json)
batch matches 12/68 steps. The remaining 56 raise native AttributeError
before loading or installation. No native cache behavior is inferred.
Exploratory seeds 0 through 9 produced the same counts.
The primary inventory reaches 140/147 original and 131/147 native
Python bodies. All 8,040 earlier per-path entry sets through 02117166
remain unchanged. Reaching the offset_at wrapper does not establish
that an offset was returned.

### Conditional sequence output (F479–F481)

Run in the pinned Python environment from this directory.

    python public_history.py sequences
    python public_history.py sequences --seed 1576259
    python public_history.py sequences --subset noop-bare
    python -m unittest test_public_history.Histories.test_sequence_mutations

The [driver](../baselines/python_history.py#L1958-L2016) records item
callbacks and output in order. The [model](public_history.py#L3881-L3928)
predicts group layout separately from the child draw and suffix.
The mutation test replays real recordings from generate and F461.

* F479 covers generate, fit, outer, prefix, inner, inner-changed and
  tight. At width seven the original breaks the inner sequence.
  Native Python keeps it inline. At six and eight the layouts agree.
* F480 covers comment, comment-changed and wide. Committing the
  comment forces both groups to break even at width 80. Native output
  puts the comma after the comment and retains inline closing delimiters.
  The fit control discards the speculative comment.
* F481 covers {live,noop,silent}-{bare,wrapped} and each inverse
  predicate. On false, true, false a disabled printer still rejects
  a non-printable second item, leaving true for the suffix. Drawing
  silently consumes that bit and leaves false. Check both callbacks
  and suffix to distinguish the paths with empty output.

Both [primary](reports/public-sequences.json) and
[fresh](reports/public-sequences-fresh.json) batches match 68/88.
Seeds 0 through 9 repeated this ratio in exploratory runs. All five
divergent subsets retain their own scores and first witness.
The primary inventory reaches 145/147 original and 136/147 native
bodies. All 8,176 earlier per-path entry sets through 67805370 remain.

### Phase and health complements (F482–F484)

Run from this directory in the pinned Python environment.

    python public_history.py gates
    python public_history.py gates --seed 1577259
    python public_history.py gates --subset cause
    python -m unittest test_public_history.Histories.test_gate_mutations

The [model](public_history.py#L3931-L4000) asks the pinned generator
for 52 passing examples. It selects predicates whose first matches
are at 50 and 51, accounting for the absent initial zero at budget one.
If an earlier example has the same value, it tries the next seed.
That prefix supplies expected values, not a model of the random number
generator. The [driver](../baselines/python_history.py#L2021-L2060)
generates independently on each path. The comparison includes every
draw, both wrapper calls, exception notes, group order and health causes.

* F482 covers cutoff, reverse, released and other-check. Seed zero,
  k=2 and budget one give 1925 on attempt 50 and 128 on attempt 51.
  Re-enable only filtering or only the timing check and change the
  predicate on the same wrapper.
* F483 covers cause, group, generated-only, explicit-only and no-input.
  At -2 the explicit failure can acquire a health error as its cause.
  Suppressing filtering allows both failures to surface together.
* F484 covers all-replay, no-generation and empty-replay. The mutation
  test extracts both recordings from the released run and checks
  which predicate now rejects four times, even without active phases.

The [primary](reports/public-gates.json) and [fresh](reports/public-gates-fresh.json)
batches match 32/48 each. In a separate diagnostic comparison of both
batches and exploratory seeds 0 through 9, the only differences were
the shorter native FilterTooMuch messages, including on retry and as
a cause. All 16 differences per batch remain in the scores.

Across 57 primary histories all 147 indexed original function bodies
and 138 native bodies were entered. All 8,352 earlier per-path entry
sets through e7e4b3fa were retained. Remaining native gaps in this
index include pool operations and zone links, name information and
wall-time resolution. This is a selected API inventory, not a measure
of full conformance.

### COBOL worker line boundaries

The [COBOL workflow](../.github/workflows/cobol.yml) uses the documented
GnuCOBOL 3.2 compiler in Debian 13. The [tuple regression](../implementations/cobol/tuple-check.sh)
sends a 9,500-character request, a 71,000-character request and the original
short request in one process. Ubuntu 24.04's GnuCOBOL 3.1.2 accepted the
oversized line as a valid request in a local reproduction. GnuCOBOL 3.2.0
returned the expected error and preserved the third response. The pinned
Python 3.12.16 image passed the following check with a warning about the
libxml build and runtime versions.

    make -B -C implementations/cobol test

### Float transfer (F485–487)

Run from this directory with the pinned requirements installed.

```sh
python -m unittest test_float_transfer
python float_transfer.py --seed 1578101 --worker python 'python -S ../implementations/python/worker.py' --out /tmp/transfer.json
python float_transfer.py --seed 1578259 --subset raw_bound --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/bound.json
```

Repeat `--worker NAME COMMAND` for additional JSON-lines workers.
[Source spans and named subsets](../antithesis/scratchbook/properties/float-transfer.md)
map to [primary](reports/float-transfer.json) and [fresh](reports/float-transfer-fresh.json)
results with hegeltest 0.6.1 and libhegel 0.53.8. Eight of 15 paths matched
every step. Ada, C, COBOL, Fortran, Kotlin, Lua and Pascal errored on
valid inputs. Count each column separately across 24 trials with 23
distinct parameter sets. Scalar trials can share inputs. Supplied blobs
exercise replay only. Predicate changes run on original Python only.

### Float collision (F488–490)

Using the same pinned environment as float transfer, run

```sh
python -m unittest test_float_transfer test_float_collision test_oracle
python float_collision.py --seed 1578293 --worker python 'python -S ../implementations/python/worker.py' --out /tmp/collision.json
python float_collision.py --seed 1578467 --subset minus_zero --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/minus-zero.json
```

[Eleven subsets and source spans](../antithesis/scratchbook/properties/float-collision.md)
cover the overflow threshold, collisions and final clamp. The
[primary](reports/float-collision.json) and [fresh](reports/float-collision-fresh.json)
reports use hegeltest 0.6.1 and libhegel 0.53.8. Compare 24 trials per
column with 23 distinct parameter sets. Some subsets reuse the same
inputs. The first scalar reduction has maximum −1 and blob
`AAEAAAAC/////////8c=`. Change only the ceiling to −0 then +0.
The corrected validator checks the final clamp. Existing float transfer
digests and worker evidence remain unchanged.

### Public float ceilings (F491–493)

    python public_history.py ceilings
    python public_history.py ceilings --seed 1579259
    python public_history.py ceilings --subset projected
    python -m unittest test_public_history.Histories.test_ceiling_tape_and_predicate_mutations

[Sixteen subsets](../antithesis/scratchbook/properties/ceilings.md)
compare Python 0.6.1 with libhegel 0.53.8 under isolated imports against
the adapted native Python package under Python 3.12 without site packages.
[Primary](reports/public-ceilings.json) and [fresh](reports/public-ceilings-fresh.json)
seeds share one of four input rows. All 16 subsets now match.
Direct recordings reject disabled subnormals before returning a tuple.
The overflow tape instead returns a subnormal on both paths. Compare callback bits, suffix, attempts and exception class.
These histories use supplied recordings and add no worker ranking points.

### Float floors and infinity admission (F494–496)

From this directory using Python 3.12, hegeltest 0.6.1 and libhegel 0.53.8

    python public_history.py floors
    python public_history.py floors --seed 1580259 --subset empty
    python direct_floors.py --worker python 'python -S ../implementations/python/worker.py' --out /tmp/floors.json
    python direct_floors.py --seed 1580259 --subset clipped --worker python 'python -S ../implementations/python/worker.py' --out /tmp/clipped.json
    python -m unittest test_public_history.Histories.test_floor_reports test_public_history.Histories.test_floor_controls

[Subset map and witnesses](../antithesis/scratchbook/properties/floors.md).
The [primary](reports/public-floors.json) and [fresh](reports/public-floors-fresh.json)
public runs each compare four rows with one shared boundary. Adapted
Python now matches 21 of 21 steps per seed. Retry repeats disabled after
finite-only. The [direct](reports/direct-floors.json) and
[fresh direct](reports/direct-floors-fresh.json) comparisons now match all
18 steps. They omit construction failure, repeated call and predicate
inversion. They include raw nodes and exact packet bytes. These paths
share an engine and overlap in inputs. Keep the columns separate.

### Independent NaN and infinity permissions (F497–498)

    python public_history.py specials
    python public_history.py specials --seed 1581259 --subset opposite
    python direct_specials.py --worker python 'python -S ../implementations/python/worker.py' --out /tmp/specials.json
    python -m unittest test_public_history.Histories.test_special_reports test_public_history.Histories.test_special_mutations

[Subset map and both seeds](../antithesis/scratchbook/properties/specials.md).
Python 0.6.1 with libhegel 0.53.8 and the native adaptation agree on
16 public subsets. The same seeds initially matched ten of 15 direct
subsets and now match all 15. The direct protocol omits the changed predicate.

### Python float repair and retained evidence

[Before](reports/python-float-before/) records F488–498 discrepancies.
Tests check the old categories against the same programs and require
the repaired Python results. Both Python paths now match all 11
collision subsets. Thirteen other paths retained their previous results.
The revision in rerun reports identifies the checkout before applying
the Python changes shipped with those reports.

[Varied budgets](reports/python-float-varied.json) cover 108 programs
at seed 1581397 with budgets from 1 to 64. Both paths produced identical
reports, stored once. The [open-bound rerun](reports/python-float-open.json)
adds 72 replay and changed-bound pairs per path. These input sets overlap
existing checks and have no separate score.

    for worker in worker frontend_worker; do
      python differential.py --seed 1581397 --cases 12 --vary-budget \
        --family float32 --family float64 --family float-adjacent \
        --family float-bounds --family float-extremes --family float-fraction \
        --family float-normal-seam --family float-subnormal --family float-zero \
        --out /tmp/float-$worker.json --worker python -S ../implementations/python/$worker.py
    done
    python float_open_replay.py --worker python 'python -S ../implementations/python/worker.py' \
      --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' --out /tmp/open.json

### Paired signed zeros (F499–500)

    python -m unittest test_zero_projection
    python zero_projection.py --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/zeros.json
    python zero_projection.py --seed 1582259 --subset tight_ceiling --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/ceiling.json

[Subset map, source and witnesses](../antithesis/scratchbook/properties/zero-projection.md)
for hegeltest 0.6.1 and libhegel 0.53.8. Two seeds, 12 rows each,
nine overlapping subsets and 15 workers. The changed predicate runs
on original Python. Direct replay of the projected zeros separates
admission from arithmetic. No ranking change.

### Racket signed endpoint recheck

    python check_racket_zeros.py
    python differential.py --seed 1582477 --cases 16 --vary-budget \
      --family float32 --family float64 --family float-adjacent \
      --family float-bounds --family float-extremes --family float-fraction \
      --family float-normal-seam --family float-subnormal --family float-zero \
      --out /tmp/racket-floats.json --worker racket ../implementations/racket/worker.rkt
    python float_open_replay.py --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/open.json

Racket CS 8.16 matched both seeds on all nine paired-zero and 11 collision
subsets. [Earlier evidence](reports/racket-zero-before/) retains the sign
loss. The revision field identifies the checkout before applying the
Racket changes shipped with the rerun. Fourteen other paths retained their
prior results. The [fresh run](reports/racket-float-varied.json) matched
144 programs at budgets 1 through 64. All 72 open-bound replay pairs
matched. The 330 trials at seed 1480729 and the four expected differences
in eight control trials at seed 1480799 reproduced the [historical
reports](reports/racket-floor-1480729.json) and [control](reports/racket-control-1480799.json)
after JSON decoding. These overlapping checks do not
change the ranked family totals.

### Cancellation plateaus (F501–502)

    python -m unittest test_float_plateau
    python float_plateau.py --worker go ../implementations/go/worker --out /tmp/plateau.json
    python float_plateau.py --seed 1583259 --subset product --worker cpp ../implementations/cpp/build/check --out /tmp/product.json

[Integer model, source and reports](../antithesis/scratchbook/properties/float-plateau.md).
Build the Go worker with `go build -o worker ./cmd/worker` in its module.
Both seeds use hegeltest 0.6.1 and libhegel 0.53.8. Each subset has
24 trials across 23 distinct rows. The scalar reductions repeat packets.
Changed predicates run on original Python. The nine subsets overlap
the existing float replay evidence and contribute no ranking points.

### Rechecking the endpoint repair

Build the workers using their maintenance guides, then run from this directory.

    python check_endpoints.py --worker go ../implementations/go/worker --worker java 'sh ../implementations/java/worker.sh' --worker typescript 'node ../implementations/typescript/dist/worker.js' --worker cpp ../implementations/cpp/build/check --worker cpp-adapted ../implementations/cpp/build/adapted-worker
    python -m unittest test_float_plateau test_zero_projection test_float_collision
    python differential.py --seed 1583491 --cases 12 --vary-budget --family float32 --family float64 --family float-adjacent --family float-bounds --family float-extremes --family float-fraction --family float-normal-seam --family float-subnormal --family float-zero --out /tmp/float.json --worker ../implementations/go/worker
    python float_open_replay.py --worker go ../implementations/go/worker --out /tmp/open.json

[Archived inputs and differences](reports/endpoint-before/) cover both seeds
per law. The updated reports record the checkout base 45b69d0e with the
endpoint fixes applied locally. Each of the five paths matched 24 trials
per subset on all 29 subsets across the three laws. Seven other paths still
error on controls. [Fresh generation](reports/endpoint-varied.json) stores
one copy of five byte-identical reports with the worker names added.
Budgets span 1 to 64. [Open bounds](reports/endpoint-open.json) records
only differences per worker across 72 cases. These samples overlap.
Both C++ paths share the engine. Neither sample adds ranking points.

### Mixed numeric replay slots (F503–504)

    python float_slots.py --seed 1584101 --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/slots.json
    python float_slots.py --seed 1584259 --subset forced --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/forced.json
    python -m unittest test_float_slots

[Seven subsets and two reports](../antithesis/scratchbook/properties/float-slots.md)
separate replay type checks from forced replacement. No ranking points.

### Lua float replay

    python check_endpoints.py --worker lua 'lua ../implementations/lua/worker.lua'
    python check_lua_floats.py
    python float_open_replay.py --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/open.json
    python differential.py --seed 1584491 --vary-budget --cases 12 --family float32 --family float64 --family float-zero --family float-subnormal --out /tmp/generation.json --worker lua ../implementations/lua/worker.lua

[Prior reports](reports/lua-float-before/) retain both seeds for float
transfer, collision, zero projection, plateau and mixed slots. Updated
reports use checkout cd388766 with the Lua changes applied. Nine paths
matched every step across the five laws. Six workers still error on valid
controls. Each of 47 subsets has 24 trials with overlap. The Lua mutants
truncate raw precision, accept an integer as a float or omit the ceiling.
[Open endpoints](reports/lua-float-open.json) matched all 72 replays.
[Fresh generation](reports/lua-float-generation.json) returned 48 errors
on 48 requests. The first reduced case uses width 32, seed
1270680123051919245 and budget 1. No ranking points were added.

The retained Lua dependent-width tests compare the worker error category,
source path, message and full event. They ignore the numeric line prefix
in diagnostics from hegel.lua and protocol.lua because editing the source
moves those lines. Archived reports keep the original locations. The same
comparison applies to the signed-reader mutant.

### Float sampling and the following draws (F505–506)

    python float_stream.py --seed 1585101 --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/stream.json
    python float_stream.py --seed 1585259 --subset fallback --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/fallback.json
    python -m unittest test_float_stream

[Nine independently runnable subsets](../antithesis/scratchbook/properties/float-stream.md)
cross interval shape, seed, budget, suffix bounds and precision. The
separate rejection schedule runs on pinned Python. No ranking points.

### Lua float generation

    python check_lua_sampling.py
    python check_lua_floats.py

Lua 5.4.7 and dkjson 2.8 against hegeltest 0.6.1 and libhegel 0.53.8.
[Before](reports/float-stream-before.json) and
[second seed before](reports/float-stream-before-fresh.json) preserve
the seven generation errors per row. [After](reports/float-stream.json)
and [second seed after](reports/float-stream-fresh.json) now match
on Lua. The reports record the checkout base 9fe3ba79 with local edits.
The singleton bypass mutation changes the integer to 79 and permitting
an extra half-integer changes the raw float at seed 109.

The script repeats varied budgets across nine families. [Seed 1584491](reports/lua-sampling.json)
includes all 48 previously failed inputs among 108. [Seed 1585491](reports/lua-sampling-fresh.json)
adds 108 and [seed 1585683](reports/lua-sampling-expanded.json) adds 900.
All 1,116 distinct input triples matched. No added ranking points.

### Scalar float shrinking (F507–508)

    python float_shrink.py --seed 1586101 --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/shrink.json
    python float_shrink.py --seed 1586259 --subset collision --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/collision.json
    python -m unittest test_float_shrink

[Nine subsets](../antithesis/scratchbook/properties/float-shrink.md)
compare inclusive failure windows on callback values and exact raw
recordings. The sign-bit predicate runs separately on pinned Python.
These histories overlap existing float evidence and add no ranking points.

### Lua float windows

    python float_windows.py --seed 1586501 --cases 128 --worker 'lua ../implementations/lua/worker.lua' --out /tmp/windows.json
    python check_lua_sampling.py
    python check_lua_floats.py

Lua 5.4.7 with dkjson 2.8 against hegeltest 0.6.1 and libhegel 0.53.8.
[First before](reports/float-shrink-before.json) and [second before](reports/float-shrink-before-fresh.json)
preserve worker differences. [First Lua repair](reports/python-shrink-before/float-shrink.json)
and [second Lua repair](reports/python-shrink-before/float-shrink-fresh.json) use base bc495fca
with local Lua edits. At that revision only Lua matched every subset on both seeds.
Mutants that accept every failing attempt or skip the first rounding
precision fail at the decision and raw value respectively.

[Seed 1586501](reports/lua-float-windows.json), [1586699](reports/lua-float-windows-fresh.json)
and [1586981](reports/lua-float-windows-expanded.json) compare exact
histories under varying bounds and windows, both widths and budgets
1–64. The 1,280 trials include 1,278 distinct inputs. Of 706 failing
searches, 426 improved. There were 2,868 acceptances in 8,709 attempts.
The remaining 574 passing searches supply generation coverage only.
The runner reduces differences by category. No ranking points.

### F509–510 · Midpoint shrink and replay

Run from this directory with the pinned oracle. Repeat with seed 1587259.
Omit `--subset even-widen` for all seven columns.

```sh
python float_midpoint.py --out midpoint.json --seed 1587101 --subset even-widen --worker python 'python -S ../implementations/python/worker.py'
python -m unittest test_float_midpoint test_float_shrink
```

[First report](reports/float-midpoint.json) and [fresh report](reports/float-midpoint-fresh.json)
cover 15 paths. Even and odd refer to the low significand bit of the upper
endpoint. Widen replays the winner at width 64. Restore lowers the threshold
to the raw value. Search varies the inner seed and can pass without shrinking.
These columns overlap and do not contribute to the family ranking.

### Python scalar float reruns

Base 25c78b5a plus local Python edits, CPython 3.12.14, hegeltest 0.6.1,
libhegel 0.53.8 in the oracle only. [Archived results](reports/python-shrink-before/)
retain both seeds of both laws. Compare the [first](reports/float-shrink.json)
and [fresh](reports/float-shrink-fresh.json) scalar results and the two
midpoint reports above. CI checks every unchanged path against the archive,
regenerates the cases and runs both Python paths. Lua and both Python paths
match all subsets. Twelve other paths remain incomplete.

```sh
python -m unittest test_float_midpoint test_float_shrink
for script in worker frontend_worker
do
  python float_windows.py --seed 1587761 --cases 256 \
    --worker "python -S ../implementations/python/$script.py" --out "$script-windows.json"
done
```

Both paths matched byte-identical reports for the three historical Lua
window batches above and [seed 1587761](reports/python-float-windows.json).
The latter reached 143 failures, 84 improved cases and 536 accepted attempts
out of 1,747. The reports store inputs and differences once for both paths.

### F511–512 · Scalar float replay verdicts

With hegeltest 0.6.1 and libhegel 0.53.8 run from this directory.
Repeat with seed 1588259. Omit the subset for all eight replay steps.

```sh
python float_verdict.py --seed 1588101 --out verdict.json --subset unordered --worker racket 'racket ../implementations/racket/worker.rkt'
python -m unittest test_float_verdict test_zero_projection test_float_midpoint
```

[First run](reports/float-verdict.json) and [fresh run](reports/float-verdict-fresh.json)
cover 15 paths. Floor, exclude and widen share a tape. Cancel and endpoint
expose the lost upper bound. Zero and strict compare signed values with
the smallest positive subnormal. Unordered requires a passing NaN replay.
Workers report one completed callback, while the pinned oracle must
actually miss four times. These subsets add no ranking points.

#### Replaying generated winners

Base 8b245a14 plus worker edits. [Archived reports](reports/float-verdict-before/)
hold both earlier runs for F507–512. Go, Java, TypeScript, Racket and
adapted C++ changed only replay results. CI compares the remaining columns
with their previous values and executes 622 replays per repaired worker.
The [first winner run](reports/float-winner.json) and [fresh winner run](reports/float-winner-fresh.json)
supply 286 of those checks. Use these commands from properties after building
the workers. Repeat the first with seed 1588817 and use `--subset winner`
or `--subset successor` to isolate each half.

```sh
python float_winner.py --seed 1588691 --worker racket 'racket ../implementations/racket/worker.rkt' --out winners.json
python check_float_verdict.py --worker racket 'racket ../implementations/racket/worker.rkt' \
  --worker java 'sh ../implementations/java/worker.sh' --worker go ../implementations/go/worker \
  --worker typescript 'node ../implementations/typescript/dist/worker.js' \
  --worker cpp-adapted ../implementations/cpp/build/adapted-worker
```

The pinned oracle searched 256 times over 255 distinct inputs at budgets
1–64. There were 143 failures including 99 improvements and 113 passes.
Each of the 143 distinct replay histories takes a final tape and raises
the failure threshold to the next binary64 value above the callback.
There were 85 distinct tapes. The five repaired paths, both Python paths,
standalone C++ and Lua matched every replay. C, Kotlin, COBOL, Pascal,
Fortran and Ada returned errors. This comparison gives no credit for
searches in the worker.

### F513–514 · Float tuple replay

From this directory run the pinned oracle with a built worker. Repeat
with seed 1589259. Omit the subset for all ten steps.

```sh
python float_product.py --seed 1589101 --subset skip --worker java 'sh ../implementations/java/worker.sh' --out product.json
python -m unittest test_float_product test_float_verdict test_float_transfer test_float_slots
```

[First run](reports/float-product.json) and [fresh run](reports/float-product-fresh.json)
use hegeltest 0.6.1 and libhegel 0.53.8. [Raw observations](reports/float-product-observed/)
at da6dfd5f include 96 apparent matches in the native Java worker.
The audit repeated those requests with a check before accepting FAILED
that the first reported exception was the exact AssertionError instance
thrown by the property. Each comparison instead raised ClassCastException.
The audited reports keep these errors visible. Unmodified upstream
bindings are outside this worker comparison. No ranking points.

#### Float tuple replay repairs

[Audited before](reports/float-product-before/) and current reports above
share the same examples and expected traces. Base 754a7615 with local
worker changes. Nine paths matched 24 trials across 23 distinct histories.
The [generated search](reports/float-product-search.json) and its
[fresh run](reports/float-product-search-fresh.json) cover 128 replay pairs
from 127 distinct inputs and tapes. Hegel permutes a float, an integer and
a Boolean and adds up to two wrappers. Replay the first occurrence of
the last observed tuple and flip the Boolean threshold. Workers replay
these cases without performing the oracle's generation phase.

```sh
python float_product_search.py --seed 1589601 --subset flipped --worker lua 'lua ../implementations/lua/worker.lua' --out flipped.json
python check_float_product.py --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --worker java 'sh ../implementations/java/worker.sh' --worker go ../implementations/go/worker \
  --worker typescript 'node ../implementations/typescript/dist/worker.js' \
  --worker racket 'racket ../implementations/racket/worker.rkt' \
  --worker cpp ../implementations/cpp/build/check --worker cpp-adapted ../implementations/cpp/build/adapted-worker
python check_lua_floats.py
```

Repeat the first command with seed 1589797. Omit the subset to include
recorded. CI checks 496 replay outcomes on each of these paths, plus a
separate malformed threshold control for Java. C, COBOL, Kotlin, Pascal,
Fortran and Ada returned errors. Scores do not enter family rankings.

### F515–516 · Scalar and singleton replay

From properties with hegeltest 0.6.1 and libhegel 0.53.8, repeat with
seed 1590259. Omit the subset to run all fourteen steps.

```sh
python float_shape.py --seed 1590101 --subset scalar-open --worker cpp ../implementations/cpp/build/check --out shape.json
python -m unittest test_float_shape test_float_product test_float_verdict test_float_open
```

[First report](reports/float-shape.json) and [fresh report](reports/float-shape-fresh.json)
compare 15 paths. Each shape has closed, open, invalid, widen, retarget,
equal and neighbour subsets. A rejection counts only when identical valid
controls work on both sides. The worker protocol checks an error and
absence of an event. Only the pinned callback distinguishes InvalidArgument
from DidNotReproduce and counts the four passing attempts. No ranking points.

#### Scalar and singleton repairs

Base 9e6b459b with local edits. [Archived reports](reports/float-shape-before/)
preserve both seeds of the shape, verdict, winner, shrink and midpoint
campaigns. The earlier four campaigns change only standalone C++ replay.
CI checks those 622 replays and 336 shape steps per supported worker.
Each shape rejection also runs a control before and after it.

```sh
python check_float_verdict.py --worker cpp ../implementations/cpp/build/check \
  --worker cpp-adapted ../implementations/cpp/build/adapted-worker \
  --worker go ../implementations/go/worker --worker java 'sh ../implementations/java/worker.sh' \
  --worker racket 'racket ../implementations/racket/worker.rkt' \
  --worker typescript 'node ../implementations/typescript/dist/worker.js' \
  --worker lua 'lua ../implementations/lua/worker.lua' \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'
python check_lua_floats.py
```

The nine paths above matched every step. Six paths still reject valid
controls. The two C++ paths share a comparator and engine. The two Python
paths share an engine. Tests distinguish a completed passing callback from
an error. This evidence does not cover shrinking a maximum finite choice.

### Signed float overflow replay

[F517](../antithesis/scratchbook/properties/float-overflow.md) uses the
same scalar and singleton comparison as F515–516. Replay opposite signs
with zero or all-one fraction bits. An unbounded binary32 draw maps
these overflowing finite words to the negative and positive endpoints
respectively. A binary64 draw preserves the raw word. Move only the
lower predicate by one around the exact projected integer.

```sh
python float_overflow.py --worker lua 'lua ../implementations/lua/worker.lua' \
  --seed 1591101 --subset negative32-equal --out /tmp/signed-overflow.json
python -m unittest test_float_shape test_float_product test_float_verdict
python check_lua_floats.py
```

Omit `--subset` for all 12 steps. Combine negative or positive with
32 or 64 and append -below, -equal or -above. Repeat with seed 1591259.
[First](reports/float-overflow.json) and [fresh](reports/float-overflow-fresh.json)
reports use the workers at 76f8a46b and hegeltest 0.6.1 with libhegel
0.53.8. Each includes 12 histories with repeated controls. The nine
paths in the preceding live check matched all 288 steps per path.
Ada, C, COBOL, Fortran, Kotlin and Pascal returned replay errors.
No matrix credit or generation results follow from these checks.

### Interior overflow cancellation

[F518](../antithesis/scratchbook/properties/float-thirds.md) checks
adjacent words and edited endpoints at one and two thirds. Select one
of left, zero, alias, miss, right, exact, next, inward or outward with
the prefix one- or two-. Omit the selector to run all 18 subsets.

```sh
python float_thirds.py --worker lua 'lua ../implementations/lua/worker.lua' \
  --seed 1592101 --subset two-zero --out /tmp/thirds.json
python -m unittest test_float_shape
python check_lua_floats.py
```

[Seed 1592101](reports/float-thirds.json) and [seed 1592259](reports/float-thirds-fresh.json)
use the 15 workers at a2d984bd, hegeltest 0.6.1 and libhegel 0.53.8.
Nine matched all 432 steps per path. Six returned errors throughout.
The live scalar check above includes these replays without ranking credit.

### Kotlin float replay update

After 0abeefe3, build the [Kotlin worker](../implementations/kotlin/MAINTENANCE.md)
and run `python check_kotlin_floats.py` here with GSON_JAR set. The
[report](reports/kotlin-floats.json) updates only Kotlin in 14 laws,
including both seeds for each. The original reports above preserve
the input digests, initial errors and witnesses. Use `--write` to
regenerate after checking all original input digests and outcome categories.

With hegeltest 0.6.1 and libhegel 0.53.8, Kotlin matched 3,302 replay
steps. This includes 1,128 endpoint and slot checks, 496 product checks
and 1,678 scalar and singleton checks. These are step counts with repeated
controls. All 240 generation and shrink requests in float-shrink and
float-midpoint still returned worker errors. CI compares the recorded
subsets, including these errors. No original binding or matrix scores change.

A [third Kotlin run](reports/kotlin-thirds-extra.json) at seed 1592377
matched 216 F518 replay steps outside the table. Reproduce with
`python float_thirds.py --seed 1592377 --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/thirds.json`.

### Raw float span copies

[F519](../antithesis/scratchbook/properties/float-copy.md) compares
copy, split and fresh generation, then first-hidden, first-visible,
first-changed and the same three steps for second. The original
[1593101](reports/float-copy.json) and [1593259](reports/float-copy-fresh.json)
runs use 15 workers at bf798a6e with hegeltest 0.6.1 and libhegel 0.53.8.
Only four matched every step. Five diverged during generation. Kotlin
matched replay only and five paths errored throughout.

```sh
python float_copy.py --worker python 'python -S ../implementations/python/worker.py' \
  --seed 1593101 --subset copy --out /tmp/copies.json
python -m unittest test_float_copy
```

Omit --subset for all nine checks. These unranked probes include
repeated controls and do not measure native float shrinking.

At f85cf262 with the repairs, the [first](reports/float-copy-repaired.json)
and [fresh](reports/float-copy-repaired-fresh.json) comparisons retain
the same inputs. Both C++ paths, both Python paths and Lua now match all
216 steps each. The two C++ paths share one engine, as do the two Python
paths. Kotlin still errors on generation. The other results are unchanged.
CI uses `python check_float_verdict.py --worker lua 'lua ../implementations/lua/worker.lua'`
and the other worker commands above. `python check_lua_floats.py` removes
the minimum magnitude comparison and requires a mismatch at the first raw
slot. The regression also substitutes a previously seen donor.

### Kotlin float generation

At 939e0431 with the sampler changes, run `python check_kotlin_floats.py`
after the [worker build](../implementations/kotlin/MAINTENANCE.md).
CI regenerates the input programs with hegeltest 0.6.1 and libhegel
0.53.8 and compares Kotlin responses. The [original replay evidence](reports/kotlin-floats.json)
is retained. The [updated report](reports/kotlin-floats-generated.json)
keeps 3,302 matching replay steps. The 240 other requests include 16
exact passing runs and 224 worker errors on failing searches. No float
shrink schedule is credited. The recorded errors describe the worker before scalar shrinking.
See the newer comparison below.

* [Copy](reports/kotlin-float-copy.json) and [fresh copy](reports/kotlin-float-copy-fresh.json)
  match all 216 F519 steps, including the previously unsupported generation
  checks. Ten paths now match. Ada, C, COBOL, Fortran and Pascal still error.
* [Stream](reports/kotlin-float-stream.json) and [fresh stream](reports/kotlin-float-stream-fresh.json)
  match all 216 F505–506 steps.
* Nine sampling families with varied budgets from 1 to 64 matched
  1,404 distinct requests. Seeds [1584491](reports/kotlin-sampling.json),
  [1585491](reports/kotlin-sampling-fresh.json) and
  [1585683](reports/kotlin-sampling-expanded.json) reuse Lua's 1,116 inputs.
  [1593433](reports/kotlin-sampling-extra.json) adds 288. No cross-campaign
  totals or ranking credit are inferred.

### Signed float ceilings

[F520](../antithesis/scratchbook/properties/float-zero-search.md) compares
positive and negative zero ceilings. Each sign also has -retain and
-exclude replay subsets. The fresh subset changes the search seed.

```sh
python float_zero_search.py --worker lua 'lua ../implementations/lua/worker.lua' \
  --seed 1594101 --subset positive --out /tmp/ceiling.json
python -m unittest test_float_shrink
python check_lua_floats.py
```

Omit --subset to run all seven. At 9e595013 the [first](reports/float-zero-search.json)
and [fresh](reports/float-zero-search-fresh.json) runs with hegeltest 0.6.1
and libhegel 0.53.8 compare 15 native paths. Lua and both Python paths
matched every step. Three paths diverged during generation. Nine returned
search errors. Ten matched all replay subsets. These unranked subsets
overlap earlier scalar searches.

### Kotlin scalar float shrinking

After 3b30a0c3, run `python check_kotlin_floats.py` with the
[built worker](../implementations/kotlin/MAINTENANCE.md). CI regenerates
the programs with hegeltest 0.6.1 and libhegel 0.53.8, verifies the old
input digests and checks all phases against Kotlin. The 224 previously
unsupported searches now match, including rejected shrink candidates.
The 16 passing searches and earlier replay checks still match.

| Law | First run | Fresh run |
| --- | --- | --- |
| Scalar | [1586101](reports/kotlin-float-shrink.json) | [1586259](reports/kotlin-float-shrink-fresh.json) |
| Midpoint | [1587101](reports/kotlin-float-midpoint.json) | [1587259](reports/kotlin-float-midpoint-fresh.json) |
| Signed ceilings | [1594101](reports/kotlin-float-zero-search.json) | [1594259](reports/kotlin-float-zero-search-fresh.json) |

Kotlin matched all 168 F520 steps. Four paths matched the complete law.
The [first](reports/kotlin-float-windows.json), [fresh](reports/kotlin-float-windows-fresh.json)
and [expanded](reports/kotlin-float-windows-expanded.json) searches repeat
the 1,280 prior Lua requests. [Seed 1594403](reports/kotlin-float-windows-extra.json)
adds 256 trials. Across all four seeds 1,533 inputs are distinct. Reproduce
the last run with
`python float_windows.py --worker 'sh ../implementations/kotlin/worker.sh' --seed 1594403 --cases 256 --out /tmp/windows.json`.
The checks cover finite single-choice failures below 2⁵³ in magnitude.
No matrix scores change.

### Infinity to finite shrink and replay (F521)

[float_infinity.py](float_infinity.py) generates a seed known to reach
positive infinity, a budget and a threshold offset of 1 through 2²⁸ binary64
steps above the binary32 maximum M. Every run checks the actual entry.
Run from this directory with the pinned oracle environment.

```sh
python float_infinity.py --seed 1594601 --worker python 'python -S ../implementations/python/worker.py' --out /tmp/float-infinity.json
python -m unittest test_float_shrink.InfinitySearch
```

Use `--subset` with `narrow` or `wide` at M, `above-narrow` or `above-wide`
at the raised threshold. Replay the original narrow winner with the higher
threshold at width 32 (`exclude`), widen it to 64 (`widen`), then restrict
the failure window to the threshold alone (`cap`). All three consume the
same blob. [1594601](reports/float-infinity.json) and
[1594759](reports/float-infinity-fresh.json) each cover 12 histories per
path. Some histories share searches. Counts describe trials per subset.
Ten paths match replay, five return replay errors. Racket, TypeScript and
adapted C++ diverge during generation. The other twelve return search
errors. No path matches the entire law. Scores are separate from rank.

### Python infinity reruns

Both Python paths matched all seven F521 subsets on the original inputs
([1594601](reports/python-float-infinity.json),
[1594759](reports/python-float-infinity-fresh.json)). These replace the two
earlier search errors per trial in the displayed results. Ten other paths
returned search errors. Three diverged during generation. The Python paths
also matched [1594907](reports/python-float-infinity-extra.json) and a
separate 84-search sweep over two widths, 21 exponents and two mantissas.
The three cohorts contain 252 trials and 203 distinct requests per path.
The extra trials are outside the scores. The two paths share one reducer.

```sh
python -m unittest test_float_shrink.InfinitySearch
python check_float_verdict.py --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'
```

The [native regressions](../implementations/python/test_engine.py) isolate
the 64-bit growth limit and 128-bit numerator truncation. The
[frontend regression](../implementations/python/test_frontend.py) replays
the same blob with a changed threshold and width.

### Negative infinity and changed predicates (F522)

Scalar float programs may set `fail_transform` to `abs` or `negate`
before comparing the public value with the inclusive `fail_at` and
optional `fail_through` window. The callback draw, node and replay tape
keep their original signs. Omit the transform for ordinary comparison.

[float_sign.py](float_sign.py) selects a known negative-infinity seed,
width, budget and offset of 0–4095 binary32 steps below binary32 maximum.
It verifies the first failure and the next finite probe at each width.

```sh
python float_sign.py --seed 1595101 --worker python 'python -S ../implementations/python/worker.py' --out /tmp/float-sign.json
python -m unittest test_float_shrink.InfinitySign
```

Select `--subset either` for magnitude, `negative` for the negative tail,
`positive-zero` or `negative-zero` for the capped searches. Replay the
magnitude winner against the negative tail with `reverse` and the
negative winner against magnitude with `fold`. [1595101](reports/float-sign.json)
and [1595259](reports/float-sign-fresh.json) measure 12 histories each.
The initial Python frontend matched the searches through the shared
recorder. All 15 paths missed both replays. A wrong generation verdict
can reflect an ignored predicate. Worker errors and replay errors remain
separate in the JSON. Subset scores stay outside the family ranking.

### Python negative infinity reruns

The [first](reports/python-float-sign.json) and
[fresh](reports/python-float-sign-fresh.json) Python reruns supersede
the two earlier rows on identical inputs. Both paths now match all
four searches and both replays. The direct worker evaluates the window
in the engine. The adapted frontend uses the shared recorder for search
and the native verdict for replay. A standalone public property checks
both outcomes without the recorder. The other 13 paths still miss all
six subsets. Including [1595407](reports/python-float-sign-extra.json)
gives 216 trials across 200 distinct requests per path. Only the first
two cohorts enter the table. Run from this directory.

```sh
python -m unittest test_float_shrink.InfinitySign
python check_float_verdict.py --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'
```

### Tied NaN replacements (F523)

[float_nan_tie.py](float_nan_tie.py) extends the scalar window law with
`fail_transform="magnitude_bits"`. Clear only the sign bit of the public
binary64 representation and compare the resulting unsigned integer
with the window. Keep the original bits in observations and tapes.

```sh
python float_nan_tie.py --seed 1595601 --worker python 'python -S ../implementations/python/worker.py' --out /tmp/float-nan-tie.json
python -m unittest test_float_shrink.NaNTie
```

Choose `--subset any` for every NaN, `payload` for the original magnitude
bits, `tighten` and `relax` for exchanged predicates, `minus` and
`canonical` for the two signs of the canonical payload. Width, seed,
replay width and budget vary. [1595601](reports/float-nan-tie.json)
and [1595759](reports/float-nan-tie-fresh.json) measure 12 histories each.
Seven paths initially matched only the passing replay, which an ignored
predicate can also produce. All 15 missed the failing replay and searches.
The separate [historical scan](float_nan.py) retains all 39 NaN seeds
below 2048. The regression checks each starting pattern at both widths
against the [original inputs](reports/float-nan-payloads.json). Repeated
trials and historical controls add no rank credit.

### Python NaN tie reruns

The [first](reports/python-float-nan-tie.json) and
[fresh](reports/python-float-nan-tie-fresh.json) Python reports replace
the two earlier rows on identical requests. Both paths match all six
subsets. Seven other paths match only the passing replay. Six match none.
Including the [additional seed](reports/python-float-nan-tie-extra.json)
gives 216 trials and 106 distinct requests per path. The additional seed
and the historical checks stay outside the scores.

```sh
python -m unittest test_float_shrink.NaNTie
python check_float_verdict.py --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'
```

Each worker also matched all 78 historical inputs under three predicates.
Allow any NaN, require the original payload, then include both infinities.
Only the last window reports a strict improvement to positive infinity.
The [public API regression](../implementations/python/test_frontend.py)
switches widths and checks the original signaling bits on replay.

### Conditional suffix reduction (F524)

[float_suffix.py](float_suffix.py) uses `kind="float-prefix"` to draw an
unbounded float of the requested width. Unless its public binary64 hex
pattern equals `skip_bits`, draw each program in `suffix` in order.
Apply the scalar failure window to the float. Keep all consumed draws.
The generator varies seed, width, budget, one to three Boolean leaves,
tuple grouping and replay width.

```sh
python float_suffix.py --seed 1596101 --worker python 'python -S ../implementations/python/worker.py' --out /tmp/float-suffix.json
python -m unittest test_float_shrink.FloatSuffix
```

Use `--subset fixed` for the tied replacement, `shorten` to suppress the
suffix on canonical NaN, `retain` to require the original payload, and
`discover` for generation without shrinking. Replay a longer recording
with `trim`, then change the short recording's predicate with `tighten`.
The `forced` replay restores True at probability one. The `exhaust` check
uses its immediate binary64 predecessor and repeats the forced control
after the error. [1596101](reports/float-suffix.json) and
[1596259](reports/float-suffix-fresh.json) each measure 12 histories.
No path matched a full subset initially. The Python frontend returned a
short trace. Other paths returned errors. These trials stay outside rank.

### Python conditional suffix reruns

Both Python paths matched all eight steps in each of 12 histories per
seed on [1596101](reports/python-float-suffix.json),
[1596259](reports/python-float-suffix-fresh.json) and
[1596407](reports/python-float-suffix-extra.json). Across 288 step
observations per path there are 169 distinct serialized requests.
Only the first two cohorts enter the comparison table. The third
checks drift independently. Run from this directory with the pinned oracle.

```sh
python float_suffix.py --seed 1596407 --worker python 'python -S ../implementations/python/worker.py' --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' --out /tmp/python-suffix.json
```

At seed 84, width 32, budget one and a single Boolean, both searches
first simplify True to False. A fixed schedule keeps False on a tied
replacement. Skipping the suffix accepts the shorter recording at
callback index 12. Sixty of the 78 callbacks interrupt while probing
other float values. Checking only the final blob misses those attempts.

### Target reservations (F525)

[reservations](public_history.py) generates real recordings with one to
three nested clones and a Boolean. On replay, catch a nonfinite score,
register on the opposite handle and try the same invalid score again.
The [pinned family map](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/data_source.rs#L557-L574)
checks finiteness before collisions. Try both handles on the occupied
label, then a separate decomposed spelling. A repaired predicate runs
the same schedule on four independent attempts.

```sh
python public_history.py reservations --subset child-negative-inf-repair
python -m unittest test_public_history.Histories.test_reservations test_public_history.Histories.test_reservation_mutations
```

Use parent or child first, nan, inf or negative-inf and optional -repair.
[1597101](reports/public-reservations.json) and
[1597285](reports/public-reservations-fresh.json) cover all three
depths, both flags and four label spellings together. The additional
[1597259](reports/public-reservations-extra.json) stresses depth three.
Each batch checks 12 subsets on four histories. The shared boundary
case counts once within each batch. No aggregate score or optimizer
coverage is inferred. The original runs under -I and native under -S.

The Python adaptation now matches 48/48 steps per batch. Compare the
earlier [primary](reports/before-target-reservations.json),
[fresh](reports/before-target-reservations-fresh.json) and
[depth-three](reports/before-target-reservations-extra.json) runs.
The same change improves [scores](reports/before-target-scores.json)
and its [fresh batch](reports/before-target-scores-fresh.json) from
8 to 24 of 64 per batch, and [competition](reports/before-target-competition.json)
and its [fresh batch](reports/before-target-competition-fresh.json)
from 16 to 32 of 88. The comparison in
`test_public_history.Histories.test_before_target_replay` requires the
same generated rows and preserves all remaining generation errors.
Across all three reservation batches, 144 step observations correspond
to 120 distinct serialized requests on five different recordings.

### Feature collisions (F526)

[masking](public_history.py) varies integer bounds, case budget, seed,
default and named targets, event order and predicate. The original
[stores events and targets separately](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/data_source.rs#L557-L590).
A clone and its parent write the same feature. Check bare scores, events
before and after a target, text replacing a number, reset on rejection,
passing generation and replay with or without failure. Also require the
duplicate target to raise. The final observation has no phase.

```sh
python public_history.py masking --subset named-reset
python -m unittest test_public_history.Histories.test_masking test_public_history.Histories.test_masking_controls
```

[1598101](reports/public-masking.json) and
[1598259](reports/public-masking-fresh.json) each check 16 subsets on
four programs. The boundary is shared. No ranking change. At seed zero
the original records AAIAAAAACgEAAABPBQAAAAA=, containing 79 and the
empty clone. Replaying after repair reaches four callbacks.

### Python target search reruns

The [native Python frontend](../implementations/python/NATIVE.md#target-search-and-observations)
now matches the pinned Python 0.6.1 and libhegel 0.53.8 observations
in both batches. These 122 subsets produce 976 step observations from
854 distinct serialized requests. Each seed includes four generated
examples. The boundary example overlaps. No worker scores change.

| Law | Earlier primary | Earlier fresh | Current primary | Current fresh |
|---|---|---|---|---|
| masking | [16/64](reports/before-search-masking.json) | [16/64](reports/before-search-masking-fresh.json) | [64/64](reports/public-masking.json) | [64/64](reports/public-masking-fresh.json) |
| search | [0/24](reports/before-search-search.json) | [0/24](reports/before-search-search-fresh.json) | [24/24](reports/public-search.json) | [24/24](reports/public-search-fresh.json) |
| scores | [24/64](reports/before-search-scores.json) | [24/64](reports/before-search-scores-fresh.json) | [64/64](reports/public-scores.json) | [64/64](reports/public-scores-fresh.json) |
| competition | [32/88](reports/before-search-competition.json) | [32/88](reports/before-search-competition-fresh.json) | [88/88](reports/public-competition.json) | [88/88](reports/public-competition-fresh.json) |
| frontier | [0/32](reports/before-search-frontier.json) | [0/32](reports/before-search-frontier-fresh.json) | [32/32](reports/public-frontier.json) | [32/32](reports/public-frontier-fresh.json) |
| rounding | [24/72](reports/before-search-rounding.json) | [24/72](reports/before-search-rounding-fresh.json) | [72/72](reports/public-rounding.json) | [72/72](reports/public-rounding-fresh.json) |
| cadence | [8/32](reports/before-search-cadence.json) | [8/32](reports/before-search-cadence-fresh.json) | [32/32](reports/public-cadence.json) | [32/32](reports/public-cadence-fresh.json) |
| octets | [48/64](reports/before-search-octets.json) | [48/64](reports/before-search-octets-fresh.json) | [64/64](reports/public-octets.json) | [64/64](reports/public-octets-fresh.json) |
| suffix | [20/48](reports/before-search-suffix.json) | [20/48](reports/before-search-suffix-fresh.json) | [48/48](reports/public-suffix.json) | [48/48](reports/public-suffix-fresh.json) |

```sh
python public_history.py suffix --subset reject --seed 1548101
python -m unittest test_public_history.Histories.test_target_generation_repair test_public_history.Histories.test_discovery_seeds
python history_surface.py
```

The original and native drivers run in separate interpreters. A
feature collision changes the displayed value while the unmasked
score still determines the next target. The [public regression](../implementations/python/test_frontend.py)
checks both effects with the same callback. At seed zero reject the
initial score of 10¹⁰. The first three target values are 220065,
220066 and 220068 even when the visible score has the opposite sign.
For an expanding tape, rejecting 220068 must revisit (220066, 5)
before advancing to (220066, 6). A premature restart removed a callback
in three historical trials. The final recording alone missed this error.

### Pool restoration (F527)

[restoration](public_history.py) varies the number of equal lists, the
attempt that terminates a consuming filter, the seed and the suffix bound.
The pinned [filter](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L1043-L1081)
temporarily borrows entries. Add a list and draw a reusable entry during
the predicate. Check the actual integer tape against an independent map
of IDs to insertion positions. Compare by object identity. The generator
and all five failure confirmations must agree.

```sh
python public_history.py restoration --subset predecessor
python -m unittest test_public_history.Histories.test_pool_restoration test_public_history.Histories.test_restored_identity
```

[1599101](reports/public-restoration.json) and
[1599259](reports/public-restoration-fresh.json) each run four programs
across ten subsets. Record, raise, accept, reject and repair share the
generated sequence. Predecessor, swap, duplicate, outside and short edit
the tape to distinguish a missing member from an invalid recording.
The batches overlap at seed zero and stay outside the worker ranking.

### Python pool and machine repair

Run `python -m unittest test_public_history.Histories.test_stateful_repair`
to compare each subset with its archived result. Run the full module
to regenerate comparisons in memory and check the archived failure
categories. The original runs under `-I` and native Python under `-S`.
Each column links the same examples on both sides of the change.

| Law | Primary before | Primary after pools | Fresh before | Fresh after pools |
|---|---|---|---|---|
| restoration | [0/40](reports/before-stateful-restoration.json) | [40/40](reports/public-restoration.json) | [0/40](reports/before-stateful-restoration-fresh.json) | [40/40](reports/public-restoration-fresh.json) |
| pool | [0/12](reports/before-stateful-pool.json) | [12/12](reports/public-pool.json) | [0/12](reports/before-stateful-pool-fresh.json) | [12/12](reports/public-pool-fresh.json) |
| workers | [0/96](reports/before-stateful-workers.json) | [96/96](reports/public-workers.json) | [0/96](reports/before-stateful-workers-fresh.json) | [96/96](reports/public-workers-fresh.json) |
| dispatch | [8/84](reports/before-stateful-dispatch.json) | [84/84](reports/public-dispatch.json) | [8/84](reports/before-stateful-dispatch-fresh.json) | [84/84](reports/public-dispatch-fresh.json) |
| rules | [0/68](reports/before-stateful-rules.json) | [68/68](reports/public-rules.json) | [0/68](reports/before-stateful-rules-fresh.json) | [68/68](reports/public-rules-fresh.json) |
| attempts | [0/52](reports/before-stateful-attempts.json) | [52/52](reports/public-attempts.json) | [0/52](reports/before-stateful-attempts-fresh.json) | [52/52](reports/public-attempts-fresh.json) |
| wire | [0/44](reports/before-stateful-wire.json) | [0/44](reports/before-summary-wire.json) | [0/44](reports/before-stateful-wire-fresh.json) | [0/44](reports/before-summary-wire-fresh.json) |
| confirmation | [20/100](reports/before-stateful-confirmation.json) | [52/100](reports/before-delivery-confirmation.json) | [20/100](reports/before-stateful-confirmation-fresh.json) | [52/100](reports/before-delivery-confirmation-fresh.json) |
| walks | [132/264](reports/before-stateful-walks.json) | [132/264](reports/before-delivery-walks.json) | [132/264](reports/before-stateful-walks-fresh.json) | [132/264](reports/before-delivery-walks-fresh.json) |

The first six laws exercise 88 subsets with four histories each per
batch. Seeds overlap. Worker checks normalize elapsed milliseconds.
Strict confirmation now agrees for changes on calls two through five.
Call six still emitted an extra observation at this revision. Quiet retries, graph construction
and replay, file output and shrink metadata still differ. Wire matches
all 44 calls and exception histories per batch under its narrower
comparison. These public histories stay separate from worker rankings.

### Strict final observations (F528)

[Publication](public_history.py) varies integer bounds, seed and budget,
then changes the fifth or sixth visit into a pass, rejection, different
exception or extra draw. Compare the exact visit number, features,
arguments, nodes and phase. Hiding generation leaves only the stable
sixth failure. The original recording must match the independently
encoded tape used for pass, reject and replacement replays.

```sh
python public_history.py publication --subset hidden-stable-6
python public_history.py publication --seed 1600259 --subset generate-extra-6
python -m unittest test_public_history.Histories.test_publication test_public_history.Histories.test_publication_mutations
```

[1600101](reports/public-publication.json) and
[1600259](reports/public-publication-fresh.json) each score 21 subsets
over four programs. Both share the seed-zero boundary. These checks
overlap F375 and stay outside worker rankings.

The pinned [final replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L2046-L2072)
checks both status and origin. At seed zero and budget one the recording
`AAEAAAAACgEAAAAH` holds 7. Only a stable failure publishes visit six.
The following links preserve each earlier trace, including quiet graph
attempts where the first difference and the score stay unchanged.

| Law | Primary before | Primary after | Fresh before | Fresh after |
|---|---|---|---|---|
| publication | [64/84](reports/before-delivery-publication.json) | [84/84](reports/public-publication.json) | [64/84](reports/before-delivery-publication-fresh.json) | [84/84](reports/public-publication-fresh.json) |
| confirmation | [52/100](reports/before-delivery-confirmation.json) | [60/100](reports/public-confirmation.json) | [52/100](reports/before-delivery-confirmation-fresh.json) | [60/100](reports/public-confirmation-fresh.json) |
| listeners | [0/40](reports/before-delivery-listeners.json) | [0/40](reports/before-summary-listeners.json) | [0/40](reports/before-delivery-listeners-fresh.json) | [0/40](reports/before-summary-listeners-fresh.json) |
| walks | [132/264](reports/before-delivery-walks.json) | [132/264](reports/public-walks.json) | [132/264](reports/before-delivery-walks-fresh.json) | [132/264](reports/public-walks-fresh.json) |

At this revision listener schedules agreed on 24/40 steps when statistics are removed,
up from 20/40. This diagnostic earns no exact credit. Run
`python -m unittest test_public_history.Histories.test_delivery_repair`
to check the paired reports and subset scores.

### Closing interrupted child spans (F99)

The existing `clone-shrink` family deletes the integer at the end of
a chain of one to four clones. The [pinned freeze operation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L2801-L2812)
closes open spans at the local node count. Reaching the last child and
overrunning its integer draw leaves two spans of length zero. Stopping
one clone earlier never opens those spans.

For seed 5718060553728106714, budget one, make one clone and draw
0 through 1 from it. Fail at zero. Call index six has an empty child.
The native frontend left the outer end unset. Restoring that mistake
fails `NativeProperties.test_interrupted_child_spans` at depth one.
The test also replays each minimum with the threshold raised to one.

| Path | Campaign | Threshold | Exhausted | Clone failures | Clone shrinking |
|---|---|---|---|---|---|
| [Direct](reports/python-child-freeze-direct.json) | 1600321 | 24/24 | 24/24 | 24/24 | 24/24 |
| [Frontend before](reports/python-child-freeze-before.json) | 1600321 | 24/24 | 24/24 | 24/24 | 4/24 |
| [Frontend after](reports/python-child-freeze.json) | 1600321 | 24/24 | 24/24 | 24/24 | 24/24 |
| [Frontend fresh](reports/python-child-freeze-fresh.json) | 1600409 | 24/24 | 24/24 | 24/24 | 24/24 |

Twenty primary programs reach the interrupted leaf 1,264 times. These
are visits within the programs, without additional scoring. The direct
and frontend reports retain the same inputs. Use the pinned environment
from this directory.

```sh
python -m unittest test_clone_streams.CloneStreams.test_child_freeze
python differential.py --replay-all reports/python-child-freeze-before.json --worker python -S ../implementations/python/frontend_worker.py
python differential.py --family threshold --family exhausted --family clone-failures --family clone-shrink --seed 1600409 --vary-budget --cases 24 --worker python -S ../implementations/python/frontend_worker.py
```

The [current stream index](reports/stream-witnesses-29.json) preserves
the previous 28 records and adds the reduced Python case. Two Clojure
sources share an input, leaving 28 distinct requests. Both Python
paths and Racket 8.16 [matched all 29 records](reports/stream-29.json).
The earlier 42-path comparison remains tied to its historical inputs.

```sh
python -m unittest test_clone_prefix
python report_matrix.py reports/stream-witnesses-29.json --worker python "python -S ../implementations/python/worker.py" --worker python-frontend "python -S ../implementations/python/frontend_worker.py" --worker racket "racket ../implementations/racket/worker.rkt" --out /tmp/stream-29.json
```

### Listener handoff (F529)

[Handoff](public_history.py) varies bounds, budget and seed with a
joined worker, an empty phase mask and strict confirmation. Register
on visit one, five or six. Change a parent-local listener to global or
move the swap into delivery. Compare producing thread, ordered events,
feature values, choice nodes, failure, recording and summary lines.
Exclude elapsed phase and runtime lines. Raising during final delivery
must leave the ValueError intact. Replay the independently checked
recording with the failure removed.

```sh
python public_history.py handoff --subset parent-6-fail
python public_history.py handoff --seed 1601259 --subset raise-6-fail
python -m unittest test_public_history.Histories.test_handoff test_public_history.Histories.test_handoff_mutations
```

[1601101](reports/public-handoff.json) and [1601259](reports/public-handoff-fresh.json)
each run four examples across 17 subsets. Seed zero overlaps. F385–388
and F528 share controls with this law. No worker ranking changes.

The [pinned listener registry](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/observability.py#L124-L196)
and [phase accounting](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/run_statistics.rs#L92-L198)
give different views of a failure. At seed zero, budget one, the last
event has ordinal 6. The summary counts one failure with ordinal 1.
A late registration on visit five can see the sixth visit even if it
missed generation. A parent-local registration alone cannot enable
capture in a worker. A replacement installed during final delivery
receives only the summary. Raising during delivery still saves
`AAEAAAAACgEAAAAH`.

| Law | Primary before | Primary after | Fresh before | Fresh after |
|---|---|---|---|---|
| handoff | [0/68](reports/before-summary-handoff.json) | [68/68](reports/public-handoff.json) | [0/68](reports/before-summary-handoff-fresh.json) | [68/68](reports/public-handoff-fresh.json) |
| listeners | [0/40](reports/before-summary-listeners.json) | [40/40](reports/public-listeners.json) | [0/40](reports/before-summary-listeners-fresh.json) | [40/40](reports/public-listeners-fresh.json) |
| reentrant | [0/48](reports/before-summary-reentrant.json) | [48/48](reports/public-reentrant.json) | [0/48](reports/before-summary-reentrant-fresh.json) | [48/48](reports/public-reentrant-fresh.json) |
| wrappers | [20/60](reports/before-summary-wrappers.json) | [60/60](reports/public-wrappers.json) | [20/60](reports/before-summary-wrappers-fresh.json) | [60/60](reports/public-wrappers-fresh.json) |
| accounting | [0/20](reports/before-summary-accounting.json) | [20/20](reports/public-accounting.json) | [0/20](reports/before-summary-accounting-fresh.json) | [20/20](reports/public-accounting-fresh.json) |
| wire | [0/44](reports/before-summary-wire.json) | [4/44](reports/before-files-wire.json) | [0/44](reports/before-summary-wire-fresh.json) | [4/44](reports/before-files-wire-fresh.json) |

Run `python -m unittest test_public_history.Histories.test_summary_repair`
for the paired comparison and the whole module to replay all histories.
At this revision only callback replay matched the full wire comparison.
The next repair adds file output. Listener and wrapper histories
check summary titles. Handoff and accounting also check selected contents.

### Observation append order (F530)

[Journal](public_history.py) changes bounds, seed and budget together.
Two failures share a directory and alternate phase visibility. Replay the
independently encoded recording under the failing and repaired predicates.
Require both actual hints to match its bytes. Check the prior case and
summary counts during every callback. Compare full decoded rows with
the listener copy before mutating its features. Verify UTC filenames,
newline termination and a shared timestamp per run. Compare the selected
case fields across engines independently of timestamps and process IDs.

```sh
python public_history.py journal --subset joined
python public_history.py journal --seed 1602259 --subset alone
python -m unittest test_public_history.Histories.test_journal test_public_history.Histories.test_journal_mutations
```

[1602101](reports/public-journal.json) and [1602259](reports/public-journal-fresh.json)
each run four histories across ten settings and listener schedules.
Seed zero overlaps. Keep these outside the worker score and separate
from F467–469, which inspect individual shrink attempts.

At seed zero, budget one, the first failing integer is 7. Its recording
`AAEAAAAACgEAAAAH` reproduces once and misses four times under repair.
The [pinned delivery order](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/observability.rs#L505-L626)
leaves three cases and four summaries after the four runs. A blocked
directory disables the current writer. The [regression](../implementations/python/test_frontend.py)
also tests the [existing-path rule](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/sys/mod.rs#L100-L112)
and a failed cleanup attempt followed by a directory change.

| Law | Primary before | Primary after | Fresh before | Fresh after |
|---|---|---|---|---|
| journal | [0/40](reports/before-files-journal.json) | [40/40](reports/public-journal.json) | [0/40](reports/before-files-journal-fresh.json) | [40/40](reports/public-journal-fresh.json) |
| profiles | [60/64](reports/before-files-profiles.json) | [64/64](reports/public-profiles.json) | [60/64](reports/before-files-profiles-fresh.json) | [64/64](reports/public-profiles-fresh.json) |
| wire | [4/44](reports/before-files-wire.json) | [28/44](reports/before-steps-wire.json) | [4/44](reports/before-files-wire-fresh.json) | [28/44](reports/before-steps-wire-fresh.json) |

Run `python -m unittest test_public_history.Histories.test_observation_files_repair`
to check before and after scores. All, raised, callback and shrinking
differed in shrink metadata before the scalar repair below.

### Shrink candidate ordinals (F531)

    python public_history.py ordinals
    python public_history.py ordinals --seed 1603259 --subset raised
    python -m unittest test_public_history.Histories.test_ordinals test_public_history.Histories.test_ordinal_mutations

The [driver](../baselines/python_history.py) reuses the wire callback.
Compare every draw, status, shrink object, final recording and exception.
The [model](public_history.py) first checks the pinned original against
plain generation, then tracks the best failing value. Each accepted
candidate must fail and strictly lower that value. The
[observer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/observability/shrinking.rs#L4-L122)
counts candidates answered by the cache. The
[scheduler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/scheduling.rs#L150-L205)
enters passes even when they emit no observations.

| Subset | Required path |
|---|---|
| search | Fail at 23 on 10 through 109 or 137. Require a binary search gap and a failing upper probe rejected for lack of improvement. |
| changed | Replay the observed final blob at threshold 24. Require four passes and DidNotReproduce. |
| raised | Start a fresh search at threshold 24 and verify the new minimum. |
| restored | Replay the first recording at 23 and fail once. |
| relocated | Move both endpoints and threshold by 100 + k. Check the new start against plain generation. |
| translated | Shift by 1 through 99. Require the same relative draws and all shrink fields. |
| reset | Repeat the initial schedule after replay and both moves. Require identical invocation and candidate numbers. |

The [primary](reports/public-ordinals.json) and [fresh](reports/public-ordinals-fresh.json)
batches each match 28/28 exactly, up from 8/28 when native Python
supplied only acceptance in shrink metadata. These are paired
measurements of the same steps. Keep the older wire reports separate.
The [mutation test](test_public_history.py) renumbers visible candidates,
leaks acceptance, changes a probe to a full attempt, carries invocations
across runs, truncates replay and changes the translated last ordinal.

Regression `python -m unittest test_public_history.Histories.test_relocated_ordinal_prefix`
replays campaign 1603561 at k=1206, inner seed 2047 and budget input 8.
The reduced case (k=76, seed 1, budget input 1) draws 186 then 239 on
186..285 with two cases. Invocation 34 emits candidates 2 through 16
consecutively. Relocation must skip candidate 1 but can lack an internal
gap. This regression is part of relocated and adds no points.

### Signed shrink order (F532)

    python public_history.py ties
    python public_history.py ties --seed 1604259 --subset cached-opposite-negative
    python -m unittest test_public_history.Histories.test_ties test_public_history.Histories.test_tie_mutations

[Search and replay](public_history.py) vary symmetric bounds from ±4 to
±100, failure magnitude, seed and budget. Positive values precede negative
ones at equal magnitude. Check every proposed value, verdict and adoption
against that order. Compare all reported shrink fields with Python 0.6.1.
The [sign swap](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L143-L161)
tries zero first. The [increment pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/index_passes.rs#L225-L248)
tries the next index then the maximum.

* `probe` starts above the threshold. A failing negative probe cannot
  displace its positive counterpart.
* `cached` starts at the negative threshold. The sign swap wins and the
  upper index is the first visible probe at candidate 2.
* Each search supplies four replay subsets. Select `winner` or `opposite`
  then `negative` or `positive`. The [driver](../baselines/python_history.py)
  uses actual observed blobs. Check one failure or four passing calls.

[Primary](reports/public-ties.json) and [fresh](reports/public-ties-fresh.json)
each match 40/40 exactly, up from 32/40 before scalar pass tracking. Shared boundary examples add no ranking
points. The mutation test changes probe numbering, acceptance, replay sign,
recording identity and the winning pass.

### Scalar shrink metadata repair

Run `python -m unittest test_public_history.Histories.test_scalar_step_repair`
to compare each subset on the same inputs. The [native scheduler](../implementations/python/hegel/shrink.py)
counts pass entry, including inactive passes, and counts attempts before
cache lookup. The [regression](../implementations/python/test_frontend.py)
runs seed 0, then 30, then 0 under a shrink-only observation mask.

| Law | Primary before | Primary after | Fresh before | Fresh after |
|---|---|---|---|---|
| wire | [28/44](reports/before-steps-wire.json) | [44/44](reports/public-wire.json) | [28/44](reports/before-steps-wire-fresh.json) | [44/44](reports/public-wire-fresh.json) |
| ordinals | [8/28](reports/before-steps-ordinals.json) | [28/28](reports/public-ordinals.json) | [8/28](reports/before-steps-ordinals-fresh.json) | [28/28](reports/public-ordinals-fresh.json) |
| ties | [32/40](reports/before-steps-ties.json) | [40/40](reports/public-ties.json) | [32/40](reports/before-steps-ties-fresh.json) | [40/40](reports/public-ties-fresh.json) |

All subsets also matched with `python public_history.py LAW --seed SEED`
for each row and seeds 1603427, 1603561, 1603693 and 1604567. These
runs share boundary programs. Only the two archived batches per law
appear in the guide. They describe the deterministic one-integer paths
above. No additional rank points or general shrink equivalence follow.

### Mixed tuple order (F533)

[Mixed order](mixed_order.py) extends the float tuple replay comparison
(F513–514) without adding a ranked family. Python 0.6.1 and libhegel
0.53.8 replay a signed integer followed by a quiet NaN. Vary the signs,
payload, projection width, envelope and zero to two singleton wrappers.
The integer must lie strictly inside the prefix window. Equality reaches
NaN, which makes that ordered comparison false. Compare integer products
with the numerator and denominator of the exact binary64 endpoints.
Check one failing callback or four passing retries before scoring workers.

| Subsets | Constraint and expected verdict |
|---|---|
| integer, lower | The same unit neighbor fails with integral and floating lower bounds. |
| upper | The unit neighbor below a floating upper bound fails. |
| tied, tied-upper | Equality at either bound reaches NaN and passes. |
| below, above | The prefix falls outside the window and passes. |
| fraction, negative-fraction | Zero or −1 falls strictly between half-integer endpoints and fails. |

    python mixed_order.py --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/mixed.json
    python mixed_order.py --seed 1605259 --subset lower --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/lower.json
    python -m unittest test_mixed_order test_float_product

Supply repeated worker options as in [float tuple replay repairs](#float-tuple-replay-repairs).
The [primary](reports/mixed-order.json) and [fresh](reports/mixed-order-fresh.json)
reports contain 12 programs per subset and share the first example.
Ten workers matched 108/108 per seed. In the [earlier primary](reports/mixed-order-before.json)
and [earlier fresh](reports/mixed-order-before-fresh.json) batches Kotlin
matched 12 and Lua 54. Both now match 108. Other path results are unchanged.
Ada, C, COBOL, Fortran and Pascal returned errors throughout. Seed
1605101 starts at 2⁶⁵, width 32, bare tuple and a raw tape. The lower
probe takes the integer 2⁶⁵ + 1. Both threshold types must leave the
same event and recording. The pinned replay API exposes callback values.
The independent tape model uses V1 signed encoding and zlib level 6
when shorter. The short DEFLATE implementation agreed on both batches.
These checks cover supplied replay only.

Run the [tuple checker](check_float_product.py) with the same worker
options to recheck all 496 older cases and 216 mixed-order cases per
supported path. Include `--worker kotlin 'sh ../implementations/kotlin/worker.sh'`
with GSON_JAR set. Java also runs its exception-origin control. Each
law, seed and subset has a separate counter. The Kotlin decimal
rounding mutation changed 30 primary verdicts. The Lua integer rounding
mutation changed 18. Seeds 1605437 and 1605581 also matched all nine
subsets on the same ten paths. Neither retries nor repeated boundary
cases add ranking credit.

### Tuple ties (F534)

[tuple_ties.py](tuple_ties.py) extends the float-product law. The first
float lies halfway between adjacent binary32 values. After rounding,
integer zero and negative floating zero tie their bounds. The final
Boolean decides inclusion. Keep one tape through five subsets.

* `tie` reaches the inclusive upper endpoint and fails.
* `flip` moves the window to the opposite Boolean and passes.
* `widen` keeps the midpoint in binary64 and passes.
* `prefix` ends the upper bound before the Boolean and passes.
* `swap` exchanges the zero generators. Require interruption and exact
  failing controls before and after it in the same process.

Run from this directory with hegeltest 0.6.1 and libhegel 0.53.8.
Use either seed from [1606101](reports/tuple-ties.json) and
[1606259](reports/tuple-ties-fresh.json).

```sh
python tuple_ties.py --worker python 'python -S ../implementations/python/worker.py' --seed 1606101 --out /tmp/ties.json
python -m unittest test_tuple_ties
```

Each batch contributes 60 checks to check_float_product.py. Controls
earn no extra credit. The pinned callback completes once on failure,
four times on a pass and zero times on interruption. Workers report
one final event or a nonempty error. This checks supplied replay only.

The C reruns use the same inputs as all eight original reports. See
[tuple](reports/c-float-product.json), [search](reports/c-float-product-search.json),
[mixed order](reports/c-mixed-order.json) and [typed slots](reports/c-tuple-ties.json)
and their `-fresh` counterparts. The guide replaces C's previous scores
in place. The worker now matches all 832 checks. Generation and shrinking
of floating fields in C remain open.

### Overflow order (F535)

[overflow_order.py](overflow_order.py) extends F517. Let M be the binary32
maximum and U = 2¹⁰⁴. Draw two binary64 choices within 2²³ words of the
overflow midpoint, the first strictly below it and the second at or above
it. At width 32 the first rounds to M. Compare the second with M−U.

* `below` has no floor and projects to M−2U. The replay passes.
* `tie` sets floor zero and reaches the Boolean. The exact window fails.
* `flip` changes the Boolean in that window and passes.
* `above` sets floor M/2. The second field reaches M and the window fails.
* `closed` and `open` use floor M and exclusive floor M−U. Both fail.
* `stale` puts a ceiling at M. Require zero completed tuples in the pinned
  replay and exact recovery on the same worker.

Run with hegeltest 0.6.1 and libhegel 0.53.8 from properties.
Omit the subset to run all seven. See [1607101](reports/overflow-order.json)
and [1607259](reports/overflow-order-fresh.json). Each batch has 84 checks
including a shared boundary case. These earn no separate ranking points.

```sh
python overflow_order.py --worker python 'python -S ../implementations/python/worker.py' --seed 1607101 --subset tie --out /tmp/order.json
python -m unittest test_overflow_order
```

The [C reruns](reports/c-floats.json) use the same input hashes as
the initial campaigns. Run `python check_c_floats.py` with the extended
worker built to rebuild all 26 batches. The checker retains generation
errors separately from replay outcomes. It also rejects both signs of
the smallest binary64 subnormal at width 32 between width 64 controls.
The 2,974 replay checks include the 168 F535 checks in
`check_float_product.py`. The latter now runs 1,000 checks per path,
plus Java's exception control. Do not sum the two totals.

### Subnormal streams (F536)

[subnormal_stream.py](subnormal_stream.py) extends F505–506 across
adjacent binary32 subnormals of either sign. The farther magnitude is
a power of two. The simplest draw takes that endpoint. The seed-zero
random choice rounds to the nearer one and retains its raw fraction.

* `single`, `longer`, `fresh` and `wide` compare generation, including
  both suffix choices, over budgets 1, 3, 9, 10, 11 and 32.
* `narrow` reproduces the exact projected tuple. `reveal` widens the
  generator and misses four times. `retarget` changes the threshold
  to the raw tuple and fails once. `tighten` excludes the raw choice
  and requires recovery on the original recording.

Run from properties with hegeltest 0.6.1 and libhegel 0.53.8. Omit the
subset to run the whole history. See [1608101](reports/subnormal-stream.json)
and [1608259](reports/subnormal-stream-fresh.json).

```sh
python subnormal_stream.py --worker python 'python -S ../implementations/python/worker.py' --subset reveal --out /tmp/reveal.json
python -m unittest test_float_stream test_subnormal_stream
```

C now matches both [stream](reports/c-float-stream.json) and
[subnormal](reports/c-subnormal-stream.json) batches and the
[copy histories](reports/c-float-copy.json), including their `-fresh`
counterparts. Run `python check_c_sampling.py` after building the C
worker. It also reruns [1584491](reports/c-sampling.json),
[1585491](reports/c-sampling-fresh.json), [1585683](reports/c-sampling-expanded.json),
[1608437](reports/c-sampling-varied.json) and [1608581](reports/c-sampling-extra.json)
across nine float families. One of the 2,268 requests repeats.
The tuple checker now includes F536 for 1,192 checks per path plus
the Java control. Its 192 F536 checks overlap the C sampling checker.

### Subnormal shrinking (F537–538)

[Midpoint decisions](subnormal_shrink.py) extend the scalar float
shrink law. Multiply the smallest positive binary32 number by a signed
power of two and draw between that value and the next magnitude.
Compare a single random case with a longer run starting at the simplest
value. Relax the predicate, retain or exclude the winner on replay,
then run an independent seed. [1609101](reports/subnormal-shrink.json)
and [1609259](reports/subnormal-shrink-fresh.json) include both signs.

[Improvement limits](subnormal_limit.py) pair a 500-improvement run
with one ending earlier. Each winner misses after widening and fails
again when retargeted to the raw value. The two batch IDs select fixed
boundary schedules. Inner seeds and budgets are in the reports.

```sh
python subnormal_shrink.py --worker c ../implementations/c/build/worker --seed 1609101 --subset simple --out /tmp/simple.json
python -m unittest test_subnormal_shrink
```

The [first](reports/subnormal-limit-guard.json) and [second](reports/subnormal-limit-guard-fresh.json)
diagnostic runs use copies of the pre-repair Python, Lua and Kotlin
reducers instrumented to raise `overrun501` on the 501st accepted
candidate. Both Python paths share the reducer. These errors demonstrate
overrun and earn no credit. Other paths ran without instrumentation.

Against hegeltest 0.6.1 and libhegel 0.53.8, C, Kotlin, Lua and both
Python paths now match every step in both [midpoint](reports/subnormal-shrink-reduced.json)
[batches](reports/subnormal-shrink-reduced-fresh.json) and both
[limit](reports/subnormal-limit.json) [batches](reports/subnormal-limit-fresh.json).
The two limit cases stop after 2,689 attempts, exactly 500 accepted.
The shorter controls stop after 112 and 141 attempts with 51 and 66
accepted. Six additional paths match only replay. Ada, COBOL, Fortran
and Pascal still error on controls. These checks extend F507–508
without changing rank.

From this directory with the C worker built, rerun the archived inputs
and compare the complete traces, including F520 and changed predicates.

```sh
python check_subnormal_shrink.py --worker c ../implementations/c/build/worker
python check_c_floats.py
```

The [C rerun](reports/c-floats-reduced.json) retains all 2,974 exact
replays and matches the 240 generation checks that errored in the
[earlier report](reports/c-floats.json). The second command also reruns
1,792 window searches on 1,788 distinct inputs at seeds
[1586501](reports/c-float-windows.json),
[1586699](reports/c-float-windows-fresh.json),
[1586981](reports/c-float-windows-expanded.json),
[1609437](reports/c-float-windows-extra.json) and
[1609581](reports/c-float-windows-varied.json).
This covers bounded scalar reduction. Mixed reductions, nonfinite
values and raw magnitudes at or above 2⁵³ remain open in C.
