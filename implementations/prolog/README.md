# SWI-Prolog

Run a unary predicate on generated ground terms. A proof means the case
passes. Failure returns the first counterexample. Exceptions propagate.

```prolog
:- use_module(aufheben).

square(X) :- X*X >= 0.
nonnegative(X) :- X >= 0.

example :-
    check(integer(-100,100), 42, 100, square, passed(100)),
    check(integer(-2,4), 42, 2, nonnegative, counterexample(-1)).
```

A budget greater than one starts with the simplest value. Here zero passes
and the next draw is −1. Each callback receives a fresh child stream.
Generators also include `boolean(P)`, `affine(G,A,B)`, `sample(Values)`
and `pair(G,H)`. Pairs produce terms of the form `X-Y`.

## Reproduce

With SWI-Prolog 9.2.9 and its core packages, run from this directory.

```sh
swipl -q -s tests.pl -g tests -t halt
swipl -q -s tests.pl -g verify -t halt -- ../../fixtures/*.json ../../fixtures/oracle/*.json
./worker.sh
```

The [verifier](tests.pl) matched 264 frozen histories and 8,679 callbacks,
skipping 475 histories. The JSON-lines worker supports scalar generation,
weighted Booleans, filters and exhaustion. It matched 126 generated
inputs from 21 ranked families including integer tails and tagged wide
bounds. The [Logtalk API](../logtalk/README.md) shares this engine.
Counterexamples are unshrunk. Failure tapes, replay, mutation and compound
program traces are still open.
