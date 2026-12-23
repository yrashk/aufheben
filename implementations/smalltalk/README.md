# Smalltalk · Pharo

<!-- manual:1 -->

Check a rule on signed numbers using two blocks. One block draws an input. The other
decides whether it passes.

## Set up

Use Pharo with the `pharo` launcher and a writable image. Set `PHARO_IMAGE` to its
absolute path. Start at the repository root.

```sh
cd implementations/smalltalk
```

## Write a property

Create `Square.st`. The launcher loads the package before evaluating your file.

```smalltalk
| result |
result := Aufheben
    seed: 42 cases: 100
    draw: [:sample | sample integerFrom: -100 to: 100]
    check: [:x | x * x >= 0].
Stdio stdout nextPutAll: (result ifNil: ['Passed']) asString; lf!
```

The result is `nil` when every square passes. A failure returns the input itself, so
test for nil explicitly.

## Run it

```sh
./run.sh Square.st
```

The script prints `Passed`.

## See it fail

Replace `>=` with `>`. The script now prints zero because its square is zero. Restore
the inclusive comparison.

## Try it yourself

Try the strict rule again with the range 1 through 100. Which case did you remove?

## Test a function

Save this as `Distance.st`. Give the distance calculation a name and check it on
opposite sides of zero.

```smalltalk
| distance result |
distance := [:x | x abs].
result := Aufheben
    seed: 42 cases: 100
    draw: [:sample | sample integerFrom: -100 to: 100]
    check: [:x | (distance value: x) = (distance value: x negated)].
Stdio stdout nextPutAll: (result ifNil: ['Passed']) asString; lf!
```

```sh
./run.sh Distance.st
```

Expect `Passed`. Replace `x abs` with `x` and the first nonzero input breaks the
equality.

## What could still pass?

A block that always returns zero is symmetric. Also require the result to equal the input on the nonnegative half of the interval. Symmetry then determines the result on negative inputs.

## Repeat a failure

Run the file again with seed 42 and 100 cases. The block API returns the first
failing input. Evaluate the distance block on that number and its negation, then
restore `abs`.

**API gap** This block API returns a failing value without a replay token.
