# More examples

## Unused text on replay

V1 text declares a count of 32-bit words. The decoder rejects a
truncated suffix and retains complete non-scalar records as opaque
data. The [native regression](mixed_test.go) checks that a failure
before the text draw reproduces, while consuming the non-scalar
choice prevents reproduction. It covers both surrogate endpoints,
0x110000 and 0xffffffff.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  /tmp/go-worker | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.
