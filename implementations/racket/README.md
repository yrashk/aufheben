# Racket

<!-- manual:2 -->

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
 ;; The generator supplies two endpoints and a stop between them.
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

For fractional positions, try a single position first. Use
`(floats #:width 32 #:min -1 #:max 1)` as the generator and
`(lambda (v) (and (flonum? v) (<= -1 v 1)))` as the predicate.
The endpoints are inclusive and must fit the chosen width exactly.
The default width is 64. Racket receives a flonum at either width.
Use `eqv?` to distinguish negative zero from positive zero.

## Test a function

Create `clock.rkt`. A countdown can move a clock back past midnight. Test that the resulting hour still fits on a 24-hour display.

```racket
#lang racket/base
(require "hegel.rkt")

(define (clock-hour offset)
  (modulo offset 24))

(check-property
 ;; Negative and positive offsets exercise both directions of travel.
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

The clock check shrinks the failing offset to −1. The exception prints
`AAEAAAAACgEAAAD/`. Save that string to try just this offset again.
In `clock.rkt`, keep the import and `clock-hour` definition. Replace the
check and its success message with
`(displayln (hash-ref (replay-property (integers -48 48) (lambda (offset) (<= 0 (clock-hour offset) 23)) "AAEAAAAACgEAAAD/") 'verdict))`.

Run `racket clock.rkt`. The result is `fail` with `remainder` and `pass`
after restoring `modulo`. To save a recording in code, catch
`exn:fail:property?` and read `exn:fail:property-blob`. Keep the same
generator and draw order for replay. Restore the full check to exercise
all 64 offsets again.
