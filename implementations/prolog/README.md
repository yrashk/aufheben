# SWI-Prolog

<!-- manual:1 -->

A lift stops at a floor between the start and destination. Does the extra stop change the distance travelled?

## Set up

Use SWI-Prolog 9.2.9 with its core packages. The example loads `aufheben.pl` directly. Start at the repository root.

```sh
cd implementations/prolog
swipl --version
```

## Write a property

Create `lift.pl`.

```prolog
:- use_module(aufheben).

same_distance(triple(A,B,Stop)) :-
    abs(B-A) =:= abs(Stop-A) + abs(B-Stop).

main :-
    check(dependent(-20,20), 42, 64, same_distance, Result),
    writeln(Result).
```

`dependent(-20,20)` draws two floors and a stop between them, including the endpoints. A case passes when Prolog can prove `same_distance/1`. The absolute values let the lift travel in either direction.

## Run it

```sh
swipl -q -s lift.pl -g main -t halt
```

The command prints `passed(64)`.

## See it fail

Replace `abs(B-A)` with `B-A` and rerun. You get `counterexample(triple(12,-2,0))`. Going down fourteen floors gives a displacement of −14 but a distance of 14. Restore `abs(B-A)`.

## Try it yourself

Add `Stop >= min(A,B), Stop =< max(A,B),` before the equation. These two goals check that the lift never overshoots.

## Test a function

Create `trays.pl`. A bakery packs twelve rolls per tray. Test a predicate that calculates how many trays to take.

```prolog
:- use_module(aufheben).

trays(Rolls, Count) :-
    Count is (Rolls + 11) // 12.

packed(Rolls) :-
    trays(Rolls, Count),
    Spare is 12 * Count - Rolls,
    between(0, 11, Spare).

main :-
    check(integer(0,120), 42, 64, packed, Result),
    writeln(Result).
```

```sh
swipl -q -s trays.pl -g main -t halt
```

Expect `passed(64)`. Change `+ 11` to `+ 12` and rerun. The result is `counterexample(0)` because an empty order now reserves a whole tray. Restore `+ 11`.

## What could still pass?

A predicate can return the right tray count first and a second, wrong answer on backtracking. Collect all answers with `findall/3` and require a singleton list.

## Repeat a failure

Leave the bad distance equation in place and repeat the first command with seed `42` and budget `64`. To try just the failing trip, run `swipl -q -s lift.pl` and enter `same_distance(triple(12,-2,0)).` at the prompt. It returns `false` before the fix and `true` afterward.

**API gap** `check/5` returns the first failing term and provides no automatic shrinking or replay blob for this triple.
