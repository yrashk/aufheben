# Writing a property in Lira

## Stop at the first true draw

The property receives a Boolean in `r0`. Count each invocation in `s4`, then
return one to continue or zero to stop.

[Run the example](#run-the-example)

```lira
evaluate_property:
    add s4, 1
    xor r0, 1
    return
```

### What to expect

With seed 42 and nine cases, false and false are followed by true. The
[complete example](test.fi) checks that the counter stops at three.

---

## Run the example

On x86-64 Linux, build [Fiat](https://fiatasm.org/) at the revision in
[NATIVE.md](NATIVE.md). From this directory set `FIAT` to that checkout.

```sh
make FIAT=/path/to/fiatasm test
make FIAT=/path/to/fiatasm build/worker
```

The first command runs the property and verifies the counter with two
budgets and a second seed. The second builds a JSON-lines worker with
libjson-c.so.5, GMP, zlib and OpenSSL’s base64 codec. On Debian install
`libjson-c-dev libgmp-dev zlib1g-dev libssl-dev` for the worker.
The standalone tests need only Fiat, a C compiler and libm.

## Try a weighted draw

Run this from the same directory. The first draw is false. Change the
probability to `0.7063400047236161` and it becomes true. These are adjacent
values in double precision.

```sh
echo '{"program":{"kind":"weighted","p":0.706340004723616},"seed":1543962,"budget":1}' | build/worker
```

The worker records all draws. The example property above stops on true.
To try the same change in the example, pass the probability in the ninth
state word using `bits(p)` as shown in [worker.c](worker.c). The callback
receives a second value in `r1`, set to one when the probability forces
the result. Only zero and one skip the random word.

## Can true stand in for one?

A counter accepts 0 or 1. You saved two choices, the integer 1 and the
Boolean true. The property now reads only the integer. Does the order
of the two saved choices matter?

```sh
build/worker <<'JSON'
{"op":"replay","program":{"kind":"integer","lo":0,"hi":1,"fail_at":1},"blob":"AAIAAAAACgEAAAABAQE="}
{"op":"replay","program":{"kind":"integer","lo":0,"hi":1,"fail_at":1},"blob":"AAIAAAABAQAKAQAAAAE="}
JSON
```

The first reply contains `"draws":[1]` and `"verdict":"fail"`. The callback
ran and found the failure again. The returned recording contains just
the integer. The second reply is an error. The Boolean comes first and
replay cannot skip it to find the integer.

Change `fail_at` to 2 in both requests. The first callback now passes.
The second recording still cannot supply an integer. The
[standalone test](replay_test.c) calls [the Lira decoder](replay.fi)
directly. Run it with `make FIAT=/path/to/fiatasm test-replay`.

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

## Try a copy

Run `make FIAT=/path/to/fiatasm test-products` to compare the two
shapes in [products.sh](products.sh). At seed zero they agree for ten
cases. On case eleven the flat tuple contains four false values.
Grouping the same fields in pairs gives `[[true, false], [false, false]]`.
The additional pair boundaries give the scheduler a new way to copy
earlier choices.

## Copy an integer into a different interval

At seed 1467011, [the product test](products.sh) pairs two copies of the
shape `[Boolean, [integer, Boolean]]`. The left interval is 33…36 and
the right interval is −68…−65. The tenth draw is
`[[false,[35,true]],[true,[-67,false]]]`. The eleventh copies the left
block onto the right. Since 35 lies outside the right interval, Lira
replaces it with −66 and emits `[[false,[35,true]],[false,[-66,true]]]`.

Integer intervals must fit within −272…272 and contain at most 256
values. At seed 1439 the following request yields 260, exercising the
change in density above 256.

```sh
echo '{"program":{"kind":"integer","lo":6,"hi":261},"seed":1439,"budget":1}' | build/worker
```

## Apply a formula after copying a choice

Draw four integers. Report the first as `5x + 6` and the third as
`−5x + 7`. Leave the other two alone. Run this from the Lira directory
after building the worker.

```sh
build/worker <<'JSON'
{"seed":1468936,"budget":11,"program":{"kind":"tuple","parts":[{"kind":"affine","lo":-11,"hi":53,"scale":5,"offset":6},{"kind":"integer","lo":-11,"hi":53},{"kind":"affine","lo":-11,"hi":53,"scale":-5,"offset":7},{"kind":"integer","lo":-11,"hi":53}]}}
JSON
```

Look at the final callback. The first and third choice nodes both hold
51. Their formulas produce 261 and −248, so the callback sees
`[261, -8, -248, 5]`. Change both scales to zero. The results become
6 and 7 while those choice nodes still hold 51. The [product tests](products.sh)
compare the tenth and eleventh callbacks.

## What does the saved length include?

[The writer](pack.fi) compares a compressed envelope, including its
one-byte flag, with the raw body **without** its flag. Try two 47-byte
bodies in [the direct test](pack_test.c).

```sh
make FIAT=/path/to/fiatasm test-pack
```

With seven low zero bytes the compressed body still takes 47 bytes.
The writer returns zero to request raw storage. With eight zeros it
takes 46 bytes, and the writer returns 47 including the flag. The test
also opens compressed blocks with zlib and compares them with the input.
Change the comparison at the end of `body` from `jgt` to `jge` to see
the one-byte saving disappear. Restore it before rebuilding the worker.

## Can the receipt stop at two items?

A recording contains 2, 3 and a Boolean. Read two prices and test whether
their sum reaches 5. The last choice can stay unused.

```sh
echo '{"op":"replay","program":{"kind":"list","lo":0,"hi":6,"minimum":2,"maximum":2,"fail_at":5},"blob":"AAMAAAAACgEAAAACAAoBAAAAAwEB"}' | build/worker
```

The property fails with `"draws":[[2,3]]`. The new recording
`AAIAAAAACgEAAAACAAoBAAAAAw==` contains just the two integers. Raise
`fail_at` to 6 and the same choices pass. Set both lengths to 3 and replay
the original recording again. Lira rejects the Boolean in the third slot.

## When does a stop become a required item?

Imagine a bank statement with two entries, a $3 debit and a $5 deposit.
The recording asks to stop before each entry. The minimum number of
entries decides which stops the reader can honor.

| Minimum | Before −3 | Before +5 | Balance | Balance below zero? |
| ---: | --- | --- | ---: | --- |
| 1 | Keep going | Stop | −3 | Yes |
| 2 | Keep going | Keep going | +2 | No |

Check the claim that the balance stays negative. Run both minimums
against the same recording.

```sh
for minimum in 1 2; do
  printf '%s\n' '{"op":"replay","blob":"AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==","program":{"kind":"list","lo":-5,"hi":5,"minimum":'"$minimum"',"maximum":3,"fail_at":0}}'
done | build/worker
```

The first response passes with `[-3]`. The second fails with `[-3, 5]`.
Find the Boolean just before `5` in the second response. Its
`was_forced` flag tells you why the reader kept going.

## Does the last reading trip the alarm?

A sensor reports 128 units every minute. The alarm trips when the total
reaches 16,384. Read one minute less from the same recording and check
which observation changes the verdict.

```sh
for minutes in 127 128; do
  printf '%s\n' '{"op":"replay","blob":"AXic7cYxAQAwCMCwdudUIx0h9IuC8h8wKaV0TSx28kcE","program":{"kind":"list","lo":0,"hi":255,"minimum":0,"maximum":'"$minutes"',"fail_at":16384}}'
done | build/worker | jq -c '[.event.draws[0] | length, add] + [.event.verdict]'
```

Expect `[127,16256,"pass"]` followed by `[128,16384,"fail"]`. The first
run replaces a continuation with a forced stop. Its saved recording
contains 127 readings. The second run keeps all 128 and reproduces
the original recording byte for byte.

Why does this test compression? A positive 128 needs two signed bytes.
With its record header and continuation flag, each reading takes ten
bytes. The count and final stop add six more. Even the shorter body
takes 1,276 bytes before compression.

## Why does a third reading invalidate the second?

Ten units shared between two readings allow five apiece. The first
recording holds `[2, 1, 5, 0]`. The leading two means the worker reads
one and five, then discards the spare zero.

```sh
build/worker <<'JSON'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":10,"sized":true,"fail_at":2},"blob":"AXicY2EAAi5GIMEEoRghFCuEYgAAA9UAOQ=="}
{"op":"replay","program":{"kind":"counted","lo":0,"hi":10,"sized":true,"fail_at":2},"blob":"AXicY2EAAi5GIMEMoRghFCuEYgAAA+sAOg=="}
JSON
```

The first reply shows `"draws":[2,1,5]`. The second recording changes
only the two to a three. Each reading can now use at most three units.
Replay stops at five, before it reaches the zero.

Try setting `"sized":false` in the second request. The limit of ten now
applies to each reading separately and the worker returns `[3,1,5,0]`.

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

## What happens when the count changes?

The first word of each sample tells the meter how many readings to take.
Run this after building the worker. Keep the seed fixed and ask for one
more passing sample each time.

```sh
for budget in 10 11; do
  printf '{"seed":0,"budget":%s,"program":{"kind":"counted","lo":0,"hi":8}}\n' "$budget" |
    build/worker | sed 's/.*"draws":\(.*\),"phase".*/\1/'
done
```

| Sample | Count | Retained readings | Fresh readings |
| --- | ---: | --- | --- |
| 10 | 4 | — | 3, 7, 8, 2 |
| 11 | 8 | 3, 7, 8, 2 | 5, 2, 8, 3 |

Sample eleven copies the third reading into the count. Follow
[`count_element`](counted.fi) to see where Lira runs out of saved
readings and switches to fresh draws. Add `"sized":true` inside
`program` and try again. Four readings now share eight units, so each
can be at most two. Sample eleven returns `[4,2,2,2,0]`.

## Does an empty sample count as a pair?

Suppose a meter sends its readings in pairs. Ignore odd counts and
require at least one pair. What happens if the meter sends nothing?

After building the worker, replay the same recording with two rules.
The recording contains one integer, the count zero.

```sh
for threshold in 0 1; do
  printf '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"counted","lo":0,"hi":8,"multiple_of":2,"fail_at":%s,"fail_through":%s}}\n' "$threshold" "$threshold" |
    build/worker
done
```

| Rule | Filter | Verdict |
| --- | --- | --- |
| Fail only at zero | Zero is even | `fail` |
| Fail only at one | Zero is even | `pass` |

Both replies keep the same recording. The filter checks whether readings
can be grouped in pairs. The first rule catches the empty batch because
the meter sent no pairs. The second rule accepts it.

## Why does a shared limit add retries?

A silent meter passes. A meter sending one to four readings fails.
Give each reading a limit of four, then divide the same allowance among
the readings. Count the attempts that run out of choices.

```sh
for shared in false true; do
  printf '{"seed":2,"budget":2,"program":{"kind":"counted","lo":0,"hi":4,"sized":%s,"fail_at":1,"fail_through":4}}\n' "$shared" |
    build/worker | grep -o '"verdict":"interrupted"' | wc -l
done
```

Expect **6** and **96**. In both runs the runner keeps one zero reading.
With a shared limit, increasing the count changes the bound on that
reading. Follow [`single_repair`](single.fi) to see the runner try five
fresh values for each of three larger counts, across six rounds.
Those 90 extra attempts use up the two available choices on the count
and first reading. Each needs at least one more reading to finish.

## Why can a failing count never occur?

Accept only even batches and fail if the meter sends exactly one
reading. Does the runner ever draw a single reading? Count the
verdicts after building the worker.

```sh
printf '%s\n' '{"seed":1,"budget":8,"program":{"kind":"counted","lo":0,"hi":4,"multiple_of":2,"fail_at":1,"fail_through":1}}' |
  build/worker | grep -o '"verdict":"[a-z]*"' | sort | uniq -c
```

Expect **8 passes and 12 rejections**. The meter did send a single
reading several times. The filter rejected every odd batch before the
failure rule could run.

Change `fail_through` to 2 and remove the pipeline after `build/worker`.
The first pair now fails. The final tape `[2, 0, 0]` contains a count of
two followed by two readings of zero.

## Can two readings shrink together?

A meter transmits readings in groups of three. Only a batch of exactly
three triggers the alarm. At seed 275 the meter sends `[3, 7, 3, 3]`.
The first 3 is the count. The other two are readings. Which of those
threes can the reducer change without losing the alarm?

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted","lo":0,"hi":10,"multiple_of":3,"fail_at":1,"fail_through":3}}' |
  build/worker | grep -o '"draws":\[[0-9,]*\],"phase":"shrink","verdict":"fail","accepted":true'
```

Read the two accepted tapes in order. First, `[3, 7, 0, 0]` lowers the
equal readings together while preserving the count. Then `[3, 0, 0, 0]`
removes the last nonzero reading. The alarm still fires. This tells us
that the batch size alone is enough to reproduce the failure.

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

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    build/worker | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
done
```

The first run fails with `[3,7,3,3]`. The readings sum to exactly 13.
With the shared limit each of three readings can reach at most 3.
This time `[3,2,1,1]` passes. Set `shrink` to `false` explicitly to
keep the first failure unchanged.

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
