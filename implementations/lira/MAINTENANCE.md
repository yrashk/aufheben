# Maintenance

## What runs where

Lira splits the random stream, schedules the draws and calls the property.
Two native math devices evaluate the floating-point proposal and its
acceptance test. A third device writes the worker's trace. The property
example uses only the two math devices.

The worker handles fair and weighted Booleans and bounded integers. It stops on failure without shrinking
or saving a new failure during generation. Single-integer replay accepts
existing recordings, including affine projections. It matched 160 fresh Boolean histories at
seed 1462930. A budget of one skips the initial simplest example.

## Follow the random stream through a tuple

```sh
echo '{"program":{"kind":"tuple","parts":[{"kind":"weighted","p":1.0},{"kind":"boolean"}]},"seed":42,"budget":2}' | build/worker
```

The first field is always true. Remove it and the second field keeps
the same values. Change its weight to 0.5 and it consumes a random word,
which can change the next field.

Lira walks the fields in order on one child stream per callback.
The JSON device flattens the request and restores nesting in the reply.
It accepts nonempty products up to 64 leaves, 32 levels and 100,000
callbacks.

## Copy an integer into a different interval

At seed 1467011, [the product test](products.sh) pairs two copies of the
shape `[Boolean, [integer, Boolean]]`. The left interval is 33…36 and
the right interval is −68…−65. The tenth draw is
`[[false,[35,true]],[true,[-67,false]]]`. The eleventh copies the left
block onto the right. Since 35 lies outside the right interval, Lira
replaces it with −66 and emits `[[false,[35,true]],[false,[-66,true]]]`.

Integer intervals must fit within −1024…1024. Intervals of at most 256
values use the narrow sampler. At seed 1439 the following request yields 260, exercising the
change in density above 256.

```sh
echo '{"program":{"kind":"integer","lo":6,"hi":261},"seed":1439,"budget":1}' | build/worker
```

## How many choices do 1,024 readings need?

A meter saves 1,024 readings of one unit each. The first choice holds
the count. With a budget of 1,024, each reading fits exactly.

```sh
for units in 1024 1023; do
  printf '%s\n' '{"op":"replay","program":{"kind":"counted","lo":0,"hi":'"$units"',"sized":true,"fail_at":1024},"blob":"AXic7cWxDQAwCAOwUDHx/8HlDuTFrk4yb0lnaitJkiRJkiRJkiRJB/rwGDAW"}'
done | build/worker | jq -c 'if .error then .error else [.event.draws[0], (.event.choice_nodes | length), .event.verdict] end'
```

The first reply is `[1024,1025,"fail"]`. The extra choice records the
count itself. The second request fails before reading the first sample.
Even the count exceeds the new maximum. To try a recording
without a count, see the [list example](#does-the-last-reading-trip-the-alarm).

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    build/worker | grep -o '"verdict":"[a-z]*"'
done
```

Expect `fail` at 34 and `pass` at 35. Both runs admit the total because
34 is divisible by 17. Change the divisor to 3 and remove the `grep`
pipeline to see the rejection error.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  build/worker | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  build/worker | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
```

The runner starts from `[3,1,10,4]`. It tries `[0]`, keeps `[1,1]`,
then tries `[1,0]`. The last attempt passes. The smallest failure is
one reading of one.

Change the seed to `275` and replace `awk` and `head` with
`sed -n '7,12p'` to see the first six shrink attempts. From
`[3,7,3,3]`, the runner keeps `[1,7]`. The packet `[1,0]` passes.
It tries seven twice as a count, but neither attempt supplies any
readings. Both stop with `interrupted`. Lowering the reading to one
gives the same smallest failure, `[1,1]`. A failing packet whose first
reading is zero still falls outside this search.

## Run the example

On x86-64 Linux, build [Fiat](https://fiatasm.org/) at the revision in
[NATIVE.md](NATIVE.md). From this directory set `FIAT` to that checkout.

## Check the Boolean callback

Run `make FIAT=/path/to/fiatasm lamp test test-products`. The lamp test
uses the callback in `examples/lamp.fi`. C provides the calling convention,
probability functions and assertions. Lira generates the bit, tries
false when legal and encodes a seven-byte little-endian raw V1
recording. Replay accepts only this exact one-Boolean envelope.
Use `s3` exclusively for the saved bit across the callback. For the
zero exclusive bound, both inputs fail. The unforced input shrinks to
false and the forced true stays true. The callback schedule is local.
The general replay device separately exercises compressed inputs.

## Rejection budget

From properties, run `python filter_budget.py --worker lira ../implementations/lira/build/worker --out /tmp/lira.json`.
The initial range limit excluded 16 of 80 requests. The extended sampler
matched 104 additional scalar traces over 13 intervals, including 256 and
257 values, both tails and the full supported range, at budget 40.
The test and lamp examples passed and both documented edits tripped
their assertions. Decimal cutoffs still depend on host math rounding.

## Mapped filters

Run the affine_filter.py campaign in properties with this worker. It
checks the callback projection separately from its underlying integer
and counts valid inputs after applying the filter. The fresh batch
matched all 54 requests. Both manual exercises passed and their
documented defects failed. This check covers generation only.

## Changing an integer formula during replay

The GMP projection device signals a nonmultiple with code 3.
Lira stops that replay before comparing the failure window. The divisor
must fit an unsigned machine word.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.
