# Lean

<!-- manual:2 -->

A clock wraps around after 24 hours. A generated check lets you explore that rule before committing to a proof.

## Set up

Use Lean 4.37.1 through Elan, Lake, a C compiler and zlib development headers on Linux. Build the shared library so that the interpreter can encode a failure. Start at the repository root.

```sh
cd implementations/lean
lake build Hegel:shared
```

## Write a property

Create `Clock.lean`.

```lean
import Hegel
open Hegel Hegel.Property

def fullDay : Property Unit := do
  -- Exclude 24 because it represents the same instant as zero.
  let hour ← forAll (Gen.int 0 23)
  assertThat ((hour + 24) % 24 == hour) "clock changed"

def main : IO Unit := do
  let r ← check "fullDay" fullDay {seed := some 7, maxExamples := 60}
  if r.isSuccess then IO.println "Clock passed"
  else throw (IO.userError "clock changed")
```

`forAll` draws a valid hour. The assertion compares it with the hour displayed a day later. The check covers a sample of inputs and does not construct a theorem.

## Run it

```sh
lake env lean --load-dynlib=.lake/build/lib/libaufheben_Hegel.so --run Clock.lean
```

Look for `Clock passed`.

## See it fail

Change `hour + 24` to `hour + 25` and run again. Midnight becomes 1 and the program raises `clock changed`. Restore `+ 24`.

## Try it yourself

Generate a day count from 1 through 7, multiply it by 24 and check the same rule.

## Test a function

Create `Zone.lean` to test an offset that can cross midnight in either direction.

```lean
import Hegel
open Hegel Hegel.Property

def shift (hour offset : Int) : Int :=
  (hour + offset) % 24

def roundTrip : Property Unit := do
  -- Use the same generated hour for the shift and its inverse.
  let hour ← forAll (Gen.int 0 23)
  let localHour := shift hour 9
  assertThat (0 ≤ localHour ∧ localHour < 24) "out of range"
  assertThat (shift localHour (-9) == hour) "offset did not cancel"

def main : IO Unit := do
  let r ← check "roundTrip" roundTrip {seed := some 7, maxExamples := 60}
  if r.isSuccess then IO.println "Zone passed"
  else throw (IO.userError "zone failed")
```

```sh
lake env lean --load-dynlib=.lake/build/lib/libaufheben_Hegel.so --run Zone.lean
```

`Zone passed` means the shifted hour stayed on the clock and the return trip restored the input. Change `(-9)` to `(-8)` and midnight comes back as 1.

## What could still pass?

Ignoring the offset preserves both the hour range and the round trip. Anchor the property by checking that moving 20 hours on the clock forward by nine yields 5. Then vary the offset itself.

## Repeat a failure

Keep seed `7`, the 60-example budget and the draw order unchanged. For a single failing draw, use `if let some f := r.failures[0]? then` inside `main` and call `let evidence ← replay f.blob roundTrip` in that branch. Print `reprStr evidence.annotations` to inspect it. Replay needs a compatible property.
