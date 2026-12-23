module Hegel.Stream (Root, Stream, Random, word, unit, runDraw, index, pick, root, copyPair, child, branch, uniform64, between, floatWeights, coin, continuation, integer, width) where

import Control.Monad.State.Strict (State, runState, state)
import Data.Bits
import Data.List (nub, sort, foldl')
import Data.Word
import Prelude hiding (foldl')

foreign import ccall unsafe "math.h log2" log2 :: Double -> Double

data Root = Root !Word64 !Word64 !Word64 !Word64
data Stream = Stream !Root !Double !Double !Double [Double]
type Random = State Root

root :: Word64 -> Root
root seed = Root (mix 1) (mix 2) (mix 3) (mix 4)
  where
    mix i = z `xor` (z `shiftR` 31)
      where
        x = seed + i * 0x9e3779b97f4a7c15
        y = xor x (shiftR x 30) * 0xbf58476d1ce4e5b9
        z = xor y (shiftR y 27) * 0x94d049bb133111eb

word :: Random Word64
word = state $ \(Root a b c d) ->
  let e = xor c a
      f = xor d b
  in (rotateL (a+d) 23 + a, Root (xor a f) (xor b e) (xor e (shiftL b 17)) (rotateL f 45))

unit :: Random Double
unit = (\x -> fromIntegral (shiftR x 11) / 9007199254740992) <$> word

gamma :: Double -> Random Double
gamma k | k < 1 = (*) <$> gamma (k+1) <*> ((** (1/k)) <$> unit)
gamma k = do
  a <- unit
  b <- unit
  let d = k - 1/3
      x = sqrt (-2 * log (1-a)) * cos (2*pi*b)
      t = 1 + 1/sqrt (9*d)*x
      v = t*t*t
  if t <= 0 then gamma k else do
    u <- unit
    if u < 1-0.0331*x*x*x*x || u == 0 || log u < 0.5*x*x + d*(1-v+log v)
      then pure (d*v) else gamma k

-- Allocate every mixture before the first draw, including the float mixture.
child :: Root -> (Stream, Root)
child parent = (Stream s (a/total) (b/total) (c/total) fs, next)
  where
    (start,next) = runState (Root <$> word <*> word <*> word <*> word) parent
    ((a,b,c,total,fs),s) = runState weights start
    weights = do
      x <- gamma 0.08
      y <- gamma 0.8
      z <- gamma 0.12
      w <- gamma 2.2
      xs <- mapM gamma (replicate 9 0.25 ++ replicate 5 0.125 ++ [0.25,0.25,4])
      pure (x,y,z,x+y+z+w,map (/sum xs) xs)

-- Nested cases inherit their parent's mixtures, but have independent entropy.
branch :: Stream -> (Stream, Stream)
branch (Stream s a b c fs) = (Stream start a b c fs, Stream next a b c fs)
  where (start,next) = runState (Root <$> word <*> word <*> word <*> word) s

floatWeights :: Stream -> [Double]
floatWeights (Stream _ _ _ _ fs) = fs

-- The tree target and floating-point bands use one word and a possible carry.
uniform64 :: Int -> Stream -> (Integer,Stream)
uniform64 n = runDraw (between 0 (toInteger n - 1))

between :: Integer -> Integer -> Random Integer
between lo hi = do
  let n = hi-lo+1
      draw = ((n*) . toInteger) <$> word
  x <- draw
  y <- if mod x (bit 64) > bit 64 - n then (+x) . flip shiftR 64 <$> draw else pure x
  pure (lo + shiftR y 64)

coin :: Double -> Stream -> (Bool,Stream)
coin p (Stream s a b c fs) = (toInteger x < truncate (p*18446744073709551616), Stream t a b c fs)
  where (x,t) = runState word s

special, diffuse :: [Integer]
special = sort $ nub $ [-8..8] ++
  concat [[x,x-1,-x,1-x] | i <- [4..13], let x = bit i] ++
  concat [[-x,x-1] | i <- [15,31,63], let x = bit i]
diffuse = sort $ nub [s*(x+d) | x <- landmarks, d <- [-1..1], s <- [-1,1]]
  where landmarks = map bit [16..65] ++ map (10^) [5..19::Int] ++
          [product [1..n] | n <- [9..20]] ++ [510510,6469693230,304250263527210,32589158477190044730]

runDraw :: Random a -> Stream -> (a,Stream)
runDraw action (Stream s a b c fs) = (x,Stream t a b c fs)
  where (x,t) = runState action s

pick :: [a] -> Random a
pick xs = (xs !!) <$> index (length xs)

index :: Int -> Random Int
index count = do
  let n = fromIntegral count
      product32 = ((n*) . flip shiftR 32) <$> word
  x <- product32
  y <- if x .&. 0xffffffff > 0x100000000 - n then (+x) . flip shiftR 32 <$> product32 else pure x
  pure (fromIntegral (shiftR y 32))

-- Collection markers consume the low byte, unlike ordinary Boolean draws.
continuation :: Double -> Stream -> (Bool,Stream)
continuation p (Stream s a b c fs) = (x .&. 255 >= cutoff, Stream t a b c fs)
  where (x,t) = runState word s
        cutoff = max 1 (min 255 (truncate (256*(1-p))))

copyPair :: Eq a => [[(Int,Int)]] -> [(a,b)] -> Root -> (Maybe [b], Root)
copyPair groups xs = runState $ do
  group <- pick groups
  i <- pick group
  j <- pick (filter (/= i) group)
  let (a,b) = min i j
      (c,d) = max i j
      values = map snd xs
      slice l h = take (h-l) (drop l values)
  -- Incompatible spans spend an attempt but no direction word.
  if a == b || c == d || fst (xs !! a) /= fst (xs !! c) then pure Nothing
  else if d <= b then pure (Just (take c values ++ drop a values))
  else do
    first <- (>= bit 63) <$> word
    let src = if first then slice a b else slice c d
    pure (Just (take a values ++ src ++ slice b c ++ src ++ drop d values))

edge, beta, alpha, right :: Double
edge = 0.4544300216602538
beta = 0.09113995667949251
alpha = 1.5128493557095921
right = 0.6996197804195076

cdf :: Double -> Double
cdf x | abs x <= 256 = edge + beta*((x+256)/512)
      | x < 0 = alpha*(0.5-0.5*r)
      | otherwise = edge+beta+alpha*(0.5+0.5*r-right)
  where z = log2 (1+abs x)/13
        r = z / sqrt (2+z*z)

sample :: Double -> Double -> Random Integer
sample a b = do
  u <- (\v -> a+v*(b-a)) <$> unit
  let p = if u <= edge then u/alpha else right+(u-edge-beta)/alpha
      y = 13*((2*p-1)/sqrt (2*p*(1-p)))
      nearest v = let (n,f) = properFraction v
                  in if abs f < 0.5 then n else n + truncate (signum f)
  pure $ if u > edge && u < edge+beta then nearest (-256+512*((u-edge)/beta))
         else nearest (expm1 (abs y * log 2)) * if y < 0 then -1 else 1

width :: Integer -> Int
width x | x < 0 = width (complement x)
        | x == 0 = 0
        | x > 0xffff = 16 + width (shiftR x 16)
        | otherwise = 1 + width (shiftR x 1)

uniform :: Integer -> Random Integer
uniform n = do
  let draw = do
        lo <- toInteger <$> word
        hi <- toInteger <$> word
        pure ((lo + shiftL hi 64)*n)
  x <- draw
  y <- if mod x (bit 128) > bit 128 - n then (+x) . flip shiftR 128 <$> draw else pure x
  pure (shiftR y 128)

bytes :: Integer -> Random Integer
bytes room = do
  let bits = width room
      draw i = (\x -> shiftL (toInteger (shiftR x 32 .&. 255)) i) <$> word
  x <- sum <$> mapM draw [0,8..bits-1]
  let v = x .&. (bit bits - 1)
  if v <= room then pure v else bytes room

large :: Integer -> Integer -> Random Integer
large lo hi = do
  let center = min hi (max lo 0)
      l = center-lo
      r = hi-center
      extent = max l r
  v <- sample (cdf (-0.5)) (cdf (min 1.7976931348623157e308 (fromInteger extent)+0.5))
  let bits = min (width extent) (width v)
      base = bit (bits-1)
  n <- if bits == 0 then pure 0 else (base+) <$> bytes (min (base-1) (extent-base))
  neg <- if n > l then pure False else if n > r then pure True else (>= bit 63) <$> word
  pure (if neg then center-n else center+n)

integer :: Integer -> Integer -> Stream -> (Integer,Stream)
integer lo hi stream | lo == hi = (lo,stream)
integer lo hi (Stream s a b c fs) = (value,Stream t a b c fs)
  where
    (value,t) = runState draw s
    within x = lo <= x && x <= hi
    big = max (width lo) (width hi) > 127
    size = hi-lo
    small = filter within special
    extra = filter within diffuse
    pool u
      | not big && size < 256 =
          let xs = sort (nub ([lo,hi] ++ small ++ extra))
          in if u < min 0.5 (0.01*fromIntegral (length xs)) then xs else []
      | u < a = nub [lo,hi,lo+1,hi-1]
      | u < a+b && not (null small) = small
      | u < a+b+c && big = sort [x | i <- [1..min 128 (width size)], sign <- [-1,1],
                                     let x = sign * bit i, within x]
      | u < a+b+c = extra
      | otherwise = []
    draw = do
      u <- unit
      let lower = cdf (fromInteger lo - 0.5)
          upper = cdf (fromInteger hi + 0.5)
      case pool u of
        [] | big -> large lo hi
           | upper-lower < 1e-13 -> (lo+) <$> uniform (size+1)
           | otherwise -> min hi . max lo <$> sample lower upper
        xs -> pick xs

-- SunPro positive-tail reduction. The platform expm1 can differ by one
-- ulp, which becomes several integers near the end of the i64 range.
-- See LICENSE.expm1.
expm1 :: Double -> Double
expm1 v
  | k > 56 = (x-e+1)*scale-1
  | k < 20 = (x-e+(1-1/scale))*scale
  | otherwise = (x-(e+1/scale)+1)*scale
  where
    k = round (v*1.4426950408889634) :: Int
    hi = v - fromIntegral k*0.6931471803691238
    lo = fromIntegral k*1.9082149292705877e-10
    x = hi-lo
    c = hi-x-lo
    h = 0.5*x*x
    poly = foldl' (\y a -> a+h*y) 0
      [-2.0109921818362437e-7,4.008217827329362e-6,-7.936507578674879e-5,
       0.0015873015872548146,-0.03333333333333313,1.0]
    t = 3-poly*0.5*x
    e = x*(h*((poly-t)/(6-x*t))-c)-c-h
    scale = encodeFloat 1 k
