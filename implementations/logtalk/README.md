# Logtalk

<!-- manual:1 -->

A traveller moves west across midnight. A clock should still display an hour from 0 through 23. Let a property object check that rule for positive and negative offsets.

## Set up

Use Logtalk 3.104 with SWI-Prolog 9.2.9. Initialise `LOGTALKHOME` and `LOGTALKUSER` using the Logtalk installation instructions. Keep the adjacent `prolog` directory in place. Start at the repository root.

```sh
cd implementations/logtalk
test -r "$LOGTALKHOME/integration/logtalk_swi.pl"
```

## Write a property

Create `clock.lgt`.

```logtalk
:- object(clock).
    :- public([holds/1, run/0]).

    holds(Offset) :-
        Hour is Offset mod 24,
        Hour >= 0, Hour < 24.

    run :-
        hegel::check(integer(-2,4), 42, 2, clock, Result),
        write(Result), nl.
:- end_object.
```

`hegel::check/5` draws offsets from −2 through 4 and sends `holds/1` to `clock`. The two comparisons must both succeed. Seed 42 and a two-case budget give midnight and one hour before midnight.

## Run it

```sh
swipl -q -f none -s "$LOGTALKHOME/integration/logtalk_swi.pl" \
  -s loader.pl -g "logtalk_load(clock), clock::run" -t halt
```

Look for `passed(2)` after the objects load.

## See it fail

Change `mod` to `rem` and rerun. The result is `counterexample(-1)`. With a negative offset, `rem` produces −1 where the clock should show 23. Restore `mod`.

## Try it yourself

Widen the generator to `integer(-48,48)` and raise the budget to 64. Add `Hour =:= (Offset + 24) mod 24` as a final goal in `holds/1` to check that a whole day leaves the display unchanged.

## Test a function

Create `seats.lgt`. A theatre groups seats into rows of ten. The `row/2` method converts a ticket number to a row. Check that the row actually contains that ticket.

```logtalk
:- object(seats).
    :- public([holds/1, run/0]).

    row(Ticket, Row) :-
        Row is (Ticket - 1) // 10 + 1.

    holds(Ticket) :-
        row(Ticket, Row),
        Ticket > (Row - 1) * 10,
        Ticket =< Row * 10.

    run :-
        hegel::check(integer(10,90), 42, 64, seats, Result),
        write(Result), nl.
:- end_object.
```

```sh
swipl -q -f none -s "$LOGTALKHOME/integration/logtalk_swi.pl" \
  -s loader.pl -g "logtalk_load(seats), seats::run" -t halt
```

The command prints `passed(64)`. Remove `- 1` inside `row/2`. Ticket 10 now lands in row 2 and the result is `counterexample(10)`. Restore the subtraction.

## What could still pass?

Try the last seat of one row and the first of the next together. Check that the row increases by one only when the earlier seat is a multiple of ten. Make the seat numbering convention explicit.

## Repeat a failure

Rerun the clock example with `rem`, seed `42` and budget `2`. To check only the saved offset, replace the `hegel::check` call with `hegel::replay(clock, counterexample(-1), Result)`. It gives `fail` before the fix and `pass` afterward.

**API gap** This message checks the supplied term directly. It cannot shrink it or reconstruct the draw history.
