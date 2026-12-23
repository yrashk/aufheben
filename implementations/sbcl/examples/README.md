# More examples

## Replay a shorter shopping list

The recording below holds prices 2, 3 and 7. Ask for only two prices.
Their sum is 5, so the assertion fails exactly at its boundary.

```sh
echo '{"op":"replay","program":{"kind":"list","lo":0,"hi":7,"minimum":2,"maximum":2,"fail_at":5},"blob":"AAMAAAAACgEAAAACAAoBAAAAAwAKAQAAAAc="}' | ./worker.sh
```

Expect `"draws":[[2,3]]` and the shorter recording
`AAIAAAAACgEAAAACAAoBAAAAAw==`. Set both lengths to 1. The sum is now 2
and the property passes. The [regression test](../prefix-tests.lisp)
checks every length from three down to zero. A fresh search still needs
a reducer for that shape. Replay reads saved choices directly.

## When does a stop become a required item?

Imagine a bank statement with two entries, a $3 debit and a $5 deposit.
The recording asks to stop before each entry. The minimum number of
entries decides which stops the reader can honor.

| Minimum | Before −3 | Before +5 | Balance | Balance below zero? |
| ---: | --- | --- | ---: | --- |
| 1 | Keep going | Stop | −3 | Yes |
| 2 | Keep going | Keep going | +2 | No |

Check the claim that the balance stays negative. Run both minimums
against the same recording.

```sh
for minimum in 1 2; do
  printf '%s\n' '{"op":"replay","blob":"AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==","program":{"kind":"list","lo":-5,"hi":5,"minimum":'"$minimum"',"maximum":3,"fail_at":0}}'
done | ./worker.sh
```

The first response passes with `[-3]`. The second fails with `[-3, 5]`.
Find the Boolean just before `5` in the second response. Its
`was_forced` flag tells you why the reader kept going.

## Which prices belong to the receipt?

A cashier reads two prices from a tape containing `[2, 3, 4, 8]`.
The two return values from `draw-counted` keep the quantity separate
from the vector of prices. Try this callback with the saved tape.

```lisp
(flet ((over-budget ()
         (multiple-value-bind (n prices) (draw-counted 8 :sized t)
           (declare (ignore n))
           (when (>= (reduce #'+ prices :initial-value 0) 7) (fail)))))
  (replay #'over-budget "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="))
```

The two prices total seven. The spare 8 stays unread. An empty receipt
has a total of zero thanks to `:initial-value`.

## Keep the first failing total

Can three prices add up to 13 if each price is at most ten? Run
one case with shrinking disabled, then share the ten across the basket.

```lisp
(flet ((basket (shared)
         (check (lambda ()
                  (multiple-value-bind (n prices) (draw-counted 10 :sized shared)
                    (declare (ignore n))
                    (when (>= (reduce #'+ prices :initial-value 0) 13) (fail))))
                :seed 275 :test-cases 1 :shrink nil)))
  (values (failure-values (basket nil)) (basket t)))
```

You get `(3 7 3 3)` and `:pass`. The leading 3 counts the prices.
Only 7, 3 and 3 contribute to the total. Sharing the ten caps each
price at three, so the second run passes.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```lisp
(let ((result (check (lambda ()
                       (let ((prices (nth-value 1 (draw-counted 10))))
                         (when (plusp (reduce #'+ prices :initial-value 0)) (fail))))
                     :seed 38 :test-cases 1 :shrink t)))
  (failure-values result))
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

```lisp
(let ((result (check (lambda ()
                       (when (>= (reduce #'+ (nth-value 1 (draw-counted 10)) :initial-value 0) 0)
                         (fail)))
                     :seed 275 :test-cases 1 :shrink t)))
  (failure-values result))
```

The result is `(0)`, a zero count with no prices.
