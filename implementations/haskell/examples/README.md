# More examples

## Can different recordings contain the same choice?

The integer below contains two copies of a ten-byte pattern, 1,004
bytes apart. One extra high bit makes the recording body 1,025 bytes.
Save this as `Compare.hs` and run `cabal exec -- runghc -package=zizek Compare.hs`
after building the package.

```haskell
import Data.Bits (bit, shiftL)
import qualified Hegel.Runner as R

main :: IO ()
main = do
  let prefix = 0x01000100010001000100
      x = prefix + shiftL prefix (8 * 1004) + bit 8112
      saved = R.consumedBlob [R.IntNode x x x]
  print saved
```

Expect `"AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER"`.
Earlier versions returned `"AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER"`.
Both decode to the same integer. A test that compared the number alone
would miss the change in saved bytes. The [native regression](../test/Spec.hs)
also repeats a pattern 4,050 bytes away.

## Unused text on replay

V1 text consists of length-prefixed 32-bit words. The decoder requires
every declared word even when an earlier draw fails. A non-scalar
record stays opaque until consumed, at which point a text draw reports
replay overrun. The [tests](../test/Spec.hs) exercise surrogate endpoints,
0x110000, 0xffffffff and a missing byte.

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
"$(cabal list-bin exe:check)" <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, set `H.phases = Just [H.Generate]`.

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

In the property, `H.forAll (G.counted 66 True)` returns `[1,33]`.
The [replay example](../test/Spec.hs) uses `R.replayBlob` and checks for
`H.Diverged` when the last choice no longer fits.

Lower the maximum to 65 and the two elements can each use at most
`floor(65 / 2) = 32`. Replay rejects 33. It never rounds the value down.
