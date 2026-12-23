# Clever

<!-- manual:2 -->

Choose two numbers in order by letting the first draw set the lower bound of the
second. Can the two ever end up equal?

## Set up

Use Clever 0.4.0. Start at the repository root.

```sh
cd implementations/clever
```

## Write a property

Open [worker.clvr](worker.clvr) and find `orderedDraws`.

```clever
fun bounded(seed: U64): Bool {
    var root = stream(seed)
    var s = root.child(false)
    val x = s.integer(-32,32)
    // The first draw becomes the lower bound of the second.
    val y = s.integer(x,32)
    x >= -32 && x <= y && y <= 32
}
law orderedDraws(seed: U64): bounded(seed)
```

The law supplies a seed. Create a stream for that seed and draw both values from the
same child. The final expression checks both endpoints and their order.

## Run it

```sh
clever test worker.clvr --law orderedDraws --n 12 --seed 42
```

The law passes. Clever also exercises boundary cases beyond the requested sample.

## See it fail

Change `x <= y` to `x < y` and rerun. For example, drawing 32 first forces 32 again.
Restore the inclusive comparison.

## Try it yourself

Reverse the dependency by drawing the second number between −32 and the first number.
Reverse the comparison as well.

## Test a function

Append these definitions to `worker.clvr`. Check that clamping a reading twice has
the same effect as clamping it once.

```clever
fun floorZero(x: I64): I64 = if (x < 0) { 0 } else { x }
fun stable(seed: U64): Bool {
    var root = stream(seed)
    var s = root.child(false)
    // Draw on both sides of zero to exercise both branches.
    val x = s.integer(-32,32)
    floorZero(floorZero(x)) == floorZero(x)
}
law stableFloor(seed: U64): stable(seed)
```

```sh
clever test worker.clvr --law stableFloor --n 12 --seed 42
```

The law should pass. Replace `else { x }` with `else { x + 1 }`. On zero, applying
the function once gives one and twice gives two.

## What could still pass?

A function that returns zero for every reading is idempotent. Add two checks on the original input. Negative readings must become zero and nonnegative readings must survive unchanged.

## Repeat a failure

Keep the law name, seed 42 and sample size 12 when rerunning the failing command.
Restore the unchanged positive branch and run it again.
