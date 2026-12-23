# Nim

<!-- manual:1 -->

Check an arithmetic rule across positive numbers, negative numbers and the boundary between them. A tiny change to the rule will expose the value you forgot.

## Set up

Use Nim 2.2, Nimble, a C compiler and zlib development files. Nimble installs `bigints` 1.1.0. Start at the repository root.

```sh
cd implementations/nim
nimble install --depsOnly
```

## Write a property

Create `squares.nim`.

```nim
import aufheben

integers(-100, 100).check(
  proc(x: int): bool = x * x >= 0,
  seed = 123, cases = 100)
echo "Squares passed"
```

`integers` includes both bounds. Each call passes one signed integer to the Boolean procedure. The range is small enough that the product fits in `int`.

## Run it

```sh
nim c -r --path:src squares.nim
```

The last line reads `Squares passed`.

## See it fail

Replace `>= 0` with `> 0` and rerun. `PropertyFailure` identifies zero, whose square is zero. Restore `>= 0` and run again.

## Try it yourself

Check `abs(x) * abs(x) == x * x` over the same range.

## Test a function

Create `postage.nim`. One stamp covers up to 100 grams. Check that every letter is covered and that removing one stamp would leave it short.

```nim
import aufheben

proc stamps(grams: int): int =
  (grams + 99) div 100

proc enough(grams: int): bool =
  let n = stamps(grams)
  (n - 1) * 100 < grams and grams <= n * 100

let weights = integers(1, 500)
try:
  weights.check(enough, seed = 17, cases = 64)
  echo "Postage passed"
except PropertyFailure as failure:
  echo failure.msg
  weights.reproduce(enough, failure.blob)
```

```sh
nim c -r --path:src postage.nim
```

Expect `Postage passed`. Remove `+ 99` and rerun. A one-gram letter gets zero stamps. Restore `+ 99` to round up.

## What could still pass?

A constant stamp capacity can hide a rate change. Parameterize the capacity and draw a weight exactly one gram above it. A hard-coded divisor of 100 will misprice a 51-gram letter under a 50-gram rate.

## Repeat a failure

The `except` branch prints the first failing case and immediately calls `reproduce` with the recorded choices. A repeated failure raises `PropertyFailure` again. A passing replay raises `ValueError`.

**API gap** The callback API stops at the first failure and does not shrink it.
