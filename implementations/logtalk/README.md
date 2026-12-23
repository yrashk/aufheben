# Logtalk

## Ask an object to check a value

Define a property with a public `holds/1` message. The runner sends that
message once per draw.

[Load the objects](#load-the-objects)

```logtalk
:- object(nonnegative).
    :- public(holds/1).
    holds(X) :- X >= 0.
:- end_object.

:- object(example).
    :- public(run/0).
    run :-
        hegel::check(integer(-2,4), 42, 2, nonnegative, Failed),
        Failed = counterexample(-1),
        hegel::replay(nonnegative, Failed, fail).
:- end_object.
```

### What to expect

Zero passes. The second draw is −1, which contradicts the property. The last
message checks that the counterexample still fails.

---

## Load the objects

A property object answers `holds/1`. The runner sends that message once
per generated value. Save a counterexample term to check it against
another property.

Load [loader.pl](loader.pl) with the SWI-Prolog integration. The examples
in [properties.lgt](properties.lgt) include replay against a changed
predicate. The `replay/3` message checks a value directly.
A separate message handles single-float blobs.

## Split a distance at a generated point

`dependent(Low,High)` chooses A and B first, then a point X between
them. A trip through X should cover the same distance as a direct trip.

```logtalk
:- object(split_distance).
    :- public(holds/1).
    holds(triple(A,B,X)) :- abs(B-A) =:= abs(X-A)+abs(B-X).
:- end_object.

:- object(distance_example).
    :- public(run/0).
    run :-
        hegel::check(dependent(-20,20),42,64,split_distance,passed(64)).
:- end_object.
```

Callback three gives `triple(12,-2,0)`. The direct distance is 14, and
the two legs cover 12 and 2. The [object tests](properties.lgt) also
use endpoints between −2¹⁶⁰ and 2¹⁶⁰.

## Nested Boolean properties

A tuple sends a nested list to the property. This check fixes two Boolean
endpoints and leaves the other choices free.

```logtalk
:- object(endpoints).
    :- public(holds/1).
    holds([false, [true, _], _]).
:- end_object.

:- object(product_example).
    :- public(run/0).
    run :-
        G = tuple([boolean(0.0), tuple([boolean(1.0), boolean(0.5)]), boolean(0.25)]),
        hegel::check(G, 42, 24, endpoints, passed(24)).
:- end_object.
```

## Check both ends of a network

Use `ipv4(Base,Prefix)` with an aligned unsigned integer base. The final
/31 network has exactly two possible addresses. The property handles both.

```logtalk
:- object(point_to_point).
    :- public(holds/1).
    holds("255.255.255.254").
    holds("255.255.255.255").
:- end_object.

:- object(address_example).
    :- public(run/0).
    run :-
        hegel::check(ipv4(4294967294,31),42,16,point_to_point,passed(16)).
:- end_object.
```

`ipv4` draws arbitrary addresses. `ipv6(false)` yields 32 hexadecimal
digits, while `ipv6(true)` can also yield dotted IPv4 strings. See
[properties.lgt](properties.lgt) for the mixed-family counterexample and
a check of the version and variant bits of `uuid(4,false)`. Version 0
leaves both fields open. Versions 1 through 5 set them. Passing `true`
as the second argument permits the nil UUID.

## Check an open floating-point interval

Use `floating(Width,Options)` for binary32 or binary64. Omitting both
bounds allows infinities and NaNs. A NaN arrives as `nan(Bits)` to
preserve its sign and payload. Other values are SWI floats.

```logtalk
:- object(unit_fraction).
    :- public(holds/1).
    holds(X) :- X > 0, X < 1.
:- end_object.

:- object(fraction_example).
    :- public(run/0).
    run :-
        {Options = _{lo:0,hi:1,lo_open:true,hi_open:true}},
        hegel::check(floating(32,Options),42,32,unit_fraction,passed(32)).
:- end_object.
```

The [examples](properties.lgt) repeat this check with width 64.

## Replay the same choice at two widths

```logtalk
:- object(saved_float).
    :- public(run/0).
    run :-
        {Any = _{}, Limited = _{hi:1.0}},
        hegel::float_blob(1.0000000596046448, Blob),
        hegel::replay_float(floating(64,Any), Blob, 1.0000000596046448),
        hegel::replay_float(floating(32,Any), Blob, 1.0),
        \+ hegel::replay_float(floating(32,Limited), Blob, _).
:- end_object.
```

The binary32 property receives 1.0. With an upper bound of 1.0 the
saved choice is too large, so replay fails before rounding. This
example appears in the [object tests](properties.lgt).

## Recheck a saved integer with two objects

Using `nonnegative` above and the `square` object from
[properties.lgt](properties.lgt), try this goal inside an object.

```logtalk
recheck :-
    Low is -(1<<160),
    Saved is Low-1,
    hegel::integer_blob(Saved, Blob),
    hegel::replay_integer(integer(Saved,0), Blob, X),
    hegel::replay(nonnegative, counterexample(X), fail),
    hegel::replay(square, counterexample(X), pass),
    \+ hegel::replay_integer(integer(Low,0), Blob, _).
```

Both objects receive the same negative integer. Raising the lower bound
by one excludes that choice, so the last replay fails before dispatch.
The [shared decoder](../prolog/integer_tape.pl) accepts raw and
zlib-compressed V1 tapes up to 1 MiB after decompression. The returned
blob uses the shortest signed encoding of the consumed integer.

## What changes at 48 bytes?

Inside an object, try saving two powers of two. Moving the single set bit up by
eight adds one byte to the integer.

```logtalk
compare_recordings :-
    A is 1<<288,
    B is 1<<296,
    hegel::integer_blob(A, First),
    hegel::integer_blob(B, Second),
    hegel::replay_integer(integer(A,B), First, A),
    hegel::replay_integer(integer(A,B), Second, B),
    writeln(First),
    writeln(Second).
```

| Body before compression | Recording |
| --- | --- |
| 47 bytes | `AXicY2QAAi5VBuIAIwAH8AAy` |
| 48 bytes | `AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz` |

The first recording uses a fixed code table. The second carries a table
built for its own contents. Describing that table costs more space, even
though both integers have almost entirely zero bytes. The [shared Prolog
writer](../prolog/short_deflate.pl) handles bodies through 8,192 bytes.
Larger integers use plain records.

## Read only the first two prices

A receipt records three prices in cents, 7, 128 and 255. What happens if
the new budget covers only the first two? Load [properties.lgt](properties.lgt)
after the loader. The object `under_budget(Limit)` requires a total strictly
below `Limit`.

```logtalk
?- hegel::integer_list_blob([7,128,255], Receipt),
   hegel::replay_list(integer(0,128), 2, Receipt, Prices),
   hegel::replay(under_budget(135), counterexample(Prices), Before),
   hegel::replay(under_budget(136), counterexample(Prices), After),
   hegel::integer_list_blob(Prices, Shorter).
```

The two prices `[7,128]` total 135. The query binds `Before` to `fail`,
`After` to `pass` and `Shorter` to `"AAIAAAAACgEAAAAHAAoCAAAAgAA="`.
Change the count from 2 to 3. Now the third price exceeds 128, so the
replay fails before the budget object receives a message.

## Can a generated receipt exceed the budget?

Use the same `under_budget(11)` object for two ways to price a basket
of up to ten items. It accepts any total of ten cents or less.

```logtalk
?- hegel::check(counted(10,shared), 42, 100, under_budget(11), Shared),
   hegel::check(counted(10,each), 42, 100, under_budget(11), Each).
```

**Shared** divides ten cents evenly among the items and rounds down.
For a three-item basket, each price can reach three cents. The query
returns `Shared = passed(100)`.

**Each** allows ten cents per item. The query returns
`Each = counterexample([5,2,3,1,5,10,9,1])`. Those eight prices add up
to 36 cents. The object receives just the prices. The count stays in
the trace. The runner reports the first failure without shrinking it.

### Shrink a basket to zero

Suppose the shop sells items in packs of three and requires at least
two packs. A count judge can ignore incomplete packs before checking
that minimum. The [example objects](properties.lgt) include this judge.

```logtalk
:- object(two_triples).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N mod 3 =\= 0 -> Verdict = reject(false)
        ; N < 6 -> Verdict = fail
        ; Verdict = pass ).
:- end_object.
```

```logtalk
?- hegel::run_counted(counted(17,shared), 42, 1, two_triples,
                      History, counterexample([], Token)),
   hegel::replay_counted(integer(0,17), shared, Token, []).
```

The first two baskets have 4 and 14 items. Both are rejected. The third
basket contains three prices, `[4,3,1]`. It fails the minimum. The runner
reduces it to an empty basket and returns `Token = "AAEAAAAACgEAAAAA"`.
The 30 steps in `History` include confirmations and incomplete reads.

### Does a free item make a basket empty?

A closed checkout should accept only empty baskets. The
[example objects](properties.lgt) include a judge that checks the item
count, so a free item still fails.

```logtalk
:- object(empty_only).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N =:= 0 -> Verdict = pass ; Verdict = fail ).
:- end_object.
```

```logtalk
?- hegel::run_counted(counted(6,shared), 8, 1, empty_only,
                      Steps, counterexample([0], Token)),
   hegel::replay_counted(integer(0,6), shared, Token, [0]).
```

The initial basket costs two cents, one cent and one cent. An empty
basket passes. A single item still fails, even when its price reaches
zero. The recording holds `[1,0]`. The first number is the count and
the second is the price. The replay returns just the prices, `[0]`.

### Sell items in pairs

Suppose a shop ignores incomplete pairs and flags small orders of one
to four items. The [paired_batch object](properties.lgt) checks the
pairing rule first.

```logtalk
:- object(paired_batch).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N mod 2 =\= 0 -> Verdict = reject(false)
        ; N > 0, N =< 4 -> Verdict = fail
        ; Verdict = pass ).
:- end_object.
```

```logtalk
?- hegel::run_counted(counted(6,shared), 42, 32, paired_batch,
                      PairSteps, counterexample([0,0], PairToken)),
   hegel::replay_counted(integer(0,6), shared, PairToken, [0,0]).
```

The first failing basket has four items. A single item is in the failure
interval, but it cannot form a pair. The smallest failing basket contains
two free items. The recording holds `[2,0,0]`, including the count.

### Reproduce a three-item checkout bug

A checkout fails on baskets of exactly three items. The
[example objects](properties.lgt) model a checkout with this defect.

```logtalk
:- object(third_slot_bug).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N =:= 3 -> Verdict = fail ; Verdict = pass ).
:- end_object.
```

```logtalk
?- hegel::run_counted(counted(6,shared), 42, 32, third_slot_bug,
                      TrioSteps, counterexample([0,0,0], TrioToken)),
   hegel::replay_counted(integer(0,6), shared, TrioToken, [0,0,0]).
```

The first failing basket costs two cents, two cents and zero cents.
Removing the free item makes the checkout work. Setting both prices
of two cents to zero keeps the failure. The saved recording reproduces
a basket of three free items.

## What if the receipt starts with a count?

The till saves `[2,1,33,66]`. The first number says to read two prices.
Use the same budget objects as above to check what reaches the property.

```logtalk
?- hegel::integer_list_blob([2,1,33,66], Till),
   hegel::replay_counted(integer(0,66), shared, Till, Items),
   hegel::replay(under_budget(34), counterexample(Items), Before),
   hegel::replay(under_budget(35), counterexample(Items), After).
```

Only `[1,33]` reaches the budget objects. The total is exactly 34, so
`Before = fail` and `After = pass`. The spare 66 stays on the receipt.

Try lowering the shared maximum to 65. The count still fits, but each
price can now reach only 32. The read fails before either budget object
runs. Switch from `shared` to `each` to allow 65 cents per item and
recover both prices.

The reader accepts up to 1,024 readings plus the count. You can set
a higher maximum when the actual count fits. For instance, a recording
of 1,024 readings with a shared maximum of 164,864 allows 161 per reading.
Lower the maximum by one and the allowance drops to 160.

## What is the total on this receipt?

A till saves a count followed by prices and a spare value. Read the
receipt, then check two spending limits using [under_budget](properties.lgt).

```logtalk
?- hegel::integer_list_blob([2,3,4,8], Bill),
   hegel::replay_counted_sum(integer(0,8), shared, Bill, Items, Total),
   hegel::replay(under_budget(7), counterexample(Items), Before),
   hegel::replay(under_budget(8), counterexample(Items), After).
```

The count of two selects `Items = [3,4]` and leaves 8 unread.
`Total = 7` is exactly the first limit, so `Before = fail`.
The second limit allows the purchase and `After = pass`.

## Reproduce

Tested on Logtalk 3.104.0 with SWI-Prolog 9.2.9. Set the standard
`LOGTALKHOME` and `LOGTALKUSER` variables and run here.

```sh
swipl -q -f none -s "$LOGTALKHOME/integration/logtalk_swi.pl" -s loader.pl -g test -t halt
./worker.sh
```

The worker matched all 24 ranked IP address and UUID histories.
Its trace endpoint shares the [SWI-Prolog engine](../prolog/README.md).
The four Boolean stream campaigns matched 192 histories and
1,024 callbacks. The object tests exercise property dispatch separately. Scalar filters
and exhaustion are supported by the shared endpoint. Replay covers single floats, integers and integer lists. Variable-length integer lists support replay. General shrinking and variable-length generation remain open.

## When does a stop become a required item?

Imagine a bank statement with two entries, a $3 debit and a $5 deposit.
The recording asks to stop before each entry. The minimum number of
entries decides which stops the reader can honor.

| Minimum | Before −3 | Before +5 | Balance | Balance below zero? |
| ---: | --- | --- | ---: | --- |
| 1 | Keep going | Stop | −3 | Yes |
| 2 | Keep going | Keep going | +2 | No |

```logtalk
Tape = "AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==",
hegel::replay_list(integer(-5,5), sizes(1,3), Tape, First),
hegel::replay_list(integer(-5,5), sizes(2,3), Tape, Second),
hegel::marked_blob(Second, Saved).
```

Look for `First = [-3]` and `Second = [-3, 5]`. The saved recording
now says to continue twice. Try reading `Saved` with a minimum of one.
You still get both entries because the second stop has been replaced.

## Keep the first failing total

Load [properties.lgt](properties.lgt) after the loader. The
`under_budget(13)` object judges the sum of the prices.

```logtalk
?- hegel::run_counted_sum(counted(10,each), 275, 1, under_budget(13), Steps, First),
   hegel::run_counted_sum(counted(10,shared), 275, 1, under_budget(13), _, Shared).
```

`First` is `counterexample([7,3,3], Blob)`. The three prices total
13. The recorded draws start with the count, giving `[3,7,3,3]`.
`Steps` contains the original draw, four confirmations and the final
replay. With ten shared across all items, `Shared` is `passed(1)`.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

Use `under_budget(1)` from [properties.lgt](properties.lgt).

```logtalk
?- hegel::run_counted_sum(counted(10,each), 38, 1, true, under_budget(1), Steps, Result).
```

The result is `counterexample([1], Blob)`. One item costs one. Removing it
or changing its price to zero makes the check pass.

## Lower the first price

Run the [free sample check](#keep-one-price) again, changing seed
`38` to `275`. The prices are now 7, 3 and 3. The first reduction
leaves a single item priced at seven, recorded as `[1, 7]`.
Changing the price to zero would make the basket free. The smallest
price that still breaks the rule is one.

## Shrink to an empty basket

Suppose a refund should have a negative total. Seed 275 gives three
prices, 7, 3 and 3. Even the empty basket breaks this rule because
its total is zero.

Use the same `under_budget` object from [properties.lgt](properties.lgt).

```logtalk
?- hegel::run_counted_sum(counted(10,each), 275, 1, true, under_budget(0), Steps, Result).
```

The result is `counterexample([], Blob)`. Replay the blob to read a count of zero.
