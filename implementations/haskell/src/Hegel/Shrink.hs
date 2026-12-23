module Hegel.Shrink (integer, integerWith, schedule, pair, stable, bisect, search, minimize) where

import Control.Monad
import Data.Bits
import Data.IORef
import Data.List (partition)
import Data.Map.Strict qualified as M
import Hegel.Stream (width)

type Try = Integer -> IO Bool

-- Passes that succeeded move to the front of the next cycle.
schedule :: Eq a => IO a -> [IO ()] -> IO ()
schedule current passes = do
  results <- forM passes $ \f -> do
    before <- current
    f
    changed <- (/= before) <$> current
    pure (changed,f)
  let (wins,idle) = partition fst results
  unless (null wins) $ schedule current (map snd (wins ++ idle))

stable :: Eq a => IO a -> IO () -> IO ()
stable current f = do
  before <- current
  f
  after <- current
  when (after /= before) (stable current f)

bisect :: Integer -> Integer -> Try -> IO ()
bisect a b f = when (b-a > 1) $ do
  let m = a + (b-a) `div` 2
  ok <- f m
  if ok then bisect m b f else bisect a m f

search :: Try -> IO ()
search f = go 1
  where
    go k = do
      ok <- f k
      if ok then go (if k < 5 then k+1 else 2*k)
            else when (k > 5) (bisect (k `div` 2) k f)

integer :: Integer -> Integer -> Integer -> (Integer -> Bool -> IO Bool) -> IO Integer
integer = integerWith (pure ())

integerWith :: IO () -> Integer -> Integer -> Integer -> (Integer -> Bool -> IO Bool) -> IO Integer
integerWith deletion lo hi x evaluate = do
  let origin = max lo (min hi 0)
      (sign,low,high) = if hi < 0 then (-1,0,hi-lo) else (1,lo-origin,hi-origin)
      start = sign*(x-origin)
      rank n = 2*abs n - if n > 0 then 1 else 0
  best <- newIORef start
  cache <- newIORef (M.singleton start True)
  let current = readIORef best
      attempt probe y = do
        old <- current
        let lower = rank y < rank old
        if y == old then pure True
        else if y < low || y > high || not (lower || probe) then pure False
        else do
          seen <- readIORef cache
          fails <- case M.lookup y seen of
            Just v -> pure v
            Nothing -> do
              v <- evaluate (origin + sign*y) lower
              modifyIORef' cache (M.insert y v)
              pure v
          when (lower && fails) (writeIORef best y)
          pure (lower && fails)
      reduce = attempt False
      magnitude y = do
        ok <- reduce y
        if not ok && y > 0 then reduce (-y) else pure ok
      neighbor anchor delta = do
        let paired = min (-low) high
            j = delta + if abs anchor <= paired then rank anchor else abs anchor + paired
            n | j > 2*paired = if high > -low then j-paired else paired-j
              | odd j = j `div` 2 + 1
              | otherwise = negate (j `div` 2)
        when (j >= 0 && j <= high-low) (void (attempt True n))
      binary = when (sign > 0) $ current >>= \v -> bisect 0 v (fmap not . reduce)
      -- When bisection stalls, individual minimization inspects the next
      -- distance for a change of tape shape. A later pass may reuse it.
      individual = do
        before <- current
        binary
        after <- current
        let y = after - signum after
        seen <- readIORef cache
        when (before == after && M.notMember y seen) $ do
          fails <- evaluate (origin + sign*y) False
          modifyIORef' cache (M.insert y fails)
  schedule current $ map (stable current)
    [ void (reduce 0), deletion
    , current >>= \v -> when (v < 0) (void (reduce (-v)))
    , minimize current magnitude reduce
    , binary, individual
    , do v <- current
         neighbor v 1
         void $ attempt True (if high > -low then high else low)
    ] ++ [do anchor <- current
             forM_ [1..5] $ \d -> neighbor anchor d >> neighbor anchor (-d)]
  (\n -> origin+sign*n) <$> current

minimize :: IO Integer -> Try -> Try -> IO ()
minimize current mag reduce = do
  let size = abs <$> current
      strip n d | n > 0 && rem n d == 0 = strip (div n d) d
                | otherwise = n
      divide d = size >>= \n -> void (mag (div n d))
      factors n d
        | d > 1000 || d*d > n = when (n > 7) (divide n)
        | otherwise = do
            let q = strip n d
            when (q < n && d > 7) (divide d)
            factors q (d+1)
      probe n len k step = when (k < len) $ do
        ok <- reduce (quot n (bit (len-k)))
        let next = if k >= 8 && k .&. (k-1) == 0 then div k 2 else step
        unless ok $ probe n len (k+next) next
  void (mag 0)
  void (mag 1)
  a <- size
  search $ \k -> if k < toInteger (width a) then mag (a .&. (bit (width a-fromInteger k)-1)) else pure False
  b <- size
  when (width b > 8) $ do
    void $ mag (shiftR b (width b-8))
    void $ mag (b .&. 255)
  stable size $ do
    x <- size
    when (x > 0) $ do
      search $ \k -> if k < 128 then mag (shiftR x (fromInteger k)) else pure False
      forM_ [3,5,7,10] $ \d -> size >>= \n -> when (n >= d) (divide d)
      size >>= \n -> factors n 2
      forM_ [10,2] $ \d -> do
        n <- size
        let power = div n (strip n d)
        when (n > 0 && power > 1 && power < n) (void (mag power))
      forM_ [2,1] $ \step -> do
        base <- size
        search $ \k -> if step*k <= base then mag (base-step*k) else pure False
  v <- current
  let len = width (abs v)
  when (len > 8) $ probe v len 2 1

data Mode = Reduce | Inspect | Probe deriving Eq

-- Fixed-length two-element lists have no continuation choices. A failed
-- inspection can be adopted later, without emitting another callback.
pair :: Integer -> (Integer,Integer) -> ([Integer] -> Bool -> IO Bool) -> IO (Integer,Integer)
pair hi initial evaluate = do
  best <- newIORef initial
  wins <- newIORef (0 :: Int)
  seen <- newIORef (M.singleton initial True)
  checkpoint <- newIORef initial
  changed <- newIORef (False,False)
  let current = readIORef best
      attempt mode xs@(a,b) = do
        old <- current
        count <- readIORef wins
        let lower = xs < old
            eligible = lower && mode /= Inspect
        if count >= 500 || min a b < 0 || max a b > hi || (not lower && mode == Reduce)
          then pure False
          else do
            cache <- readIORef seen
            fails <- case M.lookup xs cache of
              Just v -> pure v
              Nothing -> do
                v <- evaluate [a,b] eligible
                modifyIORef' seen (M.insert xs v)
                pure v
            when (eligible && fails) $ do
              writeIORef best xs
              modifyIORef' wins (+1)
              (x,y) <- readIORef checkpoint
              modifyIORef' changed $ \(l,r) -> (l || a /= x, r || b /= y)
            pure (eligible && fails)
      reduce = attempt Reduce
      each f = f fst (\v (_,b) -> (v,b)) >> f snd (\v (a,_) -> (a,v))
      fields f = each $ \get replace -> f (get <$> current) $ \mode v -> do
        xs <- current
        if v == get xs then pure True else attempt mode (replace v xs)
      lowerBoth = do
        (a,b) <- current
        search $ \k -> reduce (a-k,b-k)
      offset = do
        flags <- readIORef changed
        (x,y) <- current
        when (flags == (True,True) && min x y > 0) $ do
          lowerBoth
          writeIORef changed (False,False)
          current >>= writeIORef checkpoint
      individual = stable current $ fields $ \get put -> do
        let magnitude v = do
              ok <- put Reduce v
              when ok offset
              pure ok
        minimize get magnitude (put Reduce)
      duplicates = stable current $ do
        (a,b) <- current
        when (a == b && a > 0) $ do
          let both v = reduce (v,v)
          void $ both 0
          x <- fst <$> current
          search $ \k -> if k >= toInteger (width x) + 1 then pure False
                         else both (shiftR x (fromInteger k))
          forM_ [2,1] $ \d -> search $ \k -> do
            v <- fst <$> current
            both (v-k*d)
      zeros = fields $ \_ put -> void (put Reduce 0)
      deletion = do
        b <- snd <$> current
        cache <- readIORef seen
        count <- readIORef wins
        -- A previously explored first choice predicts this incomplete
        -- prefix. Otherwise both deletion attempts interrupt independently.
        when (count < 500 && all ((/= b) . fst) (M.keys cache)) $
          replicateM_ 2 (evaluate [b] False)
      transfer = do
        stable current $ do
          (a,b) <- current
          let move v = reduce (v,a+b-v)
          moved <- move 0
          unless moved (bisect 0 a (fmap not . move))
        lowerBoth
        (a,b) <- current
        when (a > 0) $ forM_ [0,a-1] $ \x -> do
          let probe y = reduce (x,y)
              nearby [] = pure False
              nearby (d:ds) = probe (b+d) >>= \ok -> if ok then pure True else nearby ds
          void $ probe b
          moved <- nearby [1,2,4]
          unless moved $ do
            forM_ (takeWhile (<= min hi 128) (iterate (*2) 1)) $ \k ->
              probe (k-1) >> probe k
            void $ probe hi
      loop early = do
        original <- current
        when early individual
        duplicates
        zeros
        (a,b) <- current
        swapped <- reduce (b,a)
        when swapped zeros
        deletion
        before <- current
        unless early individual
        next <- (/= before) <$> current
        fields $ \get put -> get >>= \x -> bisect 0 x (fmap not . put Reduce)
        offset
        transfer
        fields $ \get put -> do
          x <- get
          void (put Probe (x+1))
          void (put Probe hi)
        fields $ \get put -> do
          x <- get
          forM_ [1..5] $ \d -> put Inspect (x+d) >> put Inspect (x-d)
        result <- current
        if result == original then pure result else loop next
  fields $ \get put -> get >>= \v -> when (v <= 10) (void (put Inspect 0))
  void $ reduce (0,0)
  loop False
