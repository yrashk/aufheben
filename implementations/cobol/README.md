# COBOL

<!-- manual:2 -->

Could a customer pay a different total if the cashier scans two items in reverse order? Check both orders for purchases and refunds.

## Set up

Use GnuCOBOL 3.2 on 64-bit Linux with the zlib development package. On Debian, install `gnucobol` and `zlib1g-dev`. Start at the repository root. Run the commands from this directory so the compiler finds the copybooks.

```sh
cd implementations/cobol
mkdir -p build
```

## Write a property

Open [examples/example.cob](examples/example.cob). Make a working copy before editing.

```cobolfree
identification division.
program-id. addition.
data division.
working-storage section.
copy "property-data.cpy".
01 x binary-long.
01 y binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move -100 to ah-min
    move 100 to ah-max
    *> Request two draws for each call to the addition property.
    move 2 to ah-arity
    perform ah-check
    if ah-passed
        display "Addition passed"
        goback
    end-if
    if not ah-failed
        display function trim(ah-result)
        stop run returning 1
    end-if
    display function trim(ah-result) " on " x " and " y
    display function trim(ah-blob)
    stop run returning 1.
ah-property.
    move ah-input(1) to x
    move ah-input(2) to y
    if x + y not = y + x set ah-failed to true end-if.
copy "property.cpy".
```

`ah-check` calls the `ah-property` paragraph with two signed prices in cents. Each ranges from −100 to 100 inclusive. The runner treats a normal return as success. Set `ah-failed` and return so the runner can try simpler inputs. Reset any scratch fields in the paragraph on every call.

## Run it

```sh
cobc -free -x -o build/addition examples/example.cob -lz
build/addition
```

Expect `Addition passed` after 32 pairs. Every pair counts toward this budget.

## See it fail

In the working copy, replace the comparison with `if x - y not = y - x set ah-failed to true end-if.` Rebuild using that file and rerun. With seed 42 the second pair fails. The runner reduces it to **0 and −1**. The two differences are 1 and −1.

The program prints `failed on +0000000000 and -0000000001`, prints a recording and exits with code 1. Restore addition and rebuild.

## Try it yourself

What happens to that counterexample if both prices must be positive? With the failing subtraction in place, set `ah-min` to 1. The search now moves each price toward 1, the nearest allowed value to zero.

## Test a function

Open [examples/change.cob](examples/change.cob). The `split-amount` paragraph should preserve every cent and leave fewer than 100 cents outside the whole dollars. With the default arity of one, `ah-input(1)` holds the entire amount.

```cobolfree
identification division.
program-id. change-due.
data division.
working-storage section.
copy "property-data.cpy".
01 amount-in-cents binary-long.
01 dollars binary-long.
01 cents binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move 0 to ah-min
    move 9999 to ah-max
    accept ah-blob from command-line
    if ah-blob = spaces
        *> Run the search only when no saved case was supplied.
        perform ah-check
    else
        perform ah-replay
    end-if
    if ah-passed or ah-fixed
        display "Change " function trim(ah-result)
        goback
    end-if
    if not ah-failed
        display function trim(ah-result)
        stop run returning 1
    end-if
    display function trim(ah-result) " on " amount-in-cents " cents"
    display function trim(ah-blob)
    stop run returning 1.
ah-property.
    move ah-input(1) to amount-in-cents
    perform split-amount
    if cents < 0 or cents >= 100
        or dollars * 100 + cents not = amount-in-cents
        set ah-failed to true
    end-if.
split-amount.
    divide amount-in-cents by 100 giving dollars remainder cents.
copy "property.cpy".
```

```sh
cobc -free -x -o build/change examples/change.cob -lz
build/change
```

Expect `Change passed`. To simulate a till that drops the fractional part, replace the division line with `divide amount-in-cents by 100 giving dollars.` and rebuild. With no remainder assigned, `cents` stays zero. The first failure at 255 cents shrinks to one cent. The program prints `failed on +0000000001 cents` followed by `AAEAAAAACgEAAAAB`.

## What could still pass?

The arithmetic fixes both outputs for a given nonnegative amount, but a sample can miss a field that overflows at 100 dollars. Extend `ah-max` to 10000, then set `ah-min` to 10000 as well. Check that the result is 100 dollars and zero cents.

## Repeat a failure

Save the printed recording. Run `build/change AAEAAAAACgEAAAAB` to test the single cent without searching. A broken split fails again. Restore the original division and rebuild. Replay now prints `Change not reproduced`. Run `build/change` with no argument to check all 32 samples again.

For one input, choose up to 98,304 consecutive signed 64-bit integers. For 2 to 128 inputs, choose a shared interval within −32,768 through 65,535. It shrinks one input at a time and can miss smaller failures when inputs interact. Keep the bounds and input order for replay. An incompatible recording prints `invalid`. Keep the one-cent replay as a regression.
