# Lira

<!-- manual:1 -->

How many Boolean draws does it take to disprove “every draw is false”? Count the calls and stop when the first true value arrives. The example deliberately looks for a counterexample.

## Set up

Use x86-64 Linux with Make, a C compiler, libm and the [Fiat assembler](https://fiatasm.org/) source tree. Replace the path below with the absolute path to that tree. Start at the repository root.

```sh
cd implementations/lira
export FIAT=/absolute/path/to/fiatasm
make -C "$FIAT"
cp test.fi test.fi.original
```

## Write a property

Open [test.fi](test.fi). The following is the complete example. Keep a copy of the original for the second exercise.

```lira
include "lib/lira-x64.fi"
include "lib/elf-obj.fi"
obj.func "check"
    c.enter
    mov s0, r1
    mov s1, r3
    mov r0, r2
    set s4, 0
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

Replace `test.fi` with this version. An indicator takes a Boolean input and returns a brightness of zero or 255. The property asks whether the lamp stays dark. A working lamp should disprove that claim on the first true input.

```lira
include "lib/lira-x64.fi"
include "lib/elf-obj.fi"

obj.func "check"
    c.enter
    mov s0, r1
    mov s1, r3
    mov r0, r2
    set s4, 0
    call check_boolean
    st [s0 + 0], s4
    c.leave

evaluate_property:
    add s4, 1
    call brightness
    cset.eq r0, r0, 0
    return

brightness:
    mul r0, 255
    return

include "hegel.fi"
obj.end
```

```sh
make FIAT="$FIAT" test && echo "Lamp responded"
```

Expect `Lamp responded`. Change the multiplier to zero and rerun. A broken lamp stays dark even when the third draw is true, so the harness catches the missing failure. Restore 255. This property only distinguishes dark from lit. To test full brightness too, compare the actual level against the expected value for each input.

## What could still pass?

Multiplying by one also turns the lamp on. Check the returned register against 255 for true and zero for false. This distinguishes the specified brightness from any other nonzero signal.

## Repeat a failure

Run the same `make` command to repeat the fixed seed and budget. The harness checks both two and nine draws at seed 42.

**API gap** This Boolean entry point accepts a single callback label and returns a verdict. There is no callback shrinker or replay token. Restore the starting file with `cp test.fi.original test.fi`.
