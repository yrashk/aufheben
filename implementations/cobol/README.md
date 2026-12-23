# COBOL

<!-- manual:1 -->

A till should show the same total regardless of which item is scanned first. Keep two prices in working storage and check both orders.

## Set up

Use GnuCOBOL 3.2 with free-format source on 64-bit Linux. The two copybooks are in this directory. Start at the repository root.

```sh
cd implementations/cobol
mkdir -p build
```

## Write a property

Open [example.cob](example.cob).

```cobolfree
identification division.
program-id. addition.
data division.
working-storage section.
copy "aufheben-data.cpy".
01 callback-number usage binary-long.
01 x usage binary-long.
01 y usage binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move -100 to ah-min
    move 100 to ah-max
    perform ah-start
    perform varying callback-number from 1 by 1 until callback-number > ah-budget
        perform ah-next-case
        perform ah-draw-integer
        move ah-value to x
        perform ah-draw-integer
        move ah-value to y
        if x + y not = y + x
            display "Failed on callback " callback-number
            stop run returning 1
        end-if
    end-perform
    goback.
copy "aufheben.cpy".
```

`ah-start` initializes the seeded stream. Each call to `ah-next-case` starts a sample. `ah-draw-integer` replaces `ah-value`, so save the first price in `x` before drawing `y`. The range allows refunds as well as purchases.

## Run it

```sh
cobc -free -x -o build/addition example.cob
build/addition && echo "Addition passed"
```

The program returns zero after 32 cases and the shell prints `Addition passed`.

## See it fail

Replace the comparison with `if x - y not = y - x` and rerun both commands. For example, 3 minus 1 gives 2 while 1 minus 3 gives −2. With seed 42 the program stops on callback 2. Restore the additions.

## Try it yourself

Display `x` and `y` in the failure branch. Then draw a third price and compare two ways of grouping the additions.

## Test a function

Create `change.cob`. The `split-amount` paragraph should preserve every cent and leave fewer than 100 cents outside the whole dollars.

```cobolfree
identification division.
program-id. change-due.
data division.
working-storage section.
copy "aufheben-data.cpy".
01 sample-no binary-long.
01 amount-in-cents binary-long.
01 dollars binary-long.
01 cents binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move 0 to ah-min
    move 9999 to ah-max
    perform ah-start
    perform varying sample-no from 1 by 1 until sample-no > ah-budget
        perform ah-next-case
        perform ah-draw-integer
        move ah-value to amount-in-cents
        perform split-amount
        if cents < 0 or cents >= 100
            or dollars * 100 + cents not = amount-in-cents
            display "Lost change for " amount-in-cents
            stop run returning 1
        end-if
    end-perform
    display "Change passed"
    goback.
split-amount.
    divide amount-in-cents by 100 giving dollars remainder cents.
copy "aufheben.cpy".
```

```sh
cobc -free -x -o build/change change.cob
build/change
```

Look for `Change passed`. Add `move 0 to cents` after the division, moving the paragraph’s final period to the new statement. At seed 42 the program catches the error on 255 cents, which becomes 200.

## What could still pass?

Try 99, 100 and 101 cents as fixed cases. For a larger input field, also try the largest representable amount. A small sample can miss truncation in the output field even when the arithmetic is correct.

## Repeat a failure

Keep `ah-seed` at 42, `ah-budget` at 32 and the draw order unchanged. Rerun the executable to repeat the first failing case.

**API gap** The copybook provides draws and case boundaries. Your loop must record failures and stop the test. It does not automatically shrink this paragraph or emit a replay token.
