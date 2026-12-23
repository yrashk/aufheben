# Haskell

<!-- manual:1 -->

A byte stores two hexadecimal digits. Check that splitting the byte and putting the digits back together preserves its value.

## Set up

Install GHC 9.6 or newer, Cabal and the system zlib development package. Cabal resolves the Haskell dependencies. Start at the repository root.

```sh
cd implementations/haskell
cabal update
cabal build lib:zizek
```

## Write a property

Create `Digits.hs`.

```haskell
{-# LANGUAGE OverloadedStrings #-}
import Data.Function ((&))
import qualified Hegel as H
import qualified Hegel.Gen as G

main :: IO ()
main = do
  let opts = H.def { H.seed = Just (H.SeedFixed 19) }
  H.check_ opts $ do
    x <- H.forAll (G.word8 & G.min 0 & G.max 255 & G.build)
    let (high, low) = x `divMod` 16
    H.assert (high * 16 + low == x) "lost a digit"
  putStrLn "Digits passed"
```

The generator covers `Word8` values from 0 through 255. The quotient is the high digit and the remainder is the low digit. `H.assert` records a failure if recombination changes the byte.

## Run it

```sh
cabal exec -- runghc -package=zizek Digits.hs
```

Look for `Digits passed`.

## See it fail

Remove `+ low`. The byte 1 now comes back as 0. `H.check_` raises `PropertyFailed` with the message `lost a digit`. Restore the remainder.

## Try it yourself

Use `H.assume (odd x)` after the draw. Which low digits can still occur?

## Test a function

Create `Swap.hs`. Swapping the two digits twice should be an identity.

```haskell
{-# LANGUAGE OverloadedStrings #-}
import Data.Function ((&))
import Data.Word (Word8)
import qualified Hegel as H
import qualified Hegel.Gen as G

swap :: Word8 -> Word8
swap x = low * 16 + high
  where (high, low) = x `divMod` 16

main :: IO ()
main = do
  let opts = H.def { H.seed = Just (H.SeedFixed 19) }
  H.check_ opts $ do
    x <- H.forAll (G.word8 & G.min 0 & G.max 255 & G.build)
    H.assert (swap (swap x) == x) "swap lost information"
  putStrLn "Swap passed"
```

```sh
cabal exec -- runghc -package=zizek Swap.hs
```

`Swap passed` confirms the round trip for the generated sample. Drop `+ high` and swapping 1 twice produces 0.

## What could still pass?

Leaving the digits untouched also passes a double swap. Anchor the property with a known asymmetric case such as 12 becoming 21. Include 10 to decide what should happen to a leading zero.

## Repeat a failure

Rerun with `H.SeedFixed 19` and the same generators. `H.check_` throws on failure. Use `H.check` instead when you need the returned outcome and its optional `failureReplayToken`. Save that token for `H.replay` with the same property. There is no automatic failure database.
