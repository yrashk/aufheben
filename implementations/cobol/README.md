# COBOL

## Keep two draws in working storage

Draw two integers and save the first before the next call replaces it.
Addition must give the same answer in either order.

Run [the example](example.cob) from this directory with
`make build/example && build/example`.

[Prepare GnuCOBOL](#prepare-gnucobol)

```cobolfree
identification division.
program-id. addition.
data division.
working-storage section.
copy "aufheben-data.cpy".
01 callback-number usage binary-long.
01 x usage binary-long.
01 y usage binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move -100 to ah-min
    move 100 to ah-max
    perform ah-start
    perform varying callback-number from 1 by 1 until callback-number > ah-budget
        perform ah-next-case
        perform ah-draw-integer
        move ah-value to x
        perform ah-draw-integer
        move ah-value to y
        if x + y not = y + x
            display "Failed on callback " callback-number
            stop run returning 1
        end-if
    end-perform
    goback.
copy "aufheben.cpy".
```

### What to expect

The example finishes silently on success. Replace both additions with
subtraction and the first unequal pair prints its callback number.

---

## Prepare GnuCOBOL

The free-format copybooks run with GnuCOBOL 3.2.0 on Linux x86-64.
Install the system zlib development package (`zlib1g-dev` on Debian) for
replay. Run `make test` to compile and run the examples and native checks.

## How can one reading turn into four?

Give a meter six units to divide equally among its readings. Check that
the sum never exceeds six. Run [the complete property](read-meter.cob)
with `make build/read-meter && build/read-meter`. The program prints
the last two cases at seed 12.

```text
Count 1   Values 4
Count 4   Values 1 0 1 0
```

In the first line the count and the reading both range from zero to
six. The engine copies the reading 4 into the next count. Each of the
four readings now gets just one unit. The old 4 no longer fits, so the
engine uses 1 in its place and draws three more values.

The [data copybook](counted-data.cpy) exposes the count separately.
Between `ah-next-counted` and `ah-finish-counted`, check the sum like this.

```cobolfree
    move 0 to reading-sum
    perform varying reading-index from 1 by 1 until reading-index > ah-count
        add ah-reading(reading-index) to reading-sum
    end-perform
    if reading-sum > ah-maximum stop run returning 1 end-if
```

Try setting `ah-sized` to zero. Each reading can now reach six and the
sum can exceed the limit. To discard a case, move zero to `ah-accepted`
before `ah-finish-counted`. The [tests](tests.cob) show how four accepted
cases can take ten attempts.

## Why does the seventeenth reading go missing?

Suppose every sample of up to 17 readings fails. Try a single random
case so the engine can start with a nonempty sample.

```sh
make build/worker
build/worker <<'EOF'
{"seed":0,"budget":1,"program":{"kind":"counted","lo":0,"hi":17,"sized":true,"fail_at":0,"fail_through":17}}
EOF
```

The first case has 14 readings. During shrinking the engine twice asks
for 17 readings with room for only 16 fresh draws. Both attempts end
with `interrupted`. Look for a count of 17 followed by 16 values in
`draws`. The smallest failure is the empty sample, saved as
`AAEAAAAACgEAAAAA`. Its only choice is the count zero.

Include [the reducer](counted-reduce.cpy) and supply the paragraph
`ah-observe-counted`. Set `ah-fail-through` to 17. After a failing draw,
perform `ah-reduce-counted`. Inside the observer, read only the first
`ah-consumed` entries, even when `ah-count` is larger. The [native test](tests.cob)
counts 69 callbacks, including both interrupted extensions.

## What if the empty sample passes?

Change the failure rule to require at least one reading. Run both lines
through the worker after building it.

```sh
build/worker <<'EOF'
{"seed":0,"budget":1,"program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":1,"fail_through":4}}
{"op":"replay","program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":2},"blob":"AAIAAAAACgEAAAABAAoBAAAAAA=="}
EOF
```

The first sample contains three readings. Removing all three makes the
property pass. Keeping **one reading of zero** still fails. That explains
the two numbers in the final `draws` array, `[1, 0]`. The second request
replays that recording with a failure threshold of two. The same reading
now passes.

Set `ah-fail-at` to 1 and `ah-fail-through` to 4. After
`ah-reduce-counted`, read `ah-count` for the quantity and
`ah-reading(1)` for the surviving value. The [native checks](tests.cob) also try
`sized: false`. Both runs reach the same minimum. Sharing the maximum
changes the allowed range during shrinking and causes extra attempts.

## Can a filter rule out every failure?

Suppose a sample fails when it contains one or two readings. First accept
only pairs, then only groups of three. Keep the seed and budget fixed.

```sh
build/worker <<'EOF'
{"seed":0,"budget":12,"program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":1,"fail_through":2,"multiple_of":2}}
{"seed":0,"budget":12,"program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":1,"fail_through":2,"multiple_of":3}}
EOF
```

Look at the tenth draw in each trace. Both produce `[2, 1, 2]`, a count
of two followed by readings of one and two. The first run shrinks the
readings to zero. It cannot drop a reading because the filter rejects
odd counts. The second run rejects this very sample. Only counts of zero
and three survive, so all 12 accepted samples pass.

Set `ah-divisor` and `ah-fail-through` to 2 and `ah-fail-at` to 1.
The [native checks](tests.cob) use `ah-find-minimum` to inspect the rule
before drawing. A value of −1 in `ah-minimum` means no count can fail.

## Why did two readings change together?

Imagine a meter that fails only on batches of exactly four readings.
The property accepts even batch sizes. A shorter batch either passes or
gets rejected, so the reducer must keep all four positions.

```sh
build/worker <<'EOF'
{"seed":4,"budget":20,"program":{"kind":"counted","lo":0,"hi":4,"sized":false,"fail_at":4,"fail_through":4,"multiple_of":2}}
{"op":"replay","program":{"kind":"counted","lo":0,"hi":4,"sized":false,"fail_at":4,"fail_through":4,"multiple_of":2},"blob":"AXicY2UAAi5GIMECoRiwUgAFpQBB"}
EOF
```

The first number in each draw is the count. Follow the first failure
and the three shrink attempts marked `"accepted":true`.

| Step | Count | Readings |
| --- | ---: | --- |
| First failure | 4 | 2, 3, 4, 3 |
| Replace both threes together | 4 | 2, 0, 4, 0 |
| Clear the first reading | 4 | 0, 0, 4, 0 |
| Clear the third reading | 4 | 0, 0, 0, 0 |

The second request replays the last row directly. Even four zeros fail.

To watch just the improvements in COBOL, check `ah-improved = 1` in
`ah-observe-counted`. The [native tests](tests.cob) use the same check
to follow a ten-reading sample.

## Replay a negative balance

Suppose an account used to allow an overdraft of 20. A saved balance
of −1 was legal. Can you replay that same balance after removing the
overdraft? Run `make build/replay && build/replay` to try it.

```cobolfree
identification division.
program-id. saved-reading.
data division.
working-storage section.
copy "recordings-data.cpy".
procedure division.
    move 'AAEAAAAAAP8=' to rec-blob
    move '-20' to rec-low
    move '20' to rec-high
    perform rec-replay
    if rec-ok not = 1 stop run returning 1 end-if
    display function trim(rec-value)
    move rec-canonical to rec-blob
    move '0' to rec-low
    perform rec-replay
    if rec-ok = 0 display 'Outside the new range' end-if
    goback.
copy "recordings.cpy".
```

[The program](replay.cob) prints `-1`, then `Outside the new range`.
The first call converts a legacy signed byte to the current recording
format. The second call reads that new recording with a lower bound of
zero. Check `rec-ok` before using either `rec-value` or `rec-canonical`.

Try keeping the lower bound at `'-1'`. The second replay now succeeds
because the interval includes its endpoints.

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

## Can two prices share a limit of 65 cents?

The recording starts with a quantity of two. The prices are 1 cent and
33 cents. A shared allowance of 66 cents gives each item 33 cents.
What happens when you take a cent away?

Use the copybooks from [replay.cob](replay.cob). Replace the lines between
`procedure division.` and `goback.` with this example and run
`make build/replay && build/replay`.

```cobolfree
    move 'AXicY2YAAi5GIMEEoRghlCIAAlUASQ==' to rec-blob
    move '0' to rec-low
    move '66' to rec-high
    move 1 to rec-sized
    perform rec-replay-counted
    if rec-ok not = 1 stop run returning 1 end-if
    display 'Each price can reach ' function trim(rec-element-high)
    display function trim(rec-element(1)) ' and ' function trim(rec-element(2))
    move '65' to rec-high
    perform rec-replay-counted
    if rec-ok = 0 display 'Second price exceeds 32' end-if
```

The first replay prints `Each price can reach 33` and `1 and 33`.
The second prints `Second price exceeds 32`. Integer division rounds down
and each price has to fit its own share. Try `move 0 to rec-sized` to give
each price the full allowance. Both replays now succeed.

Read the quantity from `rec-list-size`. The first price is `rec-element(1)`.
The [native checks](recording-tests.cob) exercise all three cases.

### What fits on one receipt?

A counted recording can hold **1,024 prices**. A fixed list still holds
up to 128. To try a full receipt, use the 8,192-byte example in
[recording-tests.cob](recording-tests.cob). Set `rec-high` to `'12346'`
and `rec-sized` to zero. The first two prices are 12,345 and 12,346.
Check `rec-element(1023)` and `rec-element(1024)` to see the same prices
again. The tests compare the entire compressed receipt after replay.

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

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

Set `ah-total-only` and `ah-shrink-total` to 1 and `ah-fail-at` to 0.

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

## Read past a stop marker

A recording contains two readings, −5 and 4, each preceded by a stop
marker. A property that requires one reading must ignore the first stop.
If it requires two readings, it must ignore both. Keep the maximum at
three so the final stop is still a choice.

Use the same copybooks as the price example above.

```cobolfree
    move 'AAUAAAABAAAKAQAAAPsBAAAKAQAAAAQBAA==' to rec-blob
    move '-9' to rec-low
    move '9' to rec-high
    move 3 to rec-list-max
    perform varying rec-list-min from 0 by 1 until rec-list-min > 2
        perform rec-replay-bounded-list
        if rec-ok not = 1 stop run returning 1 end-if
        display rec-list-size ' readings, sum ' rec-list-sum
    end-perform
```

The totals are 0, −5 and −1. The first pass consumes just a stop.
The second reads −5 and stops at the next marker. The third reads
both values. In each case `rec-canonical` holds the new recording.
[The native tests](recording-tests.cob) check these results.

## What changes at the 128th reading?

A meter reports its highest possible reading, 2,147,483,647, on every
sample. Read the same recording twice. First allow up to 128 samples,
then lower the limit by one.

```cobolfree
    move 'AXic7caxDQAwDMMwGejUp3O6c0i0MYGE/4C2o7XW+pBZTUPGEw==' to rec-blob
    move '0' to rec-low
    move '2147483647' to rec-high
    move 0 to rec-list-min
    perform varying rec-list-max from 128 by -1 until rec-list-max < 127
        perform rec-replay-bounded-list
        if rec-ok not = 1 stop run returning 1 end-if
        display rec-list-size ' readings, sum ' rec-list-sum
    end-perform
```

| Readings | Total | Saved choices |
| ---: | ---: | ---: |
| 128 | 274,877,906,816 | 257 |
| 127 | 272,730,423,169 | 255 |

Each sample needs two choices, a decision to continue and an integer.
One final choice ends the list. That last sample pushes the count past
255, so a second byte in the recording header becomes significant.
[The regression](recording-tests.cob) checks the saved bytes both times.

## Which recording should I keep?

Try the two values in [recording-tests.cob](recording-tests.cob). Both
fit in the interval from 0 to 2⁵⁶. After `make test`, run the worker
with one recording per line.

```sh
build/worker <<'JSON'
{"op":"replay","program":{"kind":"integer","lo":0,"hi":72057594037927936,"fail_at":0},"blob":"AXicY2QAAi52BhhgBAAA6AAU"}
{"op":"replay","program":{"kind":"integer","lo":0,"hi":72057594037927936,"fail_at":0},"blob":"AAEAAAAACggAAAAAAAAAAAAAAQ=="}
JSON
```

| Draw | Raw bytes | Compressed bytes | Returned blob |
| --- | ---: | ---: | --- |
| 2⁴⁸ | 17 | 17 | `AAEAAAAACgcAAAAAAAAAAAAB` |
| 2⁵⁶ | 18 | 17 | `AXicY2QAAi4OBjhgBAABBwAV` |

The second number has one extra zero byte. That makes compression
worthwhile. In your own COBOL program keep `rec-canonical` after a
successful replay. It contains the shorter form and keeps raw bytes
on a tie. Use the original `rec-blob` if you also need to preserve
unused choices.

## Write an addition property

Set the seed, budget and bounds in working storage. Each iteration
opens a new test case. Both calls to `ah-draw-integer` consume draws
from that same case. Save the first value before requesting the second.

[Run this example](example.cob) or inspect the [negative control](tests.cob).
With seed zero, budget 32 and bounds −100 to 100, the first callback
uses zero. The next produces 58, disproving the claim that every draw
is zero. A budget of one starts directly with a random case.

Use `perform ah-draw-boolean` to read a flag into `ah-boolean`.
Set `ah-probability` between zero and one before the draw. The
default is one half. Probability zero and one force a result without
advancing the stream.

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

## Copy whole subtuples

The [copy tests](tuple-check.sh) draw the same four flags in different
shapes. With seed 1465921, draw two copies of a fair flag followed by
a forced false. On callback 11 the two pairs produce
`[[false,false],[true,false]]`. Wrapping each forced flag in its own
tuple changes the groups available to the scheduler. The result becomes
`[[true,[false]],[false,[false]]]`. Both shapes retain the original flat
order of choice nodes.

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

## Two prices from the same quantity

Suppose one shop charges twice the quantity plus a fee of one. Another
starts at ten and subtracts three per item. Try both formulas on the
same quantity in the procedure division of [the example](example.cob).

```cobolfree
move 4 to ah-value
move 2 to ah-map-scale
move 1 to ah-map-offset
perform ah-project
if ah-projected not = 9 stop run returning 1 end-if
move -3 to ah-map-scale
move 10 to ah-map-offset
perform ah-project
if ah-projected not = -2 stop run returning 1 end-if
```

Each call computes `ah-projected` and leaves `ah-value` at four.
Replace `move 4 to ah-value` with `perform ah-draw-integer` inside a
case to project a generated quantity. The two formulas still share
one draw. Adjust the checks to use that quantity.

In a tuple, each field starts with its own draw. At seed 42 with both
ranges set to −5 through 5 and budget 11, the [worker test](tuple-check.sh)
shows how copying a choice changes the prices.

| Callback | Raw choices | Prices shown to the property |
| --- | --- | --- |
| 10 | 4, 2 | 9, 4 |
| 11 | 4, 4 | 9, −2 |

On callback 11 the scheduler copies four into the second field. That
field still applies its own formula. The result is −2 even though the
first field shows 9.

## Send two recordings in a row

A 1,024-byte integer recording can require more than 8,192 characters
when the request repeats the value as two decimal bounds and a failure
threshold. The worker reads line-sequential records and consumes all
pieces of an oversized request before returning one error. The next
line starts a new case. Run `make test` to check this with a 9,500-character
request, a 71,000-character request and a final short request.
