# Maintenance

## Compile the example

[Origin and native implementation](NATIVE.md)
See also the [adapted upstream C++ frontend](adapted/README.md) sharing this engine.


Include hegel/hegel.h from include/ and compile with C++20 and
`-ffp-contract=off`. Use a compiler supporting __int128 and link with
`-lz -lgmpxx -lgmp`. Install the development headers for zlib and
[GMP](https://gmplib.org/) first. The new integer sampler uses the GMP
C++ interface (tested with 6.3.0, dynamically linked, LGPLv3+ option).
No GMP source is bundled. API names
follow the [MIT frontend](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/cpp)
([notice](LICENSE.hegel)). The [original baseline](../../baselines/reports/cpp.json)
runs separately with its Rust backend.

Run `./test.sh` here. The native test generates Boolean programs, checks
monotonicity under common seeds, reproduces a real failure and rejects bad
tapes. Only the verifier needs nlohmann/json 3.12.0. The script downloads
and checks its digest or reads json.hpp from JSON_DIR.

From properties in the pinned oracle environment run

```sh
worker=../implementations/cpp/build/check
python recheck.py reports/probability-neighbors.json reports/fsharp-all.json --family boolean --family weighted --family probability-neighbors --family probability-edges --worker "$worker"
python differential.py --family boolean --family weighted --family probability-neighbors --family probability-edges --family probability-mantissa --cases 64 --vary-budget --out /tmp/booleans.json --worker "$worker"
```

GCC 14.2.0 on Linux x64 matched 144 historical inputs and
[320 fresh programs](../../properties/reports/cpp-booleans.json).
Checked traces cover scalar draws and three related integer draws.
The test function propagates the first exception and can replay one raw or compressed
Boolean or integer tape (16 MiB decoded limit). Composite mutation, general shrinking,
databases, profiles and the upstream test suite remain open.

## Integers

`tc.draw(hegel::generators::integers<int64_t>({-100,100}))` draws an
integer with inclusive bounds. Signed and unsigned types up to 64 bits
are supported. See the [SunPro notice](LICENSE.expm1) for the inverse
distribution tail. The native tests generate dependent bounds, check
the result and replay Rust failures at both 64-bit extremes. The standalone
verifier separately checks 126 frozen failure tapes, including the original
assumptions and failure predicates. The current runner also regenerates those traces.

From properties, reproduce historical checks and the negative control with

```sh
worker=../implementations/cpp/build/check
python recheck.py reports/integer-{edges,tails}{,-before}.json --worker "$worker"
python recheck.py reports/{cpp-booleans,cpp-integers,integer-landmarks}.json --worker "$worker"
python differential.py --family integer --control --vary-budget --cases 32 --seed 42 --out /tmp/control.json --worker "$worker"
```

The first two commands matched 1,020 generated and two reduced historical
inputs, then 784 fresh programs. The last deliberately corrupts forced
flags and exited nonzero with 21 differences.

## Scalar shrinking

The public test runner retries failed scalar integer cases, caches
shrink attempts, and rethrows the final exception. TestCase::assume
rejects a case. Settings::suppress_health_check can disable FilterTooMuch.
The verifier compares the complete callback sequence and independently
replays the frozen blobs. The native tests generate thresholds and
check accepted even values and the 50 and 459 rejection limits.

From properties, the following campaign matched 432 fresh inputs.
Another 676 saved inputs and two reduced witnesses matched from the
unsigned-threshold-before, unsigned-threshold, sparse-threshold and
fsharp-all reports.

```sh
python differential.py --family threshold --family even --family window --family divisible --family unsigned-threshold --family sparse-threshold --family sparse --family exhausted --family divisible-window --vary-budget --cases 48 --out /tmp/shrink.json --worker ../implementations/cpp/build/check
```

Shrinking assumes one deterministic integer choice and one failure class.
The writer chooses compression only when it reduces the body size. Multiple failures,
changing generator shape and general predicates remain open.

The reducer also covers positive offsets and negative failure
windows, including ranges that cross zero. In these cases it measures distance from the closest valid value
to zero. See [F26 and F27](https://yrashk.com/aufheben/findings.html#F26)
for minimized examples. The native tests exercise both signs through
the public test function.

## Mapped draws

The header supports chained map calls on integer and Boolean generators.
For example, the following generator maps −10 to 31.

```cpp
auto descending = hegel::generators::integers<int>({-100,100})
    .map([](int x) { return 1 - 3*x; });
```

The callback sees 31 while the choice node and reproduction blob retain
−10. Replay runs the transform again. The verifier supports signed 64-bit
affine inputs with GMP outputs. Chained transformations have
native tests. Upstream generator type erasure, printing and move-only
callables are outside the verified API. To reproduce from properties run

```sh
python recheck.py reports/descending-map.json reports/cpp-mapped.json --worker ../implementations/cpp/build/check
```

## Vectors and sets

`gs::vectors(gs::integers<int>(), {.min_size=2, .max_size=8, .unique=true})`
draws a vector without duplicates. Here gs names hegel::generators.
`gs::sets` produces std::set. Continuation flags are recorded separately
from Boolean elements. A fixed size needs no continuation choices.
Native tests check duplicate retries, impossible uniqueness and forced
sizes. The verifier checks integer vectors, unique lists, sets and
Boolean vectors and replays all 64 frozen vector failures.

From properties run

```sh
python recheck.py reports/cpp-vectors.json reports/unique-pressure.json --worker ../implementations/cpp/build/check
```

## Vector shrinking

The runner can shrink a single variable-sized vector of integers bounded
below by zero. Its reducer calls the original property on both complete
and partial tapes. The [required element checks](../../properties/README.md#checking-the-saved-list-regressions)
exercise minimum lengths three through five for sum thresholds that a
single element can reach. Other predicates and nested reductions need
additional checks. Native tests exercise the public runner, a Rust blob
and a truncated tape. From properties run

```sh
python recheck.py reports/{cpp-sums,fsharp-sums,sum-triplets,sum-triplets-fixed,sum-triplets-fresh,sum-triplets-repeat,typescript-lists}.json --family sum --family sum-triplets --worker ../implementations/cpp/build/check
```

### Required integer vectors

With seed 1451875, one case and a vector of three or four integers in
0…2, the property `sum < 1` fails. The runner confirms the failure five
times. On calls 37–39, each deletion leaves the same five choices
`[true, 0, true, 2, true]`. The final continuation requests an integer
that the tape cannot supply. The [observer test](test.cpp) verifies
three separate interruptions and the minimum `[0, 0, 1]`. It also checks
the corresponding history when the threshold is raised to two.

Both workers matched 136 generated programs and three reductions.
Before the change the standalone worker rejected all 139 programs and
the adapted worker reported 139 missing final cases. Both also matched
528 additional varied-budget sum programs. Each passed 495 independent
replays and 495 changed thresholds across these checks.

Build both workers with `./test.sh` and `sh adapted/test.sh` (g++ 14.2.0).
Generate the two temporary reports as described in the
[required list campaign](../../properties/README.md#required-list-elements-and-repeated-choices).
From `properties/` run

```sh
python recheck.py reports/list-minima-before.json reports/ruby-list-minima-before.json /tmp/minfresh187.json /tmp/sf187.json --worker ../implementations/cpp/build/check --worker ../implementations/cpp/build/adapted-worker --replay --check-fixed
```

### UUIDs

`gs::uuids()` and `gs::uuids({.version=4})` return
`Generator<std::string>`. They produce canonical lowercase UUIDs and
accept versions 1 through 5. The two unsigned words are observable before
masking. The checker removes hyphens and implements the optional nil branch
as a separate weighted draw for the Python oracle. The pinned C++ API has
no nil option. Native tests cover field placement, invalid versions and a
compressed two-word Rust failure. Arbitrary UUID shrinking remains open.

### IP addresses

The C++20 header uses POSIX `inet_pton` and `inet_ntop` on Linux.
`gs::ip_addresses({.v=4})` draws IPv4, `gs::ip_addresses({.v=6})`
draws IPv6, and `gs::ip_addresses()` chooses between the two. Each
returns a string. The verifier converts IPv6 text to the portable
32-digit packed representation, including IPv4-mapped addresses.
The verifier handles an explicit IPv4 subnet by drawing an integer
in its inclusive range. The upstream C++ factory exposes only the
version selector.

An IPv6 host offset may need 121 bits. The engine keeps that choice
in a signed 128-bit word. The checker writes its decimal digits to the
tagged integer without narrowing. Native tests exercise the final address
in `fc00::/7`, a single-address IPv4 network, a mismatched tape and
invalid versions. The same hand-built endpoint tapes are replayed by
the [oracle tests](../../properties/test_oracle.py). Public integer
generators still accept types up to 64 bits.

### Address replay

Both workers use the [same draw helper](worker_codec.h) for generation
and unshrunk IPv4, IPv6 and UUID failure probes. Each calls its own
frontend generators. The [worker regression tests](test_address_replay.sh)
also remove the final choice to check that incomplete tapes fail.
Both paths matched 289 cases each, including all 33 IPv4 prefixes.
General address shrinking remains open.

From `properties/` with the pinned oracle

```sh
python address_replay.py reports/lean-addresses.json reports/ipv4-prefixes.json \
  --worker cpp ../implementations/cpp/build/check \
  --worker cpp-adapted ../implementations/cpp/build/adapted-worker \
  --out /tmp/cpp-address-replay.json
```

From properties run

```sh
worker=../implementations/cpp/build/check
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --vary-budget --cases 96 --seed 11164495645858390389 --out /tmp/cpp-ip.json --worker "$worker"
python recheck.py --family ipv4 --family ipv4-boundaries --family ipv6 reports/*ipv*.json reports/cpp-ip.json --worker "$worker"
```

### Binary data

`gs::binary({.min_size=1, .max_size=256})` returns a generator of
`std::vector<uint8_t>`. Each draw records a single bytes choice with
a separate copy of the returned value. Native tests check mutation
isolation, malformed bounds and strict replay of raw and compressed
Rust failures. Arbitrary binary shrinking remains open.

### Text and characters

`gs::text({.min_size=2,.max_size=8,.alphabet="β🙂"})` returns UTF-8
strings and counts Unicode scalar values. `gs::characters({.codec="ascii"})`
returns a one-scalar string. Both support inclusive code point bounds,
explicit inclusions and exclusions, and the ASCII, Latin-1 and UTF-8
codecs. Supplying an alphabet conflicts with filters. Category filters
are still unsupported. The unrestricted alphabet skips surrogate code
points. The sampler preserves repeated pool entries and uses the ordered
constants from Hegel under [LICENSE.hegel](LICENSE.hegel).

The verifier matched 661 frozen runs and 198 failure replays. Native
tests cover raw and compressed text replay, invalid UTF-8, conflicting
filters, and alphabet mismatches. Text shrinking remains open.

### Floating-point draws

`gs::floats<double>({.min_value=0., .max_value_exclusive=1.})` and
`gs::floats<float>()` support 64-bit and 32-bit draws. The raw
`FloatChoice` keeps the original binary64 value even when narrowing
remaps a finite overflow. Float replay also stores the original bits.
The portable worker uses that observation for width-32 NaN payloads,
which the public C++ float type cannot preserve in full. See
[F36](https://yrashk.com/aufheben/findings.html#F36).

The native verifier matched 693 frozen runs and 198 failure replays.
Native tests additionally replay a Rust float failure, check generation
over generated exclusive bounds and reject incompatible tapes. General
float shrinking and the upstream long double overload are open.

### Sampling from finite populations

`gs::sampled_from({1,2,3})` draws one value. `gs::permutations`,
`gs::subsequences` and `gs::samples` accept vectors or initializer lists.
Sampling without replacement removes the selected position. For example,
`gs::subsequences({1,2,1},{.min_size=2})` can return both ones.
Integer generators support `.filter(predicate)` and `.flat_map(transform)`.
The portable dictionary adapter draws a Boolean immediately after each
finite key selection. The upstream general-purpose `maps` API remains open.

The verifier matched 715 frozen runs, 24,491 callbacks and 198 failure
replays. See [F39](https://yrashk.com/aufheben/findings.html#F39)
for the dictionary mutation regression. Arbitrary mixed-type shrinking
and replay still need separate coverage.

### Composition

`gs::just`, `gs::tuples` and homogeneous `gs::one_of` compose native
draws. The portable adapter compiles variable-shape records into
labeled C++ generators. The engine groups spans by opening order and
copies an entire range of choices when proposing a mutation. The
adapter compares observable choices and results. General heterogeneous
public generator overloads and shrinking nested failures remain open.

### Recursive generators and replay

`gs::recursive(leaf, branch, {.max_depth=4,.max_leaves=8})` supplies
the branch builder with a generator for another subtree. For instance,
`gs::tuples(child,child).map(combine)` constructs a binary branch. The
engine budgets leaves across the whole draw, tracks completed branches
and retains choice nodes when it retries a tree. The portable comparison
covers binary branches with integer leaves. Other arities need separate
oracle programs.

The native verifier now requires every fixture kind to be supported.
It matched 739 runs, 25,261 callbacks and 198 failure replays. Tests
include a Rust failure for a binary tree, both [mixed failure tapes](../../properties/reports/mixed-replay.json)
and negative controls for unknown kinds, incorrect traces and incompatible
blobs. The generator tests also passed GCC 14.2 undefined behavior
sanitization. These checks cover replay of the minimized failures.
General shrinking of recursive and mixed-type values remains open.

### Arbitrary integers and mixed tuples

`gs::big_integers(lo,hi)` is an Aufheben extension accepting inclusive
`mpz_class` bounds. Its sampler handles intervals spanning the signed
and unsigned ranges, including the distribution change outside signed
128-bit bounds. Native tests cover eight widths through 2,048 bits.
Replay checks bounds even when an integer changes representation.

```cpp
namespace gs = hegel::generators;
mpz_class limit = mpz_class(1) << 511;
auto generator = gs::big_integers(-limit,limit);
hegel::test([&](hegel::TestCase& tc) {
    auto x = tc.draw(generator);
    assert(-limit <= x && x <= limit);
}, {.test_cases=100, .seed=37});
```

After `./test.sh`, run from properties with the pinned oracle environment

```sh
worker=../implementations/cpp/build/check
for name in campaign unbounded repeated seams combined; do
  python -S mixed_campaign.py --offline "reports/mixed-$name.json" --worker "$worker"
done
for name in constraints overlap; do
  python -S replay_constraints.py --offline "reports/replay-$name.json" --worker "$worker"
done
python recheck.py reports/cpp-bigint.json --worker "$worker"
```

The first two loops use saved evidence. The last command compares live
generation. For [wide offset failures](../../properties/README.md#wide-offset-failures)
the scalar reducer translates the original interval into a machine-sized
interval while preserving its sign. It keeps the offset in GMP and restores
absolute choices before every callback. Intervals that still exceed a
signed long after translation retain their initial failure. Mutation of
repeated wide integer fields needs separate coverage.

The [fixed pair checks](../../properties/README.md#fixed-pair-worker-rechecks)
cover one fixed-size collection with two integers in 0…hi and a positive
sum threshold. The reducer confirms failures, replays interrupted attempts
and redistributes values. The worker can also replay a shorter failing
prefix and return its consumed choices.

### Ordering vector reductions and replaying a repaired predicate

Draw three to five integers from zero to three, then fail when their
sum reaches nine. With seed 1451900 and a budget of three, the reducer
accepts a smaller candidate on call 131. The next six attempts start
with `[3, 0, 3]` and end with `[1, 1, 1]`. The [native test](test.cpp)
checks their order and all 198 calls. The reducer tracks which passes
shortened the list, improved its values or left it unchanged. Moving
values between elements and lowering them together are separate passes.

With the threshold raised to ten, replaying the same three 3s in
`hegel::test` reports that the failure did not reproduce. The comparison
worker records the completed passing callback and the seven consumed
choices. The [worker test](test_list_replay.sh) adds an unused choice and
checks the consumed prefix, then removes the stop marker and checks for
an error. The [replay campaign](../../properties/README.md#strict-list-replay-after-a-threshold-change)
covers changes to forced markers, bounds and predicates.

Build both workers with `./test.sh` and `sh adapted/test.sh`. From
`properties/`, run with Bash and the pinned oracle

```bash
paths=(--worker ../implementations/cpp/build/check --worker ../implementations/cpp/build/adapted-worker)
python list_replay.py "${paths[@]}"
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --replay-only --check-fixed "${paths[@]}"
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --replay --check-fixed "${paths[@]}"
```

On g++ 14.2.0 each worker matched 112 generated programs, one reduction
and one boundary witness. Before the scheduler change each worker
differed on three histories. Both now pass all seven replay variants,
55 independent replays and 55 changed predicates. The remaining 59
programs passed during generation and supplied no failure blob.

### Integer replay after a predicate change

Both comparison workers retain the passing callback and consumed choices
when an integer lies outside a changed failure interval. Public
`hegel::test` still reports a stale failure. The [worker regression](test_list_replay.sh)
replays 10 with a failure threshold of 11 and again with a failure
interval of 0 through 9. Both return a pass on the original tape.
Rejecting 10 with a divisibility constraint, replaying 21 outside the
draw bounds or truncating the tape each returns an error.

To check wide values as well, run from `properties/` with both workers built.

```sh
python recheck.py reports/signed-wide.json --replay-only --check-fixed \
  --worker ../implementations/cpp/build/check --worker ../implementations/cpp/build/adapted-worker
```

## Counted sequences

The local `TestCase::draw_counted(maximum, sized)` extension returns a
`std::vector<size_t>`. The first choice is the count, followed by one
integer choice per element. Each element ranges from zero through
`maximum`. With sizing enabled the upper bound is divided by the count,
rounding down. A zero count consumes just one choice.

```cpp
hegel::test([](hegel::TestCase& tc) {
    auto xs = tc.draw_counted(6, true);
    tc.assume(xs.size() % 3 == 0);
    if (!xs.empty()) throw std::runtime_error("nonempty multiple of three");
}, {.test_cases=32, .seed=55});
```

This deliberately fails and reduces to three zeros. Use one counted
sequence as the only draw and a verdict based on the count alone.
The maximum is 65 for generation and failures at zero, or ten for
shrinking positive minima. Both APIs run the [same native checks](test_counted.h),
including a predicate change on a real reduced tape and the 74-callback
repeated-element regression at seed 16. See the [shared replay checks](../../properties/README.md#counted-draws-and-replay).

### Can a long recording round-trip unchanged?

The [native example](test_counted.h) replays 1,024 readings. Both the first
and last are 65,600. Use `tc.draw_counted(65600, false)`
to allow each reading to reach the maximum independently.

The uncompressed recording occupies exactly 8,192 bytes. The writer
can refer back 8,171 bytes to the first reading. The test checks
every value and then compares the new recording byte for byte with
the original. Larger recordings use a fallback compressor and may
differ in their encoded bytes.

With Clang 21.0.0, both C++ workers matched 432 histories across all
eighteen counted families from the SBCL and Rust campaigns. The replay
checks covered 128 unshrunk and 64 shrunk tapes per worker. Run these
from `properties/` after building both binaries.

```bash
cpp=../implementations/cpp/build
python report_matrix.py reports/{sbcl-counted,rust-counted}.json \
  --out /tmp/cpp-counted.json --worker cpp "$cpp/check" --worker cpp-adapted "$cpp/adapted-worker"
workers=(--worker "$cpp/check" --worker "$cpp/adapted-worker")
python counted_replay.py reports/counted-replay.json "${workers[@]}"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories "${workers[@]}"
```

## Child streams

Create each child once and draw from it in any order during the callback.
Use a reference for the independent API. The adapted API returns a facade
by value. The same example works with either include path.

```cpp
hegel::test([](hegel::TestCase& tc) {
    namespace gs = hegel::generators;
    auto&& child = tc.branch();
    auto&& leaf = child.branch();
    if (leaf.draw(gs::integers<int>({0,100})) >= 4)
        throw std::runtime_error("threshold");
}, {.test_cases=20,.seed=1});
```

For seed 1 the final draw is 4. Its tape is
`AXicY2RgYGBlhBEMXCCSBQABGwAd`. Use `tc.disable_branch_shrinking()`
for generation and confirmation alone. Child streams are limited to
100 levels. The portable workers generate and replay arbitrary child
schedules of integer and Boolean draws. The reducer supports these shapes.

- One integer at the end of a chain uses the scalar search.
- Two siblings created before either draws can each draw one integer in
  either order. Each signed distance from its nearest endpoint must fit
  the scalar reducer, even when the endpoints themselves need GMP.
- A chain ending in two integer draws can use equal ranges or different
  upper bounds when both lower bounds are zero. Each distance from the
  simplest value is limited to 2^60. The search stops after 500 improvements.

General multi-child shrinking and arbitrary-width search distances
remain open.

Run from `properties/` after building both workers.

```bash
families=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  families+=(--family "$f")
done
cpp=../implementations/cpp/build/check
adapted=../implementations/cpp/build/adapted-worker
python differential.py "${families[@]}" --seed 145253811 --cases 24 --vary-budget --out /tmp/cpp255-streams.json --worker "$cpp"
python differential.py "${families[@]}" --seed 145253812 --cases 24 --vary-budget --out /tmp/adapted254-streams.json --worker "$adapted"
python recheck.py /tmp/{cpp255,adapted254}-streams.json --replay --check-fixed --worker "$cpp" --worker "$adapted"
python clone_prefix.py --worker cpp "$cpp" --worker cpp-adapted "$adapted" --out /tmp/cpp-prefix.json
```

### Two integer draws

The [native tests](test_streams.h) use different draw orders and limits.
With two siblings in 0 through 100 and a failing sum of at least 4, the
reverse schedule reaches `[4, 0]` after 111 callbacks. With one grandchild
drawing in 0 through 255 and then 0 through 9, a failing sum of at least
12 reaches `[3, 9]` after 166 callbacks. Replaying this second failure
with threshold 13 checks that the callback runs again.

Repeat the 17 paired and sibling families from `properties/` with the
worker paths above. Seed 1452573 generated 408 varied-budget programs.

```bash
families=()
for f in $(python -c 'from differential import FAMILIES;print(*(x for x in FAMILIES if x.startswith(("clone-pair","clone-sibling"))))'); do
  families+=(--family "$f")
done
workers=(--worker "$cpp" --worker "$adapted")
python differential.py "${families[@]}" --cases 24 --seed 1452573 --vary-budget --out /tmp/cpp257.json --worker "$cpp"
python recheck.py /tmp/cpp257.json --replay --check-fixed --exact-blob "${workers[@]}"
python recheck.py reports/clone-{pair,limits,sibling-bounds}-before.json --reduced-only --replay --check-fixed --exact-blob "${workers[@]}"
python clone_replay.py /tmp/cpp257.json "${workers[@]}"
```

### Open floating-point endpoints

In a float program, `lo_open` and `hi_open` exclude their respective
bounds. Both default to false. The worker steps inward at the requested
width before deriving the minimum nonzero magnitude. This example
leaves a single value, the smallest positive binary32 subnormal.

```json
{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}
```

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.
Use `build/adapted-worker` in place of `build/check` for the adaptation.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    build/check | grep -o '"verdict":"[a-z]*"'
done
```

Expect `fail` at 34 and `pass` at 35. Both runs admit the total because
34 is divisible by 17. Change the divisor to 3 and remove the `grep`
pipeline to see the rejection error.

## Dependent integers

From properties, replay the [fresh campaign](../../properties/reports/cpp-dependent.json)
and historical inputs with

```sh
python recheck.py reports/{cpp-dependent,dependent-edges,dependent-unsigned,dependent-unsigned-holdout,fsharp-dependent,go-dependent-unsigned-before,nim-dependent-unsigned-before,julia-dependent-unsigned-before}.json --family dependent --family dependent-unsigned --family dependent-edges --family dependent-span --worker ../implementations/cpp/build/check
```

## Signed projection boundary

GCC 14.2 passed `sh test.sh` including the corpus, negative controls and
[wide replay](test_affine_width.sh). The timer and shipping examples
compiled with the guide flags. Removing the remainder and the shipping
rounding term separately aborted at the respective assertions. Such
aborts cannot return replay data. The worker test uses a thrown failure
and checks the changed predicate. Scalar affine operands use native
integer bounds and GMP projections. Run `python residue_wide.py --worker cpp ../implementations/cpp/build/check --out /tmp/wide.json`
from properties.

### Scalar divisors

G++ 14.2 passed `sh test.sh` with 739 runs, 25,261 calls and 198 failure
replays. The manual timer and shipping examples printed their success
messages. Removing `+ rest` and `+ 999` in temporary copies triggered
the respective assertions. As documented, these assert-based mistakes
abort before a tape is available.

From properties, run `python cancel_boundary.py --worker cpp
../implementations/cpp/build/check --out /tmp/cpp-boundary.json`.
The scalar validator now accepts positive GMP divisors through the
same parser as the callback. The counted and collection paths have
separate validators. These results cover scalar windows only.

## Wide raw choices and tuple replay

With GCC 14.2.0, reran the edition 2 timer and shipping programs.
Both passed. The two mistakes, dropping the remaining seconds and
rounding shipping weight down, each aborted at the assertion without a
recording. The worker captures callback choices separately for replay.
`sh implementations/cpp/test.sh` passed from the repository root
including the negative control, 739 runs, 25,261 calls and 198 replays.

From properties run
`python giant_copy.py --worker cpp ../implementations/cpp/build/check --out /tmp/cpp-copy.json`.
Repeat with `--seed 0` for singleton cancellation and a changed upper limit.
Both APIs share the C++ engine and worker codec. This extends raw affine
bounds to GMP and tests lexicographic tuple replay for Boolean and integer
leaves. Tuple failure search and general heterogeneous ordering remain open.

## Forced Boolean replacement

Reran `sh implementations/cpp/test.sh` with GCC 14.2.0 after
changing the shared replay engine. All 739 runs and 198 failure replays
passed. Both edition 2 programs (timer and shipping) passed. The
mutations, omitting the remaining seconds and rounding weight down, each
aborted at its assertion. An abort produces no recording.
From properties run
`python inner_prefix.py --worker cpp ../implementations/cpp/build/check --out /tmp/cpp-inner.json`.
Repeat with seed zero for the one-flag recording and repaired predicate.
These checks cover explicit replay. They leave general tuple shrinking open.

## Dependent filters and replay

GCC 14.2.0 passed the native test script, including 739 corpus runs,
25,261 calls and 198 replays. Timer passed. Dropping the remainder failed the seconds assertion.
Shipping passed and removing the rounding term broke the capacity
assertion. The shared test_dependent_replay.sh rejects both earlier
workers. At seed 7, budget one and bounds −1 through zero, the
even filter rejects [0, −1, −1] and accepts [−1, 0, 0].
AXicY2YAAi5GIPEfQkF5DAAQ/wEk fails at zero and passes at one.

From properties run dependent_switch.py with the worker built above
and seeds 1513101, 1513257 and 0. All 121 requests matched. The
two original dependent_history.py seeds matched 140 rows. These
tests cover filtering and final replay. Exact shrinking of dependent
failures remains unverified.

### Observing rejected dependent recordings

Manual edition 2. G++ 14.2.0 passed `sh test.sh`, timer and shipping. Omitting the
remainder and removing +999 both failed. The manual uses assert, which
aborts before recording. The worker tests use catchable failures.

From properties run `python dependent_gate.py --seed 0 --worker cpp
../implementations/cpp/build/check --out /tmp/gate.json`. The worker reports
the rejected callback only with `observe_rejection` enabled. An incomplete
triple or stale final choice remains a replay error. The check covers
completed recordings. F342 search histories remain open.

### Wide list totals

G++ 14 passed test.sh (739 runs and 198 replays), timer and shipping. Removing the remainder or +999 aborted on an assertion. The manual assertions abort before recording.

From properties run
`python list_total.py --worker cpp ../implementations/cpp/build/check --out /tmp/total.json`.
Filtered generation without a failure window is supported. General filtered failure reduction remains open.

## Binary32 overflow replay (F489, F490, F499, F501, F502)

Ran `sh test.sh` (C++20). The native test replays a negative zero ceiling,
a cancellation tie and the adjacent mantissa, then inverts the predicate.
Both README programs passed. Dropping the remainder broke the timer assertion and removing the rounding term broke shipping. Built each with `c++ -std=c++20 -ffp-contract=off -Iinclude lesson.cpp -lz -lgmpxx -lgmp -o lesson` and ran `./lesson`. Both APIs share the C++ engine.

The [paired campaigns](../../properties/README.md#rechecking-the-endpoint-repair)
matched both seeds on all 29 subsets for this path. These finite tests
cover the selected replay boundaries. They leave general shrinking open.

## Float tuple replay

G++ 14.2.0. Both edition 2 examples passed. Omitting leftover seconds and removing shipping rounding both aborted at the assertion. Aborts do not yield replay data.
Run `sh test.sh` here. 739 corpus runs and 198 replays passed.

[Tuple comparisons](../../properties/README.md#float-tuple-replay-repairs) cover 496 replays per tested path.
The two C++ workers share partial ordering in worker_codec.h. These checks do not establish general mixed tuple
generation or shrink parity.

## Scalar and singleton float replay

G++ 14.2.0. Both edition 2 tasks passed. Omitting leftover seconds and removing shipping rounding both aborted at the assertion. Aborts do not yield replay data.
Run `sh test.sh` here. 739 corpus runs and 198 replays passed.

[Replay checks](../../properties/README.md#scalar-and-singleton-repairs) cover 622 earlier outcomes and 336 new
steps per path. The standalone worker validates the float generator separately from its predicate. Both C++ paths use the same GMP comparison and endpoint validation. The C++ callback test verifies the raw choice before narrowing.
The wire protocol does not distinguish exception types on rejected
requests. Exact shrinking at the largest finite value remains open.

## Float span copies

The shared proposal engine now checks float constraints and caches raw tapes, including tapes without integer or Boolean slots.
[Both seeds](../../properties/README.md#raw-float-span-copies) matched all 216 steps per path. The probes cover generation and replay only.
The standalone verifier passed 739 runs, 25,261 calls and 198 replays. Timer and Shipping passed and both prescribed changes failed. Run the corresponding worker from properties with check_float_verdict.py as shown in the linked instructions.
