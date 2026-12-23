# More examples

## Structural collections and binary trees

Both Rust frontends provide native `TestCase` methods for grouping choices
with `span`, retrying with `filtered`, retaining distinct draws with
`unique` and picking positions without replacement with `select_map`.
A three-miss filter interrupts generation before the property receives
the value. A required duplicate retry remains on the replay tape.

```rust
use hegel::{Hegel, Settings};
Hegel::new(|tc| {
    let leaves = tc.binary_tree(6, 12, || {
        let _value = tc.integer(-3, 2);
        1usize
    }, |left, right| left + right);
    assert!((1..=12).contains(&leaves));
}).settings(Settings::new().seed(Some(17)).test_cases(64)).run();
```

The two callbacks construct a leaf and combine two subtrees respectively.
Branches are visited left to right. A leaf overflow abandons the current
attempt. The runner halves the target for the next attempt and interrupts
after nine unsuccessful attempts. The maximum supported depth is 64.
The worker caps tree leaves at 4,096 and list sizes at 1,024. Tree
generation and replay are covered. General tree shrinking remains open.

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    target/debug/check | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
done
```

The first run fails with `[3,7,3,3]`. The readings sum to exactly 13.
With the shared limit each of three readings can reach at most 3.
This time `[3,2,1,1]` passes. Set `shrink` to `false` explicitly to
keep the first failure unchanged.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  target/debug/check | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  target/debug/check | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
```

The runner starts from `[3,1,10,4]`. It tries `[0]`, keeps `[1,1]`,
then tries `[1,0]`. The last attempt passes. The smallest failure is
one reading of one.

Change the seed to `275` and replace `awk` and `head` with
`sed -n '7,12p'` to see the first six shrink attempts. From
`[3,7,3,3]`, the runner keeps `[1,7]`. The packet `[1,0]` passes.
It tries seven twice as a count, but neither attempt supplies any
readings. Both stop with `interrupted`. Lowering the reading to one
gives the same smallest failure, `[1,1]`. A failing packet whose first
reading is zero still falls outside this search.

## How much can the third reading use?

Replay a saved count of three followed by the readings 5, 9 and 28.
The shared limit is 84. Divide it by three to get **28 per reading**.
The count on the recording determines how much space replay needs.
The limit determines whether each recorded value is legal.

From this directory, run the worker and paste this line into its input.
Press Ctrl-D when finished.

```sh
cargo run --locked --bin check
```

```json
{"op":"replay","program":{"kind":"counted","lo":0,"hi":84,"sized":true,"fail_at":3},"blob":"AXicY2EAAi5GIMEMoVghFCeEkgEABGMAXg=="}
```

| Change | What to look for |
| --- | --- |
| Original request | `draws` is `[3, 5, 9, 28]`. The count reaches three, so the verdict is `fail`. |
| Raise `fail_at` to 4 | The same recording passes. All four choices stay the same. |
| Lower `hi` to 83 | Replay rejects the last reading. Each reading can now reach only 27. |

Both Rust frontends accept a replay maximum that fits the host's
`usize` and the worker's unsigned 64-bit input field. They check that
the recording contains enough choices before allocating the suffix.
The generation limit remains 65.
