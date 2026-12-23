# SWI-Prolog

## Find a counterexample as a term

A proof of the predicate counts as a pass. Compare a claim about squares with
a claim that every generated integer is nonnegative.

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

A budget greater than one starts with the simplest value. Here zero passes
and the next draw is −1. Each callback receives a fresh child stream.
Generators also include `boolean(P)`, `affine(G,A,B)`, `sample(Values)`
and `pair(G,H)`. Pairs produce terms of the form `X-Y`.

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

## Reproduce

With SWI-Prolog 9.2.9 and its core packages, run from this directory.

```sh
swipl -q -s tests.pl -g tests -t halt
swipl -q -s tests.pl -g verify -t halt -- ../../fixtures/*.json ../../fixtures/oracle/*.json
./worker.sh
```

The [verifier](tests.pl) matched 269 frozen histories and 8,840 callbacks,
skipping 470 histories. The JSON-lines worker supports scalar generation,
weighted Booleans, filters and exhaustion. It matched 126 generated
inputs from 21 ranked families including integer tails and tagged wide
bounds. It also matched all 18 sampled product, affine-copy and tuple-copy
histories. The four Boolean stream campaigns matched 192 histories and
1,024 callbacks. With each budget raised to 24, the same 192 histories
matched through the mutation phase. The [Logtalk API](../logtalk/README.md) shares this engine.
Counterexamples are unshrunk. Failure tapes, replay, variable-length collection
mutation and sequence traces are still open.
