# More examples

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
_build/default/check.exe <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, pass `~shrink_counted:false` to `run_hegel_test`.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

## Why does changing the maximum break replay?

Try the recording `AXicY2YAAi5GIMEEoRghlCIAAlUASQ==`. It holds a count
of two followed by the values 1 and 33. Replay can use a maximum above
the generation limit because the recording already supplies the count.

In the callback, `draw tc (Generators.counted ~maximum:66 ~sized:true ())`
returns `[1; 33]`. The [replay example](../native.ml) catches
`Did_not_reproduce` when the last choice no longer fits.

Lower the maximum to 65 and the two elements can each use at most
`floor(65 / 2) = 32`. Replay rejects 33. It never rounds the value down.

## Can a long recording round-trip unchanged?

The [native example](../native.ml) replays 1,024 readings. Both the first
and last are 65,600. Use `draw tc (Generators.counted ~maximum:65600 ~sized:false ())`
to allow each reading to reach the maximum independently.

The uncompressed recording occupies exactly 8,192 bytes. The writer
can refer back 8,171 bytes to the first reading. The test checks
every value and then compares the new recording byte for byte with
the original. Larger recordings use a fallback compressor and may
differ in their encoded bytes.
