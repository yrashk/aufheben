# Smalltalk · Pharo

<!-- manual:2 -->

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
    "The draw block supplies the argument to the check block."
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
| distance draw symmetric result |
distance := [:x | x abs].
"Record this draw so replay can pass it to the same predicate."
draw := [:sample | sample integerFrom: -100 to: 100].
symmetric := [:x | (distance value: x) = (distance value: x negated)].
result := Aufheben recordSeed: 42 cases: 100 draw: draw check: symmetric.
Stdio stdout nextPutAll: (result
    ifNil: ['Passed']
    ifNotNil: [result at: 'blob']); lf!
```

```sh
./run.sh Distance.st
```

Expect `Passed`. Replace `x abs` with `x` and the first nonzero input breaks the
equality.

## What could still pass?

A block that always returns zero is symmetric. Also require the result to equal the input on the nonnegative half of the interval. Symmetry then determines the result on negative inputs.

## Repeat a failure

The broken distance block prints a recording of the first failing draw,
−51. Copy the string, keep the three block definitions and replace the
rest of the file with
`Stdio stdout nextPutAll: (Aufheben replay: 'AAEAAAAACgEAAADN' draw: draw check: symmetric) asString; lf!`
using the printed recording between the quotes. Run `./run.sh Distance.st`
again. Expect `false` before the repair and `true` after restoring `abs`.

The recording holds the original integer, even if the draw block transforms
it before calling the predicate. The recording API handles integers,
Booleans and child streams. It stops at the first failure.
