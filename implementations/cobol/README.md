# COBOL

## Keep two draws in working storage

Draw two integers and save the first before the next call replaces it.
Addition must give the same answer in either order.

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

### What to expect

The example finishes silently on success. Replace both additions with
subtraction and the first unequal pair prints its callback number.

---

The free-format copybooks run with GnuCOBOL 3.2.0 on Linux x86-64.
Run `make test` to compile and run the example and native checks.

## Write an addition property

Set the seed, budget and bounds in working storage. Each iteration
opens a new test case. Both calls to `ah-draw-integer` consume draws
from that same case. Save the first value before requesting the second.

[Run this example](example.cob) or inspect the [negative control](tests.cob).
With seed zero, budget 32 and bounds −100 to 100, the first callback
uses zero. The next produces 58, disproving the claim that every draw
is zero. A budget of one starts directly with a random case.

Use `perform ah-draw-boolean` to read a flag into `ah-boolean`.
Set `ah-probability` between zero and one before the draw. The
default is one half. Probability zero and one force a result without
advancing the stream.

## Compare traces

Run `make` here, then from `properties/` run

```sh
python matrix.py --worker cobol ../implementations/cobol/build/worker --out /tmp/cobol-matrix.json
python differential.py --family boolean --family integer --family weighted --family probability-edges --family probability-neighbors --seed 1465052 --vary-budget --cases 12 --out /tmp/cobol.json --worker ../implementations/cobol/build/worker
```

The native worker matched 60 fresh varied-budget histories with
hegeltest 0.6.1 and libhegel 0.53.8. Supported intervals contain at
most 256 values within −255 through 255. The protocol adapter targets
flat scalar requests below 8,192 characters with budgets through 1,000.
It includes rejection filters, health checks and exhaustion. Wide
intervals, compound generators, shrinking, blob replay and independent
corpus verification remain open.
