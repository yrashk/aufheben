# SWI-Prolog

## Find a counterexample as a term

A proof of the predicate counts as a pass. Compare a claim about squares with
a claim that every generated integer is nonnegative.

[Run the two checks](#run-the-two-checks)

```prolog
:- use_module(aufheben).

square(X) :- X*X >= 0.
nonnegative(X) :- X >= 0.

example :-
    check(integer(-100,100), 42, 100, square, passed(100)),
    check(integer(-2,4), 42, 2, nonnegative, counterexample(-1)).
```

### What to expect

The first check succeeds 100 times. The second finds −1, so the goal succeeds
by matching `counterexample(-1)`.

---

## Run the two checks

Save the example as `example.pl` next to `aufheben.pl`. From that directory run
`swipl -q -s example.pl -g example -t halt`. A successful run exits silently.

A budget greater than one starts with the simplest value. Here zero passes
and the next draw is −1. Each callback receives a fresh child stream.
Generators also include `boolean(P)`, `affine(G,A,B)`, `sample(Values)`
and `pair(G,H)`. Pairs produce terms of the form `X-Y`.

## Split a distance at a generated point

`dependent(Low,High)` draws endpoints A and B in that interval, then
chooses X between them, including either endpoint. The property receives
`triple(A,B,X)`. Travelling via X should cover exactly the direct distance.

```prolog
split_distance(triple(A,B,X)) :- abs(B-A) =:= abs(X-A)+abs(B-X).
ordered(triple(A,B,_)) :- A =< B.

check_distance :-
    check(dependent(-20,20),42,64,split_distance,passed(64)),
    check(dependent(-20,20),42,12,ordered,counterexample(triple(12,-2,0))).
```

The distance property passes in either direction. The second check
shows why the order matters. On callback three the endpoints are
12 and −2, and the point is zero. All three values and their bounds
can be arbitrary-size SWI integers.

## Nested products

Tuples return nested lists. Every leaf draws from the same child stream.
A forced endpoint records a choice without consuming a random word.

```prolog
endpoints([false, [true, _], _]).

check_endpoints :-
    G = tuple([boolean(0.0), tuple([boolean(1.0), boolean(0.5)]), boolean(0.25)]),
    check(G, 42, 24, endpoints, passed(24)).
```

The [product runner](products.pl) keeps the callback structure separate
from the flat choice sequence. After ten valid cases it tries copying
compatible spans. A copied integer is mapped again at its destination.

## Check IP addresses and UUIDs

The IPv4 generators return dotted strings. Use `ipv4` for arbitrary
addresses or `ipv4(Base,Prefix)` for a network. The base must be an
aligned unsigned 32-bit integer. Both endpoints are included.

`ipv6(false)` returns 32 hexadecimal digits. With `ipv6(true)` a case can
also produce an IPv4 string. `uuid(Version,AllowNil)` returns 32 hexadecimal
digits too. Version 0 leaves the version and variant open. Versions 1
through 5 set both fields. The property below checks the two nibbles
that a version 4 UUID must have.

```prolog
version_four(X) :-
    sub_string(X,12,1,19,"4"),
    sub_string(X,16,1,15,Variant), sub_string("89ab",_,1,_,Variant).

check_addresses :-
    check(uuid(4,false),42,32,version_four,passed(32)),
    check(ipv4(0xffffffff,32),42,12,=("255.255.255.255"),passed(12)).
```

## Check an open floating-point interval

Use `floating(Width,Options)` for binary32 or binary64. Omitting both
bounds allows infinities and NaNs. A NaN arrives as `nan(Bits)` to
preserve its sign and payload. Other values are SWI floats.

```prolog
unit_fraction(X) :- X>0, X<1.

check_fractions :-
    Options = _{lo:0,hi:1,lo_open:true,hi_open:true},
    check(floating(32,Options),42,32,unit_fraction,passed(32)).
```

With both bounds open, the first binary32 value above zero is 2⁻¹⁴⁹.
The [native tests](tests.pl) also check what happens when a large
binary64 choice exceeds the binary32 range. `run/6` keeps that original
choice in `floating(Constraints,Raw)` while the property sees the
projected value.

## Replay a floating-point choice

Use `float_blob/2` with the raw value from a trial. The same saved
choice can yield different results at different widths.

```prolog
replay_example :-
    float_blob(1.0000000596046448, Blob),
    replay_float(floating(64,_{}), Blob, 1.0000000596046448),
    replay_float(floating(32,_{}), Blob, 1.0),
    \+ replay_float(floating(32,_{hi:1.0}), Blob, _).
```

The original number lies halfway between 1.0 and its next binary32
neighbor. Rounding to even gives 1.0. The last goal succeeds because
the saved number exceeds the new upper bound, so replay fails before
rounding. The JSON worker accepts a single raw or zlib-compressed float
record and returns its original bits in an uncompressed blob.

## Replay a signed integer

Save a negative counterexample, run the property again, then change the
property while keeping the exact same draw.

```prolog
recheck :-
    X is -(1<<160)-1,
    integer_blob(X, Blob),
    replay_integer(integer(X,0), Blob, Y),
    \+ nonnegative(Y),
    square(Y),
    Next is X+1,
    \+ replay_integer(integer(Next,0), Blob, _).
```

The square property holds even though the first property fails. Raising
the lower bound excludes the recorded value, so the final replay goal
fails before either predicate runs. The JSON worker makes the same
distinction. An integer within the generator bounds fails precisely when
it falls inside the inclusive interval from `fail_at` to `fail_through`.
Omit `fail_through` for a lower threshold alone. An incompatible tape
returns an error.

The decoder accepts raw and zlib-compressed V1 tapes up to 1 MiB after
decompression. Signed integers can span as many bytes as fit in the tape.
The returned blob contains the one consumed integer in its shortest
signed representation. For an affine generator, the tape holds the
integer before scaling and the predicate sees the transformed value.

## Keep the first two readings

A meter saved 7, 9 and 128. The new property reads just two values,
each at most 9. Try this goal after loading `aufheben`.

```prolog
integer_list_blob([7,9,128], Saved),
replay_list(integer(0,9), 2, Saved, Pair),
integer_list_blob(Pair, Short),
\+ replay_list(integer(0,9), 3, Saved, _),
\+ replay_list(integer(0,128), 3, Short, _).
```

`Pair` unifies with `[7,9]` and `Short` with `"AAIAAAAACgEAAAAHAAoBAAAACQ=="`.
The original third reading exceeds the new bound. The shorter recording
has no third choice at all, so increasing the bound cannot recover it.
To retrieve all three, try `replay_list(integer(0,128), 3, Saved, All)`
in place of the last two goals.

[The native checks](tests.pl) also replace the last reading with a
Boolean. A two-element replay still succeeds. Asking for three integers
fails at the changed choice.

## Can the readings add up to more than ten?

Suppose a meter reports up to ten readings. Give it ten units to share
across the whole batch. With three readings each can reach three, so the
total stays below ten. What if each reading gets its own allowance?

Add this predicate alongside the earlier examples, or load [tests.pl](tests.pl).

```prolog
within_ten(Xs) :- sum_list(Xs,Total), Total =< 10.
```

Try both rules with the same seed.

```prolog
?- check(counted(10,shared),42,100,within_ten,Shared),
   check(counted(10,each),42,100,within_ten,Each).
```

| Rule | Result |
| --- | --- |
| One shared allowance | `Shared = passed(100)` |
| Ten per reading | `Each = counterexample([5,2,3,1,5,10,9,1])` |

The eight readings total 36. You get the first counterexample the
runner found. It does not yet shrink the list.

### Keep groups of three

Use `run/6` to see every attempt. A rejected batch consumes randomness
without filling a place in the budget.

```prolog
keep_triples(Xs,V) :-
    length(Xs,N),
    ( N mod 3 =:= 0 -> V=pass ; V=reject(false) ).
```

```prolog
?- run(counted(10,shared),42,12,keep_triples,Trace,passed(12)),
   length(Trace,Attempts).
```

You get `Attempts = 31`. The first batch is empty and passes because zero
is divisible by three. The next batch contains two readings and is rejected.

### Shrink an incomplete delivery

A delivery consists of groups of three readings. Ignore partial groups
and require at least two full groups. Use `run_counted/6` when the rule
depends only on the number of readings. The judge receives that number.

```prolog
two_triples(N,V) :-
    ( N mod 3 =\= 0 -> V=reject(false)
    ; N < 6 -> V=fail
    ; V=pass ).
```

Load [tests.pl](tests.pl) and ask for one valid case. A budget of one
starts with a random count.

```prolog
?- run_counted(counted(17,shared),42,1,two_triples,History,
               counterexample([],Token)),
   length(History,Steps),
   replay_counted(integer(0,17),shared,Token,[]).
```

The judge rejects counts 4 and 14. Three readings, `[4,3,1]`, make a
complete group but fail the minimum. Shrinking reaches an empty delivery.
The recording `"AAEAAAAACgEAAAAA"` contains the single count zero.

The history has 30 steps. At step 11 a probe asks for 17 readings with
room to draw only 16. Look for `interrupted` there. The judge never
receives a partial delivery.

### Is a zero reading the same as no readings?

Suppose a disconnected meter should report no readings. Even a single
zero would be a failure. Define the rule below or load [tests.pl](tests.pl).

```prolog
empty_only(N,V) :- ( N=:=0 -> V=pass ; V=fail ).
```

```prolog
?- run_counted(counted(6,shared),8,1,empty_only,History,
               counterexample([0],Token)),
   replay_counted(integer(0,6),shared,Token,[0]).
```

Seed 8 starts with three readings. Follow the first few attempts in
`History`. The first number of each recording gives the count.

| Step | Recording | Result |
| --- | --- | --- |
| 1 | `[3,2,1,1]` | Three unexpected readings |
| 7 | `[0]` | No readings, so the meter passes |
| 8 | `[1,2]` | One reading still fails |
| 9 | `[1,0]` | The smallest reading still fails |

The runner checks neighboring counts before returning the final
recording. The judge sees the count 1 and the caller gets the list
`[0]`. To reproduce the failure, keep the count with the reading in
`Token`.

### What if readings come in pairs?

A sensor sends complete pairs. Ignore odd counts and flag batches of
one to four readings. The order of those checks matters.

```prolog
paired_batch(N,V) :-
    ( N mod 2 =\= 0 -> V=reject(false)
    ; between(1,4,N) -> V=fail
    ; V=pass ).
```

Load [tests.pl](tests.pl) and run the query.

```prolog
?- run_counted(counted(6,shared),42,32,paired_batch,Steps,
               counterexample([0,0],Token)),
   replay_counted(integer(0,6),shared,Token,[0,0]).
```

The first failure is `[0,1,0,1]`. Dropping all the readings gives a pass.
Keeping one gives a rejection, even though 1 is inside the failure
interval. The smallest failure is a pair of zeros. Try changing the
interval to `between(1,1,N)`. Every count that could fail is now rejected.

### Keep exactly three readings

Suppose a decoder fails whenever a packet contains exactly three
readings. What is the smallest packet that still exposes the bug?
The [native examples](tests.pl) model the failure with this judge.

```prolog
third_slot_bug(N,V) :- ( N=:=3 -> V=fail ; V=pass ).
```

```prolog
?- run_counted(counted(6,shared),42,32,third_slot_bug,Steps,
               counterexample([0,0,0],Token)),
   replay_counted(integer(0,6),shared,Token,[0,0,0]).
```

The first failing packet is `[2,2,0]`. Dropping its last reading
makes the failure disappear. Replacing both twos with zero keeps
the count at three and exposes the same bug. Inspect step 22 with
`nth1(22,Steps,Accepted)` to see the accepted reduction. The recording
contains `[3,0,0,0]`, including the count.

## Let the first number tell you how many to read

The meter now saves a count followed by its readings. The recording
`[2,1,33,66]` asks for two readings. The spare 66 stays unread.

```prolog
integer_list_blob([2,1,33,66], Saved),
replay_counted(integer(0,66), shared, Saved, Readings),
replay_counted(integer(0,65), each, Saved, Readings),
\+ replay_counted(integer(0,65), shared, Saved, _).
```

The goal succeeds with `Readings = [1,33]`. Each mode checks the count
against the supplied range. The difference is what happens next.

| Mode | Maximum | Largest legal reading | Does 33 fit? |
| --- | --- | --- | --- |
| `shared` | 66 | 66 ÷ 2 = 33 | Yes |
| `each` | 65 | 65 | Yes |
| `shared` | 65 | 32 after rounding down | No |

Try changing only the count. With a shared maximum of 65, `[1,33,0]`
succeeds and `[2,33,0]` fails. The second recording has enough readings.
Its first reading exceeds the new allowance.

The reader accepts up to 1,024 readings plus the count. You can set
a higher maximum when the actual count fits. For instance, a recording
of 1,024 readings with a shared maximum of 164,864 allows 161 per reading.
Lower the maximum by one and the allowance drops to 160.

## Sum only the requested readings

Read a meter packet with a count of two. The next two values are 3
and 4. The last value, 8, belongs to the unused part of the recording.

```prolog
?- integer_list_blob([2,3,4,8],Saved),
   replay_counted_sum(integer(0,8),shared,Saved,Readings,Total).
```

You get `Readings = [3,4]` and `Total = 7`. The count controls the read
and contributes nothing to the sum. A shared maximum of 8 gives each
reading a limit of 4. Lower that maximum to 7 and the goal fails because
the second reading no longer fits.

## What changes at 48 bytes?

Try saving two powers of two. Moving the single set bit up by
eight adds one byte to the integer.

```prolog
compare_recordings :-
    A is 1<<288,
    B is 1<<296,
    integer_blob(A, First),
    integer_blob(B, Second),
    replay_integer(integer(A,B), First, A),
    replay_integer(integer(A,B), Second, B),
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

## Reproduce

With SWI-Prolog 9.2.9 and its core packages, run from this directory.

```sh
swipl -q -s tests.pl -g tests -t halt
swipl -q -s tests.pl -g verify -t halt -- ../../fixtures/*.json ../../fixtures/oracle/*.json
./worker.sh
```

The [verifier](tests.pl) matched 400 frozen histories and 12,912 callbacks,
skipping 339 histories. The JSON-lines worker supports scalar generation,
weighted Booleans, addresses, UUIDs, floats, filters and exhaustion.
The ranked sample matched all 24 IP and UUID histories, including
IPv4 prefix boundaries, and all 18 product, affine-copy and tuple-copy
histories. The four Boolean stream campaigns matched 192 histories and
1,024 callbacks. With each budget raised to 24, the same 192 histories
matched through the mutation phase. The [Logtalk API](../logtalk/README.md) shares this engine.
Counterexamples are unshrunk. Replay beyond a single float, integer or integer list, variable-length
collection mutation and sequence traces are still open.

## When does a stop become a required item?

Imagine a bank statement with two entries, a $3 debit and a $5 deposit.
The recording asks to stop before each entry. The minimum number of
entries decides which stops the reader can honor.

| Minimum | Before −3 | Before +5 | Balance | Balance below zero? |
| ---: | --- | --- | ---: | --- |
| 1 | Keep going | Stop | −3 | Yes |
| 2 | Keep going | Keep going | +2 | No |

```prolog
Tape = "AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==",
replay_list(integer(-5,5), sizes(1,3), Tape, First),
replay_list(integer(-5,5), sizes(2,3), Tape, Second),
marked_blob(Second, Saved).
```

Look for `First = [-3]` and `Second = [-3, 5]`. The saved recording
now says to continue twice. Try reading `Saved` with a minimum of one.
You still get both entries because the second stop has been replaced.

## Keep the first failing total

Save this judge in `prices.pl` alongside `aufheben.pl` and load it
with `[prices].` in SWI-Prolog.

```prolog
:- use_module(aufheben).
price_limit(Total,Verdict) :- ( Total >= 13 -> Verdict=fail ; Verdict=pass ).
```

```prolog
?- run_counted_sum(counted(10,each),275,1,price_limit,Steps,First),
   run_counted_sum(counted(10,shared),275,1,price_limit,_,Shared).
```

`First` is `counterexample([7,3,3], Blob)`. The three prices total
13. The recorded draws start with the count, giving `[3,7,3,3]`.
`Steps` contains the original draw, four confirmations and the final
replay. With ten shared across all items, `Shared` is `passed(1)`.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

Add this judge to `prices.pl` and reload it.

```prolog
positive_total(Total,Verdict) :- ( Total >= 1 -> Verdict=fail ; Verdict=pass ).
```

```prolog
?- run_counted_sum(counted(10,each),38,1,true,positive_total,Steps,Result).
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

Add this judge to `prices.pl` and reload it.

```prolog
empty_limit(Total,Verdict) :- ( Total >= 0 -> Verdict=fail ; Verdict=pass ).
```

```prolog
?- run_counted_sum(counted(10,each),275,1,true,empty_limit,Steps,Result).
```

The result is `counterexample([], Blob)`. Replay the blob to read a count of zero.
