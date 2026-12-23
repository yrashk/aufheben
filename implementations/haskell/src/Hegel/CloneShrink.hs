module Hegel.CloneShrink (reduce) where

import Control.Monad
import Data.Bits
import Data.IORef
import Data.List (nub)
import Data.Map.Strict qualified as M
import Hegel.Internal
import Hegel.Shrink
import Hegel.Tape

type Test = [Value] -> Bool -> IO Bool
type Pair = (Integer,Integer)

reduce :: [Node] -> Test -> IO [Value]
reduce initial test = visit 0 initial
  where
    visit 0 [CloneNode [IntNode l h a] _,CloneNode [IntNode m n b] _] =
      siblings test ((l,h),(m,n)) (a,b)
    visit level [CloneNode xs _] = visit (level+1) xs
    visit level [IntNode l h a] | level > 0 = leaf test level l h h [a]
    visit level [IntNode l h a, IntNode m n b] | level > 0 && l == m = leaf test level l h n [a,b]
    visit _ _ = pure (map value initial)

-- Complete tapes are memoized across recursive passes. Deleting a required
-- slot interrupts the property, so each deletion still produces an event.
cached :: Ord a => IORef (M.Map a Bool) -> a -> Bool -> IO Bool -> IO Bool
cached seen xs force run = do
  known <- readIORef seen
  case M.lookup xs known of
    Just result | not force -> pure result
    _ -> do
      result <- run
      modifyIORef' seen (M.insert xs result)
      pure result

leaf :: Test -> Int -> Integer -> Integer -> Integer -> [Integer] -> IO [Value]
leaf test depth lo hi second initial = do
  best <- newIORef initial
  seen <- newIORef (M.singleton initial True)
  let current = readIORef best
      chain level xs = iterate (\vs -> [Clone vs]) (map Number xs) !! level
      empty level = void (test (chain level []) False)
      delete level = when (level > 0) (replicateM_ 9 (empty level))
      probe xs eligible force = cached seen xs force (test (chain depth xs) eligible)
      descend level
        | level < depth = schedule current [delete level,empty (level+1),stable current (descend (level+1))]
        | otherwise = current >>= \case
            [x] -> do
              n <- integerWith (delete depth) lo hi x (\a eligible -> probe [a] eligible False)
              writeIORef best [n]
            [x,y] -> do
              (a,b) <- fields lo hi second (x,y) probe (\xs -> void (test (chain depth xs) False))
              writeIORef best [a,b]
            _ -> pure ()
  descend 0
  chain depth <$> current

-- Two children shrink independently while retaining the other child's tape.
siblings :: Test -> (Pair,Pair) -> Pair -> IO [Value]
siblings test (left@(lo,hi),right) initial = do
  best <- newIORef initial
  seen <- newIORef (M.singleton initial True)
  let current = readIORef best
      records (x,y) = [Clone [Number x],Clone [Number y]]
      center (l,h) = min h (max 0 l)
      structural repair = do
        (a,b) <- current
        let x = center left
            donor | not repair || (lo <= b && b <= hi) = b
                  | b == center right = x
                  | x < hi = x+1
                  | x > lo = x-1
                  | otherwise = x
            empty = void (test [Clone [],Clone []] False)
        known <- readIORef seen
        unless (any ((== donor) . fst) (M.keys known)) $
          replicateM_ 2 (test [Clone [Number b]] False)
        when (a == b) empty
        empty
        void (test [Clone [],Clone [Number b]] False)
        void (test [Clone [Number a],Clone []] False)
      shrinkOne (l,h) x put missing = do
        let probe n eligible = cached seen (put n) False (test (records (put n)) eligible)
        n <- integerWith (replicateM_ 9 (test missing False)) l h x probe
        writeIORef best (put n)
      descend = do
        (a,b) <- current
        shrinkOne left a (\x -> (x,b)) [Clone [],Clone [Number b]]
        (c,d) <- current
        shrinkOne right d (\y -> (c,y)) [Clone [Number c],Clone []]
  structural True
  stable current descend
  changed <- (/= initial) <$> current
  when changed (descend >> structural False)
  records <$> current

fields :: Integer -> Integer -> Integer -> Pair -> ([Integer] -> Bool -> Bool -> IO Bool) -> ([Integer] -> IO ()) -> IO Pair
fields lower upper second (a,b) probe cut = do
  -- Work in distances from the simplest permitted integer. Signed choices
  -- alternate positive/negative until the shorter side is exhausted.
  let origin = max lower (min 0 upper)
      reflect = if upper < 0 then negate else id
      restore x = origin + reflect x
      lo = if upper < 0 then 0 else lower-origin
      hi = if upper < 0 then upper-lower else upper-origin
      right = if origin == 0 then second else hi
      initial = (reflect (a-origin),reflect (b-origin))
      rank x = 2*abs x - if x > 0 then 1 else 0
      ranks (x,y) = (rank x,rank y)
      paired = min (-lo) hi
      pos x = if abs x <= paired then rank x else abs x+paired
      at j | j > 2*paired = if hi > -lo || lo == 0 then j-paired else paired-j
           | odd j = j `div` 2+1
           | otherwise = negate (j `div` 2)
  best <- newIORef initial
  checkpoint <- newIORef initial
  changed <- newIORef (False,False)
  let current = readIORef best
      attempt inspect force xs@(x,y) = do
        old <- current
        let better = ranks xs < ranks old
        if (not better && not inspect) || x < lo || x > hi || y < lo || y > right
          then pure False
          else do
            fails <- probe [restore x,restore y] better force
            when (better && fails) $ do
              writeIORef best xs
              (u,v) <- readIORef checkpoint
              modifyIORef' changed $ \(l,r) -> (l || x /= u,r || y /= v)
            pure (better && fails)
      try = attempt False False
      each f = forM_ [True,False] $ \left -> do
        let get = (if left then fst else snd) <$> current
            put inspect z = do
              (x,y) <- current
              if z == (if left then x else y) then pure True
                else attempt inspect False (if left then (z,y) else (x,z))
            end = (if left then hi else right)-lo
            neighbor x d = do
              let j = pos x+d
              when (j >= 0 && j <= end) $ void (put True (at j))
        f get (put False) neighbor (void (put True (at end)))
      offset = do
        flags <- readIORef changed
        (x,y) <- current
        -- Keep the checkpoint until both nonzero coordinates participate.
        -- They can improve on different passes of the same search.
        when (flags == (True,True) && x /= 0 && y /= 0) $ do
          forM_ (if lo < 0 then [1,-1] else [1]) $ \factor -> search $ \k ->
            if k > min (abs x) (abs y) then pure False
            else let shiftBy v = factor*(v-k*signum v) in try (shiftBy x,shiftBy y)
          writeIORef changed (False,False)
          current >>= writeIORef checkpoint
      duplicates = do
        (x,y) <- current
        when (x == y && x /= 0) $ do
          void (try (0,0))
          n <- fst <$> current
          let same v = try (v,v)
          search $ \k -> same (signum n * shiftR (abs n) (fromInteger k))
          forM_ [2,1] $ \step -> do
            u <- fst <$> current
            when (u /= 0) $ search $ \k -> fst <$> current >>= \z -> same (z-signum n*k*step)
      zeros = each $ \_ put _ _ -> void (put 0)
      reorder = do
        (x,y) <- current
        when (rank y < rank x) $
          if x <= right then void (try (y,x)) else do
            let retry = attempt True True (y,min 1 right)
            ok <- retry
            unless ok (void retry)
      deletions = do
        (x,y) <- current
        let remove = cut . map (\v -> restore (if v > hi then min 1 hi else v))
        remove []
        remove [y]
        remove [x]
        replicateM_ 7 (remove [])
        remove [y]
      signs = each $ \get put _ _ -> do
        void (put 0)
        x <- get
        when (x < 0) (void (put (-x)))
      binary = each $ \get put _ _ -> do
        let mag x = do
              ok <- put x
              moved <- if ok || x <= 0 then pure ok else put (-x)
              when moved offset
              pure moved
            prefix x = get >>= \v -> put (if v < 0 then -x else x)
        minimize get mag prefix
      halve = when (upper >= 0) $ each $ \get put _ _ -> get >>= \v -> bisect 0 v (fmap not . put)
      transfer = do
        (x,y) <- current
        when (x /= 0) $ do
          ok <- try (0,x+y)
          unless ok $ bisect 0 (abs x) $ \k ->
            let v = k*signum x in not <$> try (v,x+y-v)
      together = do
        (x,y) <- current
        let d = if x < 0 then 1 else -1
        search $ \k -> if k <= abs x then try (x+k*d,y+k*d) else pure False
      bump = do
        (x,y) <- current
        let j = pos x
            end = right-lo
        when (j > 0) $ do
          when (x < 0) (void (try (-x,-y)))
          forM_ (nub [0,at (j-1)]) $ \v -> do
            let step w = try (v,w)
                nearby [] = pure False
                nearby (d:ds) = do
                  let k = pos y+d
                  moved <- if k <= end then step (at k) else pure False
                  if moved then pure True else nearby ds
            void (step y)
            void (step 0)
            ok <- nearby [1,2,4]
            unless ok $ do
              forM_ (takeWhile (<= min 128 end) (iterate (*2) 1)) $ \k ->
                step (at (k-1)) >> step (at k)
              void (step (at end))
      shorten = each $ \get _ neighbor end -> get >>= \x -> neighbor x 1 >> end
      mutate = do
        (x,y) <- current
        forM_ [(x,hi,\v -> (v,y)),(y,right,\v -> (x,v))] $ \(v,h,put) ->
          forM_ [1..5] $ \d -> forM_ [pos v+d,pos v-d] $ \j ->
            when (j >= 0 && j <= h-lo) $ void (attempt True False (put (at j)))
      repeatStep = stable current
  schedule current [repeatStep duplicates,repeatStep zeros,reorder,deletions,
                    try (0,0) >> repeatStep zeros,signs,repeatStep binary,
                    repeatStep halve,offset,repeatStep transfer,together,bump,shorten,mutate]
  (x,y) <- current
  pure (restore x,restore y)
