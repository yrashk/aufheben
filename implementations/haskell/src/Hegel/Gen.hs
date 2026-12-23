{-# LANGUAGE FunctionalDependencies #-}
module Hegel.Gen
  ( Gen, Build(..), HasMin(..), HasMax(..), IntegralBuilder, integral, int, int8, int16,
    int32, int64, word, word8, word16, word32, word64, integer, BoolBuilder, bool, weighted,
    binaryTree, grouped, dependentInteger, counted, list, uniqueList, set, sampledFrom, oneOf, constant,
    FloatBuilder, float, double, exclusiveMin, exclusiveMax, disallowNan, disallowInfinity, floating,
    binary, text, characters, ipv4, ipv4Network, ipv6, ipAddress, IPAddress(..), uuid,
    suchThat, permutation, subsequence, dictionary ) where

import Control.Exception (throwIO)
import Control.Monad (replicateM)
import Control.Monad.IO.Class
import Data.Bits
import Data.Int
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe
import Data.Sequence qualified as Seq
import Data.Set qualified as Set
import Data.Word
import GHC.Float (double2Float,float2Double)
import Hegel.Floats (floating)
import Hegel.Internal
import Hegel.Sized (binary, text, characters)
import Hegel.Networks qualified as Networks
import Hegel.Stream qualified as S
import Hegel.Tape
import Prelude hiding (min,max)
import Prelude qualified as P

class Build b a | b -> a where build :: b -> Gen a
class HasMin b a | b -> a where min :: a -> b -> b
class HasMax b a | b -> a where max :: a -> b -> b

data FloatBuilder a = FloatBounds (Maybe a) (Maybe a) Bool Bool Bool Bool

float :: FloatBuilder Float
float = FloatBounds Nothing Nothing False False True True

double :: FloatBuilder Double
double = FloatBounds Nothing Nothing False False True True

instance HasMin (FloatBuilder a) a where
  min x (FloatBounds _ h _ ex nan inf) = FloatBounds (Just x) h False ex nan inf
instance HasMax (FloatBuilder a) a where
  max y (FloatBounds l _ ex _ nan inf) = FloatBounds l (Just y) ex False nan inf

exclusiveMin, exclusiveMax :: a -> FloatBuilder a -> FloatBuilder a
exclusiveMin x (FloatBounds _ h _ ex nan inf) = FloatBounds (Just x) h True ex nan inf
exclusiveMax y (FloatBounds l _ ex _ nan inf) = FloatBounds l (Just y) ex True nan inf

disallowNan, disallowInfinity :: FloatBuilder a -> FloatBuilder a
disallowNan (FloatBounds l h a b _ inf) = FloatBounds l h a b False inf
disallowInfinity (FloatBounds l h a b nan _) = FloatBounds l h a b nan False

instance Build (FloatBuilder Float) Float where
  build (FloatBounds l h a b nan inf) =
    double2Float <$> floating 32 (fmap float2Double l) (fmap float2Double h) a b nan inf
instance Build (FloatBuilder Double) Double where
  build (FloatBounds l h a b nan inf) = floating 64 l h a b nan inf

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
rawInteger dependent lo hi = grouped "int" (integerChoice dependent lo hi)

-- The fields of addresses and UUIDs are choices inside a single draw.
-- They must not create independently copyable spans.
integerChoice :: Bool -> Integer -> Integer -> Gen Integer
integerChoice dependent lo hi
  | lo > hi = Gen $ liftIO $ throwIO (Invalid "inverted integer bounds")
  | otherwise = extract <$> choose (Number center) (Number repair) draw validNode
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

-- | A family tag preserves the distinction between e.g. 0.0.0.1 and ::1.
data IPAddress = IPv4 Word32 | IPv6 Integer deriving (Eq,Ord,Show)

field :: Int -> Gen Integer
field bits = integerChoice False 0 (bit bits - 1)

specialAddress :: [(Integer,Int)] -> Gen Integer
specialAddress ranges = do
  i <- integerChoice False 0 (toInteger (length ranges)-1)
  let (base,bits) = ranges !! fromInteger i
  (base+) <$> field bits

ipv4Value :: Gen Word32
ipv4Value = field 1 >>= \case
  0 -> foldl' (\x y -> shiftL x 8 .|. fromInteger y) 0 <$> replicateM 4 (field 8)
  _ -> fromInteger <$> specialAddress Networks.ipv4

-- | IPv4 as an unsigned integer in network byte order.
ipv4 :: Gen Word32
ipv4 = grouped "ipv4" ipv4Value

-- | Inclusive IPv4 network. The base must have no host bits set.
ipv4Network :: Word32 -> Int -> Gen Word32
ipv4Network base prefix
  | prefix < 0 || prefix > 32 || lo .&. mask /= 0 =
      Gen $ liftIO $ throwIO (Invalid "invalid IPv4 network")
  | otherwise = grouped "ipv4" (fromInteger <$> integerChoice False lo (lo+mask))
  where lo = toInteger base
        mask = bit (32-prefix)-1

pair128 :: Gen Integer
pair128 = do
  hi <- field 64
  lo <- field 64
  pure (shiftL hi 64 .|. lo)

ipv6Value :: Gen Integer
ipv6Value = field 1 >>= \case
  0 -> pair128
  _ -> specialAddress Networks.ipv6

-- | IPv6 as a nonnegative 128-bit integer.
ipv6 :: Gen Integer
ipv6 = grouped "ipv6" ipv6Value

-- | Choose the family before generating the address.
ipAddress :: Gen IPAddress
ipAddress = grouped "ip-address" $ rawInteger False 0 1 >>= \case
  0 -> IPv4 <$> ipv4Value
  _ -> IPv6 <$> ipv6Value

-- | Generate a packed UUID. Versions 1..5 set version and variant bits.
-- The nil branch is available only for unconstrained versions.
uuid :: Maybe Int -> Bool -> Gen Integer
uuid version allowNil
  | Just v <- version, v < 1 || v > 5 || allowNil =
      Gen $ liftIO $ throwIO (Invalid "invalid UUID version or nil option")
  | otherwise = grouped "uuid" $ do
      nil <- if allowNil then flag 0.1 else pure False
      if nil then pure 0 else do
        x <- pair128
        pure $ case version of
          Nothing -> P.max 1 x
          Just v -> (x .&. complement (shiftL 15 76 .|. shiftL 3 62))
                    .|. shiftL (toInteger v) 76 .|. bit 63

newtype BoolBuilder = Probability Double
bool :: BoolBuilder
bool = Probability 0.5
weighted :: Double -> BoolBuilder -> BoolBuilder
weighted p _ = Probability p
instance Build BoolBuilder Bool where
  build (Probability p)
    | isNaN p || p < 0 || p > 1 = Gen $ liftIO $ throwIO (Invalid "invalid probability")
    | otherwise = grouped "boolean" (flag p)

flag :: Double -> Gen Bool
flag p = grouped "bool" $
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

-- | Draw a count followed by that many integers. If sized, divide the
-- element bound by the count. Reduction assumes a count-only predicate.
counted :: Int -> Bool -> Gen [Integer]
counted hi sized
  | hi < 0 || hi > 65 = Gen $ liftIO $ throwIO (Invalid "count bound outside 0..65")
  | otherwise = recordCollection (Counted hi sized) $ do
      n <- integer 0 (toInteger hi)
      let bound = if sized then toInteger hi `div` P.max 1 n else toInteger hi
      replicateM (fromInteger n) (integer 0 bound)

list :: Int -> Int -> Gen a -> Gen [a]
list lo hi element = recordCollection (ListBounds lo hi) (collection () (\() _ -> Just ()) lo hi element)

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
    go seen i duplicates = do
      let exhausted = duplicates > P.max 3 (2*i)
      -- Below the minimum no stop choice is emitted on exhaustion.
      more <- if exhausted && i < lo then Gen $ liftIO $ throwIO Overrun
              else continuation lo hi i exhausted
      if not more then pure [] else do
        x <- element
        case insertNew seen x of
          Nothing -> go seen i (duplicates+1)
          Just next -> (x:) <$> go next (i+1) duplicates

-- A fixed size never consumes a continuation choice.
continuation :: Int -> Int -> Int -> Bool -> Gen Bool
continuation lo hi i exhausted
  | lo == hi = pure (i < hi)
  | otherwise = (== Flag True) <$> chooseWith (if forced then Just (Flag required) else Nothing)
      (Flag required) (Flag (not stop)) draw validNode
  where
    gap = P.min (fromIntegral (P.max lo 5)) (fromIntegral (hi-lo)/2)
    p = 1 - 1/(2+gap)
    required = i < lo
    stop = exhausted || i == hi
    forced = required || stop
    draw s | forced = (Flag required,s)
           | otherwise = let (x,t) = S.continuation p s in (Flag x,t)
    validNode (Flag x) | not forced || x == required = Just (ContinuationNode p forced x)
    validNode _ = Nothing

suchThat :: Gen a -> (a -> Bool) -> Gen a
suchThat element accept = attempt (3 :: Int)
  where
    attempt 0 = Gen $ liftIO $ throwIO Overrun
    attempt remaining = do
      x <- grouped "attempt" element
      if accept x then pure x else attempt (remaining-1)

-- Remove positions, so equal elements retain their original multiplicity.
-- A dictionary draws its value immediately after selecting the key.
withoutReplacement :: Int -> Int -> [a] -> (a -> Gen b) -> Gen [b]
withoutReplacement lo hi xs draw
  | lo < 0 || hi < lo || lo > length xs = Gen $ liftIO $ throwIO (Invalid "invalid sample bounds")
  | otherwise = go 0 (Seq.fromList xs)
  where
    go i remaining
      | Seq.null remaining = pure []
      | otherwise = do
          more <- continuation lo hi i False
          if not more then pure [] else do
            j <- fromInteger <$> rawInteger False 0 (toInteger (Seq.length remaining)-1)
            x <- draw (Seq.index remaining j)
            (x:) <$> go (i+1) (Seq.deleteAt j remaining)

permutation :: [a] -> Gen [a]
permutation xs = withoutReplacement n n xs pure
  where n = length xs

subsequence :: Int -> Int -> [a] -> Gen [a]
subsequence lo hi xs = map snd . sortOn fst <$>
  withoutReplacement lo (P.min hi (length xs)) (zip [0 :: Int ..] xs) pure

dictionary :: Ord k => Int -> Int -> [k] -> Gen v -> Gen (Map.Map k v)
dictionary lo hi keys values
  | Set.size (Set.fromList keys) /= length keys =
      Gen $ liftIO $ throwIO (Invalid "dictionary requires distinct keys")
  | otherwise = Map.fromList <$> withoutReplacement lo hi keys (\k -> (k,) <$> values)

-- | Combine two subtrees left to right. A single root span covers the
-- target and every attempt, including prefixes abandoned at the leaf cap.
binaryTree :: Int -> Int -> Gen a -> (a -> a -> a) -> Gen a
binaryTree depth limit leaf combine
  | depth < 0 || limit < 1 = Gen $ liftIO $ throwIO (Invalid "invalid tree budget")
  | otherwise = grouped "tree" $ do
      randomTarget <- if limit >= 2 then flag 0.75 else pure False
      target <- if randomTarget then treeTarget limit else pure 1
      attempt target (0::Int) (0::Int)
  where
    attempt _ 9 _ = Gen $ liftIO $ throwIO Overrun
    attempt target i retries = do
      let goal = fromIntegral target :: Double
          tailP = 1 / (3 + 2 * fromIntegral i)
          grow x = (1 - 0.95) + 1.9*x
          profile k low
            | high < goal && k < depth = profile (k+1) high
            | high <= goal = (k,0.95)
            | low >= goal = (k,tailP)
            | otherwise = (k,tailP+(0.95-tailP)*((goal-low)/(high-low)))
            where high = grow low
          (boundary,middle) = profile 0 ((1-tailP)/(1-2*tailP))
          probability level
            | level >= depth = 0
            | level < boundary = 0.95
            | level == boundary = middle
            | otherwise = tailP
          -- Keep the last decision when there is no room for its leaf.
          subtree level used = do
            split <- if level >= depth then forcedTreeFlag (BoolNode 0 False)
                     else flag (probability level)
            if split then grouped "tree-pair" $ do
              let child = grouped "tree" . subtree (level+1)
              child used >>= \case
                Nothing -> pure Nothing
                Just (a,n) -> fmap (\(b,m) -> (combine a b,m)) <$> child n
            else if used >= limit then pure Nothing
            else Just . (,used+1) <$> leaf
          again = attempt (P.max 1 (target `div` 2)) (i+1)
          reachable n x | n == 0 || x >= goal = x
                        | otherwise = reachable (n-1) (grow x)
          levels = if depth == 0 then 0 else P.min depth 4096 + 1
      subtree 0 0 >>= \case
        Nothing -> again retries
        Just (x,count) -> do
          retry <- treeRetry (retries >= 2)
            (2 * fromIntegral count < goal && goal <= 2 * reachable levels 1)
          if retry then again (retries+1) else pure x

treeTarget :: Int -> Gen Int
treeTarget limit = grouped "int" $ extract <$> choose (Number 2) (Number (P.min hi 3)) draw valid
  where
    hi = toInteger limit
    draw s = let (x,t) = S.uniform64 (limit-1) s in (Number (2+x),t)
    valid (Number x) | 2 <= x && x <= hi = Just (IntNode 2 hi x)
    valid _ = Nothing
    extract (Number x) = fromInteger x
    extract _ = error "invalid target choice"

-- Retry markers have a Boolean encoding but consume no random word.
treeRetry :: Bool -> Bool -> Gen Bool
treeRetry True _ = forcedTreeFlag (ContinuationNode 0.5 True False)
treeRetry forced proposed = grouped "bool" $
  (== Flag True) <$> choose (Flag False) (Flag (not forced)) draw valid
  where
    draw s = (Flag (not forced && proposed),s)
    valid (Flag x) | not forced || not x = Just (ContinuationNode 0.5 forced x)
    valid _ = Nothing
