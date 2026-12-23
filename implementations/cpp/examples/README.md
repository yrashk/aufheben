# More examples

## Dependent integers

After ten valid cases the engine tries up to five mutations per fresh
success. It draws the proposals one at a time so each case consumes its
own stream before another proposal is chosen. It skips previously
executed tapes and repairs incompatible dependent values. Replay stays
strict. The current mutation group covers primitive integer draws.
The comparison covers passing programs with two draws followed by a
third bounded by the first two. Multi-choice shrinking is still open.

### A narrow interval above 2¹³⁰

Both C++ frontends keep the endpoints and the third draw in GMP integers
when the original bounds exceed machine precision. This [native
test](../test_dependent.h) checks how a copy changes the third interval.

```cpp
namespace gs = hegel::generators;
const mpz_class base = mpz_class(1) << 130;
auto endpoints = gs::big_integers(base, base + 127);
hegel::test([&](hegel::TestCase& tc) {
    mpz_class a = tc.draw(endpoints);
    mpz_class b = tc.draw(endpoints);
    mpz_class c = tc.draw(gs::big_integers(std::min(a,b), std::max(a,b)));
    assert(std::min(a,b) <= c && c <= std::max(a,b));
}, {.test_cases=12, .seed=0});
```

Subtracting `base` from each draw, case ten gives `[66, 14, 52]`.
Copying 14 onto the first endpoint leaves 14 as the only valid third
value. The next two cases give `[14, 14, 14]` and `[66, 66, 66]`.

## Unused text on replay

Both C++ frontends decode V1 text as length-prefixed 32-bit words.
A complete record can remain unused even when its contents would
fail a text draw. The [native regression](../test.cpp) checks both
surrogate endpoints, 0x110000 and 0xffffffff. Removing one byte
invalidates the entire tape.

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    build/check | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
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
  build/check | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  build/check | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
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

## Why does changing the maximum break replay?

Try the recording `AXicY2YAAi5GIMEEoRghlCIAAlUASQ==`. It holds a count
of two followed by the values 1 and 33. Replay can use a maximum above
the generation limit because the recording already supplies the count.

Inside the replay callback, `auto xs = tc.draw_counted(66, true);` returns
`{1, 33}`. See the [complete callback](../test_counted.h).

Lower the maximum to 65 and the two elements can each use at most
`floor(65 / 2) = 32`. Replay rejects 33. It never rounds the value down.
