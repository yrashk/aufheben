# More examples

## Which draws change the next value?

Use `weighted-booleans` to choose the probability of true. Run this
example beside `hegel.rkt` and try changing the weight from zero to one.

```racket
#lang racket/base
(require "hegel.rkt")
(define pair (tuple (weighted-booleans 0) (booleans)))
(define-values (calls result) (run pair 2 11))
(for ([call calls]) (displayln (car (hash-ref call 'draws))))
```

The first column is always false at weight zero. The second is a fair
draw. In the first ten cases, the forced first field takes no random
word. From case eleven the engine can copy earlier choices. Both fields
belong to the same Boolean generator family, so their positions matter
even when the first value is forced. At weight zero the last row here
is `(#f #t)`.

## Which readings count toward the total?

Replay a packet that starts with the number of readings. Ask whether
the readings add up to exactly seven.

```racket
#lang racket/base
(require "hegel.rkt" "blob.rkt")
(define saved (failure-blob '(2 3 4 8)))
(define rule (counted-sum 8 #:sized? #t #:fail-at 7 #:fail-through 7))
(define event (replay rule saved))
(displayln (hash-ref event 'draws))
(displayln (hash-ref event 'verdict))
```

The output is `(2 3 4)` followed by `fail`. The first number asks for
two readings. Only 3 and 4 enter the sum. The spare 8 stays unread.
Change both thresholds to 8 to get `pass` on the same packet.

## Keep the first failing total

Try one basket with a limit of ten per item, then share the ten
across the basket. Disable shrinking to keep the original prices.

```racket
#lang racket/base
(require "hegel.rkt")
(for ([shared? '(#f #t)])
  (define rule (counted-sum 10 #:fail-at 13 #:sized? shared? #:shrink? #f))
  (define-values (events result) (run rule 275 1))
  (displayln result))
```

The first result contains `(3 7 3 3)`. The three prices sum to 13,
so the rule fails. The shared basket passes because its total cannot
exceed ten.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```racket
#lang racket/base
(require "hegel.rkt")
(define rule (counted-sum 10 #:fail-at 1 #:shrink? #t))
(define-values (events result) (run rule 38 1))
(displayln (hash-ref result 'draws))
```

The result is `(1 1)`. One item costs one. Removing it
or changing its price to zero makes the check pass.

## Lower the first price

Run the [free sample check](#keep-one-price) again, changing seed
`38` to `275`. The prices are now 7, 3 and 3. The first reduction
leaves a single item priced at seven, recorded as `(1 7)`.
Changing the price to zero would make the basket free. The smallest
price that still breaks the rule is one.

## Shrink to an empty basket

Suppose a refund should have a negative total. Seed 275 gives three
prices, 7, 3 and 3. Even the empty basket breaks this rule because
its total is zero.

```racket
#lang racket/base
(require "hegel.rkt")
(define rule (counted-sum 10 #:fail-at 0 #:shrink? #t))
(define-values (events result) (run rule 275 1))
(displayln (hash-ref result 'draws))
```

The result is `(0)`, a zero count with no prices.

## Use the engine

The public functions live in hegel.rkt. random.rkt implements SplitMix64,
xoshiro256++, case substreams, Dirichlet sampling, boundary pools and a
piecewise integer distribution. engine.rkt handles draws and span mutation.
shrink.rkt implements the relevant shrink passes, including deletion,
integer minimization, redistribution, partial replays and random continuation.
blob.rkt supports raw and zlib-compressed integer, Boolean, float, byte and Unicode choices.

## Floating-point generation

Choose width 32 or 64. Bounds are inclusive by default. Set `lo_open`
or `hi_open` to move one representable step inward at that width.
Try this from the package directory.

```sh
echo '{"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":1.401298464324817e-45},"seed":42,"budget":1}' | racket worker.rkt
```

Only the smallest positive binary32 number fits. Both zero signs are
excluded. Look for `36a0000000000000` in the callback, the binary64
encoding of that number.

## Will saving the same readings produce the same bytes?

The recording begins with a count, followed by that many readings.
Here the first and last readings match, but the writer has to look
back 8,171 bytes to find the first one.

Save this beside [blob.rkt](../blob.rkt) and run it with Racket.

```racket
#lang racket/base
(require racket/list "blob.rkt")

(define readings
  (append '(65600) (make-list 14 1) (make-list 1008 128) '(65600)))
(define tape (cons (length readings) readings))
(define saved (failure-blob tape))
(displayln (list (length readings) (string-length saved)))
(displayln (equal? (blob-choices saved) tape))
(displayln (equal? (failure-blob (blob-choices saved)) saved))
```

Expect `(1024 88)` followed by two true values. The first check
recovers all the integers. The second checks the exact recording
after saving it again. The [native properties](../properties.rkt)
also compare the full string against the pinned writer.
