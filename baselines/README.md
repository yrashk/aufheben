# Original binding baselines

These external consumers run the original frontends with their own Rust
dependencies. No native Aufheben implementation participates. The reports
compare against the frozen 0.53.8 corpus. See [source links and remaining
projects](../implementations/PORTS.md).

| Original | Core | Exact seeded runs / compared | Blob matches / tried | Report |
| --- | --- | --- | --- | --- |
| Python 0.6.1 | 0.53.8 | 739 / 739 | 198 / 198 | [full](reports/python.json) |
| Rust 0.54.8 | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/rust.json) |
| Go | 0.53.8 | 388 / 586 | 198 / 198 | [callbacks](reports/go.json) |
| C++ | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/cpp.json) |
| C# | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/csharp.json) |
| F# | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/fsharp.json) |
| Java JNA | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/java.json) |
| TypeScript | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/typescript.json) |
| meganemura Ruby 0.5.11 | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/meganemura.json) |
| Clojure | 0.51.0 | 382 / 581 | 0 / 198 | [callbacks](reports/clojure.json) |
| Elixir | 0.44.1 | 252 / 568 | 0 / 198 | [callbacks](reports/elixir.json) |
| Erlang | 0.43.7 | 263 / 580 | 198 / 198 | [callbacks](reports/erlang.json) |
| Odin | 0.43.7 | 265 / 581 | 198 / 198 | [callbacks](reports/odin.json) |
| Swift, Semantical | 0.53.3 | 383 / 581 | 0 / 198 | [callbacks](reports/semantical.json) |
| Swift, nassersala | 0.43.1 | 73 / 580 | 198 / 198 | [Linux source build](reports/nassersala.json) |
| Lean | 0.43.1 | 74 / 586 | 198 / 198 | [callbacks](reports/lean.json) |
| hiasinho Ruby 0.1.0 | 0.44.0 | 188 / 495 | 190 / 190 | [cross-version callbacks](reports/hiasinho.json) |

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

## Findings with older cores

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

Run `python reduce.py erlang` or `python reduce.py nassersala` after the
corresponding peer comparison. The reducer preserves a first difference in
list length and equal terminal statuses. It tries removing the predicate,
then smaller budgets, seeds, bounds and thresholds, and reruns the result.
These are local minima under the implemented reductions.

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
Both Swift workers use Swift 6.4.2.
Select any subset of the names for preparation. The default cache is
`~/.cache/aufheben/baselines`. Use the same `--cache PATH` for both commands
if overriding it. Preparation verifies SHA-256 pins, extracts into scratch
space, and builds consumers separately from the upstream checkout.

```sh
python -m pip install hegeltest==0.6.1
python -m unittest test_baseline
python run.py python
gem install ffi -v 1.17.4
CGO_ENABLED=0 python prepare.py rust cpp csharp fsharp go java typescript meganemura hiasinho clojure erlang elixir odin lean nassersala semantical
for name in rust cpp csharp fsharp go java typescript meganemura hiasinho clojure erlang elixir odin lean nassersala semantical; do
  python run.py "$name"
done
```

After preparation, run the isolated Clojure control with `python run.py clojure --control`.
It exits nonzero if either replay or suppression differs from Java.

Each run replaces its JSON report. Use `--out PATH` for a separate result.
Reports group the first differing field by program family and preserve a
representative request with its fixture path and index. Exit status is nonzero
for unexpected differences (currently all older stacks), preparation errors and
worker crashes. Add `--strict` to fail on the extra reporting callbacks too.
Remaining original projects are untested until a report is linked here.
