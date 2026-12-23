# Ruby implementation notes

## Ruby meganemura

**From scratch.** Aufheben independently implements part of the API provided by [meganemura/hegel-ruby at `cdf4dccd`](https://github.com/meganemura/hegel-ruby/tree/cdf4dccd8ffa33e53d7c1241d9fe64cd36c9cd0c).

The local entry point implements the API subset over the shared Ruby engine in `lib/`. Use one load path per process.

**Source evidence.** Generator tests adapt examples from the original generator and conformance tests. A shared API name does not establish source reuse. See the [license](meganemura/LICENSE.txt) and [engine notice](LICENSE.hegel).

**Native entry point.** [`meganemura/lib/hegel.rb`](meganemura/lib/hegel.rb) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/95fc231ef096e978a7aa77ad399bcc159e3fda1c).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/meganemura.json).

**Scope.** Derandomization uses seed zero. Reporting and settings are partial.

## Ruby meganemura-adapted

**Native adaptation.** This frontend retains code from [meganemura/hegel-ruby at `cdf4dccd`](https://github.com/meganemura/hegel-ruby/tree/cdf4dccd8ffa33e53d7c1241d9fe64cd36c9cd0c).
The [entry point](meganemura-adapted/lib/hegel.rb) loads selected
[syntax methods](meganemura-adapted/lib/hegel/syntax/methods.rb) and
[generator classes](meganemura-adapted/lib/hegel/generators.rb).
The integer class retains the upstream width dispatch. Both branches use
Ruby integers. The test case owns spans and the native controller handles
array sizes and uniqueness. The public runner is shared with the scratch
frontend. The [generator tests](meganemura-adapted/test/hegel/test_generators.rb)
retain upstream test bodies with a local assertion helper.
See the [MIT license](meganemura-adapted/LICENSE.txt).

The [unmodified original](../../baselines/reports/meganemura.json) has
a separate report. Its native extension is absent from this adaptation.
Compare the files with `python3 implementations/provenance.py ruby --diff`.

## Ruby hiasinho

**Native adaptation.** This frontend retains code from [hiasinho/hegel-ruby at `35927a2f`](https://github.com/hiasinho/hegel-ruby/tree/35927a2f4bde5af2de485ad9b4495ba6da108e6d) and uses a native engine.

The earlier API has a separate Ruby facade over the same engine. Native::Error is a compatibility exception.

**Source evidence.** The integers, arrays and test methods in lib/hegel.rb match the original. The public API and runner tests were adapted. The engine identity assertion now checks aufheben-ruby. See the [license](hiasinho/LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`hiasinho/lib/hegel.rb`](hiasinho/lib/hegel.rb) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/95fc231ef096e978a7aa77ad399bcc159e3fda1c).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/hiasinho.json).

**Scope.** The original uses libhegel 0.44.0. This port targets the shared oracle.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py ruby --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](lib/short_deflate.rb) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. The three-byte
hash chain limits probes in groups of three and checks for a longer
match one byte ahead for lengths below 128. Native tests check exact
bytes for a 258-byte match and distances of 288 and 1,000 bytes.

A list of 64 signed readings at seed 713414 exposed a second limit.
The table describing the compressed block needed an eight-bit code where
DEFLATE allows only seven. The writer now redistributes those lengths,
giving shorter codes to more frequent symbols. A reduced 31-reading
test checks the exact recording and decodes it back to the original values.
Bodies above 8,192 bytes still use the existing compressor. Exact output
there is unverified. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

## Shared branch extension

Both APIs use the same local [test cases and tape codec](lib/choices.rb).
The [stream](lib/stream.rb) spawns child state without resampling weights.
The [runner](lib/engine.rb) confirms generation-only clone failures before
replay. The two span labels per direct primitive draw identify the pinned
oracle's public draw and underlying primitive. They are observation metadata.

## Nested scalar shrinking

The [shared reducer](lib/shrink.rb) runs child deletion passes at each
level and retries the remaining passes after an improvement. Incomplete
tapes re-enter the callback, including attempts that delete the same
child repeatedly. [Both Ruby APIs](test/branch_api_test.rb) infer this
behavior from the choices. Their public keyword lists are unchanged.

## Sibling reduction

The [sibling reducer](lib/siblings.rb) caches complete ordered pairs and
calls the original property on interrupted attempts. It reuses the
[scalar passes](lib/shrink.rb) on one child at a time. The [test case](lib/choices.rb)
tracks whether the property began drawing before it created both branches.
Only two root children with one integer each enter this reducer.

## Pair reduction inside one branch

The [pair passes](lib/branch_pair.rb) use the shared nested deletion
schedule and integer minimizer. They check each position's bounds,
move value between the draws while preserving their sum, and retry
both draw and primitive spans when reordering hits an invalid value.
The [verifier](verify.rb) now runs the entire frozen clone suite.

## Counted draws

The [local helper and reducer](lib/counted.rb) run the user's callback
with changed prefixes, bounded continuations and strict replay. The helper
records a standalone counted shape on the test case. It leaves the public
runner signatures and ordinary scalar draws unchanged. The [worker](portable.rb)
uses the same helper as both public APIs.

## List pass order

The Ruby [shrinker](lib/shrink.rb) follows the stable priorities in
libhegel 0.53.8 `libhegel/src/native/shrinker/scheduling.rs`, as in the
[Go](../go/shrink.go) and [Racket](../racket/shrink.rkt) ports. Each
sweep promotes passes that shortened the list, then passes that changed
its values, preserving the previous order among ties. Transferring a
value between positions and lowering both receive separate priorities.
The [native regression](test/native_test.rb) checks callback order
following a deletion, the full length of the trace and failure replay.

**Binary32 overflow.** With Ruby 3.4.6 on Linux x86-64, `pack("g")`
returned infinity for a magnitude one binary64 step below the binary32
overflow midpoint. The [shared distribution](lib/floats.rb) rounds the
interval above the largest finite binary32 number and below that midpoint
to the finite endpoint with the original sign. The midpoint itself still
overflows. [Replay tests](test/native_test.rb) preserve the raw word.
This change covers both native Ruby paths. Upstream bindings are unchanged.

### Replay by total

The `counted-sum` replay path reuses the counted reader. Divisibility and
both failure bounds apply to the consumed readings’ sum. The leading
count and unused suffix contribute nothing. With `shrink: false`,
generation stops at the first failure. The engine replays the failure with `shrink_counted: false`.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.
