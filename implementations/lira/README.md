# Writing a property in Lira

Can a Boolean generator produce true? Try to disprove the claim that all
its results are false. The runner puts each draw in `r0`. Return one to
continue and zero to stop at the first counterexample.

```lira
evaluate_property:
    add s4, 1
    xor r0, 1
    return
```

The [complete example](test.fi) starts the counter in `s4` at zero.
At seed 42 with nine cases, the first two draws are false. The third
is true, so the property returns zero and the counter stops at three.

## Run the example

On x86-64 Linux, build [Fiat](https://fiatasm.org/) at the revision in
[NATIVE.md](NATIVE.md). From this directory set `FIAT` to that checkout.

```sh
make FIAT=/path/to/fiatasm test
make FIAT=/path/to/fiatasm build/worker
```

The first command runs the property and verifies the counter with two
budgets and a second seed. The second builds a JSON-lines worker with
libjson-c.so.5. The property test needs only Fiat, a C compiler and libm.

## What runs where

Lira splits the random stream, schedules the draws and calls the property.
Two native math devices evaluate the floating-point proposal and its
acceptance test. A third device writes the worker's trace. The property
example uses only the two math devices.

This version handles fair Booleans. It stops on failure without shrinking
or encoding replay blobs. It matched 160 fresh Boolean histories at
seed 1462930. A budget of one skips the initial false example.
