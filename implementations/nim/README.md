# Nim

<!-- manual:2 -->

Is a square always positive? A program that assumes so might divide by zero. Check a safer claim for positive numbers, negative numbers and zero.

## Set up

Use Nim 2.2, Nimble, a C compiler and zlib development files. Nimble installs `bigints` 1.1.0. Start at the repository root.

```sh
cd implementations/nim
nimble install --depsOnly
```

## Write a property

Open [examples/squares.nim](examples/squares.nim). Keep a copy before making the edit below.

```nim
import aufheben

# The callback returns a verdict for each generated integer.
integers(-100, 100).check(
  proc(x: int): bool = x * x >= 0,
  seed = 123, cases = 100)
echo "Squares passed"
```

`integers` includes both bounds. Each call passes one signed integer to the Boolean procedure. The range is small enough that the product fits in `int`.

## Run it

```sh
nim c -r --path:src examples/squares.nim
```

The last line reads `Squares passed`.

## See it fail

Replace `>= 0` with `> 0` and rerun. `PropertyFailure` identifies zero, whose square is zero. Restore `>= 0` and run again.

## Try it yourself

Can a failing list of three readings shrink to a single reading? In a copy of `examples/squares.nim`, keep `import aufheben` and replace the rest with these two lines.

1. `let readings = integers(0, 10).flatMap(proc(n: int): Generator[seq[int]] = integers(0, 10).repeated(n))`
2. `readings.check(proc(xs: seq[int]): bool = xs.len == 0, seed = 275, cases = 1)`

The first draw picks the count. The second generator draws that many readings. Compile the copy with the same command using its filename. The claim that every list is empty fails on `@[7, 3, 3]`. The reduced failure prints `@[0]`. Add `shrink = false` to the call to see the original list.

## Test a function

Open [examples/postage.nim](examples/postage.nim) and save a copy. One stamp covers up to 100 grams. Check that every letter is covered and that removing one stamp would leave it short.

```nim
import aufheben

proc stamps(grams: int): int =
  (grams + 99) div 100

proc enough(grams: int): bool =
  let n = stamps(grams)
  (n - 1) * 100 < grams and grams <= n * 100

# Include exact stamp boundaries as well as partial weights.
let weights = integers(1, 500)
try:
  weights.check(enough, seed = 17, cases = 64)
  echo "Postage passed"
except PropertyFailure as failure:
  echo failure.msg
  echo "Saved choices: ", failure.blob
  weights.reproduce(enough, failure.blob)
```

```sh
nim c -r --path:src examples/postage.nim
```

Expect `Postage passed`. Replace the body of `stamps` with `min(2, (grams + 99) div 100)` and rerun. The printer now issues at most two stamps. The check prints `seed 17, case 2, value 201`. At 201 grams, two stamps fall one gram short.

## What could still pass?

A constant stamp capacity can hide a rate change. Parameterize the capacity and draw a weight exactly one gram above it. A hard-coded divisor of 100 will misprice a 51-gram letter under a 50-gram rate.

## Repeat a failure

The first failing letter weighs 445 grams. The reducer tries smaller weights until it reaches 201. Add `shrink = false` to the `check` call to see the original input. Case numbers start at zero.

The example prints `AAEAAAAACgIAAADJAA==` and immediately replays it. To repeat only this case later, replace the entire `try` and `except` block with `weights.reproduce(enough, "AAEAAAAACgIAAADJAA==")`. A repeated failure raises `PropertyFailure`. After you restore the uncapped formula the same replay raises `ValueError: failure did not reproduce`.

The reducer can shorten a dependent sequence and regenerate later draws when its bounds change. It tries one position at a time. It cannot guarantee the smallest witness for a nonmonotone property. Restore the original example and add `doAssert stamps(201) == 3` to keep this case.
