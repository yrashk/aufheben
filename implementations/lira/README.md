# Lira

<!-- manual:2 -->

How many Boolean draws does it take to disprove “every draw is false”? Count the calls and stop when the first true value arrives. The example deliberately looks for a counterexample.

## Set up

Use x86-64 Linux with Make, a C compiler, libm and the [Fiat assembler](https://fiatasm.org/) source tree. Replace the path below with the absolute path to that tree. Start at the repository root.

```sh
cd implementations/lira
export FIAT=/absolute/path/to/fiatasm
make -C "$FIAT"
cp examples/test.fi examples/test.fi.original
```

## Write a property

Open [examples/test.fi](examples/test.fi). The following is the complete example. Keep a copy of the original for the second exercise.

```lira
include "lib/lira-x64.fi"
include "lib/elf-obj.fi"
obj.func "check"
    c.enter
    mov s0, r1
    mov s1, r3
    mov r0, r2
    set s4, 0
    ; The runner invokes evaluate_property once per candidate.
    call check_boolean
    st [s0 + 0], s4
    c.leave

; Deliberately false property. All generated Booleans should be false.
evaluate_property:
    add s4, 1
    xor r0, 1
    return
include "hegel.fi"
obj.end
```

`check_boolean` supplies a zero or one in `r0`. The callback increments `s4`, then flips the bit. A return value of one continues the search, while zero stops it. The entry point stores the call count for the test harness.

## Run it

```sh
make FIAT="$FIAT" test && echo "Counter passed"
```

Expect `Counter passed`. With seed 42 and a budget of nine, the first three draws are false, false and true. The harness expects the property to fail on call three.

## See it fail

Change `xor r0, 1` to `xor r0, 0` and rerun. The first false draw now stops the search, so even the two-case check fails. Restore the flip and run again.

## Try it yourself

Replace the flip with `cset.eq r0, r0, 0`. Predict which input should return one, then rerun the example to check your prediction.

## Test a function

Open [examples/lamp.fi](examples/lamp.fi). A lamp is dark at zero and fully lit at 255.
Test a faulty strict bound of 255. A working lamp should reach it on the first
true draw. The callback compares its brightness with the limit stored
at offset 72.

```lira
include "lib/lira-x64.fi"
include "lib/elf-obj.fi"

obj.func "check"
    c.enter
    mov s0, r1
    mov s1, r3
    mov r0, r2
    jeq s1, 0, replay_lamp
    call record_boolean
    st [s0 + 0], r1
    c.leave
replay_lamp:
    ; Replay sends the saved Boolean through the same property.
    call replay_boolean
    c.leave

evaluate_property:
    call brightness
    ld r1, [s0 + 72]
    cset.b r0, r0, r1
    return

brightness:
    mul r0, 255
    return

include "hegel.fi"
obj.end
```

```sh
make FIAT="$FIAT" lamp
```

Expect `Lamp reached 255. Saved case passed at the corrected limit.`
Change the multiplier to zero and rerun. A broken lamp never reaches
255, so the test fails to find the expected counterexample. Restore 255.

## What could still pass?

Multiplying by 255 and always returning 255 both reach full brightness.
Check the dark state separately by passing a false input and requiring
zero brightness.

## Repeat a failure

`record_boolean` saves the simplest failing input in `r1`. If true fails,
it tries false too, unless the probability forces true. This example
returns the seven-byte recording `00 01 00 00 00 01 01`. The last byte
is the Boolean.

Run `make FIAT="$FIAT" lamp` again to follow both replays. A zero budget
in the lamp entry point selects `replay_boolean`. Pass the saved bytes as
a little-endian word in `r0`. The same true draw violates the strict bound of 255 and passes
with a bound of 256. The return codes are zero for failure, one for success and two
for an incompatible recording. Restore the first example with
`cp examples/test.fi.original examples/test.fi`.
