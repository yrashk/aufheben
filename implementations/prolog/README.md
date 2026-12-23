# SWI-Prolog

<!-- manual:2 -->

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
    % The dependent generator chooses a stop between the two endpoints.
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
    % Include zero so the empty packing case can be tested.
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

With the bad equation in `lift.pl`, change the call to
`check(dependent(-20,20), 42, 64, same_distance, _History, Result)`.
Rerun the lift command. The extra argument collects the calls made
during generation and shrinking. The original `check/5` stops at the
first failure. This version reduces it to `triple(0,-1,0)`.

Save the string from the second field of `counterexample`. To try only
that trip, replace the check with
`replay(dependent(-20,20), same_distance, "AXicY2YAAi5GBjj1H8oDAAoGASQ=", _, Result)`.
Run `swipl -q -s lift.pl -g main -t halt`. It prints `fail`. Restore
`abs(B-A)` and run again for `pass`. Keep the original 64-case check
alongside this one-floor regression.
