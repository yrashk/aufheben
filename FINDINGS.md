# Hegel conformance findings

Start with [Python integer loss](#f01-python-rounds-large-observed-arguments),
[Clojure replay](#f02-clojure-ignores-reproduce-failure) and
[Clojure suppression](#f03-clojure-rejects-documented-health-check-keywords).
These have controls that isolate a frontend operation. The other sections
distinguish observable disagreements from conclusions about their causes.

The **oracle** is hegeltest 0.6.1 over libhegel 0.53.8. It records callback
values directly. **Rust** means a separate run through the Rust frontend.
Where the only comparison is Python, we cannot infer what another frontend
would expose. Seeds are decimal, callback numbers start at one and JSON
indices start at zero. A budget limits valid generated cases. Shrinking,
rejections and reporting can add calls.

For setup see the [original binding battery](baselines/README.md#reproduce-on-linux-x86-64).
Run commands below from `baselines/`. Use `python battery.py PROJECT` to
compare a fresh run to its committed report without replacing evidence.
A green battery can reproduce a known discrepancy. In each report look
under `witnesses` for the request, fixture index and first differing field.

## F01 Python rounds large observed arguments

**Confirmed observation bug · 0.53.8.** Draw the singleton integer
`9223372036854775809` with seed 1 and budget 1. Compare the two observation
channels with the value inside the property.

| Channel | Value |
| --- | --- |
| Python callback | `9223372036854775809` |
| Rust choice node | `["integer","9223372036854775809"]` |
| Python observation argument | float equal to `9223372036854775808` |

[Rust encodes large magnitudes as decimal strings](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/observability.rs#L103-L109).
[Python converts arguments to float](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/_observability.py#L56).
Two consecutive integers then become indistinguishable. At exactly 2⁶³ the
type changes but the number survives. Our fixture check can pass while an
observation consumer loses data. Keep checking both channels independently.

Run `python -I observation.py` with the pinned wheel. The
[probe](baselines/observation.py) exits 1 for [three rounded arguments out of five](baselines/reports/python-observation.json).

## F02 Clojure ignores reproduce-failure

**Confirmed settings bug · Java 0.11.1 and core 0.51.0.** Draw an integer in
−100…100 and fail at 10 or higher. Set seed 2, budget 1 and
`:reproduce-failure "AAEAAAAACgEAAAAK"`. Java calls the property once with
10. Clojure starts with 13 and takes 33 calls to arrive at 10.

The [wrapper](https://github.com/aphyr/hegel-clj/blob/6da98b8c715140eab3d84114f5d5fed25f62abc5/src/hegel_clj/core.clj#L46-L148)
documents the option but leaves it out of settings construction. A fresh
search can conceal the omission by finding the same minimum. All 198
[replay comparisons](baselines/reports/clojure.json) differ. The battery
uses a larger budget than this isolated example.

Run `python run.py clojure --control`. The [paired control](baselines/workers/replay.clj)
uses the same body and dependencies for F02 and F03 and exits nonzero on disagreement.

## F03 Clojure rejects documented health check keywords

**Confirmed settings bug · core 0.51.0.** Run a passing Boolean draw with
`:suppress-health-checks [:filter-too-much]`. Direct Java passes with
`HealthCheck.FILTER_TOO_MUCH`. Clojure throws `array element type mismatch`
before calling the property.

The [settings conversion](https://github.com/aphyr/hegel-clj/blob/6da98b8c715140eab3d84114f5d5fed25f62abc5/src/hegel_clj/core.clj#L46-L148)
converts a different key to enums. No filtering is necessary to reproduce
this. The failure happens before the engine can assess the rejection rate.
Use the [same Java control](baselines/workers/replay.clj) as F02.

## F04 TypeScript rejects an empty alphabet with room for one character

**API difference · 0.53.8.** Seed 0, budget 1. Draw
`g.text({ alphabet: "", maxSize: 1 })`. TypeScript reports
`No valid characters`. Changing only `maxSize` to 0 yields `""`.
Python permits the empty string in both cases.

With minimum length zero, the empty string satisfies both specifications.
[Python special-cases the alphabet](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/strings.py#L282).
The error is reported by the TypeScript stack through the native string
API. Check the intended API contract before assigning responsibility.
[Three frozen runs differ](baselines/reports/typescript.json).

Run `python run.py typescript --control`. The [control](baselines/workers/typescript-control.mjs)
asserts the current differences for F04 and F05, so success reproduces them.

**Java JNA also reproduces this difference.** With libhegel 0.53.8,
`text().alphabet("").maxSize(1)` raises `dev.hegel.InvalidArgument`.
With `maxSize(0)` it returns the empty string. Java and TypeScript
both reach the core validator. Python bypasses it for this input.
The [original Java report](baselines/reports/java.json) records three
differences. The [Java control](baselines/java_text.py) compared 265
generated text cases and two minimal controls. All nine differences
were empty alphabets with a positive maximum. Run `python java_text.py`
in `baselines/` with the oracle environment and prepared Java worker.
Native Java preserves the public error and its portable worker uses a
constant empty string when Python does.

## F05 TypeScript loses a NaN payload

**Confirmed bit difference, conversion site open · 0.53.8.** With seed 2
and budget 32, callback 14 differs for both float widths. The F04 control
reduces this to a single replayed binary64 choice.

| Replay path | Hexadecimal bits |
| --- | --- |
| Input and direct Node Buffer round trip | `7fff257d70174927` |
| [Python replay](properties/test_oracle.py) | `7fff257d70174927` |
| [TypeScript callback](baselines/reports/typescript.json) | `7ff8000000000000` |

Both outputs are NaNs. Testing only `isNaN` misses the change. The Buffer
control rules out that particular conversion. Compare bits at the native
return and JavaScript boundary before blaming the engine or the runtime.

## F06 OCaml and Rust take different shrink paths

**Explained by element span grouping on core 0.53.8.** Seed 0, budget 1.
Generate zero to three integers in 0…1 and fail when their sum is positive.
On callback 10 OCaml passes with `[0]` while Rust fails with `[1]`. Both
finish in 15 calls. The [reduced witness](baselines/reports/ocaml-vs-rust-reduced.json)
fits both APIs. The [OCaml baseline](baselines/reports/ocaml.json) and direct Rust comparison agree.
All [29 differences](baselines/reports/ocaml-vs-rust.json)
occur during list shrinking. All reach the same last failing draw, but
17 differ in callback count.

The shrinker groups related choices into spans. Its [deletion pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/spans.rs#L68-L117)
walks those spans by position. Rust [wraps each inner draw](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust/src/test_case.rs#L512-L547).
OCaml [groups the whole list and draws a primitive leaf directly](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml/lib/generators/generators_core.ml.in#L623-L666).
This changes which deletion the shrinker tries after accepting a shorter
list. In the reduced case, Python's original observation stream identifies
the failing `[1]` as a `delete_spans` attempt. The passing `[0]` follows
two calls later in `try_trivial_spans`.

The [controlled comparison](baselines/reports/ocaml-spans.json) uses
unmodified OCaml 0.28.3, Rust 0.54.8 and Python 0.6.1. Only the OCaml
test program varies. An identity map is a useful negative control because
[OCaml fuses it into a primitive](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml/lib/generators/generators_core.ml.in#L796-L829).
A composite that draws the same integer adds an element span.

| OCaml element generator | Fixture histories matching Rust | Fresh histories matching Rust |
| --- | ---: | ---: |
| Original integer | 65/94 | 56/93 |
| Identity map | 65/94 | 56/93 |
| Composite around the same integer | 94/94 | 93/93 |

Rust matched the Python oracle throughout. Three further fresh seeds did
not fit OCaml settings. The [separate fixed-pair checks](baselines/reports/pairs.json)
matched without the wrapper. Keep the ordinary baseline intact. The
composite is an experimental control, and the grouping difference alone
does not establish an upstream contract violation.

Run `python battery.py ocaml rust`. To reduce a peer report again, use
`python reduce.py ocaml`. The reducer writes its reduced report.

[Native OCaml](implementations/ocaml/README.md#variable-length-lists)
reproduces both paths. A second example exposed an error in our first
implementation. With seed 1264879338235699415, budget 32, zero to six
integers in 0…9 and failure at sum ≥ 7, ungrouped OCaml reaches
`[0,1,1,5]`. Callback 69 should move the second integer to the fourth,
giving `[0,0,1,6]`. Our adjacent-only pass tried `[0,1,0,6]` instead.
The [Rust pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L363-L382)
checks gaps up to seven before repeating. Following that order restored
187/187 histories in each mode. This second error was in Aufheben.

## F07 Erlang and Odin generate different list lengths

**Different generator construction · core 0.43.7.** Seed 0, budget 1, list
of zero or one element, each fixed at zero. Erlang draws `[0]` and Odin
draws `[]`. Both pass. [Reduced witness](baselines/reports/erlang-vs-odin-reduced.json).

[Erlang draws the length as a bounded integer](https://github.com/ghuntley/hegel-erlang/blob/44b4c8e109313f14733b06f2025e64f3c65a0bc9/src/hegel_gen.erl#L30).
A generator can admit the same values yet consume different choices.
All [124 peer differences](baselines/reports/erlang-vs-odin.json) involve
lists. This first draw already differs before any shrinking.
Run `python battery.py erlang odin`.

## F08 Erlang repeats a fixed empty list

**Exhaustion difference · core 0.43.7.** Set both list length bounds and
both element bounds to zero, seed 8621389879048330099, budget 32.
Erlang makes 32 calls. Odin and the oracle make one.
See `run/list/.trace.length` in the [peer report](baselines/reports/erlang-vs-odin.json).

Every returned value is identical. Check whether the fixed length draw
still records a choice, since an empty choice tape permits early termination.
Run the F07 comparison. Counting distinct outputs alone misses this case.

## F09 Swift and Lean diverge during list reduction

**Open, same core 0.43.1.** Seed 0, budget 1, list of up to two integers
in 0…1, fail on a positive sum. On callback six Nassersala Swift draws
`[0, 0]` while Lean draws `[]`. Both attempts pass. The failing runs take
101 and 110 calls respectively. [Reduced witness](baselines/reports/nassersala-vs-lean-reduced.json).

All [64 peer differences](baselines/reports/nassersala-vs-lean.json) involve
lists. Both replay 198 failures successfully. Inspect which attempts reach
the outer generator versus the property body, especially interrupted draws.
This comparison covers the Linux source build only.
Run `python battery.py nassersala lean`.

## F10 Go calls the failing property again for reporting

**Expected runner behavior · 0.53.8.** Seed 2, budget 32, integers
−100…100, fail at 10 or higher. Rust and the oracle make 34 calls.
Go makes 35. The extra call repeats the last failure.
[Go witness](baselines/reports/go.json) · [Rust comparison](baselines/reports/rust.json).

The [Go runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/go/runner.go#L864)
reruns the property for reporting. All 198 differing traces match through
the oracle's last call. Classify only an exact prefix followed by one
identical failure this way. Side effects in the property are observable.
Run `python battery.py go rust`.

## F11 Elixir and Semantical Swift confirm explicit replay twice

**Replay convention.** Replay `AAEAAAAACgEAAAAK` against the F10 predicate.
The Rust baseline sees `[10]` across callbacks. [Elixir 0.44.1](baselines/reports/elixir.json)
and [Semantical Swift 0.53.3](baselines/reports/semantical.json) see
`[10, 10]` on their respective cores. All 198 tapes on each stack show this pattern.

[Elixir explicitly confirms failure](https://github.com/mvkvc/hegel-elixir/blob/82706da487e508097b87bebd283b0daf02149ecb/lib/hegel/runner.ex#L87-L94).
Swift shows the same pattern. A zero exact replay count here still means
the specified draw was recovered, unlike F02. This does not explain earlier
seeded divergences. Run `python battery.py elixir semantical rust`.

## F12 A property with no valid examples can pass

**High priority, version-dependent.** Seed 42, budget 32. Draw 1…9, require
a multiple of 10 and suppress excessive filtering. No input can be valid.
[Elixir on 0.44.1](baselines/reports/elixir.json) and [Odin on 0.43.7](baselines/reports/odin.json)
report pass. The [oracle](fixtures/oracle/outcomes.json) reports
`unsatisfiable`. The Lean adapter maps a zero-valid error to unsatisfiable.

This can make an untested assertion appear verified. Capture the raw status
and valid count before frontend mapping on each historical core. Distinguish
suppression of a health check from the meaning of an empty run.
Run `python battery.py elixir odin lean`.

A smaller probe draws only 1, requires an even value, suppresses the
filter health check and uses seed 1 with budget 10. The unmodified
Odin worker on core 0.43.7 passed after 11 rejected callbacks. The
unmodified Rust worker on 0.53.8 reported unsatisfiable after 459.
The [pinned Odin test](https://github.com/deepankarsharma/hegel-odin/blob/19fa871022c614961d6f68794f0a13675f6a5086/tests/runner_test.odin#L165-L176)
explicitly expects pass when every example is rejected. The
[native regression](implementations/odin/tests/native_test.odin)
targets the newer oracle. To repeat with the prepared baseline workers,
send this line to each after its startup message.

```json
{"program":{"kind":"integer","lo":1,"hi":1,"even_only":true,"suppress_filter":true},"seed":1,"budget":10}
```

## F13 Excessive filtering stops after different numbers of attempts

**Version-dependent.** Repeat F12 with suppression off.
[Erlang](baselines/reports/erlang.json), [Odin](baselines/reports/odin.json),
[Elixir](baselines/reports/elixir.json) and [Hiasinho Ruby](baselines/reports/hiasinho.json)
make 23 calls. The oracle makes 50. See `run/integer/.trace.length`.

The predicate rejects every possible value, so sampling luck cannot explain
the different stopping points. Check the historical health thresholds and
phase defaults. This case says nothing about which suppressed status is
correct in F12. Run `python battery.py erlang odin elixir hiasinho`.

## F14 Successful blob replay can hide different seeded searches

**Cross-version trace difference.** Use the F10 search. On callback nine
[Haskell 0.48.0](baselines/reports/haskell.json),
[Clojure 0.51.0](baselines/reports/clojure.json),
[Semantical Swift 0.53.3](baselines/reports/semantical.json),
[Elixir 0.44.1](baselines/reports/elixir.json) and
[Hiasinho Ruby 0.44.0](baselines/reports/hiasinho.json) record zero draws
where the oracle records one. These numbers are core versions.

Haskell reproduces all 198 blobs despite 198 differing seeded failures.
Hiasinho reproduces 190 of 190 attempted blobs despite 307 differing runs.
The [Ruby runner](https://github.com/hiasinho/hegel-ruby/blob/35927a2f4bde5af2de485ad9b4495ba6da108e6d/lib/hegel/runner.rb)
also confirms failures. An earlier empty draw cannot be explained by
appending a final callback. Compare interrupted attempts and phase visibility
on matching core versions before attributing a bug.
Run `python battery.py haskell clojure semantical elixir hiasinho`.

## F15 Older seeds can change whether a failure is found

**Version-dependent.** Seed 2416530330386447361, budget 1. Draw 0…1023
and fail at 132 or higher. [Lean](baselines/reports/lean.json) and
[Nassersala Swift](baselines/reports/nassersala.json), both on 0.43.1,
pass. The [0.53.8 oracle](fixtures/oracle/unsigned-threshold.json) fails.
Even a plain Boolean at seed 2 and budget 32 differs on the second callback
(true on 0.43.1, false in the oracle).

The peers agree on these scalar examples. On core 0.43.7,
[Erlang](baselines/reports/erlang.json) and [Odin](baselines/reports/odin.json)
also agree with each other on the F10 example, drawing 0 on callback
four where the oracle draws 13. Replaying a fixed tape avoids
seed expansion and sampling, so successful replay provides no guarantee
about a seeded search. Pin the core when sharing seeds. Run the F09 comparison.

## F16 Dependent draws change after ten cases

**Open across versions.** Seed 2, budget 32. Draw two integers in −20…20,
then draw between them. On callback 11 the second draw is −12 in
[Erlang](baselines/reports/erlang.json), [Odin](baselines/reports/odin.json),
[Elixir](baselines/reports/elixir.json) and [Hiasinho Ruby](baselines/reports/hiasinho.json), versus −13 in the oracle.

The difference precedes the dependent third draw. Inspect reuse of earlier
choices after the tenth valid case before changing bound arithmetic.
Run `python battery.py erlang odin elixir hiasinho`. The field is
`run/dependent/.trace[].draws[]`.

## F17 Native integer shrinking tried the wrong sign

**Fixed in Aufheben.** Seed 8202870436611261188, budget 1. Draw −260…260,
require divisibility by 13, suppress filtering and fail at 131 or higher.
At trace index 32 the [reduced C# case](properties/reports/csharp-core.json)
tried −2 where the oracle tried 8. The prefix pass must preserve the sign
of the distance. The correction applies across ports. Nine worker paths
matched the [48-input rerun](properties/reports/sparse-threshold.json).
Keep comparing rejected attempts, even when they cannot become the minimum.

## F18 Native C# UUID mutation reused a wrapper label

**Fixed in Aufheben.** Seed 1737456412597681957, budget 11, unrestricted
UUID version, allow nil. At trace index 10 the second choice was 8251
in C# and 2046753695483976960 in the oracle.
[Reduced case](properties/reports/csharp-uuid-before.json).

The adapter gave the wrapper and the underlying UUID generator the same
mutation label. This allowed a different span to be reused. Separating
the labels restored agreement on the reduced example and
[240 fresh address inputs](properties/reports/csharp-addresses.json).
See the [C# recheck instructions](implementations/csharp/README.md).

## F19 List elements can diverge without a failing predicate

**Open across versions.** Seed 2, budget 32. Generate lists of length
2…5 with elements in −3…3. On callback 13 the first element is −2 in
[Odin 0.43.7](baselines/reports/odin.json), [Elixir 0.44.1](baselines/reports/elixir.json)
and [Hiasinho Ruby 0.44.0](baselines/reports/hiasinho.json). The oracle
draws −1. With [Lean 0.43.1](baselines/reports/lean.json) the first
difference already occurs on callback two, −3 versus 0.

These differences happen during generation. Investigate the random stream
and collection spans separately from F06 and F09. Run
`python battery.py odin elixir hiasinho lean`.

## F20 Older lists shrink through different values and lengths

**Open across versions.** Seed 2, budget 32, zero to six elements in 0…9,
fail on sums of at least 7. On callback 16 [Clojure 0.51.0](baselines/reports/clojure.json)
tries a first element of 5 while the oracle tries 7. On callback 22
[Haskell 0.48.0](baselines/reports/haskell.json) tries an empty list where
the oracle tries a singleton.

Replaying the final failure skips the intermediate reductions. Compare the
sequence of candidate deletions and element replacements against each
project's own core before assigning a frontend cause. Run
`python battery.py clojure haskell`.

## F21 Native F# shifted the stream after warm-up

**Fixed in Aufheben · .NET 8.0.34 on Linux x64.** Seed 2501919288530311054,
budget 1, draw an integer in −5…5 and reject odd values. Keep sending the
same request in one worker. The oracle draws −4 and passes. The original
native F# prototype also started at −4, then drew 5 and rejected it.
The [repeatability check](properties/repeatability.py) caught the change on
request 1,742 in one run. The transition point varies.

The four starting words stayed identical. Distribution setup consumed 69
words instead of 82 after warm-up. Disabling tiered compilation or dynamic
PGO prevented the observed change. That evidence does not identify a
particular compiler optimization. The prototype discarded the results of
17 gamma samples. Computing and storing the normalized float weights
restored stable word consumption with default runtime settings.

The [initial scalar campaign](properties/reports/fsharp-scalar-before.json)
had 293 mismatches in 576 inputs. Cold single-case checks could miss them.
F# and Racket matched all original inputs, ten reduced examples and the
[456-input holdout](properties/reports/fsharp-holdout.json) after the fix.
All ten worker paths matched 5,000 repeated requests each.
See [F# commands](implementations/fsharp/README.md#checks).

## F22 Go and Nim rejected unsigned dependent bounds

**Fixed in Aufheben.** Seed 8783901038519388651, budget 1. Draw twice
from [2⁶³, 2⁶³ + 1] and then between the two results. The 0.53.8 oracle
draws 9223372036854775809 three times. [Go](properties/reports/go-dependent-unsigned-before.json)
failed a type assertion from uint64 to int64. [Nim](properties/reports/nim-dependent-unsigned-before.json)
rejected the tagged upper bound as outside signed range.

All 96 original inputs failed on both paths. Standalone unsigned draws
already worked. The dependent adapters forced the first two draws through
signed conversions. They now preserve unsigned choices and constraints
through all three draws, including values reused during mutation. The
one-case witness and F23 are regression tests in both ports.

## F23 Julia discarded large choices during mutation

**Fixed in Aufheben.** Use F22 with a budget of 11. On the eleventh
callback the oracle's first draw is 9223372036854775808. Julia produced
9223372036854775809. The [Julia campaign](properties/reports/julia-dependent-unsigned-before.json)
found 46 discrepancies in 96 inputs.

Julia represents tagged positive values with Int128. Prefix validation
accepted only Int, so even an in-range Int128 value triggered repair.
The validator now accepts both representations while still excluding Bool.
[Julia tests](implementations/julia/test/runtests.jl) check the first
random case and the first opportunity for mutation. For F22 and F23
all ten workers matched the [original 96](properties/reports/dependent-unsigned.json)
and [128 fresh inputs](properties/reports/dependent-unsigned-holdout.json).
See [reproduction commands](properties/DIFFERENTIAL.md#unsigned-dependent-bounds).

## F24 Native engines chose the wrong first bounded float

**Fixed in Aufheben.** At width 32, seed 6811497675620096208 and
budget 2, draw from [1/64, 1/32]. The oracle starts at 1/32. All ten
native workers started at 1/64. The [F# campaign](properties/reports/float-rank-before.json)
reduced this example after 49 of 64 fractional intervals differed.

The [Rust ranking function](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/float_index.rs#L85-L151)
prefers an integer when available. For this interval it prefers the
larger exponent. Within an exponent it compares fractional bits in
reverse order. For example, 7.5 beats both 7.125 and 7.875. The ports
had fallen back to the endpoint nearest zero. They now reflect negative
intervals, then clear low mantissa bits from the upper magnitude while
preserving the chosen exponent and lower bound. Ranking uses the binary64
choice even when the returned value is binary32.

## F25 Five workers excluded subnormals on one side of zero

**Fixed in Aufheben.** Let t = 2⁻¹⁴⁹. Draw a width-32 float from
[t, 2t] at seed 13857526930006449339 and budget 2. The oracle records
t as the smallest nonzero magnitude and starts at 2t. Racket, Go,
Nim, Julia and the direct Python worker recorded 2⁻¹²⁶ as the minimum,
excluding the entire requested range. The Python frontend worker, Ruby,
TypeScript, C# and F# recorded t correctly but still exhibited F24.

The five workers enabled subnormals only for intervals containing zero.
They now test for overlap with the region between the smallest negative
and positive normal magnitudes. All 64 generated subnormal programs exposed
this constraint error on those five paths. Comparing just the returned
value can miss it. The [oracle tests](properties/test_oracle.py) check
both signs, both widths and the raw constraints.

## F26 Scalar reduction started from zero outside the interval

**Fixed in Aufheben.** Draw an integer from [1, 8] at seed
7785142659680437999 with budget 1 and fail at 1 or above. The oracle
starts at 3, retries it five times and tries 1, 2, 8, 4, 5 and 6 before
reporting 1. C++ stopped probing after 2. Racket and the Python frontend
returned immediately after the first failure. All eleven workers differed
on both [reduced cases](properties/reports/offset-threshold-before.json).
The second seed, 7785142659680437997, starts at 6. C++ tried 3 where the
oracle tried 8. Comparing only final failures hides this ordering bug.

The [Rust choice implementation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/choices.rs#L94-L151)
clamps the target to the range and measures distance from it. The native
reducers now work in distances from the positive lower bound, then
restore the value for the predicate, trace and tape. Racket and the
Python frontend now enter the reducer when zero is out of range.
The wire constraint shrink_towards stays zero.

## F27 Negative failure windows skipped or reordered probes

**Fixed in Aufheben.** Draw from [−8, −1] with seed 4813398660549407230,
budget 2 and fail only at −1. After confirming the failure, the oracle
tries −2, −8, −3, −4, −5 and −6. C++, C#, F#, Go, Julia, Nim, Ruby,
TypeScript and direct Python tried −8 first. Racket stopped after the
first callback. The Python frontend tried −2 during confirmation.
See the [reduced example](properties/reports/negative-window-before.json).

For these intervals, the [Rust reducer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L196-L215)
measures distance down from the upper bound. One pass is directional.
[Individual choice bisection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L190)
searches upward from the simplest value, so it adds no probes below that
value. Reflecting the entire positive algorithm would add a spurious −28
for seed 42, budget 64, bounds [−100, −10] and failure window [−70, −35].
The final −35 alone would conceal the difference. The native implementations
now reverse the distance calculation and skip the ascending bisection
on strictly negative intervals. See [oracle tests](properties/test_oracle.py).

## F28 Mixed-sign ranges lost the sign-swap attempt

**Fixed in Aufheben.** Use bounds [−2, 2], fail on [−2, −1], seed
10913482489346013613 and budget 3. Generation draws 0, 2, −2. Racket
stopped there. The oracle confirms −2 five times, probes 0, 2, 1 and −1,
then reports −1. C++ tried 1 immediately after 0. See the first
[reduced example](properties/reports/crossing-window-before.json).

The [Rust sign pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L143-L160)
tries the positive counterpart before lowering the magnitude. A passing
draw from generation can therefore recur in the shrink trace. The ports
now try that counterpart when valid, reduce the absolute distance, and
retain the sign for prefix attempts. Racket and the Python frontend now
route negative mixed-sign failures through their scalar reducers.

## F29 Bounded neighbors skipped the unpaired tail

**Fixed in Aufheben.** Use bounds [−7, 0], fail on [−2, −1], seed
10913482489346013612 and budget 1. The oracle starts at −2 and tries
0, −1, −7, −3, −4, −5 and −6 during shrinking. C++ reached its final
callback while the oracle still had −4 through −6 to try. The second
[reduced case](properties/reports/crossing-window-before.json) records
this discrepancy even though both final failures were −1.

The [Rust integer index](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/choices.rs#L141-L195)
alternates signs only while both values are in range. Beyond that point
each index advances one step on the longer side. The original mapping
left holes for unavailable values and used the lower endpoint as the last
probe even when the positive side was longer. The ports now compute the
paired span, then use consecutive indices in the remaining tail.

## F30 A sum that requires two elements changes shrink order

With oracle seed `4267051902068883773`, budget 32, draw zero to two integers
in [0, 2]. Fail when their sum reaches three. On callback 21 the oracle
tries `[0,1]`. Every native worker at e6f9d26 tries `[2,2]`. Raise the
threshold to four and callback 32 tries `[0]` while the workers are
already reporting `[2,2]`. Matching the final pair misses both errors.

Of [48 generated programs](properties/reports/sum-pairs-before.json),
17 first differed in choice nodes and 17 in acceptance on each of eleven
worker paths. A singleton could satisfy the older sum tests. Here both
positions must survive. The Rust core [transfers weight and lowers pairs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L363-L465)
and [probes shorter suffixes and neighboring increases](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/index_passes.rs#L49-L145).
All eleven workers now match the bounded pair family.
See [384 additional varied-budget programs](properties/reports/sum-pairs.json).

## F31 Repeated choices can make compressed replay shorter

Use the F30 seed and budget with [0, 1] and threshold two. The failure
is `[1,1]`. The oracle emits `AXicY2VgYGBkZOBiBNNwBgMAAe4AIw==`.
All eleven workers originally emitted `AAUAAAABAQAKAQAAAAEBAQAKAQAAAAEBAA==`.
Both decode to true, 1, true, 1, false. This accounted for the other
12 first differences in the [original run](properties/reports/sum-pairs-before.json).

[Rust's encoder](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/blob.rs#L81-L110)
uses level six with a zlib wrapper when the body shrinks and its original
size is at most 64 MiB. In this example 24 bytes become 21. With seed 42,
budget 64, [0, 4] and threshold six, the failure `[2,4]` uses 24 bytes
either way and stays raw. All eleven workers now emit the expected bytes for these
examples. Different DEFLATE implementations can still differ on other
inputs. Exact byte comparison stays enabled.

## F32 Larger failing lists still need general shrinking

With seed 42, budget 64, zero to three integers in [0, 3] and threshold
seven, the oracle accepts `[1,3,3]` at callback 43. C++ at e6f9d26 tries
`[3,2,3]` without accepting it. With maximum four, [0, 2] and threshold
five, callback 54 draws `[0,2,1]` in the oracle while C++ interrupts.
Both require at least three elements. The pair passes alone cannot
address the choice of positions and deletion order. Longer lists and arbitrary predicates remain open.

The [36-program C++ campaign](properties/reports/sum-required-triples-before.json)
at 97fa169 found 26 mismatches. Two reduced examples use budget 32.

* At seed `11772612783605499995`, maximum three, [0, 2], threshold
  six, the oracle tries `[0]` on callback 63. C++ reports `[2,2,2]`.
* At seed `11772612783605499994`, maximum four, [0, 1], threshold
  three, the oracle interrupts callback 40. C++ draws `[1,1,1,0]`.

The oracle treats continuation booleans as tape slots in some passes
and skips them in others. Lowering an integer and raising a later
continuation can exhaust a prefix. The [Rust pass list](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mod.rs#L754-L780)
also tries five-slot deletions before shorter cuts. Racket, Python and C++ now
exercise these passes. Compare the [128 varied-budget programs](properties/reports/sum-required-triples-python.json).
At 062e94a all eleven workers matched the 420 generated cases and two
reduced witnesses, including [160 fresh cases](properties/reports/sum-required-triples-fresh.json).
The checked programs cap length at four and use nonnegative integers
through six. They do not establish general list shrinking.

## F33 Different level-six encoders produce different bytes

For F30's threshold four example, the oracle emits
`AXicY2VgYGBkZOBiBNJMCAYDAAH9ACU=` for `[2,2]`. Node 24.22.3 with
zlib 1.3.2.1-motley-285e94b emits `AXicY2VgYGBkZOBiZGBgYEIwGAAB/QAl`.
To reproduce from the TypeScript directory after building, run

```js
import { deflateSync, inflateSync } from "node:zlib";
const reference = Buffer.from("AXicY2VgYGBkZOBiBNJMCAYDAAH9ACU=", "base64");
const body = inflateSync(reference.subarray(1));
const packed = deflateSync(body, { level: 6 });
console.log(Buffer.concat([Buffer.of(1), packed]).toString("base64"));
```

Both streams carry the same choices. The Node encoder missed the oracle
bytes on 51 of the 435 generated and reduced F30 cases. Ruby's zlib matched
all of them. DEFLATE permits different decisions about short repeated
strings. Matching the compression level alone cannot guarantee the exact
stream. TypeScript now encodes short bodies using fixed Huffman codes
and a one-byte lookahead for longer matches. This matched the pair corpus.
Longer inputs and dynamic Huffman blocks still need independent evidence.

## F34 Duplicate groups can change membership mid-shrink

Draw up to three integers in [0, 6], fail at sum 15, and run with seed
`8049279563992743450` and budget 11. Callback 17 accepts `[5,5,5]` after
lowering the two sixes in `[5,6,6]`. At callback 18 the oracle tries
`[0,0,0]` while the Python worker at 97fa169 tries `[5,2,2]`.

The old reducer kept halving the same pair after the value changed.
[Rust](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L484-L530)
recomputes membership on the next pass. All three fives now belong
together. When the pass succeeds it can also move ahead of deletion
in the [next sweep](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/scheduling.rs#L228-L247).
For example, seed `11772612783605501880`, budget 32 and threshold 13
elicits `[1,3,3]` at callback 125. A fixed deletion-first order in the
intermediate Python reducer tried `[6,6]` there. Both examples now match on all eleven workers. They are
[Python regression tests](implementations/python/test_engine.py) and
[oracle checks](properties/test_oracle.py).

## F35 A character filter can select just NUL

At f6c77cb, ask for one ASCII character with both code point bounds set
to zero, empty inclusions and exclusions, seed `15719819911798519187`
and budget one. The pinned oracle and native C++ draw U+0000. They record
one unforced string node with size one and interval `[[0,0]]`.
The native Python frontend raised “this backend requires an explicit
nonempty alphabet”. The Python engine worker and Racket worker rejected
the program kind. These were gaps in Aufheben. The original Python binding
successfully runs the example.

The character generator builds a string of exactly one Unicode scalar.
A zero upper bound is meaningful. An explicit alphabet, a codec and a
range can all constrain membership in different ways. For example,
restricting to ASCII digits, excluding `3` and including `a` produces
`[[48,50],[52,57],[97,97]]`. The new implementations build sorted,
disjoint intervals before sampling. This also keeps the surrogate range
out of UTF-8 without constructing a million-character string.

Both native Python paths and Racket now match C++ and the oracle on
[256 generated programs](properties/reports/cpp-characters.json) and
[128 fresh programs](properties/reports/racket-characters.json).
A [third campaign](properties/reports/character-filters-fresh.json)
brought the total to 512 filter inputs, matching on all eleven worker
paths. In F#, the portable adapter uses a length-one string so it can
represent scalars above U+FFFF. For example, U+1F600 requires two UTF-16
code units and cannot fit in a single .NET `char`. This is a distinction
between public types. The comparison checks the complete string and
its choice node. See the [reproduction commands](properties/DIFFERENTIAL.md#character-filters).
Unicode category filters remain open.

## F36 A finite width-32 draw can change sign

**Expected core behavior, libhegel 0.53.8.** Ask for an unbounded
width-32 float with seed 1 and budget 1. The recorded choice is positive
`0x1.6c686c243a7f7p+735`. The Python callback sees
`-5.20847309431422e37`, binary64 bits `c7c39793c0000000`. Replaying
`AAEAAAAC96dDwobG5m0=` through both original Python and native C++
returns that same negative number.

The [Rust engine records the choice](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3229-L3235)
before [narrowing](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/mod.rs#L169-L194).
When a finite value would round to infinity, Rust uses its mantissa
as a fraction of the permitted finite range. Fractions below one half
land on the negative side of a symmetric interval. Replaying only the
callback value would lose the original choice.

NaNs take a different path. Rust returns the original payload at both
widths. C++ `float` has only 23 fraction bits. The native C++ worker reads
the binary64 choice for NaN comparisons, so passing that check establishes
observation fidelity only. Run `python -m unittest test_oracle.OracleProperties.test_finite_float_remap`
from `properties/` and `./test.sh` from `implementations/cpp/`. See the
[extreme-value campaign](properties/DIFFERENTIAL.md#largest-finite-floats).

## F37 Negative zero as an upper bound

**Aufheben generation and transport errors.** Give the worker
`{"program":{"kind":"float","width":64,"hi":-0.0},"seed":42,"budget":2}`.
The pinned Python oracle returns `8000000000000000` on the first call.
All eleven worker paths at be485fe returned `0000000000000000`. Hegel
also [reduced the C++ case](properties/reports/float-zero-before.json)
to width 32 with seed 5985467576111921905 and budget 2.

Rust [tries positive zero first, then negative zero](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/choices.rs#L685-L692).
Its [validator compares signs at both endpoints](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/choices.rs#L765-L784).
The upper bound excludes positive zero. With bounds `[-0.0,+0.0]`,
both zeros are legal and positive zero wins.

Racket 8.16 additionally parses the JSON number `-0.0` as positive zero.
The adapter now preserves the sign when reading decimal tokens, leaving
quoted strings untouched. The oracle had tagged negative zero in the
choice value only. It now [uses the same encoding for both bounds](properties/README.md).
The [signed-zero campaigns](properties/DIFFERENTIAL.md#signed-zero-bounds)
exercise both widths and the two sign orders that admit values.

## F38 The successor of negative zero depends on the sampling path

**Aufheben endpoint sampling error.** Use width 64, bounds
`[-0.0, 1e-323]`, seed 11800411108097443566 and budget 64. On call 50,
the Rust-backed oracle returns positive zero. After enforcing signed
bounds, the native Python engine returned `1e-323` (bits ending in
`0002`). See the [reduced trace difference](properties/reports/float-zero-neighbor.json).

The [endpoint sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3788-L3806)
uses [sign-aware neighbors](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/floats.rs#L29-L39)
at width 64. The next value after negative zero is positive zero.
At width 32 it goes directly to the smallest positive subnormal.
Changing the neighbor changes the set of bit-distinct candidates
sampled at the same random index. The ports now distinguish the two
widths here. The [exclusive-bound adjustment](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/mod.rs#L124-L138)
uses ordinary floating-point steps at both widths.

## F39 A Boolean draw contributes two mutation labels

**Aufheben C++ mutation error.** Generate a dictionary with keys
`["v0","v1"]`, Boolean values, sizes 0 through 2, seed
18054082321276791459 and budget 32. On call 25 the pinned oracle returned
`{"v1":false,"v0":true}`. The first C++ implementation returned
`{"v1":true}`. The [reduced witness](properties/reports/cpp-dict-before.json)
records the first disagreement at the third choice node.

In this program each key index has a primitive integer span. Each
Boolean value has both a generator span and a primitive Boolean span.
The two Boolean labels cover the same choices. Treating them as one
changes the odds of copying values between repeated spans. That also
changes how much randomness the engine consumes before the next fresh
case. A collection containing only Boolean values can hide this error.

C++ now keeps both Boolean groups. All eleven worker paths matched the
original 24 dictionary inputs and the reduced case. See the
[reproduction commands](properties/DIFFERENTIAL.md#repeated-populations).
General nested span mutation needs additional coverage.

## F40 Java recompression changes a Boolean blob

**Encoding difference, OpenJDK 21.0.13 and libhegel 0.53.8.** Use seed
42 and budget 10. Draw a tuple of 32 Booleans and fail if any is true.
Rust shrinks to 31 false values followed by true. Both of these blobs
inflate to the same 68 bytes after removing the compression tag.

| Encoder | Base64 |
| --- | --- |
| Rust core | `AXicpcEBDQAAAIIwaGL/lIZgH2DjAQzlAEI=` |
| Java Deflater level 6 | `AXicU2BgYGCkDDICAAzlAEI=` |

The first Java implementation replayed the correct failing tuple but
re-encoded it for the failure report. The two encoders selected different
DEFLATE representations, as in [F33](#f33-different-level-six-encoders-produce-different-bytes).
Java now returns the original blob after consuming its choices and
reproducing the failure. Newly generated compressed blobs still need
byte-level conformance work. The one-Boolean control `AAEAAAABAQ==`
round-trips byte for byte without compression.

Run `./test.sh` in `implementations/java/`. The
[replay test](implementations/java/src/test/java/dev/hegel/NativeTest.java)
checks the two Rust blobs and independently decodes newly encoded tapes.

## F41 Java logarithm rounding changes wide integers

**Fixed in the native Java port.** In the [initial campaign](properties/reports/java-integers-before.json)
eight of 448 programs differed. The reduced wide witness draws from
`[-8796093022208, 8796093022207]` with seed `2565493350502856648` and
budget 8. On callback 6 the oracle drew `7933675567455` and Java 21
drew `7933675567454`. The choice node differed too. The same error
in the frozen regression with seed `17484139584407837075` changed
`-63908062878971016` to `-63908062878973736` on callback 29.

Java originally computed base-two logarithms as `Math.log(x)/Math.log(2)`.
Even at a power of two, division can introduce rounding. This perturbs
the cumulative probability at a bound and the inverse distribution
amplifies the error in the tails. As in [Racket](implementations/racket/random.rkt),
Java now extracts the exponent and only takes the logarithm of the
normalized significand. Both reduced witnesses pass, as do
[672 fresh cases](properties/reports/java-integers.json). Other inputs
could still expose differences between math libraries.

From `properties/` after the Java build, run
`python differential.py --replay reports/java-integers-before.json --worker ../implementations/java/worker.sh`.

The native Haskell port initially reproduced the same callback 29
difference with GHC 9.12.2 and `logBase 2`. Calling the system log2
function directly in [Hegel.Stream](implementations/haskell/src/Hegel/Stream.hs)
cleared that regression and both reduced Java cases. The separate
exponential issue is documented in [F84](#f84-the-platform-exponential-shifted-a-wide-haskell-integer-by-eight).

## F42 Four native workers reject bounds below signed 64-bit minimum

**Open coverage gap.** In the [first seam campaign](properties/reports/java-integers-before.json)
use seed `14723579701761424712`, budget 8 and inclusive bounds
`[-9223372036854775968, -9223372036854775714]`. The libhegel 0.53.8
oracle starts with the upper bound, the value nearest zero. Java,
Racket, both Python paths, Ruby, TypeScript, C# and F# matched the trace.

C++ reported an unsupported program, Go an invalid integer tag, Nim
expected a signed 64-bit value and Julia failed to convert the lower
bound to Int64. Across the [two campaigns](properties/reports/java-integers.json)
each rejected 68 inputs. An unsigned path can cover a positive bound
above the signed maximum. It cannot represent the negative counterpart.
The tag itself is valid. These workers need wider input handling and
sampling before the mixed-sign family can join the common suite.

From `properties/`, run `python recheck.py reports/java-integers*.json --family integer-seam --worker ../implementations/cpp/build/check`
and repeat with a second worker to compare. The positive-only control
is [upper-seam.json](properties/reports/upper-seam.json).

## F43 A failing zero still has a shrink trace

**Fixed in native Racket and the native Python frontend.** Both
[the Racket campaign](properties/reports/racket-mapped-before.json) and
[the Python campaign](properties/reports/python-mapped-before.json)
reduced this to seed `7728746388735518029`, budget 2. Draw an integer
`x` from `[-4,4]`, report `y = 2 - 2*x`, assume even `y` and fail when
`0 <= y <= 2`. The initial choice is zero and the reported draw is 2.

The libhegel 0.53.8 oracle, Java and the standalone Python engine
executed 13 callbacks. Racket and the Python frontend stopped after the
first. Both had special cases that bypassed the integer shrinker at
zero. Even when no smaller choice exists, the oracle checks stability
five times, probes alternatives and replays the minimum. The stored
choice must still be zero. Eight of 160 programs hit this on each path.

Both now run their normal scalar shrinker. The native tests also use
`x + 30` with rejection of nonmultiples of five, checking the distinction
between the stored choice and the mapped value. From `properties/` run

```sh
python differential.py --replay reports/racket-mapped-before.json --worker racket ../implementations/racket/worker.rkt
python differential.py --replay reports/python-mapped-before.json --worker python -S ../implementations/python/frontend_worker.py
```

## F44 Mapping an integer lost filter suppression in Racket

**Fixed in native Racket.** The [original campaign](properties/reports/racket-mapped-before.json)
first drew from `[-42,42]`, mapped to `47 - 2*x`, required a multiple of
nine and failed in `[-33,-22]`. With seed `7728746390449823793`, budget
31 and filter suppression, the oracle returned -27 after 115 calls.
Racket stopped at 54. Three of 160 cases showed premature health checks.

A smaller control isolates the setting. Use seed 0 and budget 1, map
the singleton integer 1 by the identity function, require an even
output and suppress the filter health check. The original Racket code
at `fc967e6` returned `filter_too_much` after 50 rejections. The oracle
and corrected Racket both return `unsatisfiable` after 459. The mapping
constructed a new integer program and passed on the verdict function
while dropping the suppression flag. It now forwards the setting.
The public Racket affine constructor also accepts negative scales used
by the portable programs. Run `racket properties.rkt` in
`implementations/racket/` for both controls.

The initial harness grouped all differing callback counts together.
During reduction it traded this health check for F43. The comparator
now records which side stopped with which health check, so the
two causes shrink independently. The [second reduction](properties/reports/racket-mapped-separated.json)
against the old worker retained all three health checks in their own
category. Its witness uses seed `7728746388735438131`, budget 9, bounds
`[-5,5]`, output `30 - 10*x`, divisor 3 and failure only at zero.
The oracle ran 64 callbacks and Racket stopped at 58. Both reduced
cases now match. From `properties/` run
`python differential.py --replay reports/racket-mapped-separated.json --worker racket ../implementations/racket/worker.rkt`.

## F45 Java completed a list after its shrink prefix ran out

**Fixed in native Java.** In the [initial campaign](properties/reports/java-sums.json)
49 of 240 programs differed. The first reduced witness uses seed `3335313256743633095`, budget 3,
lists of zero to two integers in `[0,3]` and a failing sum of at least
3. On callback 15 the libhegel 0.53.8 oracle recorded four choices,
no completed draws and an interrupted attempt. Java recorded five
choices and returned `[1,0]` to the property.

After the second element the size limit determines that the list must
stop. The stop flag still occupies a choice slot. Java supplied the
forced flag before checking whether the edited prefix had any slots
left. Checking exhaustion first preserves the partial trace and prevents
a property from seeing a list the oracle never delivered. All 240
inputs and four reduced witnesses matched after the fix.

The [Java regression](implementations/java/src/test/java/dev/hegel/NativeTest.java)
also checks the frozen case with seed `2321797716842530843`, budget
32, upper bound 5 and threshold 5. Callback 16 interrupts after four
choices, and the final minimum is `[5]` after 46 calls.
From `properties/` run
`python differential.py --replay reports/java-sums.json --worker ../implementations/java/worker.sh`
and the [fresh campaigns](properties/DIFFERENTIAL.md#list-sum-byte-boundaries).

## F46 Java worker dropped the portable set tag

**Fixed in the native Java adapter.** The [initial eight cases](properties/reports/java-sets-before.json)
all differed. The reduced example uses seed `18169101312956876832`,
budget 1 and a set of size zero over integers in `[-4,4]`. The oracle
recorded a single draw `["set", []]`. The adapter returned `[]` for
the same empty set. This lost the distinction between a list and a set
even though the choice nodes agreed.

The Java encoder now wraps the sorted, individually encoded members in
the set tag. The original Java adapter also reports tagged sets, and
all three frozen set runs match. From `properties/` run
`python recheck.py reports/java-sets-before.json --worker ../implementations/java/worker.sh`.

## F47 Java maps retry keys that the portable oracle removes

**Frontend difference.** The [unmodified Java JNA baseline](baselines/reports/java.json)
and Python oracle use libhegel 0.53.8. All three frozen dictionary cases
differ. With keys `a,b,c,d`, Boolean values, sizes 1 through 4, seed 42
and budget 32, Java returned false for key `d` on callback 2. The oracle
returned true.

A smaller control uses keys `a,b`, exactly two entries, seed 42 and
budget 2. Python's first callback draws `{"a":false,"b":false}`. The
index bounds shrink from 0–1 to 0–0. Java interrupts its first two
callbacks and then draws `{"b":false,"a":true}` followed by
`{"a":false,"b":false}`. The Java
[MapGenerator](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java/shared/src/main/java/dev/hegel/generators/MapGenerator.java)
draws from the original key generator each time. A duplicate rejects
that attempt and skips the value draw. The portable generator removes
each selected key before picking the next one. The two algorithms
consume different choices even on the same core.

Native Java preserves the public retry behavior. Its portable `dict`
adapter composes the remaining-key algorithm with the native collection,
integer and Boolean operations. The separate [Java comparison](implementations/java/compare_maps.py)
matched the original public API on 145 inputs, comparing callback draws,
verdicts and status. From the repository root after building both Java
workers, run `python implementations/java/compare_maps.py` with the same
`--cache` directory used by `baselines/prepare.py`. The fixed-size control
also runs in `implementations/java/test.sh`.

## F48 Python retries a completed tree twice

**Likely Python frontend bug on libhegel 0.53.8.** Draw one binary
tree with seed 7, depth 1, at most 3 leaves and integer leaves in
[0, 1]. Python 0.6.1 returns `0`. Rust 0.54.8 and Java JNA return
`[0, 0]`. A depth-one binary tree can have at most two leaves, so it
cannot exhaust this budget. Both the [Rust report](baselines/reports/rust.json)
and the [Java report](baselines/reports/java.json) differ from Python
on three of the six frozen tree traces.

The [core contract](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/include/hegel.h#L365-L372)
uses one signal for two situations. A rejected leaf needs an explicit
retry. A completed tree whose size misses the target has already been
discarded by `finish`. The caller starts again directly.
[Rust](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust/src/generators/recursive.rs#L243-L261)
and [Java](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java/shared/src/main/java/dev/hegel/generators/RecursiveGenerator.java#L104-L122)
distinguish those paths.
[Python](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/recursive.py#L48-L94)
catches both signals together and calls `retry`. That extra call
[advances the attempt counter](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/mod.rs#L771-L789),
lowering the target and changing the next branch probability.

Run `python tree_retry.py` in `baselines/` with the pinned Python
environment and prepared Java and Rust workers. Use the same `--cache`
as for preparation. The [control](baselines/workers/Baseline.java)
uses Java's recursion primitives. Restarting directly returns `[0, 0]`.
Adding just the extra retry returns `0`. Native Java defaults to the
original Java policy and explicitly opts into the Python behavior when
verifying portable traces. Keep both witnesses when updating the oracle.

## F49 Mapping tree nodes for JSON alters mutation

**Corrected baseline adapter error.** With the original Rust 0.54.8
binding on libhegel 0.53.8, generate binary trees at depth limit 1 with
one leaf, bounds [0, 1], seed 9 and budget 11. The first ten callbacks
agree. Callback 11 returns `0` with transparent conversion and `1` with
`.map()` conversion. The two adapters use the same integer, tuple and
recursive generators and draw silently.

The initial Rust adapter wrapped leaves and branches in `.map()` just
to represent the result as JSON. These are real generator operations
with their own spans, which affect mutation of prior draws. Rust's
[generator contract](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust/src/generators/generators.rs)
describes how a forwarding layer avoids adding a span. The corrected
[adapter](baselines/workers/rust.rs) forwards labels and `do_draw`.
This removed three additional differences on the frozen one-leaf
trees. Rust and Java now agree on all 240 fresh tree programs.

The [reproducer](baselines/tree_retry.py) checks the mapped variant
as a negative control alongside the F48 comparison. Preserve the
original span structure in future adapters and test any conversion
using budgets long enough to reach mutation.

## F50 Java narrows a NaN payload in the typed float generator

**Expected type conversion on Java 21, JNA and libhegel 0.53.8.**
Seed 2, width 32, no bounds, budget 32. Callback 14 in the
[Java baseline](baselines/reports/java.json) returns a NaN with different
bits from Python. Replay the single choice `AAEAAAACJ0kXcH0l/38=`
to remove generation and mutation from the comparison.

| Path | Width 32 | Width 64 |
| --- | --- | --- |
| Python callback | `7fff257d70174927` | `7fff257d70174927` |
| Original Java `TestCase.generateFloat` | `7fff257d70174927` | `7fff257d70174927` |
| Original Java typed generator, widened to double | `7fff257d60000000` | `7fff257d70174927` |

The Rust-backed primitive returns the original binary64 choice at both
widths. [FloatGenerator.doDraw](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java/shared/src/main/java/dev/hegel/generators/FloatGenerator.java#L122-L131)
casts that double to a Java float. Binary32 has fewer payload bits.
Widening back to binary64 cannot restore them. This differs from the
canonical NaN observed in [F05](#f05-typescript-loses-a-nan-payload).
The specific narrowed payload above is the result on the tested JVM.

Run [`python java_float.py`](baselines/java_float.py) in `baselines/`
with the prepared Java worker. Native Java retains the typed conversion
and preserves the raw bits on the choice tape. Its portable worker reads
the recorded bits for NaN callbacks to match Python. The native JUnit
suite also checks both typed paths independently.

## F51 Java emitted untagged high float bits

**Corrected Aufheben worker error.** With width 32, no bounds, seed
4861505775584117656 and budget 1, both workers returned
`3e397cdd00000000`. The lower bound in the recorded choice was different.
Python encoded negative infinity as
`["float",["integer","18442240474082181120"]]`. Java emitted the bit
pattern directly as a JSON number inside the float tag. The integer
exceeds the portable untagged range. Negative zero hits the same issue
at exactly 2⁶³.

The [first campaign](properties/reports/java-floats-before.json) found
90 differing runs and retained five reduced cases. The fix applies the
existing lossless integer encoder to exceptional float bits. The
[rerun](properties/reports/java-floats.json) matched every program.
Run `python recheck.py reports/java-floats-before.json --worker ../implementations/java/worker.sh`
in `properties/` to verify all 384 inputs and five reduced cases.
Retain both the raw choice and callback comparisons, since comparing
only the returned float missed this error.

## F52 Racket used integer weights for nested floats

**Corrected native Racket generation error.** Seed 0, budget 1. Draw
a tuple containing a binary64 float in [−1, 1] followed by a Boolean.
Compare the callback bits and the next draw.

| Implementation | Float bits | Boolean |
| --- | --- | --- |
| Racket at a9bce0d | `bff0000000000000` | true |
| Python 0.6.1 with libhegel 0.53.8 | `0452869124d09b61` | false |
| Native Java and corrected Racket | `0452869124d09b61` | false |

Each case initializes both sets of weights. Racket kept only one,
selected by the outermost generator. A tuple therefore passed four
integer weights to the float sampler. The resulting category selection
also changed how many random words the float consumed. Racket now keeps
both distributions from the same initialization and passes each to the
matching primitive. The [self-hosted property](implementations/racket/properties.rkt)
compares a standalone draw with the first field of the tuple for 100 seeds.

Run from the repository root to check the example.

```sh
echo '{"program":{"kind":"tuple","parts":[{"kind":"float","width":64,"lo":-1.0,"hi":1.0},{"kind":"boolean"}]},"seed":0,"budget":1}' | racket implementations/racket/worker.rkt
```

The [mixed campaign](properties/reports/mixed-campaign.json) also checks
the generated values against original observations and tests replay
in both directions.

## F53 Java's tuple adapter lost the raw NaN payload

**Corrected Aufheben worker error.** Generate a tuple of one unbounded
width-32 float followed by a Boolean, seed 84, budget 1. Replaying
`AAIAAAACT5rBi0my/X8BAQ==` exercises the same pair.

| Path | Callback bits | Boolean |
| --- | --- | --- |
| Rust-backed Python, both native Python paths and Racket | `7ffdb2498bc19a4f` | true |
| Java portable tuple before the fix | `7ffdb24980000000` | true |
| Java portable tuple after the fix | `7ffdb2498bc19a4f` | true |

[F50](#f50-java-narrows-a-nan-payload-in-the-typed-float-generator)
explains the public Java conversion. The worker already retained raw
NaN bits for a top-level float. Its tuple serializer used the narrowed
value for each child. The fix walks float choices in draw order when
serializing the tuple, leaving the public typed API unchanged.

Both NaNs in 256 fresh mixed programs were canonical and survived
narrowing. The added seed-84 control exercises a payload that loses
bits. Replay [the saved campaign](properties/reports/mixed-unbounded.json)
with `python -S mixed_campaign.py --offline reports/mixed-unbounded.json --worker ../implementations/java/worker.sh`
from `properties/`. The covered tuples expose every float in draw order.
Generators that discard or reorder float draws need separate checks.

## F54. F# omitted the bytes tag inside a tuple

Native worker at `1ace596`, checked against hegeltest 0.6.1 with
libhegel 0.53.8. At seed 0 and budget 1, draw a tuple of exactly one
byte and a Boolean. The Rust failure tape is `AAIAAAADAQAAAM0BAA==`.

| Path | Tuple in the callback |
| --- | --- |
| Rust via Python and native C# | `[["bytes","zQ=="],false]` |
| Native F# before the fix | `["zQ==",false]` |
| Native F# after the fix | `[["bytes","zQ=="],false]` |

The choice nodes already agreed on byte 0xcd. The F# adapter handled
top-level byte arrays, but the JSON serializer converted a nested array
to bare base64. The adapter now traverses tuple fields and leaves typed
string arrays intact. The last case in the [repeated-field campaign](properties/reports/mixed-repeated.json)
checks generation, replay and the exact decompressed choices.

## F55. Native F# rejected integer bounds beyond signed 128 bits

Using the same versions as F54, draw an integer in `[0, 2^127]` and a
Boolean as one tuple at seed 0, budget 1. Rust via Python and native C#
returned `[759977847,false]`. Native F# at `1ace596` raised
`Expected ordered i128 bounds` during generator construction.

Removing the check alone would have left the narrow sampler in use.
For wider bounds the core uses a different set of powers of two and
samples a magnitude by bit length, with rejection and a sign choice.
All of these can affect the next draw. F# now matches both fields.
[The wide integer campaign](properties/reports/fsharp-wide.json) covers
64 arbitrary-size intervals and 64 boundary programs with varied budgets.
Racket, C# and F# matched the reference on these inputs. Arbitrary-size
failure minimization remains a separate question.

## F56. Replaying a float at another width can reverse its sign

**Reference behavior.** With hegeltest 0.6.1 and libhegel 0.53.8,
draw a tuple of an unbounded width-32 float and a Boolean at seed 1,
budget 1. Replay the same tape `AAIAAAAC96dDwobG5m0BAA==` with width
64. The Boolean stays false. These are the binary64 bit patterns of
the choice and the callback values.

| Path | Stored choice | Width 32 callback | Width 64 replay |
| --- | --- | --- | --- |
| Rust through Python | `6de6c686c243a7f7` | `c7c39793c0000000` | `6de6c686c243a7f7` |
| All twelve native worker paths | `6de6c686c243a7f7` | `c7c39793c0000000` | `6de6c686c243a7f7` |

The positive recorded number is about 2.57 × 10²²¹. An ordinary
binary32 cast would yield positive infinity. The Rust core deliberately
keeps finite inputs finite. [The narrowing step](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/mod.rs#L168-L194)
uses [the mantissa fraction](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1326-L1339)
to choose a point across the whole finite interval. A fraction below
one half lands on the negative side. Widening retrieves the original
positive choice. A recorder saving only the callback value would lose it.

In the opposite direction, width 64 seed 2 records about 4.90 × 10⁻²⁹⁹.
Width 32 rejects that nonzero choice below its least positive subnormal.
The [width campaign](properties/reports/replay-width.json) checks both
examples, exceptional values and two independently edited float fields.
[Reproduction commands](properties/README.md#changing-float-width-on-replay)
cover the portable worker contract. Typed frontend conversions have
separate behavior, including [F50](#f50-java-narrows-a-nan-payload-in-the-typed-float-generator).

## F57. Platform rounding changed native Rust integer draws

**Fixed in Aufheben.** Use the [reduced integer-tails case](properties/reports/integer-tails-before.json)
with seed `11941615908667851908`, budget 31 and inclusive bounds
`[-2305843009213693952, -2251799813685248]`. Callback 30 produced these
values in both the integer choice and the draw.

| Path | Integer |
| --- | ---: |
| Python 0.6.1 over libhegel 0.53.8 | -427015873581530304 |
| Aufheben Go, Racket and corrected Rust | -427015873581530304 |
| Aufheben Rust with platform `f64::exp_m1` on Linux x86-64 | -427015873581530240 |

The inverse CDF converts a logarithmic tail back to a magnitude with
[libm::expm1](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/statistics.rs#L224).
One binary64 step at this magnitude spans 64 integers. Changing only
that function to pure Rust `libm` 0.2.16 cleared 10 mismatches in 2,054
historical inputs and two reductions. This happens before observation
or JSON encoding, unlike [F01](#f01-python-rounds-large-observed-arguments).

The [fresh campaign](properties/reports/rust-scalars.json) passed even
before the fix. Keep the [native regression](implementations/rust/tests/native.rs)
and [historical checks](implementations/rust/README.md) alongside fresh seeds.

## F58. Pair mutation changes which failures generation discovers

**Fixed in native Rust.** Generate two integers in 0..1, fail on sum ≥ 2,
use seed `5877597224025531635` and budget 11. Callback 10 draws `[1,0]`.
At callback 11 the oracle (libhegel 0.53.8), Racket and corrected Rust draw
`[1,1]` and fail. Rust previously drew `[0,0]` and exhausted the budget
without discovering the failure. See the [reduced generation witness](properties/reports/fixed-pair-before.json).

After ten valid cases the engine tries to duplicate one compatible span
over the other. A cached result skips the callback. Even choosing from a
singleton consumes randomness. The [native runner](implementations/rust/src/lib.rs)
now models this for matching nonnegative integer pairs. The [native regression](implementations/rust/tests/native.rs)
checks the transition and replays the resulting failure.

## F59. Repeating a successful shrink pass changes the next callback

**Fixed in native Rust.** Draw two integers in 0..5 and fail on sum ≥ 5.
With seed `5877597224025531540` and budget 8, libhegel 0.53.8 first
reduces `[5,5]` to `[3,3]`. At callback 15 it tries `[1,1]`. Native Rust
previously moved on to `[0,3]`. The duplicate-value pass must repeat on
the improved pair before moving on to individual values.

The [second shrink witness](properties/reports/fixed-pair-before.json)
uses seed `5877597224025531536` and budget 1. After sorting `[4,3]`
to `[3,4]`, callback 12 tries `[3,0]` and declines it. Native Rust had
already accepted `[1,4]` at that position. Rechecking zeros after the
swap restored the missing callback. [Rust](implementations/rust/src/shrink/pair.rs)
and [Racket](implementations/racket/shrink.rkt) now match both traces.

## F60. Fixed-size lists have no continuation choices

**Fixed in Racket, native Rust, native Python and Go.**
Use [seed 5877597224025530516](properties/reports/fixed-pair.json), budget
33, two integers in 0..31 and failure on sum ≥ 62. All paths find
`[31,31]`. At callback 23 libhegel 0.53.8 tries `[0,0]`, with two integer
choices. The native Python worker and Go previously tried a one-element list `[31]`
with Boolean continuation choices. Their old final blob was
`AXicY2VgYGBkZOBiBNLyCAYDAAOwAF8=`. The oracle, corrected Racket and
native Rust emit `AXicY2IAAi5GICEPpQACHABX`. The extra flags change
replay even when the final public values agree.

Racket initially stopped after 17 generation calls instead of completing
70 calls. Enabling the variable-list reducer also left 52 mismatches
across 512 programs. For example, with seed `5877597224025532267`,
budget 32, upper bound 10 and threshold 16, callback 26 tried `[5,10]`
instead of `[0,1]`. The two integers occupy adjacent tape positions.
Racket now tests compensating changes to the second integer immediately
after lowering the first. An unseen one-choice prefix interrupts the
callback before it returns a list. The [campaign procedure](properties/README.md#fixed-pair-sum)
covers both the trace and independent blob replay.

The [byte-boundary rerun](properties/reports/fixed-pair-bytes.json) also
matched Go and both Python adapters on 128 new programs. Their final
events and consumed bytes now agree with Racket and Rust across all
47 discovered failures. See [reproduction commands](properties/README.md#fixed-pair-replay).

## F61. A shorter failing callback can reproduce a longer choice tape

**Oracle correction.** Replay F60's `AXicY2IAAi5GICEPpQACHABX` with
a fixed list of **one** integer in 0..31 and fail on sum ≥ 31. Original
Python 0.6.1 over libhegel 0.53.8 fails on `[31]`. A callback failing
before drawing anything also reproduces. Asking for three integers or
raising the threshold to 63 on the original pair gives `DidNotReproduce`.

The [Rust core v1 replay loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L249-L276)
stops on an interesting result. It does not require the property to
consume every choice. Bytes after the encoded envelope and an unused
suffix of valid decoded choices are different cases. The original Python
recorder exposes callback values on replay but no choice observation.
Our workers return the portion consumed, which we check independently.

Our [mixed campaign](properties/mixed_campaign.py) had incorrectly demanded
rejection on shortening. [New controls](properties/pair_replay.py) check
shorter failures, missing draws, changed constraints and a passing result.
Racket, Go, Rust and both Python adapters now pass. The first tuple audit
also found overstrict suffix checks in C++, C#, F#, Java, Julia, Nim, Ruby
and TypeScript. See the [regression test](properties/test_pair_replay.py).

**Verified fix.** All 13 workers now accept valid failing prefixes on
[64 fresh integer tapes](properties/reports/prefix-integers.json). The
12 supporting richer tuples also passed [53 mixed tapes](properties/reports/prefix-mixed.json).
The [procedure](properties/README.md#replay-every-tuple-prefix)
tests each possible stopping position. Java validates the remaining
records even though it decodes lazily.

## F62. The v1 Boolean decoder accepts nonzero bytes other than one

**Fixed on all 13 worker paths.** Replay `AAEAAAABAg==` on a tuple containing
one Boolean with an unconditional failure. Original Python 0.6.1 over
libhegel 0.53.8 reports true, as it does for `AAEAAAAB/w==`. The value
bytes are 2 and 255. All 13 Aufheben workers initially rejected both. All accepted
the canonical `AAEAAAABAQ==` and returned true.

The [wire format](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L217-L226)
specifies 0 or 1. The [decoder](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L419-L425)
tests whether the byte is nonzero. This affects externally supplied blobs.
The [decoder campaign](properties/reports/v1-decoder.json) now covers all
256 input bytes in both envelopes and verifies canonical output. See [oracle controls](properties/test_pair_replay.py).

## F63. Raw replay stops decoding at the declared choice count

**Fixed on all 13 worker paths.** `AAEAAAABAQEA` declares one Boolean true,
followed by bytes for a Boolean false outside the declared list. Original
Python 0.6.1 over libhegel 0.53.8 reproduces a failure on true. All 13
workers initially rejected this input. Conversely, `AAIAAAABAf8B` declares two
choices with an unknown second tag. All workers and the core reject it,
even if the callback would have failed after the first choice.

[V1 blob decoding](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/blob.rs#L193-L203)
uses [deserialize_choices](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L382-L392),
which discards the end position. The adjacent exact decoder requires
full consumption. This differs from F61, where every record is declared
and decoded. [Regression inputs](properties/test_pair_replay.py) cover raw
payloads. The [decoder checks](properties/README.md#v1-decoder-boundaries)
also cover extra bytes inside a compressed body.

## F64. The first complete zlib stream determines replay

**Fixed on all 13 worker paths.** For an always-failing single Boolean,
`AXicY2RgYGBkAAAADgADeJxjZGBgYGQEAAAPAAQ=` contains two compressed
streams, false followed by true. Python 0.6.1 over libhegel 0.53.8 returns
false. Appending one zero byte instead, `AXicY2RgYGBkAAAADgADAA==`,
also yields false. Native Rust previously insisted on consuming every
compressed byte. C# and F# looked at the last four bytes of the input
to check the checksum, which can belong to a different stream.

The [reference decompressor](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/blob.rs#L193-L203)
returns the first complete stream. Each worker now checks that stream's
integrity and ignores subsequent bytes. Truncating the stream or changing
its checksum still fails. See the [648-case report](properties/reports/v1-decoder.json)
and [tests](properties/test_decoder_campaign.py).

## F65. Legacy integer width tags remain readable

**Fixed in the 13 native workers.** Use a tuple containing one integer in
−300..300 and an unconditional failure. With Python 0.6.1 over libhegel
0.53.8, `AAEAAAAAAP8=` gives −1 and `AAEAAAAABf8=` gives 255. Both
carry the byte FF. Native Go, Python, Rust and Racket rejected both.

The [integer reader](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L335-L371)
accepts signed tags 0–4 and unsigned tags 5–9 in increasing widths
from 8 to 128 bits. Current writers emit tag 10, so new recordings
alone miss this behavior. [Oracle controls](properties/test_decoder_campaign.py)
also verify rejection of tag 11. The [integer replay campaign](properties/reports/integer-decoder.json)
checks both ends of every width, both sides of its sign bit and short
records. All 13 workers now agree with the original Python binding over
Rust and return canonical tag 10 choices. The Boolean after each integer
also checks the read position.

## F66. Tag 10 accepts redundant sign bytes and empty zero

**Fixed in the 13 native workers.** Use the same property as F65.
`AAEAAAAACgIAAAABAA==` encodes 1 with a redundant zero byte.
The pinned core, native Python and Racket returned 1. Native Go and Rust
rejected it. For `AAEAAAAACgAAAAA=` the core returned 0, while all four
rejected the empty payload.

The [tag 10 branch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L361-L369)
reads exactly the declared bytes as a signed little-endian number without
checking minimality. The [oracle controls](properties/test_decoder_campaign.py)
cover both examples. The [campaign](properties/integer_decoder.py)
adds negative sign extension, a missing length byte and a truncated
payload. Each worker matched 396 accepted and 30 rejected tapes across
F65 and F66 with raw and compressed inputs.

## F67. Native Rust encoded zero with an empty payload

**Fixed before shipping the wider replay reader.** Replaying
`AAEAAAAACgAAAAA=` should produce `AAEAAAAACgEAAAAA`. For zero,
Dashu 0.6.2 returned an empty signed byte string. The pinned Rust writer
and the other 12 workers wrote one zero byte. Both forms decode to zero,
so comparing only draws would miss this. The native Rust writer now
emits one zero byte, checked by a [unit test](implementations/rust/src/blob.rs)
and the independent canonical payload comparison.

## F68. Native OCaml rounded a tail draw by 16

**Fixed in Aufheben.** The [reduced witness](properties/reports/ocaml-scalars-before.json)
uses seed `15600972722419324628`, budget 64 and inclusive bounds
`[-144115188075855872, -72057594037927936]`. On the 42nd callback the
original Python 0.6.1 over libhegel 0.53.8, native Rust and Racket drew
−99020430816561920. Native OCaml 5.3.0 initially drew −99020430816561904.
The raw choice also differed. This is a native port regression. The original
OCaml API cannot directly take this unsigned seed as a positive OCaml int.

The difference is one binary64 step at that magnitude. As in [F57](#f57-platform-rounding-changed-native-rust-integer-draws),
the platform exponential in the inverse CDF rounded differently from the
reference. Replacing that operation with the [portable reduction](implementations/ocaml/stream.ml)
cleared both occurrences in 96 tail programs. The reduced case took 297
attempts. All three native workers then matched the pinned core on those
96 inputs and the reduction. The [native test](implementations/ocaml/native.ml)
pins the affected callback. A [fresh run](properties/reports/ocaml-scalars.json)
matched all 96 additional tail cases.

## F69. A smaller failing neighbor was ignored during shrinking

**Fixed for single integer choices in all 14 workers.** The [reduced program](properties/reports/shifted-divisible.json)
draws 32762..32793, rejects nonmultiples of three, suppresses the filter
health check and fails on 32764..32769. Use seed `9573317098187249366`
and budget 8. Hegel reduced 19 occurrences in 128 inputs to this case
after 14,858 attempts.

The original Python 0.6.1 over libhegel 0.53.8 and the initial native
OCaml and Go implementations all encountered 32769 and then 32766.
At zero-based callback 51 the reference accepted 32766. Both native
paths marked the same failure ineligible and kept 32769. That changes
the replay payload from `AAEAAAAACgIAAAD+fw==` to `AAEAAAAACgMAAAABgAA=`.
The same category affected all 13 pre-OCaml worker paths on those 19 inputs.

The core's [mutation pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mutation.rs#L51-L99)
builds up to ten neighbors from a snapshot. Each candidate can improve
the live best. In this example the next two new draws are 32773 and
32774, still relative to 32769. Native code had treated this entire
pass as observation only. [Oracle test](properties/test_differential.py).

The [scheduler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/scheduling.rs#L157-L246)
moves successful passes first in stable order. A successful mutation
yields after one sweep. Bind deletion and individual minimization both
bisect the same scalar. Ordinarily their attempts hit the same cache,
but a mutation between them makes the second bisection observable.
See the [campaign results](CONFORMANCE.md#shifted-divisibility-and-ocaml-shrinking)
for verified ports and remaining work.

## F70. Two scalar bisections became visible after pass reordering

**Native scheduler bug discovered while fixing F69.** Take the
[recorded program](properties/reports/ocaml-shifted-divisible.json)
with seed `9573317098187249198` and budget 10. Set L = 36028797018963751.
Draw L..L+257, reject nonmultiples of 11 and fail on L+1..L+208.
Suppress the early filter health check.

The original Python observation stream over libhegel 0.53.8 identifies
the first bisection as `bind_deletion`. It accepts L+97. A later
`binary_search_integer_towards_zero` accepts L+9. On zero-based callback
48, `minimize_individual_choices` tries L+6. The intermediate native OCaml
reducer with a single bisection went straight to L+11. Both numbers are
rejected, so the final minimum alone hides the missing callback.

The [two passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L64-L194)
normally visit identical candidates. After one moves up the pass order,
a change in the intervening integer pass gives the second a new starting
point. The [observation regression](properties/test_differential.py)
checks the original pass names and final offsets 6, 11, 12, 5, 14.
All 14 native workers now match this order. The original Rust binding
also matches the original Python [callback sequence](baselines/README.md#shifted-failure-windows).
Native worker checks compare the callbacks and acceptance decisions,
without asserting that every worker exports the internal pass names.

Two more [reduced examples](properties/reports/shifted-divisible-order-before.json)
from the intermediate scheduler isolate the missing second bisection.
Both reject nonmultiples of three and suppress the early filter check.
Callback indices start at zero.

| Seed | Budget | Range | Failure window | Callback | Original Rust and Python | Intermediate OCaml |
| --- | ---: | --- | --- | ---: | --- | --- |
| 12928437715173962427 | 2 | 32702..32829 | 32731..32817 | 51 | Reject 32729 | Reject 32734 |
| 12928437715173962300 | 1 | 32609..32864 | 32650..32766 | 48 | Reject 32699 | Accept 32727 |

Hegel took 14,535 and 8,292 attempts to reduce the two categories.
All 14 native workers now reproduce the original histories, ending
at 32733 and 32652 respectively. The [post-fix report](properties/reports/ocaml-shifted-divisible-second.json)
uses the same 256 generated inputs.

## F71. Native Rust and OCaml stopped at a balanced pair

**Fixed in Aufheben.** Use seed 4840416558516898675, budget 1, zero to
two integers from 0…7 and fail at sum ≥ 8. Both native ports at
`aa4364a` stopped at `[4,4]`. The pinned Python 0.6.1 and original Rust
0.54.8 on core 0.53.8 accept `[2,6]` on callback 30 and finish at
`[1,7]`. The seed exceeds the original OCaml machine range.

A second [reduced witness](properties/reports/rust-multi-before.json)
uses seed 16876471439365264537, budget 1, maximum 127 and threshold 128.
The earlier native ports returned `[19,109]`. Python, original Rust and
original OCaml 0.28.3 all reached `[1,127]`. The signed seed with the
same bits fits OCaml. Both examples use a variable list capped at two,
so the tape includes continuation flags even at the final minimum.

The first implementation tried transferring the whole left value to
the right. That exceeds the element bound whenever the sum requires
both slots. The [core redistribution pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L363-L413)
bisects the transfer. Both native reducers now try partial transfers,
joint reductions and increases to nearby choices. Even unsuccessful
prefix attempts matter. For threshold 4 and bound 2 the minimum stayed
`[2,2]`, but the old ports omitted a passing `[0]` attempt.

[Reproduction and controls](properties/README.md#multi-element-sums)
include fresh pair, triple and four-element thresholds. Both native test
suites assert the two minima above and replay their failure blobs.

## F72. Shrinking dropped the forced continuation marker

**Native Python engine, fixed.** Seed 7774064195582126077, budget 1,
one to two integers in 0…1, failure at sum ≥ 1. On callback 7 the
[old worker](properties/reports/nonempty-before.json) and the pinned
Python 0.6.1 recorder on core 0.53.8 both drew `[0]`. Only the recorder
marked the leading true flag as forced. All 16 initial programs exposed
the same discrepancy. The old shrinker reconstructed every true flag as
optional. It could also propose lists below the declared minimum.

A [second reduction](properties/reports/nonempty-duplicates-before.json)
with seed 7774070607822058085, budget 1, length 1…3, values 0…3 and
threshold 3 exposed a pass ordering error. The intermediate native
implementation tried `[1]` on callback 11. The reference tried `[0,0,0]`.
A forced first flag prevents a simultaneous replacement of all true flags.
The duplicate integer reduction still runs before the whole-list trivial
candidate. Tracking forced positions and separating these two proposals
restored both histories. The [original binding comparison](baselines/reports/minimum.json)
checks draws and verdicts. The full node evidence comes from the recorder.

## F73. A forced choice invalidates the entire replacement

**Native Racket reducer, fixed.** With seed 728035019723207003, budget
1, length 2…4, integers 0…5 and failure at sum ≥ 5, callback 49 was
`[0,2,2]` in an intermediate Racket implementation. The Python recorder
on core 0.53.8 tried `[1,0]`. Four of 192 programs differed in this
[initial two-element campaign](properties/reports/min-two-before.json).

The [zeroing pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L121-L144)
advances a whole block even when the
[replacement](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mod.rs#L640-L659)
is refused for touching a forced choice. Our old code applied the rest of
the block. This differs from replay after a cut, where a required flag can
consume the last available slot and interrupt the draw. The updated workers
also track interrupted paths. A known longer path predicts a strict prefix,
while identical exhausted attempts can recur. See the
[rechecks](properties/README.md#required-list-elements) and
[fresh histories](properties/reports/min-two-fresh.json).

## F74. List extension ran past the shrink probe budget

**Aufheben reducer error.** The [first Racket campaign](properties/reports/sum-continuation-before.json)
found 40 differences in 96 histories. The reduced program uses seed
12133076547877604449, budget 1, length 1…10, elements 0…1 and failure
at sum ≥ 1. By callback 19 the best list is `[1]`. At callback 20 the
old Racket worker returned ten ones. The pinned Python 0.6.1 recorder
on core 0.53.8 reported an interruption with no completed draw.

The [Rust pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/index_passes.rs#L262-L273)
changes the stop flag to true, then adds at most
[16 choices](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/index_passes.rs#L21-L24)
to the current tape. With one integer and one continuation per extra
element, the eighth continuation occupies the final slot. The same
seed shows both outcomes when only the maximum changes.

| Maximum | Choices at callback 20 | Final flag | Result |
| ---: | ---: | --- | --- |
| 9 | 19 | forced false | nine ones, failure |
| 10 | 19 | unforced true | interrupted before the tenth integer |

Both traces next try `[1,0]` and finish at `[1]`. Comparing only the final
blob would miss the bug. The [oracle test](properties/test_differential.py)
and self-hosted checks in [Racket](implementations/racket/properties.rkt)
and [Python](implementations/python/test_engine.py) cover this boundary.
The [binding comparison](baselines/reports/continuation.json) checks
callback draws and verdicts on the generated programs. Exact node counts
come from the recorder. See the [recheck instructions](properties/README.md#list-extension-budget).

## F75 Clojure replay can start at the correct value by chance

**Original binding bug, second witness for [F02](#f02-clojure-ignores-reproduce-failure).**
Draw from 2147483647…2147483649 and fail only at 2147483648. Use seed
17816704553623318382, budget 1 and blob `AAEAAAAACgUAAAAAAACAAA==`.

| Path | First draw | Replay callbacks |
| --- | ---: | ---: |
| Original Rust 0.54.8, core 0.53.8 | 2147483648 | 1 |
| Original Clojure 6da98b8c, core 0.51.0 | 2147483648 | 18 |
| Native Clojure | 2147483648 | 1 |

The first draw already fails. This masks the missing setting if a test
compares only the first value or the minimum. In the [boundary battery](baselines/reports/int32.json),
all 143 original Clojure replays repeated their entire seeded search.
Two agreed with Rust through the first callback. The other 141 differed
immediately. The original Rust replay matched the oracle in all 143 cases.
The separate empty draw on callback eight of this seeded example falls
under [F14](#f14-successful-blob-replay-can-hide-different-seeded-searches).

Run `python int32.py` from `baselines/` after preparing Rust and Clojure.
The [native settings tests](implementations/clojure/test/aufheben/properties.clj)
also cover the [F03 keyword](#f03-clojure-rejects-documented-health-check-keywords)
and the difference between stopping at 50 and 459 rejected attempts.

## F76 Native Clojure skipped the upper half of a shrink interval

**Fixed during development.** With seed 2416530330386448247 and budget 31,
draw from 0…256 and fail at 256. The [fixture](fixtures/oracle/unsigned-threshold.json)
and original Rust with core 0.53.8 try 192 after 64. The first Clojure
implementation went straight to 253. Both finished at 256 with blob
`AAEAAAAACgIAAAAAAQ==`.

When the midpoint 128 passed, the search revisited smaller cached values.
A search over reduction distances increases the distance on success.
Bisection over candidate values instead lowers the upper bound on success.
Reversing the predicate for the latter restores the probes at 192, 224,
240, 248 and 252. The [probe-order test](implementations/clojure/test/aufheben/properties.clj)
checks all 22 attempts, including the final neighbor probes. The
[original Rust comparison](baselines/int32.py) includes this case alongside
the 160 generated windows.

## F77 Fixed pair confirmations expose choices on three native paths

**Fixed in native Ruby, C# and F#.** Use seed 4662251092761699030,
budget 1, two integers in 0…1 and failure on sum ≥ 1. Generation draws
`[1,0]`. Callback two repeats it to confirm the failure. The pinned
Python oracle has `phase: "unreported"` and `choice_nodes: null`.
Native Clojure, Rust and Racket agree. Ruby and both .NET paths previously exposed
two integer nodes here. This describes portable observation behavior.
The [original Rust comparison](baselines/reports/vectors.json) checks
draws and verdicts only.

On this [campaign](properties/reports/clojure-vectors.json), all 119
failing pairs first diverged at confirmation on those three paths.
Julia and Nim first diverged at shrinking. On the example, callback
seven tried `[0,0]` and their first node was a continuation flag where the
oracle has an integer. This is [F60](#f60-fixed-size-lists-have-no-continuation-choices).
C++, Java and TypeScript rejected all 288 sum programs as unsupported.

The comparison stops at the first differing field per program. Hiding
confirmation nodes alone cannot establish shrink compatibility. The
[final recheck](properties/README.md#fixed-pair-worker-rechecks)
matched all 384 programs across 15 paths. Each worker also passed 357
prefix reproductions and 357 negative controls on the 119 failures.

## F78 The C++ worker reconstructed the wrong blob after a correct shrink

**Fixed in the native C++ adapter.** Repeat the [F77 example](#f77-fixed-pair-confirmations-expose-choices-on-three-native-paths).
The corrected reducer reached `[0,1]` with the same callback history as
the pinned Python oracle, native Rust and Clojure. The C++ worker still
returned a different blob.

| Source | Blob | Decoded tape |
| --- | --- | --- |
| Oracle and corrected C++ | `AXicY2IAAi5GBjjFCAABBgAa` | `[0,1]` |
| Initial C++ adapter | `AXicY2VgYGBkZOBiZEBiAGkAAeIAIg==` | `[true,0,true,1,false]` |

The adapter added variable-length list flags when rebuilding the result
from public values. Replaying a supplied oracle blob already worked.
The defect affected all 955 failing entries among 1,600 generated vector
cases and three reductions, including overlapping historical reports.
The [worker](implementations/cpp/check.cpp) now saves the consumed choices
from the failing callback directly. The [C++ test](implementations/cpp/test.sh)
checks the emitted blob and the [replay checks](properties/README.md#fixed-pair-worker-rechecks)
verify the consumed prefix separately.

## F79 The first difference at the BEAM integer boundary occurs after generation

**Cross-version observation.** At seed 7337355583677352384 and budget 1
let `b = -2^59`. Draw in `b-1…b+2` and fail on `b…b+1`.
All four original bindings first draw `b+1`. The [oracle regression](properties/test_differential.py)
checks the five confirmations and the three probes. The one at `b` also
fails but moves farther from zero, so the minimum stays `b+1`.

| Original binding | First mismatch against the oracle | Explicit replay of `AAEAAAAACggAAAABAAAAAAAA+A==` |
| --- | --- | --- |
| Rust 0.53.8 | None | `b+1` once |
| Erlang and Odin 0.43.7 | Callback 3 draws `b+2` while the oracle confirms `b+1` | `b+1` once |
| Elixir 0.44.1 | Callback 8 has no draw while the oracle tries `b` | `b+1` twice |

Versions in the table refer to the core. In the [96-case comparison](baselines/reports/tagged.json)
Erlang and Odin agree on all 96 histories and 89 replays. Their agreement
across runtimes points to a version difference in the search or the
callbacks the frontend sees. This example gives no evidence of an integer
conversion error. All 89 Elixir replays repeat the exact final event,
consistent with [F11](#f11-elixir-and-semantical-swift-confirm-explicit-replay-twice).
The native Elixir API preserves the extra confirmation. The portable
worker checks one replay independently.

Run `python tagged.py` from `baselines/` with the four bindings prepared.
[Recheck the same windows](properties/README.md#beam-integer-windows)
against the native engines.

## F80 Nine empty callbacks on a two-value integer range

**Cross-version observation.** With seed 0 and budget 2, draw an integer
in `-129…-128` and fail only on `-128`. The first value needs two signed
bytes and the second needs one. The [reduced example](baselines/reports/byte-window.json)
shows the completed draws in callback order. An empty callback means the
property was entered but no draw returned to the adapter.

| Original binding and core | Seeded run | Explicit replay of `AAEAAAAACgEAAACA` |
| --- | --- | --- |
| Rust 0.53.8 | Six × −128, −129, −128 | −128 once |
| Erlang and Odin 0.43.7 | Two × −128, nine empty callbacks, −129, −128 | −128 once |
| Elixir 0.44.1 | Six × −128, nine empty callbacks, −129, two × −128 | −128 twice |

Across [192 programs](properties/reports/byte-window.json), Rust matched
all runs. The other three originals matched the 82 passing runs. Erlang
and Odin agreed on all 192 histories and matched Rust on all 110 explicit
replays. Elixir repeated the exact final event twice in each replay.
The nine empty callbacks survive reduction to adjacent values. The
shared behavior across runtimes and successful replay suggest a difference
in search or callback exposure. Identifying the cause requires tracing
the older cores at the interrupted draw. This comparison alone does not
establish a serialization defect.

Run `python tagged.py --byte-window` from baselines/ with the four original
bindings prepared. The [native recheck](properties/README.md#signed-byte-windows)
targets the pinned 0.53.8 search.

## F81 A zero probe can become the minimum without an accepted callback

**Fixed across 17 existing native worker paths.** Draw an integer in
`0…2` with seed 1 and budget 1. Fail on 0 or 1. The pinned Rust core
0.53.8 draws 1, confirms it five times, tries 0 and 2, and reports 0.
Both shrink observations have `accepted=false`. All 17 native paths
initially marked 0 accepted. The [initial Erlang campaign](properties/reports/bounded-integral-before.json)
found three examples and reduced one. The [regression](properties/test_differential.py)
also checks the boundary on `0…12`. With seed 0 the initial 10 triggers
the preliminary pass. With seed 4 the initial 11 skips it, so the same
failing zero is marked accepted.

Rust's [coarse pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/coarse.rs#L40)
treats an unforced integer with minimum 0 and value at most 10 as a
possible branch selector. It tests the shape after setting the choice to
zero. The [observer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/observability/shrinking.rs#L95)
attributes acceptance to a specific invocation and candidate. A later
pass can adopt the cached result without emitting another callback.
The scalar engines now separate that observation from the decision to
keep zero. Multi-choice shape changes require additional testing.

The [unmodified Rust and Haskell comparison](baselines/reports/bounded.json)
measures completed draws, verdicts and status. Rust matched 193 histories.
Haskell with core 0.48.0 matched the 54 passing histories. On the seed 1
example it inserts nine empty callbacks after 0 and nine after 2, similar
to [F80](#f80-nine-empty-callbacks-on-a-two-value-integer-range). Both
replayed all 139 blobs exactly. Those adapters cannot establish acceptance
metadata. Run `python bounded.py` from baselines/ with both originals prepared.

## F82 Haskell serialized probability endpoints as integer tokens

**Fixed in the native worker.** With seed 7652108164471356125 and budget
1, draw a weighted boolean with probability 0. Both the Rust oracle and
Haskell drew false and marked the choice forced. Rust reported `p: 0.0`.
The initial Haskell adapter emitted `p: 0`. Decoding an Aeson Value for
the offline comparison hid the lexical distinction. The Python driver
compares the numeric types on the wire and caught 27 differences in the
[first campaign](properties/reports/haskell-scalars-before.json).
The [worker](implementations/haskell/test/Main.hs) now encodes probability
fields as Double even when integral. The seeded draw algorithm was unchanged.

## F83 Haskell rounded an already integral tail sample a second time

**Fixed in the native sampler.** Draw in
`[-144115188075855872, -2251799813685248]` with seed 5988766288984018548
and budget 8. On callback 8 Rust drew −7289662261634493 and the initial
Haskell engine drew −7289662261634494. At this magnitude the spacing
between consecutive doubles is one. Subtracting 0.5 before truncating
rounded the exact odd integer to the adjacent even integer. The sampler
now splits the integral and fractional parts before deciding whether
to round away from zero. The [first report](properties/reports/haskell-scalars-before.json)
contains 17 tail differences. [Native tests](implementations/haskell/test/Spec.hs)
retain the reduced case and the distinct F84 example.

## F84 The platform exponential shifted a wide Haskell integer by eight

**Fixed in the native sampler.** Seed 14876075230990966752 and budget 8
with bounds `[-4611686018427387904, -9007199254740992]` gave
−53823880805467624 in Rust and −53823880805467632 in Haskell on
callback 7. This survived the rounding fix in F83 and a direct call
to the system expm1. One binary64 step here spans eight integers.
The [second campaign](properties/reports/haskell-scalars-second.json)
reduced the case. As in [F57](#f57-platform-rounding-changed-native-rust-integer-draws),
the exponential implementation matters. Adopting the SunPro positive
tail calculation used by Aufheben Python cleared both campaigns' 192
integer-tail cases and their two reduced examples.

## F85 A reflected interval exposed a missing individual shrink probe

**Fixed in the native scalar engines.** At seed 52 and budget 1 draw in
`-170…-1`, require a multiple of five, and fail on `-170…-26`.
The initial draw is −170. Rust 0.53.8 tries −35, −34, −3 in that
order. The previous scalar schedule tried −3 immediately after −35.
Both still found −30 and emitted `AAEAAAAACgEAAADi`.

The [third Haskell campaign](properties/reports/haskell-scalars-third.json)
first found this near −2^53. Hegel's five-minute limit stopped reduction
after 8,779 attempts. The saved reduction differs at zero-based callback
74, where Rust tries −32759 and Haskell tried −32696. The seed 52 case
above independently isolates the same transition with smaller values.

A productive mutation moves ahead of individual minimization on the next
sweep. When bisection stalls, [the Rust pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L180)
also inspects the neighbor toward the simplest value for a change in
shape. Earlier passes usually already cached that neighbor. Treating
the individual pass as a second bisection loses this callback when the
order changes. The scalar implementations now inspect the neighbor
without immediately adopting it. The [oracle test](properties/test_differential.py)
checks the three pass names. [Racket](implementations/racket/properties.rkt)
and [Haskell](implementations/haskell/test/Spec.hs) check the same order.
General shape-changing tapes remain open.

## F86 Odin narrowed large integral samples during conversion

**Fixed in the native Odin sampler.** Draw `2^63…2^63+2^48` at seed
2997623593404310832 with budget 1. Rust 0.53.8 draws 9223642459002996736.
Odin returned the lower bound 9223372036854775808. The [initial campaign](properties/reports/odin-scalars-before.json)
found eight unsigned mismatches and reduced this case in 2,852 attempts.

The sampled binary64 value was correct. On Linux x86-64 with Odin
dev-2026-08-nightly 902106f, pass `9223621156740270080.0` as a runtime
`f64` argument to `proc(x: f64) -> i128 { return i128(x) }`.
The result was −9223372036854775808. The corresponding `u128` conversion
returned 9223621156740270080. The compiler runtime's
[conversion helpers](https://github.com/odin-lang/Odin/blob/902106f/base/runtime/internal_i128.odin#L95-L107)
use 64-bit intermediates. Clamping the negative result to the positive
interval concealed the overflow. The [sampler](implementations/odin/hegel/stream.odin)
now reconstructs large integral magnitudes from the binary64 significand
and exponent before applying the sign. The [new campaign](properties/reports/odin-scalars.json)
exercises unsigned draws and both signs up to the signed 128-bit limits.
This finding concerns our native port and toolchain.

## F87 OCaml rejected wide intervals before sampling

**Fixed in native OCaml.** Use seed 10077959795979912286, budget 31,
and `−2^127…−2^126−1`. Rust 0.53.8 starts at the upper bound and next
draws −96082847625226747254560893484490817536. Odin matched. OCaml
reported `range wider than 64 bits` on the second callback, after
the deterministic initial draw. The [wide-tail family](properties/reports/odin-scalars.json)
hit this guard 27 times in 96 programs.

The sampler already multiplies a 128-bit random index by a Zarith range
size. A separate guard enforced the original 64-bit scope. It now checks
signed 128-bit endpoints. The [native test](implementations/ocaml/native.ml)
checks three exact values. All 96 histories then matched across the
[eight peers](properties/README.md#wide-integer-tails) and Odin.
General unbounded generation still requires a separate sampling path.

## F88 Odin applied the outer tuple parameters to each field

**Fixed in the Aufheben worker.** Use seed 491549505725819783 and
budget 1. Draw two integers from 0…1, mapping the first to `0*x` and
the second to `0*x+1`. Rust 0.53.8, Racket and the Swift workers
return `[0,1]`. The Odin worker returned `[0,0]`. The [first campaign](properties/reports/odin-affine-before.json)
found 63 wrong histories in 64 programs. This reduced example removes
all dependence on which integers were sampled.

The mapping callback looked up scale and offset on the containing tuple.
Both keys were absent and the numeric accessor supplied zero. The
[adapter](implementations/odin/check/main.odin) now binds the current
field for the duration of its draw. Repeating the same inputs removed
the mapping errors and exposed a distinct difference in generation.

## F89 Equal mapped values concealed different integer choices

**Fixed for homogeneous scalar spans in Swift and Odin.** Keep F88's
seed, map both integers to `0*x`, and raise the budget to 11. On callback
11 all implementations returned `[0,0]`. The [second campaign](properties/reports/odin-affine-mapped.json)
found that Rust's first choice was 1 while Odin's was 0. This was one
of 22 different histories in 64 after fixing F88.

A [fixture](fixtures/composition.json) also caught this in the first Swift
engine. At seed 6672676797920625857, draw two integers in −9…9 and
map them to `4*x+2` and `3*x+7`. On callback 11 Rust draws −6 twice
and returns `[-22,-11]`. Swift initially drew 6 and 7 and returned
`[26,28]`. As in [F58](#f58-pair-mutation-changes-which-failures-generation-discovers),
mutation copies compatible spans after ten valid cases. Candidate
selection advances the parent stream even if a cached tape suppresses
the callback. Each map still runs on its own field.

The [Swift](implementations/swift/Tests/EngineTests/Engine.swift) and
[Odin](implementations/odin/tests/native_test.odin) tests preserve the
visible example. The [seven-worker check](properties/README.md#mapped-tuple-mutation)
also covers both minimized examples. Heterogeneous groups, nested spans
and general structure-changing mutations remain open.

## F90 The original Lean binding and its Rust core agree across the signed 128-bit boundary

Draw once from `[2^127 - 1, 2^127]` with seed 0. Alok Singh's
[original Lean frontend](implementations/PORTS.md) and a direct call to
Rust 0.43.1 both pick the lower endpoint. The 0.53.8 oracle and native Lean
pick the upper endpoint. Changing the seed to 4726720857829179283 and failing
at the upper endpoint makes the original fail and the oracle pass.

The [baseline report](baselines/reports/lean-seam.json) records 185 different
draw histories in 192 generation programs. In a separate 128-program failure
search, seven outcomes changed. Original Lean still replayed all 125 oracle
failures. Seeded discovery and explicit reproduction measure different things.

The [direct control](baselines/workers/lean_seam.c) calls
`hegel_generate_integer_big` with 17-byte signed bounds and reads only the
returned integer bytes. Lean uses variable-width bounds and reads the
sign-filled buffer. The control agreed with Lean on 3,371 callbacks across
the generation programs and seed-zero probe. This isolates a core version
difference for those histories. The controls do not locate the first
upstream change or establish why each individual failure search differed.

## F91 Scalar failures could run but could not replay through three workers

Send this line to the JSON worker, using the first F90 program with a threshold.

```json
{"op":"replay","program":{"kind":"integer","lo":["integer","170141183460469231731687303715884105727"],"hi":["integer","170141183460469231731687303715884105728"],"fail_at":["integer","170141183460469231731687303715884105728"]},"blob":"AXicY2QAAi5BBgzQwAAAA3cAnQ=="}
```

The 0.53.8 oracle, native Lean, Haskell, Elixir, Erlang and Clojure
reconstructed the upper endpoint and failed. Native Racket and both native
Python workers rejected all 125 [wide failures](properties/reports/lean-wide-failures.json)
at dispatch with `expected tuple or list`. Their corpus verifiers already
had scalar replay support.

The workers now admit scalar integer and affine programs. The new
[replay check](properties/recheck.py) sends each failure independently and
checks the final event and decompressed choice bytes. All eight workers
matched on 608 programs and 334 replays each. A changed verdict or tape
fails the check even if the other one matches.

## F92 A mutation can demand more choices than its source consumed

Draw n in 0..2 and then n integers in 0..2. At seed 4 and budget 11,
Rust 0.53.8, Racket and both native Python paths end with `[1,2]`, then
`[2,2,1]`. Copying 2 over the count leaves a prefix of two values.
The third value comes from the new callback's random stream.

Native Lean stopped with an overrun, Swift raised `invalidTape` and Odin
reported an interrupted callback with two nodes and empty draws while
the run passed. The [initial campaign](properties/reports/lean-counted-before.json)
found 40 errors in 128 Lean runs. Reduction kept the same behavior at
seed 15460622701009622362 and budget 12. The shorter seed-4 case is in
the native tests. These engines now extend generated prefixes and still
reject an incomplete explicit tape. The [fresh campaign](properties/reports/lean-counted.json)
adds 192 programs.

## F93 A copied count can invalidate an existing element

The original Lean `reverseTwice` property intermittently failed on the
native engine before it could check the list. Reproduce the generator by
drawing n in 0..30 followed by n integers in 0..floor(30/max(1,n)).
At seed 64, budget 11, the tenth callback draws `[1,28]`. The next
starts with `[28,1,0]` on Rust 0.53.8. Once the count becomes 28,
the copied element 28 is outside 0..1. Merely extending a short prefix
as in F92 still leaves the invalid element.

The native Lean generator now repairs the out-of-range mutation before
drawing the remaining suffix. The tested zero-based positive-width ranges
use 1 for that element. Explicit Lean replay still overruns on the same
invalid value. Native Racket and Python agree on the
[192 sized programs](properties/reports/lean-sized.json). General bounds,
arbitrary span labels and switches between choice types need separate checks.

## F94 Nine more workers rejected independent scalar replay

The [Lean scalar report](properties/reports/lean-scalars.json) includes
this failure from the bounded-integral family.

```json
{"op":"replay","program":{"kind":"integer","lo":2147483645,"hi":2147483647,"fail_at":2147483647,"fail_through":2147483647},"blob":"AAEAAAAACgQAAAD///9/"}
```

Rust 0.53.8 reconstructs 2147483647 and fails. The 23 native worker
paths matched the 192 generation histories from bounded-integral and
shifted-divisible. Adding independent replay exposed 147 dispatch errors
per worker in Nim, C++, Julia, Go, TypeScript, Ruby, C#, F# and Java.
The other 14 paths matched. The failing workers restricted the operation
to lists and tuples even where the corpus verifier handled integer blobs.
This is a protocol coverage gap. Generation with the same seed cannot
test the separate path that reads a caller-provided failure.

The nine adapters now route integer and affine requests through the native
replay path and apply the predicate. Adding mapped-window to the original
two families gave 288 generated runs, 209 independent replays and 209
changed-predicate controls per worker. All 23 paths matched. The
[control](properties/README.md#checking-whether-a-failure-still-applies)
changes the failure interval to exclude the recorded output. It accepts
a rejection or a passing event, so it cannot classify the rejection reason.

## F95 A valid unused clone record prevented scalar replay

Send the following line to a worker. The blob declares an integer zero
and an empty clone (a nested list of choices, tag 5).

```json
{"op":"replay","program":{"kind":"integer","lo":0,"hi":0,"fail_at":0},"blob":"AAIAAAAACgEAAAAABQAAAAA="}
```

Python with Rust 0.53.8 draws zero and fails. The worker should return
only the consumed integer, encoded as `AAEAAAAACgEAAAAA`. All 23 native
paths initially rejected a suffix containing a clone of the same integer
(`AAIAAAAACgEAAAAABQEAAAAACgEAAAAA`) in both raw and compressed form.
The example above reduces the clone to zero children.

The [Rust decoder](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L394-L478)
validates every declared child recursively before the property runs.
F61 permits the callback to consume a shorter prefix. Both rules apply.
The [new probes](properties/scalar_replay.py) show that depth 100 is valid,
101 and truncated children are decoding errors, and a clone presented
in place of the requested integer is a reproduction mismatch.

All 23 worker paths now validate the nested integer suffixes and return
the consumed prefix. The checks cover decoding and scalar replay. They
leave generating clones, executing cloned callbacks, shrinking across
clones and nested choices outside each port's type support open.

## F96 Erlang crashed while reporting a malformed integer

Send these two lines to the same native Erlang worker.

```json
{"op":"replay","program":{"kind":"integer","lo":0,"hi":0,"fail_at":0},"blob":"AAEAAAAACgIAAAD8"}
{"op":"replay","program":{"kind":"integer","lo":0,"hi":0,"fail_at":0},"blob":"AAEAAAAACgEAAAAA"}
```

The first tape promises two integer bytes but supplies only `fc`.
Rust 0.53.8 raises InvalidArgument. Python and Racket workers return
an error and continue. The Erlang worker on OTP 28.5.0.9 exited with
`invalid_byte,252` before the second request. The first witness had an
affine program and a truncated nested record. A single truncated integer
was enough to reproduce it.

The decoder rejected the malformed input. Formatting the unmatched
binary as a Latin-1 byte string passed invalid UTF-8 to the JSON writer.
The [worker](implementations/erlang/test/aufheben_check.erl) now encodes
the formatted diagnostic as Unicode. It returns an error, then correctly
replays zero. The [regression](properties/test_scalar_replay.py) pins the
truncated input and the campaign sends further requests on the same stream.

## F97 A parent mutation changes the next draw even with a cloned child

Create child 1, draw two root integers and one child integer, each in
0..1. Use seed 1363375060803595729 and budget 11. The tenth callback
returns `[0,0,1]`. The eleventh returns `[1,0,0]` on Rust 0.53.8
and initially returned `[0,0,0]` on Racket.

The two identical root draws still form a mutation group. The attempted
copies hit the execution cache but selecting their positions and donors
advances the campaign RNG. Ignoring those attempts changes the next
case's seed. Only the parent's own spans enter this mutation pass.
Within a case, cloning spawns a child RNG while retaining the shared
generation weights. A child's draw order is local to that stream.

The [initial report](properties/reports/clone-before.json) reduced this
witness in 1,413 attempts. Racket now accounts for the cached attempts.
Both native Python paths and Racket match the fresh
[clone campaign](properties/reports/clone-streams.json). The
[original Python control](baselines/reports/python-clones.json) also
checks the creation order against two thread submission orders.

## F98 Short nested failure tapes exposed another compression difference

Use seed 12764089880126794214, budget 1 and bounds 0..1. Clone the root,
draw from the root, clone the root again, then draw from the first child.
Fail if the sum is at least zero. Both draws are zero. The second child
has no draws. The callback fails even with shrinking disabled.

| Encoder | Result |
|---|---|
| Rust 0.53.8 and Python zlib on this example | `AXicY2ZgYGBlBBIMXGASSrGCCAACVQAl` |
| Initial Racket encoder | `AXicY2ZgYGBlBBIMXGASSrGC2AACVQAl` |

The decompressed bytes are identical. As in F33, a valid encoder can
choose different matches. After fixing F97, Racket still differed on 22
blob strings in the original and reduced inputs. Python zlib differed on
21. The checker retained string equality throughout.

The [Racket](implementations/racket/short-deflate.rkt) and
[Python](implementations/python/hegel/short_deflate.py) encoders now follow
the short-block decisions of miniz_oxide 0.8.9, including dynamic Huffman
blocks starting at 48 bytes. They match the tested strings. Inputs longer
than 128 bytes and exceptional code-length tables fall back to the host
compressor, so arbitrary failure strings may still differ.

## F99 Deleting a cloned integer repeats interrupted callbacks

Create one child, draw a child integer in 0..100, and fail at 4.
Use seed 1 and budget 20. The Rust 0.53.8 generation-only run takes
seven callbacks and returns 97 with `AAEAAAAFAQAAAAAKAQAAAGE=`.
Enabling shrinking gives 59 callbacks and returns 4 with
`AAEAAAAFAQAAAAAKAQAAAAQ=`.

The original Racket and native Python generation paths stopped at 97.
With shrinking enabled, both now agree with Rust on all 59 callbacks,
including 38 interruptions and the accepted sequence 33, 16, 8, 4.
Adding another clone before the draw gives 118 callbacks including 96
interruptions. The [frozen examples](properties/fixtures/clone-shrink.json)
and [oracle test](properties/test_clone_streams.py) pin both depths.

Rust shrinks the child independently and replays each edit through its
parent. Removing the sole choice exhausts the child. One node deletion
and eight chunk widths can therefore produce nine identical callbacks.
Completed candidates are cached. Interrupted attempts remain observable
on subsequent sweeps. Trying to draw the missing integer opens two spans
of length zero. Trying to create a missing clone opens neither.

The [threshold](properties/reports/clone-shrink.json) and
[window](properties/reports/clone-window.json) campaigns cover one
bounded integer at the end of a chain. F100 extends this to two separate children. Draws interleaved with
parent choices still need a separate comparison.

## F100 Sibling shrinking follows creation order

Create two children A and B before drawing. Draw one integer in 0..100
from each and fail when the sum reaches 4. Use seed 1 and budget 1.
The [paired examples](properties/fixtures/clone-shrink.json) change only
the order of the two draws.

| Draw order | Generation | Accepted edits in callback order | Final callback |
|---|---|---|---|
| A then B | 97, 14 | (0, 14), (0, 6), (0, 4) | 0, 4 |
| B then A | 14, 97 | (14, 0), (6, 0), (4, 0) | 4, 0 |

Rust 0.53.8 produces the same failure blob in both cases,
`AXicY2JgYGBlBBIMXGASic0CAAI0ACk=`. Each run takes 111 callbacks,
including 80 interruptions. The native Python frontend previously
stopped after confirming the original failure. The standalone Python
and Racket reducers only supported a chain. All three now reproduce the
complete trace for these examples. This was a port gap.

The parent records clones in creation order and reduces A before B.
A callback that reaches an empty A immediately produces no draws.
Visiting B first can expose its value before A interrupts the callback.
The [regression test](properties/test_clone_streams.py) checks both
partial observations. Caching complete pairs preserves the effects of
changing either sibling. Caching just a child value would hide attempts
made after its sibling changed.

The [threshold](properties/reports/clone-siblings.json) and
[signed window](properties/reports/clone-sibling-window.json) campaigns
exercise both orders. F101 covers two draws within one child.

## F101 A discarded attempt at lowering both child values

Create a child, draw two integers from 0..4 in it, and fail if their
sum reaches 5. Use seed `14427431692393976013` with budget 8. Hegel
reduced the original upper bound of 29 and threshold of 31 to this
example in the [first campaign](properties/reports/clone-pair-before.json).
Six of 384 generated cases exposed the same discrepancy.

The first failure is `[3, 2]`. Rust 0.53.8 reorders it to `[2, 3]`.
At zero-based callback 31 Rust tests `[1, 2]`, which passes, so the edit
is rejected. The first native Python frontend run went straight to
`[1, 4]` and accepted it. That is also Rust's final counterexample.
Comparing only the blob or the final result misses this bug.

Reordering changed both positions. After bisection Rust tries lowering
the changed integers by a common offset before shifting the sum to the
right. Both native reducers now run that pass in the child. The
[regression](properties/test_clone_streams.py) pins the rejected and
accepted events, and the [new campaign](properties/reports/clone-pairs.json)
includes deeper chains.

Deletion also has an observable effect. With seed 1, budget 1, bounds
0..10 and threshold 4 the first pair is `[10, 6]`. Deleting the first
choice lets the property draw 6, then interrupts its second draw. The
[frozen trace](properties/fixtures/clone-shrink.json) records two spans
covering 0..1 and two empty spans at position 1. F102 covers signed bounds.

## F102 Signed child pairs shrink in order of magnitude

Create one clone and draw two integers from −3 through 3 in it. Fail
when their sum is at most −4. Use seed 68 and budget 1. All paths
initially draw `[-3, -1]`. Compare the [frozen trace](properties/fixtures/clone-shrink.json)
with the previous native code at `cb8f4d1`.

| Path | Callbacks | Result |
|---|---:|---|
| Rust 0.53.8 through Python 0.6.1 | 78 | `[-1, -3]` |
| Previous native Python frontend | 6 | `[-3, -1]` after confirmation |
| Previous standalone Python and Racket workers | No completed trace | Unsupported clone shrink schedule |
| Updated frontend and both standalone workers | 78 | `[-1, -3]` |

Rust compares the first choice before the second. Its order within
these bounds is 0, 1, −1, 2, −2, 3, −3. Swapping the two choices
reduces the first magnitude while preserving the sum. Numeric sorting
would keep the original order. Rust later tries `[0, -2]` and its
mirror `[0, 2]`. Both pass, so neither edit replaces the failure.
The [regression](properties/test_clone_streams.py) checks these attempts.

The native engines now agree with [signed thresholds](properties/reports/clone-pair-signed.json)
and [bounded failure intervals](properties/reports/clone-pair-window.json).
The [finite check](properties/signed_pairs.py) enumerates ordered values to
verify the oracle's minimum independently. F103 covers bounds excluding zero.
Different constraints on the two draws still need comparison.

## F103 A child pair can shrink across the integer encoding boundary

Let `m = 2**63`. Create one child and draw two integers from `m-1`
through `m+1`. Fail when their sum is at least `2*m`. Use seed 5 and
budget 1. The first failure is `[m+1, m+1]`.

| Path | Observed behavior |
|---|---|
| Rust 0.53.8 through Python 0.6.1 | Accepts `[m, m]` and then `[m-1, m+1]` in 59 callbacks |
| Native Python frontend at `e9ad531` | Confirms the initial pair and stops after six callbacks |
| Standalone Python and Racket at `e9ad531` | Both reject the shrink schedule |
| Current native paths | All 59 callbacks and the final blob match Rust |

The closest allowed value to zero is `m-1`. Shrinking the offsets
`[2, 2]` to `[1, 1]` and then `[0, 2]` preserves the sum threshold.
The reducers have to convert those offsets back to actual values on
every callback, including interrupted draws. At callback 12, counting
from zero, the child consumes just `m` before exhaustion. The observation
encodes that value as `["integer", "9223372036854775808"]`. In the
final pair the first value is the bare integer `9223372036854775807`
and the second uses the tag.

The [frozen examples](properties/fixtures/clone-shrink.json) and
[regression](properties/test_clone_streams.py) include a reflected
case around `-2**63` with seed 0. The [offset campaign](properties/reports/clone-pair-offsets.json)
and [wide campaign](properties/reports/clone-pair-wide.json) cover
identical bounds on both draws. F104 examines unequal maxima.

## F104 Shrinking repairs an incompatible swap

Create one child and draw integers from 0..10 and 0..1. Fail when
the sum is at least 1. With seed 11 and budget 1, Rust 0.53.8 draws
`[8, 0]`. Reordering the spans would put 8 outside the second range.
The child instead realizes `[0, 1]` and the shrinker accepts it at
zero-based callback 8. The blob is `AXicY2RgYGBlAhIMXIwMcIoRAAGBACA=`.

Explicit reproduction follows a different rule. Python 0.6.1 with
the same Rust core reproduces `[0, 1]` if the second range is widened
to 0..2. Narrowing it to 0..0 raises `DidNotReproduce`. All three
native paths agree on the draws and reject the incompatible replay.
Python omits choice observations during explicit reproduction, so the
[replay check](properties/clone_replay.py) verifies the native constraint
against the generated tree with the new bound applied.

The [frozen traces](properties/fixtures/clone-shrink.json) include
two additional outcomes. With seed 1, budget 1 and threshold 7,
maxima 10 and 3 give two rejected `[0, 1]` attempts, one for each span
label. Reversing the maxima leaves a single draw of 1 when deleting
the first choice moves 6 into the 0..3 slot. Shrink attempts can
replace an invalid value with the next legal choice even when the
callback later exhausts its tape. The [regression](properties/test_clone_streams.py)
checks each outcome.

## F105 A constant first draw hid a legal second probe

Use the [first unequal limits campaign](properties/reports/clone-limits-before.json)
with seed `13399429869638031242`, budget 1, bounds 0..0 and 0..1,
and failure on a sum of at least zero. Rust 0.53.8 probes `[0, 1]`
at callback 18, rejects the larger pair and returns `[0, 0]` after
20 calls. The initial native Python reducer went straight to the
final callback. A second reduction with seed `13399429869638031243`
and second range 0..2 exposed the same omission at callback 19.

The implementation chose the direction of both index searches from
the first range. A constant zero gives no direction for the second
draw. The reducers now use each position's own upper bound, including
when the first position has no successor. The [new campaign](properties/reports/clone-limits.json)
and the finite check over 20 unequal pairs of maxima verify the fix.

## F106 A sibling deletion can be predicted before the callback

Create two siblings. Draw one integer from 0..2 in the first and one
from 5..9 in the second. Fail when their sum is at least zero. With
budget 1 the [two frozen examples](properties/fixtures/clone-shrink.json)
reach the same minimum `[0, 5]` through different callbacks.

| Seed | Initial pair | Zero-based callbacks showing just one clone | Total calls |
|---|---|---|---:|
| 2 | `[1, 5]` | 6, 7, 80, 81 | 86 |
| 7 | `[1, 6]` | 89, 90 | 95 |

Rust 0.53.8 can predict exhaustion when deleting the first sibling.
It tries to interpret the remaining child in the first child's range.
For seed 2 the donor's 5 is its simplest choice, so it maps to 0.
That prefix has not been seen. For seed 7 the donor's 6 maps to 1,
which matches the first child's recorded value. Two initial callbacks
are skipped. Once an interrupted child makes the subtree ambiguous,
prediction requires an exact match.

The first native implementation compared the raw donor value with
previous first values. That could report two extra callbacks when the
ranges were disjoint. Both native engines now account for the original
bounds during prediction. See the [regression](properties/test_clone_streams.py)
and [independent signed sibling campaign](properties/reports/clone-sibling-ranges.json).

The [pre-fix campaign](properties/reports/clone-sibling-bounds-before.json)
found 24 mismatches in 192 programs. Hegel reduced both categories to
siblings with ranges 0..0 and 0..1, failing for sums 0..1. Shrinking
hit the slow-progress limit, so these are best-known reductions.
Seed 3 also reproduces both at budget 1. With the old raw-value check
restored in isolation, callback 6 had zero spans on the first clone
instead of two in creation order (8 cases), or one clone instead of
two in reverse draw order (16 cases). Both callbacks had empty draws.
Checking values alone would miss the first divergence. All 192 inputs
and both reductions now agree across Racket and both Python paths.

The [original Rust frontend](baselines/reports/rust-clones.json) also
matches Python on the draws, verdicts and status of these 194 cases
and 121 explicit replays. This comparison does not inspect spans.

## F107 The Rust clone adapter must check both draws and their sum

**Baseline adapter limitation.** At seed 0 and budget 1, clone the root,
draw twice on the child from the singleton range `2^62..2^62` and fail
for sums at least zero. Python 0.6.1 reports the two exact values and
fails as requested. Our initial debug Rust adapter panicked on addition even
though Rust 0.54.8 can draw both integers. The sum is one past
`i64::MAX`. Lowering both draws by one gives the same failure on both
frontends. Both use libhegel 0.53.8.

In the [first comparison](baselines/reports/rust-clones-before.json)
all 161 differing runs and 113 differing replays hit a related, earlier
limit. Our adapter unwrapped an absent signed 64-bit bound. For example
`clone-pair-wide` input 1 starts at `-2^128 - 3`. An independent check
of the input ranges identified exactly those 161 programs. This is
evidence about the adapter's chosen integer type, not an upstream
generation bug.

The first [width check](baselines/run.py) validated thresholds, each
draw range and every partial sum before dispatch. The [repeat run](baselines/reports/rust-clones-i64.json)
counts those programs as unsupported. It still tests the 31 wide
programs that fit. Arbitrary-precision clone traces remain covered by
the Python oracle and the independent Python and Racket engines.

The [updated adapter](baselines/workers/rust.rs) uses the original
Rust signed and unsigned 128-bit generators and sums in `BigInt`.
The singleton example now matches, including replay. Of the 161
excluded inputs, 60 now agree. The remaining 101 require draw bounds
outside a single primitive generator. The [new comparison](baselines/reports/rust-clones.json)
also includes 192 fresh programs near the limits, 70 of which need
unsigned 128-bit draws. All 192 agree.

## F108 A family list hid missing replay checks

Run the [clone replay checker](properties/clone_replay.py) with
`clone-pair-primitive.json` and `clone-sibling-bounds-before.json`.
The original checker reported success with 121 exhausted-tape checks
per worker. The Python oracle produced 121 failure blobs for siblings
and **132 more** for the new pair family. Running the pair report alone
raised the checker's empty-coverage error.

The checker filtered by family name before inspecting the programs.
It now selects stream programs in generated inputs and reductions
regardless of the family name. On the two reports together, Racket
and both native Python paths each reject 253 exhausted tapes and
253 final-type changes, including all 132 pair cases. The
[selection regression](properties/test_clone_streams.py) uses an
unknown family name to check this independently of the current catalog.

## F109 Count filters must inspect the first draw after consuming the sequence

Draw a count n in 0..2 followed by n integers in 0..2. Require n to be
even. The pinned Python 0.6.1 oracle with libhegel 0.53.8 rejects the
following callbacks. The original native workers returned the same
values but marked them as passing.

| Worker and preserved report | Seed | Budget | Callback (zero-based) | Draws | Differing runs |
|---|---:|---:|---:|---|---:|
| [Lean](properties/reports/lean-count-filter-before.json) | 10708086180225292435 | 3 | 2 | `[1,2]` | 27/32 |
| [Odin](properties/reports/odin-count-filter-before.json) | 10708086180225292436 | 8 | 3 | `[1,1]` | 30/32 |
| [Swift](properties/reports/swift-count-filter-before.json) | 10708086180225292437 | 8 | 3 | `[1,1]` | 30/32 |

Lean and Swift tried to read an integer from the complete array, so
they skipped the predicate. Odin left the tested value at zero.
The fix retains the count as the predicate input while preserving all
element draws before rejection. Rejecting immediately after drawing n
would change the trace. Miscounting valid callbacks can also mask
`filter_too_much`.

These were native worker errors. Racket, Julia, Nim and both Python
paths agree with the oracle. See the [new inputs](properties/reports/count-filter-fresh.json)
and [reproduction commands](properties/README.md#filtered-counted-draws).

## F110 Changing the count changes which elements a replay may consume

With Python 0.6.1 and libhegel 0.53.8, draw n in 0..6 and n elements
in 0..floor(6/max(1,n)). Fail for any count. Replay these raw tapes.

| Tape | Blob | Result |
|---|---|---|
| `[1,6,0]` | `AAMAAAAACgEAAAABAAoBAAAABgAKAQAAAAA=` | Failure on `[1,6]` |
| `[2,6,0]` | `AAMAAAAACgEAAAACAAoBAAAABgAKAQAAAAA=` | `DidNotReproduce` |

Both tapes have enough elements. The first callback consumes just one
element and discards the suffix. In the second, 6 exceeds the new maximum
of 3. The repair used for generated mutations in [F93](#f93-a-copied-count-can-invalidate-an-existing-element)
would change a recorded choice. Explicit replay must reject that tape.
All [ten native paths](properties/README.md#counted-failure-replay)
now agree on the verdict and the exact consumed prefix.

## F111 A removed predicate still produced a failure

Replay `AAEAAAAACgEAAAAA` (one integer zero) against
`{"kind":"counted","lo":0,"hi":0}`. With `fail_at=0` the example
fails. Remove that field and the original Python 0.6.1 binding with
libhegel 0.53.8 raises `DidNotReproduce`. Racket and native Python
reject the request too. Lean, Odin and the three Swift paths still
returned a failing event. The [original responses](properties/reports/removed-predicate-before.json)
also cover integer and affine programs.

The workers had applied the tuple replay convention to every program
without a threshold. They now use an unconditional failure only for
tuples. All ten paths reject the three predicate-free examples and
still reproduce a one-element tuple on the same tape. This checks a
different path from merely moving an existing threshold.

## F112 Counted minima can change without an accepted observation

At seed 510982787, budget 32, draw n in 0..2 followed by n integers
in 0..floor(2/max(1,n)). Fail at n ≥ 1. In the [shrunk report](properties/reports/counted-replay-shrunk.json)
the first failure is `[1,2]`. Zero-based callback 8 fails with
`[1,0]` and `accepted=false`. Callback 72 returns that same smaller
failure as the final result. No callback is marked accepted.

This extends [F81](#f81-a-zero-probe-can-become-the-minimum-without-an-accepted-callback)
to a multi-draw property. A cached result can supply the minimum.
The acceptance flag describes the observed attempt. Counting those
flags cannot determine whether the final choices changed. Eleven of
64 cases changed with zero accepted observations. The
[original Rust frontend](baselines/reports/rust-counted.json) matched
Python on draws, verdicts and status. Only the Python oracle measured
the acceptance flags. The [regression](properties/test_counted_replay.py)
checks the flag and final minimum separately.

## F113 An empty sequence still has a count choice

Use a count drawn from 0..0, budget 1 and seed 3662056925809801735.
Fail when the count is zero. Rust 0.53.8 through Python 0.6.1 calls the
property seven times. Generation returns `[0]`, five confirmations
have no choice observations and the final failure contains the one
integer choice. The original native Racket path stopped after the
generation event. The [first campaign](properties/reports/counted-zero-before.json)
found 47 differing histories among 48 programs.

Zero is already minimal, but the failure still needs confirmation and a
reproduction blob. Racket now runs that lifecycle. At seed 16 and budget
1, increasing the maximum from 10 to 11 produces counts 10 and 11
respectively. The failing zero probe is marked unaccepted at 10 and
accepted at 11. The [coarse pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/coarse.rs#L40)
checks potential branch selectors only through 10. See F81 and F112
for other examples of the distinction between a probe and an improvement.

## F114 A one-choice minimum can require a longer callback on the next probe

Draw a count in 0..1 followed by that many integers from the same
range. Fail only on zero. With seed 3662056926523084848 and budget 1,
both engines found `[0]`. At callback 6 Rust drew `[1,1]`. The native
Python frontend attempted `[1]` and ran out of choices. The
[initial frontend campaign](properties/reports/counted-zero-frontend-before.json)
found 36 differences among 40 programs.

A scalar and an empty sequence can have identical failure tapes. The
frontend now runs the callback with room for a random continuation
during size probes. With seed 0, budget 1 and an unconditional count
failure, probing the maximum 16 completes with 17 choices. Probing 17
interrupts after the same 17 choices. Neighbor probes have no extra
space. Unfinished attempts can recur for six unsuccessful stochastic
passes. See the [regression](properties/test_differential.py) and
[upstream scheduler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/scheduling.rs).

## F115 A fresh continuation must bypass the completed-prefix cache

Use 0..11 for count and elements, seed 3662056935109227436,
budget 1 and fail on all counts. Rust starts at 11, reaches zero
during the main loop and tries `[1,3]` at callback 16. The improvement
starts another sweep. At callback 42 Rust draws `[1,8]` while the
first Python frontend fix skipped that callback and attempted `[2]`.
The [reduced report](properties/reports/counted-zero-cache-before.json)
preserves five differing runs among 80.

The prefix 1 determines the length but leaves the element random.
The frontend now distinguishes probes with a new random suffix from
ordinary repeated prefixes. Its [self-hosted test](implementations/python/test_frontend.py)
checks both values and all 69 calls. The [fresh campaign](properties/reports/counted-zero-fresh.json)
matched on 256 programs. The [original Rust comparison](baselines/reports/rust-counted.json)
checks draws, verdicts and status for all three findings. The Python
oracle also checks choice nodes and acceptance flags for the native paths.

## F116 A minimal first failure still triggers shrinking

Draw n in 0..1 and then n elements in 0..1. Fail if n is one.
With seed 15062771745957144065 and budget 3, Racket originally
stopped after `[0]`, `[0]`, `[1,0]`. Python 0.6.1 and Rust 0.54.8
on libhegel 0.53.8 made 11 calls. The [original campaign](properties/reports/counted-one-before.json)
found 43 differences in 48 programs and reduced the length discrepancy
to this example.

The first failure already has the smallest possible element. The core
still confirms it five times, tests the empty branch again, explores
`[1,1]` and finally replays `[1,0]`. The earlier Racket path handled
only failures that included zero. Racket, Nim, Julia and both native
Python paths now match this sequence and the [fresh campaign](properties/reports/counted-one.json).
The [original bindings](baselines/reports/rust-counted.json) agreed on
draws and verdicts throughout. This was a gap in Aufheben.

## F117 A changed element bound adds sixty interrupted callbacks

Repeat [F112](#f112-counted-minima-can-change-without-an-accepted-observation)
with seed 510982787 and budget 32. Draw n in 0..2 and fail after
drawing n elements when n ≥ 1. Keeping every element in 0..2 gives
13 callbacks. Limiting each to 0..floor(2/max(1,n)) gives 73. Both
start failing at `[1,2]` and finish at `[1,0]`. The Python oracle
and the [native Python callback](implementations/python/test_frontend.py)
agree on both counts. The [Rust baseline](baselines/reports/rust-counted.json)
also matches the saved variable-bound run.

Changing n from one to two narrows the second choice to 0..1.
The [mutation code](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mutation.rs)
detects the changed constraints and retries with a random suffix.
The incumbent allows two choices in total. These attempts consume
`[2,0]` or `[2,1]` and run out of choices before the second element.
Five consecutive overruns across six rounds and two sweeps account
for all 60 interruptions. Adopting the cached zero element triggers
the second sweep. This explains a core behavior that a check of
only the final blob would miss. The [history check](properties/README.md#shrinking-counted-draws-to-one)
now compares the order and contents of these attempts.

## F118 A passing shorter branch gets three random continuations

Draw n in 0..2 and then n elements in 0..2. Fail for n = 2.
At seed 8016742490769978467 and budget 1, Racket originally stopped at
`[2,1,0]` after a single call. Python 0.6.1 and Rust 0.54.8 on
libhegel 0.53.8 took 16 calls and returned `[2,0,0]`. The
[initial campaign](properties/reports/counted-two-before.json) reduced
28 discrepancies in 32 programs to this example.

After checking zero, the [coarse pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/coarse.rs)
keeps the first element and tries `[1,1]`. That passes. It then
draws three fresh suffixes, yielding `[1,0]`, `[1,1]`, `[1,2]`.
The repeated value represents an independent draw. Skipping that
attempt also changes the random stream used by subsequent probes.
The [native callback test](implementations/python/test_frontend.py)
checks another seed where two pairs of passing attempts coincide.

## F119 The starting failure belongs in the shrink cache

Use the same 0..2 bounds and predicate as F118. The first Racket fix
cached the element probes but missed the original failure. The
[second campaign](properties/reports/counted-two-cache-before.json)
found two symptoms in 42 of 160 programs. Callback indices start at zero.

| Seed | Budget | Initial failure | Rust and Python | Earlier Racket |
| --- | ---: | --- | --- | --- |
| 8016742574318660074 | 3 | `[2,1,0]` | Call 15 tries `[2,2,0]` | Call 15 repeats `[2,1,0]` |
| 8016742574318660075 | 8 | `[2,0,2]` | Call 21 finalizes `[2,0,0]` | Call 21 repeats `[2,0,2]` |

In both runs one element was already zero. Incrementing the other
element from the minimum can recreate the entire original failure.
The core skips this deterministic attempt. The second example first
surfaced as a missing acceptance flag because the oracle had already
reached the final phase. The extra call explains that difference.
Racket now records the initial two-element sequence in the cache.
The [fresh campaign](properties/reports/counted-two-fresh.json) and
[original Rust comparison](baselines/reports/rust-counted.json)
cover both the fixed and count-dependent bounds. These were native
implementation errors. The original bindings agreed on draws and verdicts.

## F120 A filter can remove the lower endpoint or the entire window

Use seed 0, budget 1, count and elements in 0..2. Draw n elements,
reject odd n, then fail for n in 1..2. Python 0.6.1 and Rust 0.54.8
on libhegel 0.53.8 took 17 calls and minimized to `[2,0,0]`. At
a885f9d Racket stopped after one call without a replay blob. Julia,
Nim and the native Python engine reported unsupported predicates.
The native Python public frontend already matched the oracle.

Narrowing the window to 1..1 makes failure impossible. Rust and
Python passed in one call, while Julia and Nim still reported an
unsupported minimum. See the [two examples](properties/reports/filtered-minimum-before.json)
and the [reduced Racket discrepancy](properties/reports/counted-filter-window-before.json).

The reducer was selected from the declared threshold. The effective
minimum is the first count that survives filtering and fails. Reducer
selection now happens after a failure, using actual verdicts. All five
paths match both examples and the [fresh campaign](properties/reports/counted-filter-window.json).
The [original bindings](baselines/reports/rust-counted.json) agreed on
draws, verdicts and status.

## F121 A rejected sequence was reported as a counterexample

Take seed 0, budget 1, count and elements in 0..3. Reject counts
indivisible by three and fail in 2..3. The original Rust and Python
bindings from F120 took 31 calls and returned `[3,0,0,0]`. Racket,
Julia and Nim took 21 calls and reported `[2,0,0]` as a failure,
even though their last callback said `reject`. The native Python
engine already declined this predicate. The [saved results](properties/reports/filtered-minimum-before.json)
include the final verdict separately from the result.

The two-element reducer assumed that a threshold of two guaranteed
a failing pair. At c710593 the engines began declining the unsupported
minimum. The [three-element reducer](properties/README.md#three-element-counted-minima)
now matches all 31 calls and the final blob on all five paths. The [semantic check](properties/counted_replay.py)
requires the final event to fail and agree with the reported choices.
F122 covers the earlier Python frontend fallback.

## F122 The observed blob could point at an earlier failure

For F121 the native Python public frontend returned the correct draws
`[3,0,0,0]` in 27 calls, but the last observed reproduction blob
decoded to `[3,0,0,2]`. The Python oracle on libhegel 0.53.8 emitted
a blob for `[3,0,0,0]`. Compare the third example in the
[pre-fix report](properties/reports/filtered-minimum-before.json).
The original Rust comparison covers callback values and verdicts.
It does not measure Python observation metadata.

The generic reducer reran the final callback without attaching the
observation listeners. The recorder therefore retained an earlier
blob. The native frontend now publishes the final observation. Its
[self-hosted test](implementations/python/test_frontend.py) replays
that blob and checks the exception arguments. Both tapes can fail,
so a successful replay alone cannot detect this error. The
[regression](properties/test_counted_replay.py) also compares decoded
choices. The subsequent three-element reducer also matched all 31
callbacks for F121. The public frontend also matches the 42 calls at bound four with
the same divisor. The [fallback test](implementations/python/test_frontend.py)
now uses a divisor of six to keep exercising larger minima.

## F123 A generation prefix does not suppress a shrink probe

Draw n in 0..3 and n integers in 0..3. Fail at n = 3 with budget 32.
Python 0.6.1 on libhegel 0.53.8 starts shrinking `[3,1,3,0]` at both
seeds 9 and 10. Both finish at `[3,0,0,0]`. The [oracle regression](properties/test_counted_replay.py)
isolates a difference during chunk deletion.

| Seed | Earlier completed tape | Deletion attempts |
| --- | --- | --- |
| 9 | `[2,0,2]` during shrinking | `[2,0,0]` |
| 10 | `[2,0,1]` during generation | `[2,0]` interrupted, then `[2,0,0]` |

The count requires two elements. A completed shrink attempt starting
with `[2,0]` lets the shrinker predict that stopping there will overrun.
A generation callback with that prefix does not have the same effect.
The native reducers now keep this cache local to shrinking. Across
[the campaigns and all starting triples](properties/README.md#three-element-counted-minima),
89 histories contained the interrupted deletion. The
[original Rust frontend](baselines/reports/rust-counted.json) agreed
with Python on callback draws, verdicts and status in those campaigns.
The [initial Racket report](properties/reports/counted-three-before.json)
records 29 unsupported histories in 32 programs before this reducer.

## F124 A one-step bound change adds 77 callbacks

Use seed 0 and budget 32. Draw n in 0..hi followed by n elements
in 0..floor(hi/max(1,n)). Fail for n ≥ 3. At both hi=8 and hi=9
the first failure is `[7,0,0,1,0,1,1,1]` and the final tape is
`[3,0,0,0]`. Python 0.6.1 and Rust 0.54.8 on libhegel 0.53.8
agree on [both histories](properties/reports/counted-bound-shift.json).
Racket, Julia, Nim and both native Python paths now match the oracle.
The [earlier Racket campaign](properties/reports/counted-three-wide-before.json)
found 28 unsupported histories in 32 programs.

| Observed callbacks | hi=8 | hi=9 |
| --- | ---: | ---: |
| Interrupted attempts at count four | 0 | 60 |
| Interrupted attempts at count eight | 60 | 72 |
| Completed shrink attempts at counts two and three | 15 | 20 |
| All callbacks | 309 | 386 |

At hi=8, changing the count from three to four keeps the element
limit at two. At hi=9 it drops from three to two. This triggers five
random continuations in each of six rounds across two sweeps, all
interrupted by the four-choice budget. See F117 for the same rule
with one surviving element.

Count eight is the maximum at hi=8. The size probe completes its
prefix, so the ordinary mutation can skip a predictable overrun.
At hi=9 that probe moves to nine and the count-eight mutation makes
12 additional attempts. Finally, the larger element limit allows
two extra completed probes at count two and three at count three.
Together these explain all 77 calls. The [regression](properties/test_counted_replay.py)
checks the count-four constraints and final minimum separately.

## F125 Redistribution visits intermediate counts

Draw n in 0..5 and then n elements in 0..5. Fail at five. With seed
9680084366991532033 and budget 8, the first failure is
`[5,5,2,5,3,5]`. Python 0.6.1 and Rust 0.54.8 on libhegel 0.53.8
make 91 calls and finish at `[5,0,0,0,0,0]`. The
[initial Racket campaign](properties/reports/counted-long-before.json)
reduced 14 unsupported five-element histories to this example. It also
found 16 unsupported four-element histories. The earlier native reducers
only handled minima through three.

During [integer redistribution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs),
zero-based calls 45 through 47 try `[2,3,0]`, `[3,2,0,0]` and
`[4,1,0,0,0]`. Each preserves the sum of choices at five. All
three pass because the predicate depends on the count alone.
Rounding the next midpoint up after two skips three. The same search
repeats for later element positions, where only counts large enough
to reach that position can expose the transferred value.

The [oracle regression](properties/test_counted_replay.py) checks all
nine calls in order, including the position receiving the difference.
The [original binding comparison](baselines/reports/rust-counted.json)
covers draws, verdicts and status. The five native paths additionally
compare choice nodes, acceptance flags and replay tapes against Python.

## F126 Six elements change the replay block

The [reduced case](properties/reports/counted-six-before.json) uses
seed 2634055112676151102 and budget 64. Draw a count and that many
elements, all integers in 0..6. Fail at count six. Racket originally
rejected the shrink operation in 19 of 32 cases. After extending all
five paths, Julia and Nim matched the minimum `[6,0,0,0,0,0,0]` but
differed on every one of the 193 failure strings.

| Encoder | Replay string |
| --- | --- |
| libhegel 0.53.8 via Python 0.6.1, Racket and both native Python paths | `AXicjcWxCQAADAJB00Rw/4EVXMAv/oiky75gwArCAFs=` |
| Julia and Nim using system zlib | `AXicY2cAAi5GIMEGoRiIoAAKwgBb` |

Both inflate to the same 53 bytes and reproduce the failure. With five
elements the body is 46 bytes. The extra integer crosses the 48-byte
threshold where miniz_oxide uses dynamic Huffman codes. System zlib
selected fixed codes and produced a shorter valid stream. Exact replay
strings expose that decision even when every callback agrees.

[Julia](implementations/julia/src/short_deflate.jl) and
[Nim](implementations/nim/src/hegel/short_deflate.nim) now implement
the short-block encoder described in F98. Both test the five- and
six-element strings and decode the alternate stream. Longer bodies
above 128 bytes and exceptional code tables still use system zlib.

## F127 Seven changes the count search order

Use seed 0, budget 16 and a count in 0..7. Draw that many integers
bounded by the floor quotient of seven by the count. Fail at seven.
After reaching seven zero elements, libhegel 0.53.8 via Python tries
complete shorter all-zero counts in order `6,3,2,5,4`. Extending the
native Python reducer's size guard alone gives `6,2,3,4,5`. The first
difference is callback 42. Six gives `5,2,3,4` on both.

The reference integer pass masks off the high bit of seven, leaving
three. Division by three then gives two. Subtraction by two gives
five. Four appears later during mutation. At eight the corresponding
order is `7,4,2,6,5,3`. A loop over ascending shorter counts cannot
model those pass boundaries. The [oracle test](properties/test_counted_replay.py)
retains all three orders. The [fix](CONFORMANCE.md#counted-minima-of-seven-through-ten)
runs the integer probes, binary search with deletion and remaining
neighbor mutations separately. Julia, Nim, Racket and both Python paths
now agree through ten on the tested scope.

## F128 Count redistribution stops before the eighth element

Draw a count in 0..9 and that many elements in 0..1 when the count
is nine, using the floor quotient of nine by the positive count at
other sizes. Fail at nine. With seed 1 and budget 16, callback 65 via
Python on libhegel 0.53.8 is a nine-element probe beginning with one.
The initial Python extension to larger counts tried eight elements
ending in one instead.

The reference redistribution loop uses an exclusive gap bound of eight.
Only positions one through seven can receive a unit from the count.
Earlier minima never reached this boundary. The five paths now respect
the bound and [match the expanded campaigns](CONFORMANCE.md#counted-minima-of-seven-through-ten).


## Maintaining this file

Append a stable numbered section for each new finding. Include a concrete
input, observed values on both paths, engine versions, evidence, analysis
and a next check or verified fix. Link to original reports even after a fix.
Use a same-core peer when available. Label hypotheses and keep reporting
conventions separate from generation errors. The [conformance history](CONFORMANCE.md)
and [campaign log](properties/DIFFERENTIAL.md) retain earlier port regressions.

Run `python -m unittest test_baseline test_battery` from `baselines/`.
Review new witness categories before updating the coverage check.
