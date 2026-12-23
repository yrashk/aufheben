-- Single-block V1 compression following miniz_oxide 0.8.9 (LICENSE.miniz).
module Hegel.ShortDeflate (pack) where

import Data.Bits
import Data.ByteString qualified as B
import Data.IntMap.Strict qualified as M
import Data.List (group, insert, sort)
import Data.Word

type Token = (Int,Int,Int)
type BitsLE = [Bool]

lengths, distances, order :: [Int]
lengths = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131]
distances = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129]
order = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]

slot :: [Int] -> Int -> Int
slot table x = length (takeWhile (<=x) table) - 1

little :: Int -> Int -> BitsLE
little n w = map (testBit n) [0..w-1]

bytes :: BitsLE -> [Word8]
bytes [] = []
bytes bits = sum [bit i | (i,True) <- zip [0..] front] : bytes rest
  where (front,rest) = splitAt 8 bits

widths :: Int -> [Int] -> [Int]
widths minimumSize symbols = [M.findWithDefault 0 i sizes | i <- [0..size-1]]
  where
    size = max minimumSize (1 + maximum (0:symbols))
    queue = sort [(length xs,v,[v]) | xs@(v:_) <- group (sort symbols)]
    sizes = merge queue size M.empty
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

tokens :: B.ByteString -> [Token]
tokens input = go 0
  where
    size = B.length input
    common i j k | i+k<size && B.index input (i+k)==B.index input (j+k) = common i j (k+1)
                 | otherwise = k
    longest i = foldl choose (2,0) [i-1,i-2..1]
      where choose acc@(n,_) j = let k = common i j 0 in if k>n then (k,i-j) else acc
    go i | i==size = [(256,0,0)]
         | d==0 || fst (longest (i+1))>n = (fromIntegral (B.index input i),0,0) : go (i+1)
         | otherwise = (257+slot lengths n,n,d) : go (i+n)
      where (n,d) = longest i

tables :: Int -> [Token] -> Maybe (BitsLE,[Int],[Int])
tables size items
  | size<48 = Just (little 3 3,replicate 144 8 ++ replicate 112 9 ++ replicate 24 7 ++ replicate 8 8,replicate 32 5)
  | maximum sizes>7 = Nothing
  | otherwise = Just (header,lit,dist)
  where
    lit = widths 257 [v | (v,_,_) <- items]
    dist = widths 1 [slot distances d | (_,_,d) <- items, d>0]
    packed = runs (lit++dist)
    sizes = widths 19 [v | (v,_,_) <- packed]
    table = codes sizes
    ordered = map (sizes !!) order
    n = max 4 (length (dropWhile (==0) (reverse ordered)))
    header = little 5 3 ++ little (length lit-257) 5 ++ little (length dist-1) 5
          ++ little (n-4) 4 ++ concatMap (\w -> little w 3) (take n ordered)
          ++ concat [table v ++ little x w | (v,x,w) <- packed]

pack :: B.ByteString -> Maybe B.ByteString
pack raw | B.length raw>147 = Nothing
pack raw = do
    let items = tokens raw
    (header,lit,dist) <- tables (B.length raw) items
    let lc = codes lit
        dc = codes dist
        item (v,_,0) = lc v
        item (v,n,d) = lc v ++ little (n-lengths!!i) (max 0 (div i 4-1))
                     ++ dc j ++ little (d-distances!!j) (max 0 (div j 2-1))
          where i=v-257; j=slot distances d
        step (a,b) x = let c=(a+fromIntegral x) `mod` 65521 in (c,(b+c) `mod` 65521)
        (lo,hi) = B.foldl' step (1::Int,0) raw
        trailer = map fromIntegral [shiftR hi 8,hi,shiftR lo 8,lo]
    pure (B.pack ([120,156] ++ bytes (header ++ concatMap item items) ++ trailer))
