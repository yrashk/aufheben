module Hegel.Runner (check, replay, checkWith, replayBlob, consumedBlob, Node(..), Verdict(..), Observer) where

import Control.Exception
import Control.Monad
import Control.Monad.Reader (runReaderT)
import Data.IORef
import Data.Set qualified as Set
import Data.List.NonEmpty (NonEmpty(..))
import Data.Maybe
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Typeable
import Hegel.Internal
import GHC.Float (castDoubleToWord64)
import Hegel.CloneShrink qualified as CloneShrink
import Hegel.Counted qualified as Counted
import Hegel.Internal.Replay
import Hegel.ListShrink qualified as ListShrink
import Hegel.Phase
import Hegel.Report
import Hegel.Replay
import Hegel.Seed
import Hegel.Settings
import Hegel.Shrink qualified as Shrink
import Hegel.Stream qualified as Stream
import Hegel.Tape qualified as Tape
import System.Random (randomIO)

data Verdict = Pass | Fail | Rejected | Interrupted deriving (Eq,Show)
type Observer = Text -> [Node] -> Verdict -> Bool -> IO ()
data Row = Row { verdict :: Verdict, choices :: [Node], ranges :: [[(Int,Int)]], bounds :: Maybe Collection, origin :: Text, evidence :: FailureEvidence }

version :: Text
version = "aufheben-haskell-0.1"

sync :: SomeException -> Maybe SomeException
sync e = case fromException e :: Maybe SomeAsyncException of
  Just _ -> Nothing
  Nothing -> Just e

invoke :: IORef Stats -> Observer -> Property () -> Text -> Source -> Bool -> IO Row
invoke counts observe (Property body) phase src eligible = do
  logRef <- newIORef []
  tc <- newContext logRef 0 src (phase == "final")
  outcome <- tryJust sync (runReaderT body tc)
  ctx <- readIORef tc
  (status,key,msg) <- case outcome of
    Right () -> pure (Pass,"","")
    Left ex@(SomeException e) -> case fromException ex of
      Just Reject -> pure (Rejected,"","")
      Just Overrun -> pure (Interrupted,"","")
      Just (Invalid _) -> throwIO ex
      Nothing -> pure (Fail,T.pack (show (typeOf e)),T.pack (displayException e))
  xs <- snapshot ctx
  notes <- readIORef logRef
  modifyIORef' counts $ \s -> case status of
    Pass -> s{valid=s.valid+1}
    Fail -> s{failing=s.failing+1}
    Rejected -> s{invalid=s.invalid+1}
    Interrupted | phase == "generate" -> s{invalid=s.invalid+1}
                | otherwise -> s
  observe phase xs status (eligible && status == Fail)
  pure (Row status xs (groups ctx) ctx.collectionShape key (FailureEvidence msg (reverse notes)))

report :: (IORef Stats -> IO Result) -> IO Report
report body = do
  ref <- newIORef (Stats 0 0 0)
  outcome <- catchJust sync (body ref) (pure . Aborted . Errored)
  counts <- readIORef ref
  pure (Report outcome counts Unstored [])

failure :: Maybe Bool -> Row -> Result
failure emit r = Failures (FailureOutcome r.origin (if emit == Just False then Nothing else Just token) Nothing (Captured r.evidence) :| [])
  where token = makeReplayToken version r.origin (Tape.encode (map value r.choices))

-- A replay can consume just a prefix, even after a predicate becomes valid.
consumedBlob :: [Node] -> Text
consumedBlob = TE.decodeUtf8 . Tape.encode . map value

quiet :: Observer
quiet _ _ _ _ = pure ()

check :: Settings -> Property () -> IO Report
check = checkWith quiet

checkWith :: Observer -> Settings -> Property () -> IO Report
checkWith observe opts body = report $ \counts -> do
  let budget = fromMaybe 100 opts.testCases
      active = fromMaybe [Generate,Shrink] opts.phases
      suppressed = FilterTooMuch `elem` fromMaybe [] opts.suppressHealthCheck
      call = invoke counts observe body
      finish root r = do
        let xs = map value r.choices
            confirm phase vs = do
              row <- call phase (Replay vs) False
              unless (row.verdict == Fail && row.origin == r.origin && map value row.choices == vs)
                (throwIO (Invalid "unstable failure"))
              pure row
        replicateM_ (if Shrink `elem` active then 5 else 4) (confirm "unreported" xs)
        best <- case r.choices of
          CloneNode{} : _ | Shrink `elem` active ->
            CloneShrink.reduce r.choices $ \vs eligible -> do
              row <- call "shrink" (Replay vs) eligible
              pure (row.verdict == Fail && row.origin == r.origin)
          IntNode 0 _ n : suffix
            | Just (Counted hi sized) <- r.bounds, Shrink `elem` active
            , let items = [x | IntNode 0 _ x <- suffix]
            , length items == length suffix, toInteger (length items) == n -> do
                bestCount <- Counted.reduce root hi sized (n:items) $ \ns eligible -> do
                  row <- call "shrink" (Replay (map Tape.Number ns)) eligible
                  pure (row.verdict == Fail && row.origin == r.origin)
                pure (map Tape.Number bestCount)
          [IntNode lo hi x] | Shrink `elem` active -> do
            y <- Shrink.integer lo hi x $ \n lower -> do
              -- The coarse branch-shape probe populates the cache before adoption.
              let coarse = lo == 0 && x <= 10 && n == 0
              row <- call "shrink" (Replay [Tape.Number n]) (lower && not coarse)
              pure (row.verdict == Fail && row.origin == r.origin)
            pure [Tape.Number y]
          [IntNode 0 hi a, IntNode 0 h b]
            | hi == h && r.bounds == Just (ListBounds 2 2) && Shrink `elem` active -> do
                (u,v) <- Shrink.pair hi (a,b) $ \ns eligible -> do
                  row <- call "shrink" (Replay (map Tape.Number ns)) eligible
                  pure (row.verdict == Fail && row.origin == r.origin)
                pure [Tape.Number u, Tape.Number v]
          ContinuationNode _ _ True : IntNode 0 hi _ : _
            | Just (ListBounds low high) <- r.bounds, low < high, Shrink `elem` active
            , let items = [v | IntNode 0 h v <- r.choices, h == hi]
            , xs == concatMap (\x -> [Tape.Flag True,Tape.Number x]) items ++ [Tape.Flag False] ->
                ListShrink.variable root low high hi items $ \vs eligible -> do
                  row <- call "shrink" (Replay vs) eligible
                  pure (row.verdict == Fail && row.origin == r.origin)
          _ -> pure xs
        failure opts.printBlob <$> confirm "final" best
      -- Compare float bounds bitwise so that opposite zero signs cannot alias.
      constraints CloneNode{} = Nothing
      constraints (FloatNode l h tiny nan inf _) = Just (Left (castDoubleToWord64 l,castDoubleToWord64 h,tiny,nan,inf))
      constraints (IntNode l h _) = Just (Right (Left (l,h,Nothing)))
      constraints (BytesNode l h _) = Just (Right (Left (toInteger l,toInteger h,Just [])))
      constraints (StringNode l h rs _) = Just (Right (Left (toInteger l,toInteger h,Just rs)))
      constraints (BoolNode p _) = Just (Right (Right p))
      constraints (ContinuationNode p _ _) = Just (Right (Right p))
      propose root _ Nothing = (Nothing,root,Nothing)
      propose root seen (Just (xs,gs,n))
        | n <= (0 :: Int) = (Nothing,root,Nothing)
        | otherwise =
          let (ys,next) = Stream.copyPair gs xs root
              more = Just (xs,gs,n-1)
          in case ys of
            Just vs | Set.notMember vs seen -> (Just vs, next, more)
            _ -> propose next seen more
      generate parent v i seen pending
        | v == budget = pure Ok
        | otherwise = do
          let (prefix,root,remaining) = propose parent seen pending
              (src,next) | v+i == 0 && budget > 1 = (Simple,root)
                         | otherwise = let (s,t) = Stream.child root
                                       in (maybe (Random s) (\vs -> Prefix vs s) prefix,t)
          r <- call "generate" src False
          case r.verdict of
            Pass | null r.choices -> pure Ok
                 | otherwise ->
                     let xs = [(constraints x,value x) | x <- r.choices]
                         more | v >= 9 && isNothing prefix && not (null r.ranges) = Just (xs,r.ranges,5)
                              | otherwise = remaining
                     in generate next (v+1) i (Set.insert (map snd xs) seen) more
            Fail -> finish next r
            _ | v < 10 && i+1 >= 50 && not suppressed -> pure (Aborted (UnhealthyInput "filter_too_much"))
              | i+1 > 458+100*v -> pure (if v == 0 then GaveUp "unsatisfiable" else Ok)
              | otherwise -> generate next v (i+1) (Set.insert (map value r.choices) seen) remaining
  when (budget <= 0 || active `notElem` [[Generate],[Generate,Shrink]] ||
        opts.derandomize == Just True || opts.reportMultipleFailures == Just True)
    (throwIO (Invalid "unsupported settings"))
  initial <- case opts.seed of Just (SeedFixed n) -> pure n; _ -> randomIO
  generate (Stream.root initial) 0 0 Set.empty Nothing

replay :: Settings -> ReplayToken -> Property () -> IO Report
replay _ token = runReplay quiet (Just token) (TE.decodeUtf8 (tokenBlobOf token))

replayBlob :: Observer -> Text -> Property () -> IO Report
replayBlob observe = runReplay observe Nothing

runReplay :: Observer -> Maybe ReplayToken -> Text -> Property () -> IO Report
runReplay observe token blob body = report $ \counts -> do
  let expected = maybe "" replayTokenOrigin token
      diverged reason = pure $ Failures (FailureOutcome expected token Nothing
                            (Diverged (ReplayDivergence reason)) :| [])
  case token of
    Just t | replayTokenVersion t /= version -> diverged (IncompatibleVersions (replayTokenVersion t) version)
    _ -> do
      decoded <- catchJust sync (Tape.decode (TE.encodeUtf8 blob)) (const (pure Nothing))
      case decoded of
        Nothing -> diverged (InvalidReplayBlob "invalid tape")
        Just xs -> do
          r <- invoke counts observe body "final" (Replay xs) False
          case r.verdict of
            Interrupted -> diverged ReplayOverran
            Fail | isJust token && expected /= r.origin -> diverged (ChangedOrigin r.origin)
                 | otherwise -> pure (failure Nothing r)
            _ -> diverged DidNotReproduce
