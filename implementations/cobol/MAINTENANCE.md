# Maintenance

## Run a paragraph as a property

`make test` builds [addition](examples/example.cob), [making change](examples/change.cob)
and [the native runner checks](property-tests.cob) with GnuCOBOL 3.2 and
`-lz`. The [mutation test](property-check.sh) builds temporary copies,
introduces the two manual defects and checks the reduced witnesses, exit
statuses, replay after repair and malformed recording path.

Include [property-data.cpy](property-data.cpy) in working storage and
[property.cpy](property.cpy) after the application's paragraphs. Set
`ah-min`, `ah-max`, `ah-seed`, `ah-budget` and optionally `ah-arity`
(default 1). A property reads `ah-input` and sets `ah-failed` on a
counterexample. Treat inputs and runner settings as read-only in the
callback. Initialize application fields on every invocation.

* `ah-check` counts generated cases in `ah-cases` and stops at the first
  failure. `ah-initial-blob` holds the original input. The runner retries
  the property, searches for a smaller failure, then reruns the final
  input. `ah-probes` counts these additional calls. Set `ah-shrink` to 0
  to keep the first failure without extra calls.
* With one input, the [scalar reducer](scalar.cpy) confirms the failure
  five times before trying smaller choices. It caches verdicts during
  search, then invokes the property again on the final value. The worker
  can reject a candidate after projection. Public paragraphs still
  distinguish only passing and failing inputs.
* With multiple inputs, for each coordinate try zero clamped to the shared interval. If it
  passes, bisect between that point and the failing value. Repeat the
  sweep after progress. This is a local search for deterministic
  paragraphs. Neither global minimality nor the reference shrink trace
  is guaranteed. No failure identity is available beyond the verdict.
* Read `ah-blob` for the final V1 recording. Each of the 1 to 128
  integers uses the shortest signed little-endian representation. The
  existing recorder handles compression. Load a saved string into
  `ah-blob` and perform `ah-replay` to validate the tape, consume the
  requested prefix and call the property once. `ah-failed` confirms
  failure. `ah-fixed` means this input passed. A valid unused suffix
  drops out of the returned recording.
* `ah-invalid` means invalid settings or an incompatible tape.
  `ah-unstable` means a confirmation passed unexpectedly.
  The original recording remains available in `ah-initial-blob`.
  The paragraph API has no rejection signal or dynamic draw sequence.
  Use the separate counted procedures for length-dependent packets.

## Read just the first two prices

A receipt stores three prices in cents, 7, 9 and 255. You want to check
whether the first two reach 16 cents. Set both length bounds to two and
limit each price to nine cents. After `make test`, run these two checks
against the same recording.

```sh
build/worker <<'JSON'
{"op":"replay","program":{"kind":"list","lo":0,"hi":9,"minimum":2,"maximum":2,"fail_at":16},"blob":"AXicY2YAAi5GIMEOoTgZuJiA1H8GAAT4ATU="}
{"op":"replay","program":{"kind":"list","lo":0,"hi":9,"minimum":2,"maximum":2,"fail_at":17},"blob":"AXicY2YAAi5GIMEOoTgZuJiA1H8GAAT4ATU="}
JSON
```

The first check fails at exactly 16 cents. Raising the threshold to 17
makes the second pass. Both show one list draw, `[[7,9]]`, two integer
choices, and a shorter recording, `AAIAAAAACgEAAAAHAAoBAAAACQ==`.
Change both length bounds to three. Now the worker must read 255,
which is outside the permitted range, so it rejects the recording.

To try this in COBOL, use the copybooks from the negative balance example.
[The native checks](recording-tests.cob) include this case.

```cobolfree
    move 'AXicY2YAAi5GIMEOoTgZuJiA1H8GAAT4ATU=' to rec-blob
    move '0' to rec-low
    move '9' to rec-high
    move 2 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 1 stop run returning 1 end-if
    if rec-list-sum >= 16 display 'Reached 16 cents' end-if
```

Read the prices from `rec-element(1)` through `rec-element(rec-list-size)`.
The list can contain zero to 128 integers in the signed 32-bit range.

## Why does sharing the limit change the result?

A meter trips when its readings add up to at least 13. Use the same seed
twice and give each run one sample. In the first run, each reading can
reach 10. In the second, the readings share that limit.

```sh
build/worker <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event keep those same readings. The second run caps each reading at
`floor(10 / 3) = 3`. It draws **2, 1, 1** and passes.

In COBOL, set `ah-total-only` to 1, `ah-fail-at` to 13 and
`ah-fail-through` to 100. After drawing, move `ah-count` to
`ah-consumed` and perform `ah-judge-counted`. Read the total from
`ah-subject`. The [native test](tests.cob) shows how to confirm
the failure with `ah-reduce-counted`.

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
build/worker <<'EOF'
{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":true,"fail_at":1}}
EOF
```

The first packet `[3,1,10,4]` contains three readings totaling **15**.
An empty packet passes. Keeping just the first reading still trips the
meter, and changing that reading to zero makes the check pass. The final
`[1,1]` means one reading of **1**.

Change the seed to `275`. This time the readings are **7, 3, 3**.
Look for the two accepted steps. First the meter still trips on **7**
alone, then it still trips when the reducer lowers **7** to **1**.
The two interrupted `[7]` attempts between them treat 7 as a count
without any readings to follow it.

## Does the count belong in the total?

The saved choices are `[2, 3, 4, 8]`. The first number says to read two
values. Their total is **7**. The trailing 8 belongs to an older check
and drops out of the new recording.

```sh
build/worker <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return the draws `[2, 3, 4]` and the same shorter
recording. Change `multiple_of` to 2 in the second request. A total
of 7 fails that filter, so the worker returns an error before checking
the failure window.

After `rec-replay-counted`, read `rec-list-sum` or check the total directly.

```cobolfree
    move 1 to rec-by-total
    move 7 to rec-multiple
    move '7' to rec-fail-at rec-fail-through
    perform rec-check-counted
    if rec-ok = 1 and rec-failed = 1 display 'Exactly seven' end-if
```

A rejected filter sets `rec-ok` to zero. Set `rec-by-total` to zero to
check the count again.

## Compare traces

Run `make` here, then from `properties/` run

```sh
python matrix.py --worker cobol ../implementations/cobol/build/worker --out /tmp/cobol-matrix.json
python differential.py --family boolean --family integer --family weighted --family probability-edges --family probability-neighbors --seed 1465052 --vary-budget --cases 12 --out /tmp/cobol.json --worker ../implementations/cobol/build/worker
```

The native worker matched 60 fresh varied-budget histories with
hegeltest 0.6.1 and libhegel 0.53.8. Integer intervals can span the
full signed 16-bit range from −32,768 through 32,767. The protocol adapter targets
scalar requests below 8,192 characters with budgets through 1,000.
It includes rejection filters, health checks and exhaustion. Wider
intervals, arbitrary compound generators, general shrinking and independent
corpus verification remain open.

## Keep a Boolean stream across tuple levels

This example draws a fair flag, two forced endpoints and a second fair
flag. Both fair flags use the same test case. The result is
`[false, [true, false, true]]`. All four choices appear on the tape.

```sh
build/worker <<'JSON'
{"seed":3,"budget":1,"program":{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"tuple","parts":[{"kind":"weighted","p":1.0},{"kind":"weighted","p":0.0},{"kind":"boolean"}]}]}}
JSON
```

The worker accepts nonempty tuples up to 32 levels including
leaves, 64 Boolean or bounded integer draws and budgets from one
through 1,000. The worker matched
the 192 plain, forced, fair and weighted insertion histories with seed
1465061.

## Copy a flag and a bounded integer together

With seed 1467011 and budget 11, draw two pairs. Each starts with a
fair flag. The first integer ranges from 33 to 36, the second from
65 to 68. Callback 10 gives `[[false,35],[true,67]]`. The scheduler
copies the first pair into the second because both start with the
same probability. The copied 35 falls outside the second interval.
The worker restores it to 66, one step from the simplest value 65.
Callback 11 gives `[[false,35],[false,66]]`.

Reversing the fields puts the two different integer bounds first,
preventing that whole-pair copy. The [tests](tuple-check.sh) also
exercise a nested negative interval where the replacement is −66.

## Send two recordings in a row

A 1,024-byte integer recording can require more than 8,192 characters
when the request repeats the value as two decimal bounds and a failure
threshold. The worker reads line-sequential records and consumes all
pieces of an oversized request before returning one error. The next
line starts a new case. Run `make test` to check this with a 9,500-character
request, a 71,000-character request and a final short request.

## Mapped filters

Run the affine_filter.py campaign in properties with this worker. It
checks the callback projection separately from its underlying integer
and counts valid inputs after applying the filter. The fresh batch
matched all 54 requests. Both manual exercises passed and their
documented defects failed. This check covers generation only.

## Changing an integer formula during replay

Affine replay checks the projected decimal against a positive divisor
of at most 18 digits before applying the failure window.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.

## Signed scalar checks

GnuCOBOL 3.2.0 passed both manual tasks with `make -B test`. Subtraction
failed on 0 and −1. Dropping the remainder failed on one cent and
reproduced from `AAEAAAAACgEAAAAB`. The repaired example reported
`Change not reproduced`. The signed regression also replays −3 under
two predicates. This Debian build warned about libxml 2.12 headers with
runtime 2.9 on stderr. These tests use no XML.

From properties run
`python filtered_precision_history.py --worker cobol ../implementations/cobol/build/worker --out /tmp/precision.json`.
The original checks used intervals within −32,768 through 65,535 and
18-character affine operands. See Low-bit shrinking for the expanded
worker domain. Failure limits use the 4,096-character replay comparator.
A single observation of a rejected replay requires `observe_rejection`.
Generation with integer weights or a custom shrink target remains unsupported.

## First diffuse integer

With GnuCOBOL 3.2.0, `make -B test` passed both manual tasks. The
subtraction mutation still failed at 0 and −1. Dropping the remainder
failed at one cent and the saved case stopped failing after repair.
The signed recording regression also shrinks 65535 to 65499, replays
that failure and checks the same blob under a different predicate.
The tuple regressions exercise 32768 in isolation and 65535 followed
by 71. Bounds above 65535 and below −32768 remain unsupported in tuple
generation. Replay can read larger integers separately. The local
libxml version warning on stderr persisted.

From properties run
`python diffuse_history.py --seed 1495001 --worker cobol ../implementations/cobol/build/worker --out /tmp/diffuse.json`.

## Tuple replay and adjacent flags

GnuCOBOL 3.2.0 with zlib. Run `make -B test` here. Addition and Change
passed. Subtraction failed at 0 and −1. Omitting the remainder failed
at one cent, reproduced on AAEAAAAACgEAAAAB and stopped reproducing
after repair. The libxml 212 versus 209 warning persisted on stderr.
The recording suite checks slot replacement, repeated forced extension,
type and range errors and ordinary exhaustion. The worker regression
uses a changed bound inside a nested tuple. Replay supports the existing
integer, affine and Boolean product plan. Neither general tuple shrinking
nor products of text or floats are covered.

From properties run
`python flag_runs.py --worker cobol ../implementations/cobol/build/worker --out /tmp/flags.json`.
Seed 1498001 matched 60 requests. The earlier 48-request version missed
a change to proper prefix ordering. The longer subset caught it in all
12 programs. The first forced-product batch matched 80 requests and
mapped_replay.py matched 232 historical steps.

## Projection edges

With GnuCOBOL 3.2.0 run `make -B test`. Addition and Change passed.
property-check.sh detected the two manual defects at (0, −1) and one
cent. AAEAAAAACgEAAAAB reproduced the faulty change and missed the
repair. The runtime warned about libxml 209 versus build version 212.
From properties run `python -m unittest check_cobol_products` and
`python projection_edges.py --worker cobol ../implementations/cobol/build/worker --out /tmp/cob.json`.
The three historical tests passed. Seed 1500011 moved from 0 to 72
matches. Changing display-integer to rec-order > 0 lost all 24 events
at signed tag equality. The worker still limits raw tuple leaves to
−32768 through 65535 and does not widen public packed decimal maps.

## Shifted single inputs

GnuCOBOL 3.2.0 passed `make -B test` with the libxml 212 versus 209
warning. The two edition 2 examples passed. property-check.sh caught
subtraction at (0, −1) and lost change at one cent. Replaying
AAEAAAAACgEAAAAB failed before the repair and missed after it.
property-tests.cob now shrinks to 4611686018427387905, checks the
exact blob, replays the failure and raises its threshold by one.
It also round trips the signed minimum and rejects 98,305 values.

From properties run
`python shifted_filter.py --worker cobol ../implementations/cobol/build/worker --out /tmp/shift.json`.
The first seed moved from 40 to 108 exact results. Seed 1501187 also
matched 108. The signed 64-bit expansion applies to one raw input.
Tuple bounds and the scalar cache capacity remain unchanged. Decimal
interpolation can still differ near rounding and sampler boundaries.

## Identity at the 32-bit minimum

GnuCOBOL 3.2.0 moved binary-long-long −2147483648 to packed decimal
as −18446744071562067968. The raw choice remained correct. Multiplying
by one before assignment preserved the value. From properties run
`python signed_conversion.py --worker cobol ../implementations/cobol/build/worker --out /tmp/identity.json`.
The initial nine checks passed. Two subsequent one-case reductions also matched. The two 48-input batches at seed 1501351
also passed after repair. Repeating `make -B test` ran both edition 2
examples and caught both described defects at (0, −1) and one cent.
The one-cent replay missed after repair. The libxml version warning
remains. Other compiler versions may handle direct conversion differently.

## Outer CDF rounding

GnuCOBOL 3.2.0 passed `make -B test` including both edition 2 examples.
The subtraction mutation failed at (0, −1) and missing remainder at
one cent. Replaying AAEAAAAACgEAAAAB failed again and missed after repair.
The libxml 212 versus 209 warning persists. Paragraph tests pin both
signs at 2⁴⁷ and replay the positive value against a changed predicate.
From properties run `python check_shifted.py --worker ../implementations/cobol/build/worker`
and `python check_shifted_tail.py --worker cobol ../implementations/cobol/build/worker`
with and without `--sweep` on the latter. The cutoff law catches changing
the multiplier in tail-draw from 10¹³ to either 10¹² or 10¹⁴ and removing
nearest-even rounding in tail-round. Decimal EXP and LOG and the final
interpolation remain possible sources of differences. This does not
extend the scalar span or tuple bounds.

## Low-bit shrinking

GnuCOBOL 3.2.0 passed both edition 2 examples in `make -B test`.
Subtraction failed at (0, −1), dropping the remainder at one cent.
AAEAAAAACgEAAAAB reproduced the latter and missed after repair. The local
libxml 212 versus 209 warning persists. The worker's new coefficient and
interval limits are in NATIVE.md. In properties run
`python masked_distance.py --seed 0 --worker cobol ../implementations/cobol/build/worker --out /tmp/byte.json`.
Seed 1036 exercises collisions in the reducer as it shrinks 204663 to 119.
Also run without the seed and with masked_compact.py. The initial
batches at seeds 1505101 and 1505257 refused wide generation at
origins near 2⁵³ and 2⁶⁰. The far-tail uniform fallback assumes small
cardinalities there. Centered floating-point inversion remains approximate.

## Distant distribution windows

Rechecked both edition 2 examples under GnuCOBOL 3.2.0 with
`make -B test`. Subtraction failed at (0, −1), omitted remainder at
one cent. The same blob reproduced the latter and missed after repair.
The libxml version warning remains. The worker now measures tail mass
for wider windows and handles 33-digit products for uniform sampling.
From properties run `python cdf_distant.py --worker cobol ../implementations/cobol/build/worker --out /tmp/far.json`
at seeds 1506101 and 1506257. The shrink prefix schedule now increases
its step at 16 and 32 retained bits. Decimal LOG and EXP can differ from
binary64 near ties. The public interval limit remains unchanged.

### Dependent recordings

GnuCOBOL 3.2.0 passed `make -B test` with both edition 2 examples.
Subtraction failed at zero and −1. Dropping the remainder failed at
one cent, reproduced on AAEAAAAACgEAAAAB and passed after repair.
The local compiler warned about a libxml version mismatch.

From properties run `COBOL_WORKER=../implementations/cobol/build/worker
python -m unittest test_dependent_decimal`. Three integer choices use
the same decoder as scalar replay. There is no list sum or conversion
to an 11-character element. The worker requires a failure threshold
and accepts positive divisors of up to 18 decimal digits. Dependent
generation and shrinking remain unsupported.

### Long division on replay

GnuCOBOL 3.2.0 passed `make -B test` including both edition 2 examples,
the subtraction defect at zero and −1 and the missing remainder at one
cent. AAEAAAAACgEAAAAB reproduced the defect and passed after repair.
The local libxml version warning persists. Run from properties with
`python dependent_modulus.py --worker cobol ../implementations/cobol/build/worker --out /tmp/modulus.json`.
The 18-digit divisor limit now applies to generation and counted replay.
Scalar, affine and dependent replay allow 4,096 digits within the input
buffer. Earlier records above describe the previous worker.

### Long division during generation

The same divisor parser now serves scalar and affine generation,
including the predicate used during reduction. Counted programs retain
the 18-digit bound. GnuCOBOL 3.2.0 passed the full make test above,
both manual mutations, the one-cent replay before and after repair,
and all 48 requests from `python divisor_edge.py --seed 0 --worker
cobol ../implementations/cobol/build/worker --out /tmp/edge.json`
from properties. The libxml version warning persists.

### Wide list totals

GnuCOBOL 3.2 passed make -B test. Subtraction failed at zero and −1. Dropping the remainder failed at one cent. The libxml version warning persists. AAEAAAAACgEAAAAB reproduced the second defect and passed after repair.

From properties run
`python list_total.py --worker cobol ../implementations/cobol/build/worker --out /tmp/total.json`.
The new copybook entry accepts at most 128 signed 64-bit elements. build/recording-tests checks cancellation, a forced stop, the shortened tape and the repaired window.
