# Common Lisp (SBCL) implementation notes

**From scratch.** This frontend introduces a Common Lisp API. There is no
upstream Lisp frontend in the pinned battery.

**Native entry point.** [hegel.lisp](hegel.lisp) loads Common Lisp code for
randomness, replay, reduction and execution. The JSON adapter and frozen
verifier are separate. The engine never reads fixtures.

**Source evidence.** The implementation follows the algorithms exercised
by Aufheben's Elixir and Python engines. See the [Hegel notice](LICENSE.hegel).
The numerical tail calculation uses [SunPro range reduction](LICENSE.expm1).
The [short DEFLATE encoder](deflate.lisp) follows miniz_oxide 0.8.9 under
its [license](LICENSE.miniz). System zlib provides decompression and
fallback compression. SBCL's binary logarithm primitive is used directly
to keep sampling stable at wide integer bounds.

**Scope.** See the [test commands and current limits](MAINTENANCE.md).
The [inventory](../PORTS.md) describes the other language paths.

## Collection choices

The [engine](engine.lisp) implements position sampling, dependent
generators, duplicate limits and filter attempts using the same local
choice source as scalar draws. Its attempt grouping and cache of
interrupted tapes follow the [native Python runner](../python/hegel/engine.py).
The [adapter](portable.lisp) maps sets to sorted integer vectors with
a type tag and emits dictionaries as JSON objects. These conversions
preserve the chronological choices in the observer.

The [fixed pair reducer](shrink.lisp) uses the same integer magnitude
passes as scalar reduction. The search order and joint changes follow
the [Clojure](../clojure/src/aufheben/shrink.clj) and [Zig](../zig/src/shrink.zig)
algorithms. All proposals run in SBCL. A cached failing inspection can
be adopted later without another callback. The improvement limit counts
those adoptions as well.

The [vector reducer](list-shrink.lisp) runs in SBCL. Its repeated
choice search follows `delete_between_repeats` in libhegel 0.53.8
(`libhegel/src/native/shrinker/deletion.rs`). Compare the local
[Clojure reducer](../clojure/src/aufheben/shrink.clj). A candidate
cut is tried once per pass. Different cuts can still exhaust the
tape at the same point and must each produce an interruption.

The [variable list reducer](list-shrink.lisp) tracks progress after each pass.
Passes that shortened the list run first on the next sweep, followed
by passes that improved values and then by idle passes. Ties retain
their previous order. Moving a sum between positions has its own
priority, separate from lowering two values together. Fixed pairs
take a separate path because they have no continuation flags.

For F220, [the engine](engine.lisp) reconstructs required continuation
flags during explicit replay. A present record consumes one slot even
when it has a different type. Reaching the maximum or exhausting
duplicate retries forces a stop, including on a tape with no final
record. A non-forced decision still requires a Boolean. The
[native tests](tests.lisp) compare the consumed tape with the canonical
one and check missing and out-of-range elements.

## Recursive generators

The [binary tree generator](tree.lisp) follows the [Python depth and leaf
model](../python/hegel/recursion.py) for two-child branches. Each completed
branch has exactly two children, so the estimated arity stays at two.
Attempts that run out of leaves retain their partial choices and spans.
A separate Boolean at the end of a complete tree can request a retry
without consuming a random word. The generator halves the target on
each retry and forces that Boolean to false after two completed retries.

The root and recursive calls share a mutation group. Pair spans and
primitive choices have distinct groups. Replay uses the same generator
and validates the forced choices, including the depth limit. The worker
exercises integer leaves. General recursive failure reduction and other
branch arities remain untested.

## Counted draws

[The reducer](counted.lisp) follows the pass order investigated in the
[native Python port](../python/hegel/counted.py). It discovers the first
failing count by invoking the Lisp property on shorter prefixes. Fresh
continuations use child streams. Incomplete attempts retain their draws
and stop when the supplied prefix runs out. Replay checks the current
element bound before exposing the consumed choices. The [guide](MAINTENANCE.md#counted-integer-draws)
describes the count-only restriction.

### IP addresses and UUIDs

The [Common Lisp generators](addresses.lisp) use the ordered network
bases and host widths from libhegel 0.53.8 via the [TypeScript port](../typescript/src/addresses.ts).
The local [engine](engine.lisp) records each component word as an
integer node. The raw components have no independent spans to copy
during mutation. Treating two UUID words as ordinary integer draws
can replace one with the other after ten valid cases. At seed
10615391314450644878, the eleventh version 1 UUID must be
`00001307-7775-1000-8002-000000000000`.

The [worker](portable.lisp) removes colons from expanded IPv6 strings
and hyphens from UUIDs to expose the portable hexadecimal representation.
IPv4 stays in dotted decimal form.

[Sized choices](sized.lisp) sample octets and Unicode scalars natively
and record a copy of each value before the callback can modify it.
The string constant pool follows Hegel's selection order under its
[MIT license](LICENSE.hegel). The JSON adapter encodes octet vectors
as Base64.

The [tape codec](tape.lisp) uses tag 3 for specialized octet vectors
and tag 4 for strings. It checks payload lengths before allocation and
rejects surrogate or out-of-range UTF-32 values. A single failing byte
or string choice can be confirmed and replayed without minimization.

## Floating-point choices

The [generator](floats.lisp) follows Aufheben's
[Python algorithm](../python/hegel/floats.py). It uses the 17 weights
drawn for each child stream, including categories for endpoint neighbors,
fractional and integral values, and exponent transitions. SBCL primitives
preserve signed zeros and both quiet and signaling NaN payloads. Only
the draw masks overflow, underflow and invalid-operation traps. The
choice codec saves the raw binary64 payload in tag 2, little endian.

Two implementation details affected conformance. The domain must reject
both zero signs before distinguishing their order when the interval
excludes zero entirely. Also, SBCL 2.5.2 can read decimal `4.4e-323` as
eight units of the smallest subnormal. The nearest value is nine units.
The [protocol parser](json.lisp) rounds decimal subnormals directly to
units of 2⁻¹⁰⁷⁴ using integer arithmetic.

### Child streams

`clone-stream` forks the parent RNG using four words and shares only
the case distribution weights. Children have independent trial state,
choice tapes and spans. The callback can alternate draws between live
children. [engine.lisp](engine.lisp) captures these draws in callback
order and freezes the nested records in creation order. The scalar
shrinker descends through child boundaries and replays each interrupted
candidate. The 8,192-byte encoder follows the same bounded match search
as the Python implementation. The header limits codes to seven bits. Larger blocks
still use system zlib and may produce different bytes.

The [child reducer](child-shrink.lisp) minimizes two integer choices
in one child with common bounds or independent zero-based limits. It
also handles one integer per sibling created before either draw. It
shares the scalar reducer and the descent scheduler, with separate
outcome caches for completed pairs. Arbitrary mixed shrinking is open.

[The portable adapter](portable.lisp) allows fixed and variable integer
vectors during replay even when fresh failure reduction is unavailable
for that length or for a negative lower bound.
[The regression test](prefix-tests.lisp) checks the consumed records and
both verdicts and confirms that the fresh search restriction still applies.

### Replay by total

The `counted-sum` replay path reuses the counted reader. Divisibility and
both failure bounds apply to the consumed readings’ sum. The leading
count and unused suffix contribute nothing.

To [keep the first failure](examples/README.md#keep-the-first-failing-total), set
`shrink: false`, `lo = 0`, `hi` from 1 through 10 and a budget from 1
through 24. The first failing total triggers four confirmations and
a final replay of the same choices.

[Empty basket shrinking](examples/README.md#shrink-to-an-empty-basket) requires
`shrink: true`, `lo = 0`, `fail_at = 0` and an interval that includes
zero. With budgets 2 through 33, `hi` can range from 0 to 65. With
one random draw, the upper limit is 10.

[One retained price](examples/README.md#keep-one-price) covers `shrink: true`,
`fail_at = 1`, `lo = 0` and `hi` from 1 through 10. The first failing
packet must start with a positive price, and one must fail on its own.
[Lowering a larger price](examples/README.md#lower-the-first-price) restarts
the count probes with that price reduced to one. Deleting the original
count gives two interrupted reads unless it equals the first price.
A zero first price and higher failure thresholds remain unsupported.
