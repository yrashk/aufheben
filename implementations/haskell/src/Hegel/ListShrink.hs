module Hegel.ListShrink (variable) where

import Control.Monad
import Data.Bits (shiftR)
import Data.IORef
import Data.List (findIndices, isPrefixOf, nub, sort, sortOn, tails)
import Data.Map.Strict qualified as M
import Data.Set qualified as Set
import Hegel.Shrink (bisect, minimize, search, stable)
import Hegel.Stream qualified as Stream
import Hegel.Tape (Value(..))

type Items = [Integer]
type Candidate = Items -> IO Bool
type Raw = Items -> IO ()
data Progress = Shorter | Improved | Idle deriving (Eq, Ord)
data Mode = Reduce | Inspect | Probe | Extend deriving Eq

-- Cuts can move an integer into a continuation slot and vice versa.
-- Normalize the resulting sequence before attempting a strict replay.
slots :: Items -> Items
slots xs = concatMap (\x -> [1,x]) xs ++ [0]

tape :: Items -> [Value]
tape xs = concatMap (\x -> [Flag True,Number x]) xs ++ [Flag False]

cut :: Int -> Int -> Items -> Items
cut i n xs = take i xs ++ drop (i+n) xs

putAt :: Int -> Integer -> Items -> Items
putAt i x xs = take i xs ++ x : drop (i+1) xs

firstWin :: [IO Bool] -> IO Bool
firstWin [] = pure False
firstWin (probe:rest) = probe >>= \ok -> if ok then pure True else firstWin rest

-- Match the previous occurrence by kind and value first, then verify
-- forced markers before deleting the choices between the two starts.
repeatCuts :: Int -> Int -> [Value] -> [(Int,Int)]
repeatCuts low high ts = Set.toDescList (Set.fromList (concatMap cuts [1..4]))
  where
    forced i = even i && (i < 2*low || i == 2*high)
    cuts width = snd $ foldl' step (M.empty,[]) (zip [0..length ts-width] (tails ts))
      where
        step (seen,found) (i,suffix) =
          let key = take width suffix
              flags j = map forced [j..j+width-1]
              proposals = case M.lookup key seen of
                Just j | i-j >= 2 && flags i == flags j -> (j,i):found
                _ -> found
          in (M.insert key i seen,proposals)

-- The two passes cut through the original tape, then zero blocks of the
-- new best tape. Forced continuation decisions cannot be zeroed.
chunks :: IO Items -> Int -> Int -> Raw -> IO ()
chunks current low high raw = do
  original <- current
  let ts = slots original
      n = length ts
  forM_ [5,4..1] $ \k -> forM_ [0..n-k] $ \i -> raw (cut i k ts)
  forM_ (reverse [1..min 8 (n-1)]) $ \k -> forM_ (reverse [0..n-k-1]) $ \i -> do
    let shorter = cut i k ts
    raw shorter
    when (i > 0 && ts !! (i-1) /= 0) $
      raw (putAt (i-1) (ts !! (i-1) - 1) shorter)
  xs <- current
  forM_ (repeatCuts low high (tape original)) $ \(i,j) -> raw (cut i (j-i) ts)
  let ys = slots xs
      size = length ys
      zero k i
        | i+k > size = pure ()
        | ys !! i == 0 = zero k (i+1)
        | otherwise = do
            let forced = (i+k == size && length xs == high) ||
                         any (\j -> i <= 2*j && 2*j < i+k) [0..low-1]
            unless forced (raw (take i ys ++ replicate k 0 ++ drop (i+k) ys))
            zero k (i+k)
  forM_ (takeWhile (>0) (iterate (\v -> div v 2) size)) $ \k -> zero k 0

-- A sum-preserving transfer may improve the list even when no pair can
-- be lowered together. Give the two passes independent priorities.
transfer :: IO Items -> Candidate -> IO ()
transfer current attempt = do
  n <- length <$> current
  stable current $ forM_ [1..min 7 (n-1)] $ \gap ->
    forM_ (reverse [0..n-gap-1]) $ \i -> do
      xs <- current
      let j = i+gap
          total = xs !! i + xs !! j
          move x = attempt (putAt i x (putAt j (total-x) xs))
      moved <- move 0
      unless moved (bisect 0 (xs !! i) (fmap not . move))

lowerTogether :: IO Items -> Integer -> Int -> Candidate -> Raw -> IO ()
lowerTogether current hi high attempt raw = do
  start <- current
  let n = length start
      coordinated = sum start > hi
      two i x j y = current >>= attempt . putAt i x . putAt j y
      prefix k = current >>= attempt . take k
      extend xs = replicateM_ 3 $ raw (init (slots xs) ++ [1])
      options x = nub [0,x-1]
      adjust i v = do
        xs <- current
        let j = i+1
            b = xs !! j
            move = two i v j
        when (j < n) $ do
          ok <- firstWin [move (b+d) | d <- [1,2,4]]
          unless ok $ do
            forM_ (takeWhile (<=min hi 128) (iterate (*2) 1)) $ \k -> move (k-1) >> move k
            void (move hi)
        pure False
      -- These gaps count continuation choices as well as integer choices.
      gapProbe gap i = do
        win <- if gap == 1 then prefix i else pure False
        if win then pure True else do
          x <- (!! i) <$> current
          firstWin [lower gap i v | x > 0, v <- options x]
      lower gap i v
        | gap == 2 = adjust i v
        | otherwise = do
            xs <- putAt i v <$> current
            let size = i + if gap == 1 then 1 else 2
            when (gap == 1) (void $ attempt xs)
            when (size == n && n < high) (extend xs)
            if size < n then attempt (take size xs) else pure False
  when coordinated $ forM_ [0..n-1] $ \i ->
    forM_ [i+1..min (n-1) (i+3)] $ \j -> do
      xs <- current
      search $ \k -> two i (xs !! i-k) j (xs !! j-k)
  shorter <- if n > 1 && n < high then prefix (n-1) else pure False
  unless shorter $
    if coordinated then void $ firstWin [gapProbe gap i | gap <- [1..3::Int], i <- [0..n-1]]
    else do
      win <- firstWin [prefix i | i <- [1..n-1]]
      unless win $ do
        x <- last <$> current
        forM_ (filter (>=0) (options x)) $ \v -> do
          xs <- putAt (n-1) v <$> current
          void $ attempt xs
          when (n < high) $ extend xs

variable :: Stream.Root -> Int -> Int -> Integer -> Items -> ([Value] -> Bool -> IO Bool) -> IO [Value]
variable root low high hi initial evaluate = do
  parent <- newIORef root
  best <- newIORef initial
  checkpoint <- newIORef initial
  changed <- newIORef Set.empty
  seen <- newIORef (M.singleton initial True)
  partials <- newIORef Set.empty
  wins <- newIORef (0 :: Int)
  let current = readIORef best
      value i = (!! i) <$> current
      each f = current >>= \xs -> forM_ [0..length xs-1] f
      spawn = atomicModifyIORef' parent (\r -> let (s,t) = Stream.child r in (t,s))
      rank xs = (length xs,xs)
      attempt mode xs = do
        old <- current
        count <- readIORef wins
        let better = rank xs < rank old
            eligible = better && mode /= Inspect
        if count >= 500 || length xs < low || (not better && mode == Reduce) ||
           any (\v -> v < 0 || v > hi) xs then pure False
        else do
          cache <- readIORef seen
          fails <- case M.lookup xs cache of
            Just v | mode /= Extend -> pure v
            _ -> do
              when (mode == Probe) (void spawn)
              v <- evaluate (tape xs) eligible
              modifyIORef' seen (M.insert xs v)
              pure v
          when (eligible && fails) $ do
            writeIORef best xs
            modifyIORef' wins (+1)
            base <- readIORef checkpoint
            if length base /= length xs then writeIORef changed Set.empty
            else modifyIORef' changed $ Set.union (Set.fromList (findIndices id (zipWith (/=) base xs)))
          pure (eligible && fails)
      reduce = attempt Reduce
      put i mode x = do
        xs <- current
        if xs !! i == x then pure True else attempt mode (putAt i x xs)
      -- A complete path predicts its prefixes. An interrupted path only
      -- predicts strict prefixes, so exact repeated cuts remain observable.
      partial rev wait = do
        let path = init (tape (reverse rev)) ++ [Flag True | wait]
        cache <- readIORef seen
        past <- readIORef partials
        unless (any (isPrefixOf path . tape) (M.keys cache) ||
                any (\xs -> path /= xs && isPrefixOf path xs) past) $ do
          modifyIORef' partials (Set.insert path)
          void (evaluate path False)
      raw = consume 0 []
      consume _ rev [] = partial rev False
      consume i rev (marker:rest)
        | i >= low && marker == 0 = void $ reduce (reverse rev)
        | otherwise = case rest of
            [] -> partial rev True
            x:more -> consume (i+1) (x:rev) more
      delete = stable current (scan 0 (-1))
      scan k previous = do
        xs <- current
        let i = div k 2
            ys = cut i 1 xs
        when (i < length xs) $
          if length ys >= low then reduce ys >> scan (k+1) previous
          else when (i /= previous) (raw (slots ys)) >> scan (k+1) i
      offset = do
        base <- current
        active <- Set.filter (\i -> base !! i > 0) <$> readIORef changed
        when (Set.size active >= 2) $ do
          search $ \k -> reduce [if Set.member i active then x-k else x | (i,x) <- zip [0..] base]
          writeIORef changed Set.empty
          current >>= writeIORef checkpoint
      individual = stable current $ each $ \i -> do
        let magnitude x = do
              ok <- put i Reduce x
              when ok offset
              pure ok
        minimize (value i) magnitude (put i Reduce)
      group [] = pure ()
      group places@(i:_) = do
        let replace x = do
              xs <- current
              reduce [if j `elem` places then x else y | (j,y) <- zip [0..] xs]
        void $ replace 0
        v <- value i
        search $ \k -> replace (shiftR v (fromInteger k))
        forM_ [2,1] $ \d -> search $ \k -> value i >>= \x -> replace (x-k*d)
      duplicates = do
        xs <- current
        when (length xs > 1) $ do
          void $ reduce []
          stable current $ do
            base <- current
            forM_ (nub base) $ \v -> do
              let places = findIndices (==v) base
              when (v > 0 && length places > 1) $ do
                group places
                when (length places >= 3 && length places <= 8) $
                  forM_ places $ \skip -> do
                    now <- current
                    when (all (\i -> now !! i == v) places) $ group (filter (/= skip) places)
      probability = 1 - 1 / (2 + min (fromIntegral (max low 5)) (fromIntegral (high-low)/2))
      extend limit xs rng = do
        let (x,s) = Stream.integer 0 hi rng
            ys = xs ++ [x]
            (more,t) = Stream.continuation probability s
        if length ys == high || not more then void $ attempt Extend ys
        else if length ys == limit then void $ evaluate (init (tape ys) ++ [Flag True]) False
        else extend limit ys t
      probes = do
        each $ \i -> do
          x <- value i
          void $ put i Probe (x+1)
          void $ put i Probe hi
        xs <- current
        when (not (null xs) && length xs < high) $ spawn >>= extend (length xs+8) xs
        each $ \i -> do
          x <- value i
          forM_ [1..5] $ \d -> put i Inspect (x+d) >> put i Inspect (x-d)
      simplify = do
        when (low > 0) (void $ reduce (replicate low 0))
        stable current $ each $ \i -> void $ put i Reduce 0
      reorder = current >>= void . reduce . sort
      blocks = do
        xs <- current
        when (length xs > 1) $ chunks current low high raw
      halve = stable current $ each $ \i -> value i >>= \x -> bisect 0 x (fmap not . put i Reduce)
      together = current >>= \xs -> unless (null xs) (lowerTogether current hi high reduce raw)
      -- Equal priorities preserve the previous sweep's order.
      schedule :: [IO ()] -> IO ()
      schedule passes = do
        results <- forM passes $ \step -> do
          before <- current
          step
          after <- current
          let progress | length after < length before = Shorter
                       | after /= before = Improved
                       | otherwise = Idle
          pure (progress,step)
        when (any ((/= Idle) . fst) results) $ schedule (map snd (sortOn fst results))
  each $ \i -> value i >>= \v -> when (v <= 10) (void $ put i Inspect 0)
  schedule [delete, duplicates, simplify, reorder, blocks, individual, halve, offset,
            transfer current reduce, together, probes]
  tape <$> current
