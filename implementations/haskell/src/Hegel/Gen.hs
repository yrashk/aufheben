{-# LANGUAGE FunctionalDependencies #-}
module Hegel.Gen
  ( Gen, Build(..), HasMin(..), HasMax(..), IntegralBuilder, integral, int, int8, int16,
    int32, int64, word, word8, word16, word32, word64, integer, BoolBuilder, bool, weighted,
    grouped, dependentInteger, list, uniqueList, set, sampledFrom, oneOf, constant ) where

import Control.Exception (throwIO)
import Control.Monad.IO.Class
import Data.Int
import Data.Maybe
import Data.Set qualified as Set
import Data.Word
import Hegel.Internal
import Hegel.Stream qualified as S
import Hegel.Tape
import Prelude hiding (min,max)
import Prelude qualified as P

class Build b a | b -> a where build :: b -> Gen a
class HasMin b a | b -> a where min :: a -> b -> b
class HasMax b a | b -> a where max :: a -> b -> b

data IntegralBuilder a = Bounds (Maybe a) (Maybe a)
integral :: IntegralBuilder a
integral = Bounds Nothing Nothing
instance HasMin (IntegralBuilder a) a where min x (Bounds _ h) = Bounds (Just x) h
instance HasMax (IntegralBuilder a) a where max y (Bounds l _) = Bounds l (Just y)
instance (Bounded a, Integral a) => Build (IntegralBuilder a) a where
  build (Bounds l h) = fromInteger <$> integer (toInteger (fromMaybe minBound l)) (toInteger (fromMaybe maxBound h))
int :: IntegralBuilder Int
int = integral
int8 :: IntegralBuilder Int8
int8 = integral
int16 :: IntegralBuilder Int16
int16 = integral
int32 :: IntegralBuilder Int32
int32 = integral
int64 :: IntegralBuilder Int64
int64 = integral
word :: IntegralBuilder Word
word = integral
word8 :: IntegralBuilder Word8
word8 = integral
word16 :: IntegralBuilder Word16
word16 = integral
word32 :: IntegralBuilder Word32
word32 = integral
word64 :: IntegralBuilder Word64
word64 = integral

integer :: Integer -> Integer -> Gen Integer
integer lo hi = grouped "integer" (rawInteger False lo hi)

dependentInteger :: Integer -> Integer -> Gen Integer
dependentInteger lo hi = grouped "integer" (rawInteger True lo hi)

rawInteger :: Bool -> Integer -> Integer -> Gen Integer
rawInteger dependent lo hi
  | lo > hi = Gen $ liftIO $ throwIO (Invalid "inverted integer bounds")
  | otherwise = grouped "int" $ extract <$> choose (Number center) (Number repair) draw validNode
  where
    center = P.max lo (P.min hi 0)
    repair | dependent = center
           | center < hi = center+1
           | center > lo = center-1
           | otherwise = center
    draw s = let (x,t) = S.integer lo hi s in (Number x,t)
    validNode (Number x) | lo <= x && x <= hi = Just (IntNode lo hi x)
    validNode _ = Nothing
    extract (Number x) = x
    extract _ = error "invalid integer choice"

newtype BoolBuilder = Probability Double
bool :: BoolBuilder
bool = Probability 0.5
weighted :: Double -> BoolBuilder -> BoolBuilder
weighted p _ = Probability p
instance Build BoolBuilder Bool where
  build (Probability p)
    | isNaN p || p < 0 || p > 1 = Gen $ liftIO $ throwIO (Invalid "invalid probability")
    | otherwise = grouped "boolean" $ grouped "bool" $
        (== Flag True) <$> choose (Flag (p == 1)) (Flag (p > 0)) draw validNode
    where
      forced = p == 0 || p == 1
      draw s | forced = (Flag (p == 1),s)
             | otherwise = let (x,t) = S.coin p s in (Flag x,t)
      validNode (Flag x) | not forced || x == (p == 1) = Just (BoolNode p x)
      validNode _ = Nothing

constant :: a -> Gen a
constant = grouped "constant" . pure

index :: [a] -> Gen a
index xs = (xs !!) . fromInteger <$> rawInteger False 0 (toInteger (length xs)-1)

sampledFrom :: [a] -> Gen a
sampledFrom = grouped "sample" . index

oneOf :: [Gen a] -> Gen a
oneOf xs = index xs >>= id

list :: Int -> Int -> Gen a -> Gen [a]
list = collection () (\() _ -> Just ())

-- Preserve draw order and consume every duplicate, even on a fixed-length tape.
uniqueList :: Ord a => Int -> Int -> Gen a -> Gen [a]
uniqueList = collection Set.empty insertNew
  where
    insertNew seen x
      | Set.member x seen = Nothing
      | otherwise = Just (Set.insert x seen)

set :: Ord a => Int -> Int -> Gen a -> Gen (Set.Set a)
set lo hi element = Set.fromList <$> uniqueList lo hi element

collection :: s -> (s -> a -> Maybe s) -> Int -> Int -> Gen a -> Gen [a]
collection initial insertNew lo hi element
  | lo < 0 || hi < lo = Gen $ liftIO $ throwIO (Invalid "invalid length bounds")
  | otherwise = go initial 0 0
  where
    gap = P.min (fromIntegral (P.max lo 5)) (fromIntegral (hi-lo)/2)
    p = 1 - 1/(2+gap)
    go seen i duplicates = do
      let exhausted = duplicates > P.max 3 (2*i)
      -- Below the minimum no stop choice is emitted on exhaustion.
      more <- if exhausted && i < lo then Gen $ liftIO $ throwIO Overrun
              else if lo == hi then pure (i < hi)
              else marker i (exhausted || i == hi)
      if not more then pure [] else do
        x <- element
        case insertNew seen x of
          Nothing -> go seen i (duplicates+1)
          Just next -> (x:) <$> go next (i+1) duplicates
    marker i stop = (== Flag True) <$> choose (Flag required) (Flag (not stop)) draw validNode
      where
        required = i < lo
        forced = required || stop
        draw s | forced = (Flag required,s)
               | otherwise = let (x,t) = S.continuation p s in (Flag x,t)
        validNode (Flag x) | not forced || x == required = Just (ContinuationNode p forced x)
        validNode _ = Nothing
