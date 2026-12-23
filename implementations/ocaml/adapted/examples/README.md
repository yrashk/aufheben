# More examples

## Why does sharing the limit change the result?

Run the [meter example](../../examples/README.md#why-does-sharing-the-limit-change-the-result)
with `../_build/default/adapted/check.exe` from here. With shrinking disabled,
the first failing packet keeps all three readings, 7, 3 and 3.
Enable shrinking with a zero lower threshold to see the
[empty packet](../../examples/README.md#when-does-an-empty-packet-fail).
Try the [positive threshold](../../MAINTENANCE.md#why-keep-one-reading) to see why
the same reducer sometimes keeps one reading.

## Does the count belong in the total?

Use `../_build/default/adapted/check.exe` from this directory for the
[replay example](../../MAINTENANCE.md#does-the-count-belong-in-the-total).
The `counted-sum` check adds the two readings 3 and 4. Both the length
and the unused final choice stay outside the total.
