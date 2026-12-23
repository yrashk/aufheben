# Racket

<!-- manual:1 -->

A map shows a stop between two towns. Check that travelling via the stop covers exactly the same distance as travelling straight to the destination.

## Set up

Use Racket CS 8.16 with its standard libraries. Both examples load `hegel.rkt` from the same directory. Start at the repository root.

```sh
cd implementations/racket
racket --version
```

## Write a property

Create `trip.rkt`.

```racket
#lang racket/base
(require "hegel.rkt")

(check-property
 (dependent -20 20)
 (lambda (a b stop)
   (= (abs (- b a))
      (+ (abs (- stop a)) (abs (- b stop)))))
 #:seed 42 #:cases 64)

(displayln "64 trips passed")
```

`dependent` chooses two positions from −20 through 20, then a stop between them. The positions can come in either order. The predicate compares the direct distance with the sum of the two legs.

## Run it

```sh
racket trip.rkt
```

You should see `64 trips passed`. A failing predicate raises an exception before `displayln` runs.

## See it fail

Replace `(abs (- b a))` with `(- b a)` and rerun. A trip from 12 to −2 via 0 covers 14 units, yet the subtraction gives −14. Restore the absolute value.

## Try it yourself

Use `and` to add `(<= (min a b) stop (max a b))` to the predicate. That checks the location of the stop directly.

## Test a function

Create `clock.rkt`. A countdown can move a clock back past midnight. Test that the resulting hour still fits on a 24-hour display.

```racket
#lang racket/base
(require "hegel.rkt")

(define (clock-hour offset)
  (modulo offset 24))

(check-property
 (integers -48 48)
 (lambda (offset) (<= 0 (clock-hour offset) 23))
 #:seed 42 #:cases 64)

(displayln "64 clock offsets passed")
```

```sh
racket clock.rkt
```

Expect `64 clock offsets passed`. Replace `modulo` with `remainder`. One hour before midnight now gives −1 instead of 23, and the predicate fails. Restore `modulo`.

## What could still pass?

A clock stuck at noon passes the range test. Require adding 24 to leave the display unchanged and check that each offset from 0 through 23 displays itself.

## Repeat a failure

Keep the failing edit and rerun the same command with `#:seed 42 #:cases 64`. The exception includes the seed and failing values.

**API gap** `check-property` returns `void` on success and does not return a failure blob. The separate `run` and `replay` functions work with program specifications.
