-- Reduce a counted sequence by length. A sum predicate can retain a
-- positive reading and lower it to one when zero would pass.
module Hegel.Counted (reduce) where

import Control.Exception (throwIO)
import Control.Monad
import Data.IORef
import Data.List (isPrefixOf, nub)
import Data.Set qualified as Set
import Hegel.Internal (Control(..))
import Hegel.Stream qualified as Stream

-- The count and all suffix bounds fit in 0..65.
type Tape = [Int]

zeros :: Int -> Tape
zeros n = n : replicate n 0

replace :: Int -> Int -> Tape -> Tape
replace i x vs = take i vs ++ x : drop (i+1) vs

duplicates :: Tape -> [Int]
duplicates xs = [x | x <- nub xs, x /= 0, repeated x xs]

repeated :: Int -> Tape -> Bool
repeated x = not . null . drop 1 . filter (==x)

reduce :: Stream.Root -> Int -> Bool -> [Integer] -> ([Integer] -> Bool -> IO Bool) -> IO [Integer]
reduce _ _ _ [] _ = throwIO (Invalid "missing count")
reduce parent hi sized (count:choices) evaluate = do
  let n = fromInteger count
      items = map fromInteger choices
      initial = n:items
      limit k = if sized then hi `div` max 1 k else hi
  seen <- newIORef (Set.singleton initial)
  root <- newIORef parent
  -- A continuation reserves a fresh child stream even for a complete prefix.
  let probe [] _ _ = throwIO (Invalid "missing count prefix")
      probe prefix@(k:_) extra eligible = do
        suffix <- if extra == 0 then pure [] else do
          (child,next) <- Stream.child <$> readIORef root
          writeIORef root next
          let values s = let (x,t) = Stream.integer 0 (toInteger (limit k)) s
                         in fromInteger x : values t
          pure (take (min extra (k+1-length prefix)) (values child))
        let xs = prefix ++ suffix
        modifyIORef' seen (Set.insert xs)
        evaluate (map toInteger xs) eligible
      novel xs action = do
        known <- Set.member xs <$> readIORef seen
        unless known action
      attempt eligible xs = novel xs $ do
        failed <- probe xs 0 eligible
        when (eligible && not failed) $ throwIO (Invalid "expected a count-only predicate")
      inspect = attempt False
      adopt xs = attempt True xs >> pure xs
      change x y v = if v == x then y else v
      -- Large initial counts skip the coarse zero probe. Shrink equal
      -- suffix choices together in order of their first occurrence.
      empty = do
        when (n > 10) $ do
          forM_ (zip [0..] initial) $ \(i,x) -> when (x > 0 && x <= 10) $
            void (probe (replace i 0 initial) 0 False)
          let group xs x = adopt (map (change x 0) xs)
          void (foldM group initial (takeWhile (/=n) (duplicates initial)))
          attempt True [0]
        replicateM_ (if n > 10 then 2 else 1) $ do
          forM_ (nub [1,hi]) $ \k -> when (hi > 0) $ void (probe [k] 16 False)
          replicateM_ 6 $ forM_ [2..min hi 6-1] $ \k ->
            when (k /= n) $ void (probe [k] 0 False)
        pure [0]
      -- Find the minimum via callback evaluation. A shorter prefix that
      -- passes or rejects is retried with three independently drawn suffixes.
      shorter k
        | k == n = pure k
        | otherwise = do
            failed <- probe (k : take k items) 0 True
            if failed then pure k else do
              replicateM_ 3 (probe [k] 16 False)
              shorter (k+1)
      many m best = do
        let bound = limit m
            group xs x = do
              when (x == m) $ forM_ [m `div` 2,m-2,m-1] $ \k ->
                inspect (map (change m k) (take (k+1) xs))
              if repeated x (drop 1 xs) then adopt (m : map (change x 0) (drop 1 xs))
                else pure xs
            groups xs = do
              next <- foldM group xs (duplicates xs)
              if next == xs then pure next else groups next
        grouped <- groups best
        void (foldM (\xs i -> adopt (replace i 0 xs)) grouped [1..m])
        forM_ [max 1 (m-8)..m-1] $ \i -> do
          let prefix = take (i+1) (zeros (m-1))
          cached <- any (isPrefixOf prefix) <$> readIORef seen
          unless cached (inspect prefix)
        -- Integer search, suffix deletion and redistribution.
        let masked = m - last (takeWhile (<=m) (iterate (*2) 1))
            lengths = takeWhile (<m) (iterate (\k -> max (k+1) ((m+k) `div` 2)) (m `div` 2))
        forM_ ([1,masked] ++ map (div m) [2,3,5,7,10] ++ [m-2,m-1]) $ \k ->
          when (k > 0) (inspect (zeros k))
        mapM_ (inspect . zeros) lengths
        forM_ [1..min 8 m-1] $ \i -> forM_ lengths $ \k ->
          when (i <= k && m-k <= bound) (inspect (replace i (m-k) (zeros k)))
        forM_ [1..min 4 m-1] $ \i -> forM_ [2,4,3,7,8,bound] $ \x ->
          when (x <= bound) (inspect (replace i x (zeros (m-1))))
      sweep m changed base = replicateM_ (if changed then 2 else 1) $ do
        let start = if base == [1,1] then 2 else 1
            bound = limit m
        forM_ (nub [m+1,hi]) $ \k -> when (m < k && k <= hi) $
          void (probe (k : drop 1 base) 16 False)
        forM_ [1..m] $ \i -> forM_ [min start bound,bound] $ \x -> do
          let xs = replace i x base
          novel xs (void (probe xs 16 False))
        replicateM_ 6 $ do
          forM_ [1..5] $ \delta -> do
            let k = m+delta
            when (k <= hi) $ do
              when (delta /= 1 && k /= hi && (k /= n || changed)) $
                void (probe (k : drop 1 base) 0 False)
              when (limit k /= bound) $ replicateM_ 5 (probe [k] m False)
            when (m >= 3 && m > delta) (inspect (zeros (m-delta)))
          forM_ [1..m] $ \i -> forM_ [start..min (start+4) bound] $ \x -> inspect (replace i x base)
  zero <- if n == 0 || n > 10 then pure True else probe [0] 0 False
  if zero then empty else do
    when (hi > 10) $ throwIO (Invalid "unsupported positive count reduction")
    m <- shorter 1
    let best = m : take m items
        bound = limit m
    base <- case best of
      [1,x] | x > 0 -> do
        failed <- probe [1,0] 0 False
        if failed then pure (zeros m) else do
          when (x > 1 && x /= n) $ replicateM_ 2 (probe [x] 0 False)
          when (x > 1) (attempt True [1,1])
          pure [1,1]
      _ -> do
        forM_ [1..m] $ \i -> inspect (replace i 0 best)
        pure (zeros m)
    case best of
      [2,a,b] -> do
        when (a == 2) (inspect [1,1])
        when (a /= 0 && b /= 0) (attempt True (zeros 2))
        forM_ [0,1,2,4,3,7,8,bound] $ \x -> when (x <= bound) (inspect [1,x])
      _ -> when (m >= 3) (many m best)
    sweep m (base /= best) base
    pure (map toInteger base)
