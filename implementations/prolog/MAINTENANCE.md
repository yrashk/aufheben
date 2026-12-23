# Maintenance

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
