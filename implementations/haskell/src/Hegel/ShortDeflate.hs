-- Single-block V1 compression following miniz_oxide 0.8.9 (LICENSE.miniz).
module Hegel.ShortDeflate (pack, maxSize) where

import Data.Bits
import Data.ByteString qualified as B
import Data.IntMap.Strict qualified as M
import Data.List (group, insert, mapAccumL, sort)
import Data.Word

type Token = (Int,Int,Int)
type BitsLE = [Bool]

lengths, distances, order :: [Int]
lengths = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]
distances = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145]
order = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]

slot :: [Int] -> Int -> Int
slot table x = length (takeWhile (<=x) table) - 1

little :: Int -> Int -> BitsLE
little n w = map (testBit n) [0..w-1]

bytes :: BitsLE -> [Word8]
bytes [] = []
bytes bits = sum [bit i | (i,True) <- zip [0..] front] : bytes rest
  where (front,rest) = splitAt 8 bits

widths :: Int -> Int -> [Int] -> [Int]
widths limit minimumSize symbols = [M.findWithDefault 0 i sizes | i <- [0..size-1]]
  where
    size = max minimumSize (1 + maximum (0:symbols))
    queue = sort [(length xs,v,[v]) | xs@(v:_) <- group (sort symbols)]
    raw = merge queue size M.empty
    -- At depth limit a split keeps the same number of occupied slots.
    -- Drop one deepest leaf per split, then rank by weight and symbol.
    sizes | all (<=limit) raw = raw
          | otherwise = M.fromList (zip [i | (_,i,_) <- queue] reassigned)
    clipped = M.fromListWith (+) [(min limit w,1::Int) | w <- M.elems raw]
    occupied = sum [shiftL n (limit-w) | (w,n) <- M.toList clipped]
    redistribute 0 bins = bins
    redistribute n bins =
      let k = maximum [w | (w,c) <- M.toList bins, w < limit, c > 0]
      in redistribute (n-1) (M.insertWith (+) (k+1) 2
           (M.adjust pred k (M.adjust pred limit bins)))
    final = redistribute (occupied - bit limit) clipped
    reassigned = concat [replicate n w | (w,n) <- M.toDescList final]
    merge [(_,_,[v])] _ _ = M.singleton v 1
    merge ((a,_,xs):(b,_,ys):rest) serial acc =
      let leaves = xs ++ ys
          next = foldr (\v -> M.insertWith (+) v 1) acc leaves
      in merge (insert (a+b,serial,leaves) rest) (serial+1) next
    merge _ _ acc = acc

codes :: [Int] -> Int -> BitsLE
codes sizes = (table M.!)
  where
    table = M.fromList (assign 0 0 (sort [(w,i) | (i,w) <- zip [0..] sizes, w>0]))
    assign _ _ [] = []
    assign prev next ((w,i):rest) =
      let c = shiftL next (w-prev)
      in (i,reverse (little c w)) : assign w (c+1) rest

runs :: [Int] -> [Token]
runs = concatMap one . group
  where
    one (w:rest) | w>0 = (w,0,0) : copies w (length rest)
    one xs = copies 0 (length xs)
    copies w n | n<3 = replicate n (w,0,0)
    copies 0 n | n<=10 = [(17,n-3,3)]
    copies 0 n = (18,min n 138-11,7) : copies 0 (n-138)
    copies w n = (16,min n 6-3,2) : copies w (n-6)

-- Level six uses a chain of prior three-byte hashes. The two-byte
-- suffix check can reject up to three candidates per probe. A candidate
-- that survives the check consumes the rest of that probe.
tokens :: B.ByteString -> [Token]
tokens input = go 0
  where
    size = B.length input
    octet i = fromIntegral (B.index input i) :: Int
    key i = (shiftL (octet i) 10 `xor` shiftL (octet (i+1)) 5 `xor` octet (i+2)) .&. 32767
    link heads i = (M.insert (key i) i heads, (i,M.findWithDefault 0 (key i) heads))
    prior = M.fromDistinctAscList (snd (mapAccumL link M.empty [1..size-3]))
    match i start = search i (if start >= 32 then 11 else 43) (3::Int) (start,0)
      where
        limit = min 258 (size-i)
        equal j k = B.index input (i+k) == B.index input (j+k)
        common j k | k < limit && equal j k = common j (k+1)
                   | otherwise = k
        search prev budget left best@(n,_)
          | budget <= (0::Int) || n >= limit || j == 0 = best
          | equal j (n-1) && equal j n =
              let m = common j 0 in search j (budget-1) 3 (if m>n then (m,i-j) else best)
          | left == 1 = search j (budget-1) 3 best
          | otherwise = search j budget (left-1) best
          where j = M.findWithDefault 0 prev prior
    go i | i == size = [(256,0,0)]
         | otherwise = emit i (match i 2)
    -- Lazy matching emits a literal only when the following position
    -- has a longer match. At 128 bytes the first match wins immediately.
    emit i (_,0) = (octet i,0,0) : go (i+1)
    emit i (n,d)
      | n < 128, next@(_,offset) <- match (i+1) n, offset /= 0 =
          (octet i,0,0) : emit (i+1) next
      | otherwise = (257+slot lengths n,n,d) : go (i+n)

tables :: Int -> [Token] -> Maybe (BitsLE,[Int],[Int])
tables size items
  | size<48 = Just (little 3 3,replicate 144 8 ++ replicate 112 9 ++ replicate 24 7 ++ replicate 8 8,replicate 32 5)
  | otherwise = Just (header,lit,dist)
  where
    lit = widths 15 257 [v | (v,_,_) <- items]
    dist = widths 15 1 [slot distances d | (_,_,d) <- items, d>0]
    packed = runs (lit++dist)
    sizes = widths 7 19 [v | (v,_,_) <- packed]
    table = codes sizes
    ordered = map (sizes !!) order
    n = max 4 (length (dropWhile (==0) (reverse ordered)))
    header = little 5 3 ++ little (length lit-257) 5 ++ little (length dist-1) 5
          ++ little (n-4) 4 ++ concatMap (\w -> little w 3) (take n ordered)
          ++ concat [table v ++ little x w | (v,x,w) <- packed]

maxSize :: Int
maxSize = 8192

pack :: B.ByteString -> Maybe B.ByteString
pack raw | B.length raw>maxSize = Nothing
pack raw = do
    let items = tokens raw
    (header,lit,dist) <- tables (B.length raw) items
    let lc = codes lit
        dc = codes dist
        item (v,_,0) = lc v
        item (v,n,d) = lc v ++ little (n-lengths!!i) (if i == 28 then 0 else max 0 (div i 4-1))
                     ++ dc j ++ little (d-distances!!j) (max 0 (div j 2-1))
          where i=v-257; j=slot distances d
        step (a,b) x = let c=(a+fromIntegral x) `mod` 65521 in (c,(b+c) `mod` 65521)
        (lo,hi) = B.foldl' step (1::Int,0) raw
        trailer = map fromIntegral [shiftR hi 8,hi,shiftR lo 8,lo]
    pure (B.pack ([120,156] ++ bytes (header ++ concatMap item items) ++ trailer))
