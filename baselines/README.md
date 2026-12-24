# Original binding baselines

See the [findings register](https://yrashk.com/aufheben/findings.html) for individual examples, peer comparisons and analysis.

These external consumers run the original frontends with their own Rust
dependencies. No native Aufheben implementation participates. The reports
compare against the frozen 0.53.8 corpus. See [source links and native port
status](../implementations/PORTS.md).

| Original | Core | Exact seeded runs / compared | Blob matches / tried | Report |
| --- | --- | --- | --- | --- |
| Python 0.6.1 | 0.53.8 | 739 / 739 | 198 / 198 | [full](reports/python.json) |
| Rust 0.54.8 | 0.53.8 | 589 / 592 | 198 / 198 | [callbacks](reports/rust.json) |
| OCaml 0.28.3 | 0.53.8 | 372 / 401 | 198 / 198 | [callbacks](reports/ocaml.json) |
| Go | 0.53.8 | 388 / 586 | 198 / 198 | [callbacks](reports/go.json) |
| C++ | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/cpp.json) |
| C# | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/csharp.json) |
| F# | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/fsharp.json) |
| Java JNA | 0.53.8 | 720 / 730 | 198 / 198 | [callbacks](reports/java.json) |
| TypeScript | 0.53.8 | 641 / 646 | 198 / 198 | [callbacks](reports/typescript.json) |
| meganemura Ruby 0.5.11 | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/meganemura.json) |
| Clojure | 0.51.0 | 382 / 581 | 0 / 198 | [callbacks](reports/clojure.json) |
| Haskell, zizek | 0.48.0 | 383 / 581 | 198 / 198 | [callbacks](reports/haskell.json) |
| Elixir | 0.44.1 | 252 / 568 | 0 / 198 | [callbacks](reports/elixir.json) |
| Erlang | 0.43.7 | 263 / 580 | 198 / 198 | [callbacks](reports/erlang.json) |
| Odin | 0.43.7 | 265 / 581 | 198 / 198 | [callbacks](reports/odin.json) |
| Swift, Semantical | 0.53.3 | 383 / 581 | 0 / 198 | [callbacks](reports/semantical.json) |
| Swift, nassersala | 0.43.1 | 73 / 580 | 198 / 198 | [Linux source build](reports/nassersala.json) |
| Lean | 0.43.1 | 74 / 586 | 198 / 198 | [callbacks](reports/lean.json) |
| hiasinho Ruby 0.1.0 | 0.44.0 | 188 / 495 | 190 / 190 | [cross-version callbacks](reports/hiasinho.json) |

The Java baseline uses the original public factories for selection,
tuples, nested lists, filters, permutations, subsequences, unique lists,
sets, maps, binary arrays, text, recursive trees, UUIDs and IP addresses. The 27 UUID and IP
runs match the portable oracle. Java lacks public selectors for nil UUIDs
and IPv4 subnet bounds, so the baseline skips those nine runs.
Java matches 31 of 32 floating-point runs. [F50](https://yrashk.com/aufheben/findings.html#F50)
compares the original primitive and typed callbacks. Run `python java_float.py`
with the prepared Java worker and the same `--cache` as preparation.
All nine binary array runs match. Three text runs differ on
[empty alphabets](https://yrashk.com/aufheben/findings.html#F04).
Run `python java_text.py` using the pinned oracle environment to compare
265 generated text inputs and two controls with the original Java worker.
Three differences involve [map key sampling](https://yrashk.com/aufheben/findings.html#F47).
Java and Rust also differ from Python on the same three recursive tree runs.
See [F48](https://yrashk.com/aufheben/findings.html#F48). Run
`python tree_retry.py` in this directory with the oracle environment
and both workers prepared, passing the same `--cache` if customized.

Python uses an isolated interpreter and checks the installed wheel and PyO3
extension. It shares the fixture producer, so it detects drift but cannot
independently validate the recorder. It compares the complete stored trace
and result including choice nodes, phases and failure blobs. Explicit Python
blob replay exposes one unreported failure without choice nodes or a new blob.

Run `python -I observation.py` for an [independent precision probe](reports/python-observation.json).
It exits nonzero for three rounded arguments. At 2⁶³ + 1 the callback and
choice node retain 9223372036854775809, while Python's
[`_to_jsonable`](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/_observability.py#L56)
converts the argument to a float equal to 2⁶³. The main recorder reads the
callback directly, so perfect fixture matches cannot reveal this loss.

The .NET adapter selects C# `Property.Test` and `Generators` or F# `Hegel.test`
and `Gen` explicitly. Both builds use the same upstream C# engine bridge.

Other workers compare chronological callback draws, verdicts and final status.
They exercise integers, dependent bounds, lists, affine maps and plain and
weighted booleans where supported. Rust, C++ and Go use unsigned generators for the five wide intervals. Hiasinho accepts signed 64-bit bounds.
Hiasinho lacks the boolean, map and suppression APIs used here. Skips include
adapter gaps and never count as matches. Blob replay checks the failing draws
and verdict. It does not check whether these bindings emit identical blobs.

Go's [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/go/runner.go#L864)
calls the property again for failure reporting. All 198 differing runs match
through the entire oracle trace, then repeat the last failure exactly once.
Only this precise pattern is classified as a frontend difference. The
[older Ruby runner](https://github.com/hiasinho/hegel-ruby/blob/35927a2f4bde5af2de485ad9b4495ba6da108e6d/lib/hegel/runner.rb)
also replays failures, but 307 comparisons diverge earlier or otherwise differ.
Treat these as unresolved across versions. A mismatch alone cannot identify a
frontend bug. Check the adapter and compare with a same-version core first.

### TypeScript strings and floats on 0.53.8

The TypeScript adapter additionally compares byte, text and float callbacks.
Of 60 additional runs, 55 match exactly. Run
`python run.py typescript --control` for [two isolated checks](workers/typescript-control.mjs).
This command asserts the observed frontend behavior. Both differences
remain counted against the oracle.

* With an empty alphabet and a maximum length of one, the original binding
  raises an invalid-argument error. A maximum of zero yields the empty
  string. [Python handles the empty alphabet before generation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/strings.py#L282).
  Three seeded examples differ.
* The other two differences occur on callback 14 of seed 2 at widths 32
  and 64. Replaying a single NaN choice of `7fff257d70174927` yields
  `7ff8000000000000` through Node at both widths. A local Buffer round trip
  retains the input bits. The [Python control](../properties/test_oracle.py)
  preserves the payload through the same replay. This isolates an observable
  difference between stacks. The precise conversion site is unconfirmed.

### OCaml and Rust on 0.53.8

OCaml exposes signed 63-bit machine integers for bounds and seeds.
The worker skips 66 intervals and 119 additional seeds that do not fit.
For high unsigned seeds that fit after two’s-complement conversion, OCaml
passes the signed value to UInt64.of_int. Rust receives the original bits.
Blob replay can use seed zero when the original seed cannot be passed.

The [direct Rust comparison](reports/ocaml-vs-rust.json) reproduces the same
29 differences as the oracle. Each first difference occurs during list
shrinking. All 29 runs end with the same last failing callback as the
oracle, although 17 differ in callback count. Checking only the final
counterexample would have missed every one. The [element span control](reports/ocaml-spans.json) explains the
difference. The original leaf and identity-map variant both matched
65/94 fixture and 56/93 fresh histories. Wrapping just the element in
an OCaml composite matched all 187. See [F06](https://yrashk.com/aufheben/findings.html#F06).
The ordinary baseline still draws the original integer directly.

After preparing both workers, run the following commands from this directory.

```bash
python ocaml_spans.py --cache /tmp/battery --out /tmp/ocaml-spans.json
(cd ../properties && python differential.py --family sum --cases 96 --vary-budget --seed 12428717533604807109 --out /tmp/ocaml-span-sums.json --worker racket ../implementations/racket/worker.rkt)
```

## Findings with older cores

* **Haskell reproduces every tested blob.** The adapter gets the assertion
  origin and core version from a one-case failure, then inserts each fixture
  blob into that envelope and calls zizek’s public replay API. The 198 seeded
  failures all differ from the oracle during the run. We skip the five
  unsigned intervals outside the adapter’s signed Int range.

* **Clojure ignores replay.** [The original API](https://github.com/aphyr/hegel-clj/blob/6da98b8c715140eab3d84114f5d5fed25f62abc5/src/hegel_clj/core.clj#L46-L148)
  documents `:reproduce-failure` but omits it from destructuring and the Java settings.
  [One example](workers/replay.clj) uses the same Java 0.11.1, engine 0.51.0,
  generator and predicate on both paths. Java replays only 10. Clojure starts at
  13 and makes 33 callbacks before reaching 10. All 198 blob comparisons differ.
  Separately, passing the documented `:suppress-health-checks [:filter-too-much]`
  throws an array type mismatch. The binding converts a different key to enums.
  The same control checks a passing boolean property with suppression enabled.
  Java succeeds and Clojure throws before reaching the predicate.
* **Elixir confirms replay twice.** Each blob gives the expected failing callback
  followed by exactly one repeat. [The runner](https://github.com/mvkvc/hegel-elixir/blob/82706da487e508097b87bebd283b0daf02149ecb/lib/hegel/runner.ex#L87-L94)
  explicitly confirms the failure. The exact-match column excludes these.
  The binding has no weighted boolean entry point. The suppressed all-reject
  case reports pass on this stack and unsatisfiable in the oracle.
* **Lean replay remains compatible across these examples.** All 198 blobs
  replay exactly despite 512 differing seeded runs. Its runner converts a
  passing campaign with zero valid cases to an error, which the adapter
  records as unsatisfiable.
* **Erlang chooses list length via a bounded integer.** See
  [hegel_gen:list/3](https://github.com/ghuntley/hegel-erlang/blob/44b4c8e109313f14733b06f2025e64f3c65a0bc9/src/hegel_gen.erl#L30).
  Its public runner has no phase or suppression controls. We use its default
  phases and skip suppression. Erlang, Odin and Clojure use signed bounds.

Run `python run.py erlang --peer` to [compare with Odin](reports/erlang-vs-odin.json)
on 0.43.7. Both workers receive the same frozen inputs. The expected fields
in this report come from Odin. They agree on 456 of 580 seeded runs and all
198 replays. Every one of the 124 differences involves lists. This isolates
a difference between the frontends that the core version alone cannot explain.

### Swift build scope

Both adapters use signed bounds. Semantical runs inside Swift Testing with
the public trait and the pinned CHegel artifact. We compile the original
library without its optional macro plugin. Like Elixir it confirms each blob
with another identical failing callback. All 198 seeded failures differ
earlier in the trace.

Nassersala bundles an Apple-only XCFramework. We compile its complete
unchanged Hegel sources for Linux with Swift 6.4.2, the matching upstream
Linux Rust 0.43.1 archive and the package's byte-identical C header. An
external module re-exports Glibc for the two Darwin imports. The Apple
binary, Apple platforms and HegelTesting extension remain untested. The public
replay API returns a value, so the adapter evaluates the predicate on it.
The adapter skips the unavailable suppression option. Instrumenting the outer
generator captures interruptions before the property body.

Run `python run.py nassersala --peer` for [a comparison with Lean](reports/nassersala-vs-lean.json)
on 0.43.1. They agree on 516 of 580 seeded traces and all 198 replays.
All 64 disagreements are list programs.

### Reduce a discrepancy

Run `python run.py PROJECT --peer` then `python reduce.py PROJECT` with
`ocaml`, `erlang` or `nassersala`. The reducer preserves a first difference
in list length or element value and equal terminal statuses. It tries removing the predicate,
then smaller budgets, seeds, bounds and thresholds, and reruns the result.
These are local minima under the implemented reductions.

* [OCaml and Rust](reports/ocaml-vs-rust-reduced.json) use seed 0, a budget
  of one, up to three bits and failure on a positive sum. On callback ten,
  OCaml draws `[0]` and passes, Rust draws `[1]` and fails. Both finish
  after 15 calls.
* [Erlang and Odin](reports/erlang-vs-odin-reduced.json) disagree on the very
  first draw with seed 0 and a budget of one. A list of zeroes of length
  zero or one produces `[0]` in Erlang and `[]` in Odin. Both pass.
* [Nassersala and Lean](reports/nassersala-vs-lean-reduced.json) both fail
  with seed 0 and a budget of one. Their sixth callbacks differ when drawing
  up to two zeroes or ones and failing on a positive sum.

## Reproduce on Linux x86-64

Run inside this directory. Python 3.12 in a fresh virtual environment works.
The other adapters use Rust 1.100.1 with Cargo, g++ 14 (reflection and throw-site capture disabled), Go 1.26.12, .NET SDK 9 with .NET 8 reference packs and runtime, Java 21, Node 24 with npm, Ruby 3.4 with ffi, and curl.
Clojure needs Java 22+ with native access (tested on 25). Erlang and Elixir
use OTP 28 and Cargo. Elixir uses 1.19.7 with Mix and Hex installed.
The BEAM workers increase scheduler stack sizes for native calls.
Odin uses dev-2026-08, GCC and Cargo.
Lean needs Lake and Lean 4.37.1. Lake verifies the upstream engine lock.
Both Swift workers use Swift 6.4.2. Haskell uses GHC 9.12.2, Cabal 3.14.2
with a current package index, pkg-config and the checked-in dependency freeze.
OCaml uses a 5.3.0 opam switch and libffi development headers. Install the
OCaml build dependencies in that switch before preparing the adapter.

```sh
opam install dune cppo yojson sexplib0 ctypes ctypes-foreign ipaddr cmdliner dune-site ocplib-endian ppx_js_style ppxlib
```

Select any subset of the names for preparation. The default cache is
`~/.cache/aufheben/baselines`. Use the same `--cache PATH` for both commands
if overriding it. Preparation verifies SHA-256 pins, extracts into scratch
space, and builds consumers separately from the upstream checkout.

```sh
python -m pip install hegeltest==0.6.1
python -m unittest test_baseline test_battery
python battery.py python
gem install ffi -v 1.17.4
CGO_ENABLED=0 python prepare.py rust cpp csharp fsharp go java typescript meganemura hiasinho clojure erlang elixir odin lean nassersala semantical
python prepare.py ocaml haskell
python battery.py
```

### Detect regressions

`battery.py` runs all originals by default. Pass project names for a subset,
for example `python battery.py python go java`. Selecting both sides of a
peer comparison runs that comparison too. New results go to the cache under
`results/` or a separate directory supplied with `--out`. The command fails
if any selected worker fails, is unavailable or changes its baseline.
An unchanged discrepancy still counts as a discrepancy in the table above.

Each report pins the fixture digest and hashes every ordered request and
response as newline-delimited, key-sorted compact JSON. A single changed
draw can thus trigger a regression even if the first witness and match
totals are unchanged. The comparison checks the full report except for
runtime, Java runtime and compiler version metadata. Unit tests check that
each report accounts for every fixture, including explicit skips.

### Investigate a binding

After preparation, run the isolated Clojure control with `python run.py clojure --control`.
It exits nonzero if either replay or suppression differs from Java.

Each `python run.py PROJECT` replaces its checked-in JSON report. Use `--out PATH` for a separate result.
Reports group the first differing field by program family and preserve a
representative request with its fixture path and index. Exit status is nonzero
for unexpected differences (including TypeScript, OCaml and older stacks), preparation errors and
worker crashes. Add `--strict` to fail on the extra reporting callbacks too.

### Shifted failure windows

Run `python shifted.py --cache /tmp/battery` with the prepared Rust
worker and the pinned Python environment. Change the cache path to the
one used for preparation. The [F69 comparison](https://yrashk.com/aufheben/findings.html#F69)
checks raw callback draws, verdicts, final status and original Python
blobs replayed by original Rust. The Rust adapter does not expose shrink
acceptance metadata. With Python 0.6.1 and Rust 0.54.8 on libhegel 0.53.8
all 480 generated programs and three reductions matched (25,896 callbacks,
425 additional failure replays). See the [recorded counts](reports/shifted.json).

### Fixed integer pairs

Run `python pairs.py --cache /tmp/battery --out /tmp/pairs.json` in the
pinned environment with both original workers prepared. The [report](reports/pairs.json)
compares every callback's draws and verdict plus final status against Python
0.6.1 on libhegel 0.53.8. Rust 0.54.8 matched 448 runs. OCaml 0.28.3
matched 319 runs, skipping 129 seeds outside its public range. Both
replayed all 252 Python failure blobs. Replay uses seed zero when the
recorded seed is unavailable through the OCaml settings API.

### Variable lists requiring several elements

Run `python pairs.py --variable --cache /tmp/battery --out /tmp/multi.json`
after preparing the Rust and OCaml adapters. The [recorded run](reports/multi.json)
compares [352 generated programs](../properties/README.md#multi-element-sums)
against pinned Python. The original OCaml test program uses the composite
element control from [F06](https://yrashk.com/aufheben/findings.html#F06).
It matched 225 runs. The other 127 seeds do not fit its signed machine
integer. Original Rust matched all 352 runs. Both reproduced 136 failures,
including replays independent of the original seed. The comparison checks
callback draws, verdicts and status. Omit `--variable` to repeat the
original fixed pair campaign.

### Required list elements

`python pairs.py --minimum --cache /tmp/battery --out /tmp/minimum.json`
runs the same original bindings on [one and two required elements](../properties/README.md#required-list-elements).
The [recorded comparison](reports/minimum.json) matched all 384 original
Rust histories and all 187 representable seeds on grouped OCaml.
197 seeds were outside OCaml's signed integer range. Both bindings
replayed all 372 failure tapes.

### Shrink continuation limits

Run `python pairs.py --continuation --cache /tmp/battery --out /tmp/continuation.json`
for the [three probe campaigns](../properties/README.md#list-extension-budget).
The [report](reports/continuation.json) counts 352 generated programs
and one reduction. Rust 0.54.8 matched all 353 histories. OCaml 0.28.3
with grouped elements matched all 98 histories with representable seeds
and skipped 255. The first two campaigns covered only two representable
seeds, so the third used a different salt to expand that comparison.
Both bindings matched 345 replays on core 0.53.8.

### Signed 32-bit windows

After preparing Rust and Clojure, run with JDK 25 on PATH.

```bash
python int32.py > /tmp/int32-baseline.json
diff -u reports/int32.json /tmp/int32-baseline.json
```

The [report](reports/int32.json) covers 160 generated cases and the
[F76 bisection example](https://yrashk.com/aufheben/findings.html#F76).
Original Rust matched 161 searches and 143 replays. Original Clojure
matched the 18 nonfailing runs. All 143 replay traces equal the full
search trace for the same seed. [F75](https://yrashk.com/aufheben/findings.html#F75)
shows how the first callback can conceal the missing replay setting.

### Fixed vector copies and pair sums

After preparing Rust and OCaml, run
`python pairs.py --vectors --out /tmp/vectors.json` and compare with
[the report](reports/vectors.json). Rust matched 384 searches and 119
replays. OCaml with grouped elements matched 100 searches and all 119
replays. Its public seed type excludes 284 searches. Replay consumes the
provided blob, so an out-of-range seed does not prevent that check.

### BEAM integer windows

Prepare Rust, Erlang, Odin and Elixir. Run `python tagged.py > /tmp/tagged.json`
and compare with [the report](reports/tagged.json). Erlang and Odin share
core 0.43.7 and agreed on all searches and replays. Elixir’s 89 explicit
replays each repeated the final event. [F79](https://yrashk.com/aufheben/findings.html#F79)
compares callback histories and distinguishes this reporting convention
from integer precision.

### Lean wide integer control

With Lean 4.37.1, the pinned Python oracle and a C compiler, from this directory

```bash
python prepare.py lean nassersala --cache /tmp/battery
python lean_seam.py --cache /tmp/battery | cmp - reports/lean-seam.json
```

The original Lean binding uses Rust 0.43.1. The direct control uses the
same static library and a checksum-verified C header from the pinned
Nassersala archive. [F90](https://yrashk.com/aufheben/findings.html#F90) separates version-dependent
generation from failure replay.

### Python clone scheduling

Run `python -I python_clones.py | cmp - reports/python-clones.json` with
the pinned wheel. Two threads rendezvous at a barrier before drawing on
separate child handles. Eight seeds run in both submission orders with
generation only, followed by explicit replay in each order. The
[report](reports/python-clones.json) records the parent and two child
values in creation order, callback counts and blobs. This exercises
independent streams, without assuming that a particular thread wins a race.

### Rust and Python clone streams

From this directory with the pinned Python wheel and Rust toolchain, run

```sh
python prepare.py rust --cache /tmp/battery
python pairs.py --streams --cache /tmp/battery --out /tmp/rust-clones.json
cmp /tmp/rust-clones.json reports/rust-clones.json
```

The [comparison](reports/rust-clones.json) exercises the original Rust
0.54.8 public `TestCase::clone` against Python 0.6.1 on libhegel 0.53.8.
Seventeen campaign reports include nested children, interleaving, reversed
orders, signed ranges, shrinking, partial callbacks and explicit replay
of the Python failure blobs. All 5,443 compared runs (381,657 callbacks)
and 3,679 replays agreed on ordered draws, verdicts and terminal status.
The adapter retains partial draws when a callback is interrupted.
It does not expose the choice tree or phase labels. The adapter
uses the binding's signed 64-bit, signed 128-bit and unsigned 128-bit
generators. It transports tagged integers and uses num-bigint 0.4.8
for sums and thresholds. The 101 exclusions require an integer draw
outside those generator ranges. See [F107](https://yrashk.com/aufheben/findings.html#F107)
for the original mismatches and the width regression.

The [follow-up comparison](reports/rust-stream-cross.json) covers eight
more campaigns from Java, TypeScript, Rust, Swift, OCaml and Clojure.
The same unmodified Rust binding matched 1,761 runs (128,144 callbacks)
and 1,145 independent replays. We excluded 156 programs outside its
primitive integer ranges. This comparison checks ordered draws, verdicts
and terminal status. It cannot detect differences in empty spans such
as the Java discrepancy in [F192](https://yrashk.com/aufheben/findings.html#F192).

```sh
python pairs.py --stream-cross --cache /tmp/battery --out /tmp/rust-stream-cross.json
cmp /tmp/rust-stream-cross.json reports/rust-stream-cross.json
```

### Counted callbacks in Rust and Python

After building the Rust adapter above, use the pinned Python environment.

```sh
python pairs.py --counted --cache /tmp/battery --out /tmp/counted.json
cmp /tmp/counted.json reports/rust-counted.json
```

The [report](reports/rust-counted.json) compares original Rust 0.54.8
and Python 0.6.1 with libhegel 0.53.8. All 5,497 programs, 330,391 callbacks
and 3,416 explicit replays matched on draws, verdicts and status. The
adapter records partial draws on interruption. The comparison includes
[387 filtered runs, 128 generation-only failures and 64 positive threshold
runs](reports/rust-counted-initial.json), plus 939 programs where zero
is a failure, 369 with minimum failing count one and 515 with minimum
failing count two. Another 516 programs combine count filters and failure
windows, including the [three boundary examples](../properties/reports/filtered-minimum-before.json).
The three-element campaigns add 617 histories, including [all 72 starting
triples](../properties/reports/counted-three-starts.json) under two bound rules.
Wider bounds contribute 355 more histories, including the [paired
constraint change](../properties/reports/counted-bound-shift.json).
The [four- and five-element campaigns](../properties/README.md#four-and-five-element-counted-minima)
add 594 histories. [Six elements](../properties/README.md#six-element-counted-minima)
add 305 histories and 193 replays. Seven through ten add 708 histories and 388 replays. The comparison omits shrink acceptance flags and choice trees.

### Generated property sample

The [sample comparator](sample.py) runs the unmodified Clojure package
on the [published inputs](../properties/reports/matrix.json). It starts
only the isolated worker from this directory. Use the same prepared cache
as `run.py clojure`, JDK 25 and the pinned Python oracle. From this directory
run the following, adding `--cache PATH` for a nondefault cache.

```sh
python sample.py clojure --out /tmp/clojure-sample.json
diff -u samples/clojure.json /tmp/clojure-sample.json
python sample.py clojure --campaign /tmp/end148.json --out /tmp/clojure-endpoints.json
```

The last command uses [96 fresh inputs](../properties/README.md#signed-endpoints).
The original matched 45 runs. All 51 replay requests repeated the seeded
search. For example, seed 6596078924343254100, budget 1, range 126…127
and failure only at 127 produced 17 callbacks on replay instead of one.
The first run difference was an empty draw list at callback eight.
See findings F02 and F03 for isolated replay and suppression probes.

The [shared sample report](samples/clojure.json) stores each family's counts
and first difference or exception using zero-based matrix indices. An absent
counter means zero. Unsupported inputs are skipped. The comparator checks
callback draws, verdicts and status. It sends oracle blobs on failures and
expects one failing callback. It cannot observe the original's choice nodes.
Treat differences as observations across versions until isolated. The
original uses core 0.51.0 and the reference uses 0.53.8.

### Original Elixir and Erlang on generated properties

The same comparator accepts the original Elixir and Erlang packages.
Prepare all three originals, put JDK 25, Elixir 1.19.7 and OTP 28 on PATH
and use the pinned oracle environment. From this directory run

```sh
for name in clojure elixir erlang; do
  python sample.py "$name" --out "/tmp/$name-sample.json"
  diff -u "samples/$name.json" "/tmp/$name-sample.json"
done
python dependent.py > /tmp/dependent-budgets.json
diff -u samples/dependent-budgets.json /tmp/dependent-budgets.json
```

The [budget sweep](samples/dependent-budgets.json) holds seed zero
and the interval 0…1 fixed. With budgets 11 and 12 the older Elixir
and Erlang callbacks first differed from the oracle on draw one of
callback 11. Clojure matched at all twelve budgets. See finding F16.
[Elixir](samples/elixir.json) calls the failing property one extra time
on replay. The report counts this as a trace difference and also records
the exact extra-confirmation subset. [Erlang](samples/erlang.json) can
reject oracle list blobs as stale. These comparisons use different core
versions, so a mismatch alone cannot identify a frontend defect.

### Generated callback comparisons

The [samples](samples/) cover all 19 pinned bindings. They share the
native matrix inputs and compare callback draws, verdicts and status.
Python's full response is projected to those same fields. On failure
the adapter also requests replay of the oracle blob. Extra confirmations
count as differences. The frozen battery retains its own broader checks.

The shared sample scope is integer, affine, boolean, weighted boolean,
dependent and list programs. Skips include other program kinds, missing
adapter features and unrepresentable values. In particular, some adapters
sum lists in machine integers. We skip any list whose possible prefixes
can overflow that sum. OCaml receives the same seed bits through a signed
machine integer when representable. A skipped input tells us nothing
about the original binding's behavior.

With each original prepared as above, run from this directory in the
oracle environment. Use JDK 21 for Java and set JDK25_HOME for Clojure.

```bash
for name in cpp csharp elixir erlang fsharp go haskell java lean ocaml odin \
  python meganemura hiasinho rust nassersala semantical typescript clojure; do
  (
    if [ "$name" = clojure ]; then export PATH="$JDK25_HOME/bin:$PATH"; fi
    python sample.py "$name" --out "/tmp/$name-sample.json" &&
      diff -u "samples/$name.json" "/tmp/$name-sample.json"
  ) || exit 1
done
```

The 170-family sample produced 7,221 seeded runs and 3,051 replays.
5,132 runs and 2,508 replays matched. Inspect the first difference or
error for each family before attributing a discrepancy to a binding.
The site checks each report against the pinned version and input digest.

When new families are appended to the sample, pass
`--extend samples/$name.json` to the command above to reuse earlier
measurements. The input digest must match the old prefix, the reported
identity and pinned revision must match, and the new inputs must belong
to new families. A changed adapter or oracle requires a full run. Use
a separate output file and compare the counts before replacing a sample.

For `sum-window`, 18 originals matched 69 of 108 generated histories and
43 of 54 replays. The OCaml adapter skipped all six variable-length
programs. The replay differences include six extra confirmations, three
searches and one error.

For `fixed-pair-window` all 19 originals received all six programs.
They matched 77 of 114 generated histories and 45 of 57 replays. The
remaining replays include six extra confirmations, three Clojure searches
and three Erlang stale reproduction errors. The full Python sample was
also regenerated and matched its incremental update byte for byte.
Use JDK 21 for the Java worker. The identity check rejected a trial on
JDK 25, which is used for Clojure.

### Two integers across the signed limit

Eight original bindings ran all six `signed-cardinality` inputs. C#, F#,
Java, meganemura Ruby, Python and TypeScript matched all six. Lean and
Elixir each matched one. The other eleven adapters skipped this family.

The [two-value control](samples/signed-pair-input.json) holds the budget
at one and seed at three. Draw an integer from 2¹²⁷−1 through 2¹²⁷.
Python with core 0.53.8 returns the lower endpoint. Lean with 0.43.1
and Elixir with 0.44.1 return the upper endpoint. The versions differ,
so these results alone cannot isolate a binding error.

```bash
for name in python lean elixir; do
  python sample.py "$name" --campaign samples/signed-pair-input.json --out "/tmp/pair-$name.json"
  diff -u "samples/signed-pair-$name.json" "/tmp/pair-$name.json"
done
```

### Boolean decision boundaries

Run these commands from this directory after preparing the original
bindings. Use the same cache as for the ranked sample. Start with Python
and replace `python` after `sample.py` with another project name to
compare its callbacks. Preserve file order so that the witness indices
and the input digest refer to the same programs as the native run.

```bash
b=../properties/reports
python sample.py python --examples \
  "$b"/boolean-{decision,endpoints,fair}.json \
  "$b"/boolean-{decision,endpoints,fair}-fresh.json \
  --out /tmp/boolean-python.json
diff samples/boolean/python.json /tmp/boolean-python.json
```

The [reports](samples/boolean/) record the first difference in each
subset. The adapters compare callback histories only. The native workers
also compare the exact choice nodes. An unsupported operation or seed
contributes a skip and never counts as a match.

### Compare the same positions in very large intervals

From this directory, use the prepared binding cache. The four file names
are ordered. They define the witness indices in the reports.

```bash
inputs=(../properties/reports/translate-{integer,dependent}-{near,far}.json)
for name in $(python -c 'from sample import PINS; print(*PINS)'); do
  python sample.py "$name" --cache /tmp/battery --examples "${inputs[@]}" \
    --out "/tmp/translated-$name.json"
done
python lean_translated.py --cache /tmp/battery | cmp - reports/lean-translated.json
```

The [19 original samples](samples/translated) distinguish unsupported
adapter ranges from actual callback differences. Eleven adapters skip all
160. The Elixir adapter uses `String.to_integer/1` for JSON integer tokens
to read endpoints beyond the default parser's 310-digit limit. This changes
only the test harness. The original package remains untouched.

[Lean's direct control](lean_translated.py) compiles the existing C check
with enough bytes to represent both signed endpoints. It compares 80
single-integer histories and one two-value example with the pinned Rust
archive. All 611 callbacks agree. This control excludes dependent draws.

### Filter budgets

With the pinned workers prepared, repeat the original binding comparison
from this directory. Replace `python` after `sample.py` with a project ID.

```sh
python sample.py python --cache /tmp/battery --matrix ../properties/reports/filter-budget.json --out /tmp/python-filter.json
```

[All 19 reports](samples/filter-budget/) use the first 80 requests.
They compare callback histories and final status. Each subset keeps its
first difference or error and the reason for any skips. Clojure’s 40
suppression errors reproduce F03. The 40 skipped requests each for
Erlang, hiasinho Ruby and nassersala Swift require suppression.
See F12 and F13 for how older cores treat all-rejected runs.

The [mapped filter reports](samples/affine-filter/) use the same command
with `--matrix ../properties/reports/affine-filter.json`. Of 1,026 requests,
810 matched, 81 differed, 27 encountered the Clojure suppression error and
108 were skipped. The hiasinho Ruby adapter skips affine maps. Erlang and
nassersala Swift skip suppression. Each report retains the pinned identity
and the first difference per affected subset.

### Replaying the original formula

Run from baselines with a prepared binding. Use its pinned project ID
in place of python to repeat the comparison for another language.

```sh
python sample.py python --cache /tmp/battery --matrix ../properties/reports/projection-replay.json --out /tmp/original-formula.json
```

The [19 reports](samples/projection-replay/) compare the initial ten
searches and replay the unchanged failures. Of 180 attempted comparisons
in each mode, 90 searches and 150 replays matched. Elixir and Semantical
Swift each made an extra final confirmation on ten replays. Clojure's ten
replay traces equalled its searches. The hiasinho Ruby adapter skipped all
ten inputs because it lacks affine maps. Only the native workers ran the
eight changed-program and control probes.

### Dependent intervals

From properties run `python dependent_public.py` and repeat with
`--seed 1479137`. The [driver](python_replay.py) uses CPython 3.12.14
with -I for unmodified hegeltest 0.6.1 and libhegel 0.53.8 and -S for
the local Python adaptation. It matched all 80 calls to the runner
in each [first](../properties/reports/dependent-public.json) and
[second](../properties/reports/dependent-public-fresh.json) batch,
152 distinct requests. Seven subsets share worker inputs. The eighth
checks four incomplete replay attempts after the endpoints collapse.
Only callback arguments and outcomes are scored here. The independent
worker reports cover choice nodes and recording bytes.

### Scalar callbacks without a filter

The [isolated driver](python_replay.py) accepts plain scalar generation
requests without a divisor or failure window. It applies the assumption
only when supplied and uses the drawn value for an omitted upper limit.
The earlier adapter raised KeyError on a missing divisor, which the
driver reported as a property failure. The pinned package was unchanged.
From properties run `python diffuse_copy_public.py --shifted-tail --seed 1501633`
for [plain callbacks](../properties/reports/shifted-tail-public-fresh.json)
or `python filtered_precision_public.py --shifted --seed 1501187`
for [filtered generation and replay](../properties/reports/shifted-filter-public-fresh.json).
