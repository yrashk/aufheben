-- Raw choices use IEEE binary64 even for a binary32 public draw.
module Hegel.Floats (floating) where

import Control.Exception (throwIO)
import Control.Monad.IO.Class (liftIO)
import Data.Bits
import Data.List (nubBy, findIndex)
import Data.Maybe (fromMaybe)
import GHC.Float (double2Float, float2Double, castDoubleToWord64, castWord64ToDouble,
                  castFloatToWord32, castWord32ToFloat)
import Hegel.Internal
import Hegel.Stream qualified as S
import Hegel.Tape (Value(..))

bits :: Double -> Integer
bits = toInteger . castDoubleToWord64

real :: Integer -> Double
real = castWord64ToDouble . fromInteger

mask :: Integer
mask = bit 52 - 1

power :: Int -> Double
power = encodeFloat 1

largest64 :: Double
largest64 = real 0x7fefffffffffffff

finite :: Double -> Bool
finite x = not (isInfinite x || isNaN x)

positive :: Double -> Double -> Double
positive a b
  | not (finite a) = a
  | whole <= b = whole
  | otherwise = real (trim (bits b))
  where
    whole = fromInteger (ceiling a)
    trim n | n .&. mask /= 0 && next >= bits a = trim next
           | otherwise = n
      where next = n .&. (n-1)

toss :: S.Random Bool
toss = (\x -> testBit x 63) <$> S.word

-- Try both signs before abandoning a magnitude strategy.
signed :: Double -> Double -> Double -> (Double -> Double -> S.Random (Maybe Double)) -> S.Random (Maybe Double)
signed low high snm magnitude = do
  sign <- toss
  x <- attempt sign
  maybe (attempt (not sign)) (pure . Just) x
  where
    attempt negative = do
      let l = max snm (if negative then -high else low)
          h = min largest64 (if negative then -low else high)
      if l > h then pure Nothing else fmap (if negative then negate else id) <$> magnitude l h

floating :: Int -> Maybe Double -> Maybe Double -> Bool -> Bool -> Bool -> Bool -> Gen Double
floating width lower upper excludeLow excludeHigh nanOK infinityOK
  | width /= 32 && width /= 64 || invalid a || invalid b ||
    lo > hi || (bits lo == 0 && isNegativeZero hi) ||
    (excludeLow && a == inf) || (excludeHigh && b == -inf) ||
    (not allowInf && (lo == inf || hi == -inf)) =
      Gen (liftIO (throwIO (Invalid "invalid floating-point bounds")))
  | otherwise = grouped "float" $ project <$> choose center center draw validate
  where
    small = width == 32
    (e,m,largest) = if small then (127,23,decode 0x7f7fffff) else (1023,52,largest64)
    normal = power (1-e)
    tiny = power (1-e-m)
    inf = 1/0
    a = fromMaybe (-inf) lower
    b = fromMaybe inf upper
    allowNan = nanOK && lower == Nothing && upper == Nothing
    allowInf = infinityOK && (lower == Nothing || upper == Nothing)
    narrow = float2Double . double2Float
    invalid x = isNaN x || (small && narrow x /= x)
    encode = if small then toInteger . castFloatToWord32 . double2Float else bits
    decode = if small then float2Double . castWord32ToFloat . fromInteger else real
    next x | x == 0 = tiny
           | otherwise = decode (encode x + if x < 0 then -1 else 1)
    successor x | not small && isNegativeZero x = 0
                | otherwise = next x
    lo | excludeLow = next a
       | not (allowNan || allowInf) && a == -inf = -largest
       | otherwise = a
    hi | excludeHigh = -next (-b)
       | not (allowNan || allowInf) && b == inf = largest
       | otherwise = b
    snm = if lo < normal && hi > -normal then tiny else normal
    simplest | lo > 0 = positive (max lo snm) hi
             | hi < 0 = -positive (max (-hi) snm) (-lo)
             | hi == 0 = hi
             | otherwise = 0
    center = IEEE (castDoubleToWord64 simplest)
    valid x | isNaN x = allowNan
            | isInfinite x && not allowInf = False
            | x < lo || x > hi = False
            | isNegativeZero x = bits lo /= 0
            | x == 0 = not (isNegativeZero hi)
            | otherwise = abs x >= snm
    validate (IEEE w) | valid (castWord64ToDouble w) = Just (FloatNode lo hi snm allowNan allowInf w)
    validate _ = Nothing
    project (IEEE w)
      | not small || not (finite x) = x
      | finite (narrow x) = narrow x
      | otherwise = narrow (l + (h-l)*(fromInteger (bits x .&. mask)/fromInteger mask))
      where x = castWord64ToDouble w
            l = max lo (-largest)
            h = min hi largest
    project _ = error "expected float choice"
    draw stream = S.runDraw (IEEE . castDoubleToWord64 <$> sample (S.floatWeights stream)) stream

    pick xs = case nubBy (\x y -> bits x == bits y) (filter valid xs) of
      [] -> pure Nothing
      ys -> Just <$> S.pick ys
    magnitude = signed lo hi snm
    band start end = magnitude $ \l h -> do
      let u = bits (max l start)
          v = bits (min h end)
      if u > v then pure Nothing else do
        base <- (\k -> shiftL k 52) <$> S.between (shiftR u 52) (shiftR v 52)
        Just . real <$> S.between (max base u) (min (base+mask) v)
    integer half = magnitude $ \l h -> do
      let delta = if half then 0.5 else 0
          u = max (if half then 0 else 1) (ceiling (l-delta))
          v = min (if half then bit m-1 else bit (m+1)) (floor (h-delta))
      if u > v then pure Nothing else do
        k <- (S.width u+) <$> S.index (S.width v-S.width u+1)
        n <- S.between (max u (shiftR (bit k) 1)) (min v (bit k-1))
        pure (Just (fromInteger n+delta))
    edge nearOne = magnitude $ \l h -> do
      let u = encode l
          v = encode (min h largest)
      if nearOne then do
        k <- S.index m
        swap <- toss
        let one = encode 1
            d = bit (m-1-k)
            sides = [(one,one+d-1),(one-2*d+1,one-1)]
        case [(max u x,min v y) | (x,y) <- (if swap then reverse sides else sides), max u x <= min v y] of
          [] -> pure Nothing
          (x,y):_ -> Just . decode <$> S.between x y
      else do
        let first = max 1 (shiftR (u+bit m-1) m)
            lastExp = shiftR v m
        if first > lastExp then pure Nothing else do
          x <- (\k -> shiftL k m) <$> S.between first lastExp
          adjust <- toss
          pure (Just (decode (if adjust && x>u then x-1 else x)))
    oddDenominator = (\x -> 2*x+1) <$> S.between 1 500
    fraction = do
      decimal <- toss
      q <- if decimal then (\k -> 10^(1+k)) <$> S.index 8 else oddDenominator
      n <- S.between 1 (if decimal then 100*q else 300)
      negative <- toss
      let p = if mod n (if decimal then 5 else q) == 0 then n+1 else n
          x = fromInteger (if negative then -p else p) / fromInteger q
      if valid x then pure (Just x) else if valid (-x) then pure (Just (-x))
      else if not (finite (hi-lo)) then pure Nothing else do
        d <- oddDenominator
        i <- S.between 1 (d-1)
        pure (Just (lo+(hi-lo)*(fromInteger i/fromInteger d)))
    previous x = real (bits x-1)
    category = \case
      0 -> pick [lo,hi,successor lo,lo+1,hi-1,-successor (-hi)]
      1 -> band normal (previous 0.1)
      2 -> band tiny (normal-tiny)
      3 -> edge True
      4 -> integer False
      5 -> integer True
      6 -> band (power e) largest
      7 -> let k = (1+e) `div` 2 in band (power (k-1)) (previous (power (k+1)))
      8 -> let k = (1-e) `div` 2 in band (power (k-2)) (previous (power (k+1)))
      9 | allowNan -> do
        negative <- toss
        quiet <- toss
        payload <- if quiet then pure (bit 51) else S.between 1 mask
        pure (Just (real ((if negative then bit 63 else 0) .|. 0x7ff0000000000000 .|. payload)))
      10 -> pick [inf,-inf]
      11 -> pick [largest,-largest]
      12 -> pick [power (m+1),-power (m+1)]
      13 -> pick [0,-0.0]
      14 -> edge False
      15 -> fraction
      _ -> pure Nothing
    sample weights = do
      u <- S.unit
      candidate <- maybe (pure Nothing) category (findIndex (>u) (scanl1 (+) weights))
      case candidate of
        Just x | valid x -> pure x
        _ -> do
          useBand <- toss
          fallback <- if useBand then band snm largest64 else pure Nothing
          case fallback of
            Just y -> pure y
            Nothing -> do
              t <- S.unit
              let x = max lo (-largest64)*(1-t) + min hi largest64*t
              pure (if valid x then x else simplest)
