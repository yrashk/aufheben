# Logtalk implementation notes

**From scratch.** [hegel.lgt](hegel.lgt) defines a message-based property
runner for the SWI-Prolog backend. [loader.pl](loader.pl) loads the shared
[SWI-Prolog engine](../prolog/NATIVE.md) into that same process. The
property loop calls its sampler and sends `holds/1` to a Logtalk object.
The JSON-lines tests call the same Prolog protocol through a Logtalk
message. These results measure a shared engine. There is no upstream
Logtalk binding in the pinned inventory.

The [product runner](../prolog/products.pl) handles nested tuples in the
shared engine. The loader routes property callbacks back through Logtalk's
message dispatch. This lets the public API observe copy proposals in the
same order as the JSON-lines endpoint.

IP addresses and UUIDs use the shared [address grammar](../prolog/addresses.pl).
[Object tests](properties.lgt) check both endpoints of a /31 network,
UUID version and variant bits, and the first dotted address that fails
a property expecting packed IPv6.

The shared [float generator](../prolog/floats.pl) applies open endpoints
at the declared width. The [property object](properties.lgt) checks the
projected SWI float in both widths. The protocol retains the underlying
binary64 choice separately.

The `float_blob/2` and `replay_float/3` messages use the shared
[single-float codec](../prolog/float_tape.pl). The property can inspect
the projected value after validation. The JSON worker also reports the
raw choice and its exact payload.

The `dependent(Low,High)` generator sends `triple(A,B,X)` to the
property. The shared [product runner](../prolog/products.pl) updates
the third interval after each endpoint copy. The Logtalk object checks
the distance identity using the backend’s arbitrary-size integers.

The `integer_blob/2` and `replay_integer/3` messages use the shared
[integer grammar](../prolog/integer_tape.pl). Object tests exercise
both property outcomes for the same saved 161-bit magnitude and
verify that an incompatible generator rejects it.

`integer_list_blob/2` records a list of integers through the shared
[SWI-Prolog codec](../prolog/integer_tape.pl). The message
`replay_list(integer(Low, High), Count, Blob, Values)` consumes a prefix
of 0–1,025 integer records. It applies the bounds only to the prefix and
validates the remaining declared records. The [object tests](properties.lgt)
send the same prefix to two budget objects. They also cover empty,
exhausted, out-of-range and mixed-type recordings. With `sizes(Min,Max)` in place of a count, the same
message follows variable-length markers. The `marked_blob/2` message
encodes those decisions. List generation and shrinking remain open.

The `replay_counted/4` message delegates to the same
[SWI-Prolog reader](../prolog/NATIVE.md#counted-integer-replay).
A count from 0 to 1,024 determines the length of the list sent to the
property. The [object tests](properties.lgt) exercise both `shared`
and `each` bounds, a missing price and two budget outcomes.

`hegel::check(counted(High,Mode), Seed, Budget, Property, Result)`
sends the readings to `Property::holds/1`. The
[shared scheduler](../prolog/NATIVE.md#counted-generation) supports integer
maxima through 1,024, including copies that change the number of prices.
The trace worker also supports count filters. The native check reports the
first failure.

`hegel::run_counted/6` sends `judge(Count, Verdict)` to the property
object. It uses the [shared reducer](../prolog/NATIVE.md#shrinking-a-count-to-zero)
when zero fails and the upper bound is at most 65. When zero passes and one
fails, the [single-item reducer](../prolog/NATIVE.md#keeping-one-reading)
supports maxima from 1 to 10. The object tests check both the empty basket
and a basket containing one free item.

The [pair reducer](../prolog/NATIVE.md#keeping-a-pair) supports maxima
from 2 to 10 when one item passes or is rejected. The `paired_batch`
object rejects odd counts and reproduces the final pair using its saved
recording.

For [larger minima](../prolog/NATIVE.md#keeping-three-to-ten-readings)
the same reducer handles counts through ten with a maximum through ten,
including exact-length requirements. The `third_slot_bug` judge exercises
a three-item failure and replays the final basket. Shrinking predicates
that depend on individual prices remains open.

## Counted sums on replay

`hegel::replay_counted_sum/5` returns the consumed prices and
their total through the [shared reader](../prolog/integer_tape.pl).
The `counted-sum` worker applies divisibility and the inclusive failure
interval to the sum of the readings. A zero count gives a sum of zero.
Replay returns an error for filtered totals and keeps the count
in the recording. To keep the first failure, set `shrink: false`,
`lo = 0`, `hi` from 1 through 10 and budgets from 1 through 24.
Filtered draws count toward the health check. A failure triggers four
unreported confirmations and a final replay.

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
