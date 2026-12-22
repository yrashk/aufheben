module Hegel.Runner (check, replay, checkWith, replayBlob, Node(..), Verdict(..), Observer) where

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
import Hegel.Internal.Replay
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
data Row = Row { verdict :: Verdict, choices :: [Node], origin :: Text, evidence :: FailureEvidence }

version :: Text
version = "aufheben-haskell-0.1"

sync :: SomeException -> Maybe SomeException
sync e = case fromException e :: Maybe SomeAsyncException of
  Just _ -> Nothing
  Nothing -> Just e

invoke :: IORef Stats -> Observer -> Property () -> Text -> Source -> Bool -> IO Row
invoke counts observe (Property body) phase src eligible = do
  tc <- newIORef (Context src [] [])
  outcome <- tryJust sync (runReaderT body tc)
  ctx <- readIORef tc
  (status,key,msg) <- case outcome of
    Right () -> pure (Pass,"","")
    Left ex@(SomeException e) -> case fromException ex of
      Just Reject -> pure (Rejected,"","")
      Just Overrun -> pure (Interrupted,"","")
      Just (Invalid _) -> throwIO ex
      Nothing -> pure (Fail,T.pack (show (typeOf e)),T.pack (displayException e))
  let xs = reverse ctx.nodes
  modifyIORef' counts $ \s -> case status of
    Pass -> s{valid=s.valid+1}
    Fail -> s{failing=s.failing+1}
    Rejected -> s{invalid=s.invalid+1}
    Interrupted -> s
  observe phase xs status (eligible && status == Fail)
  pure (Row status xs key (FailureEvidence msg (reverse ctx.journal)))

report :: (IORef Stats -> IO Result) -> IO Report
report body = do
  ref <- newIORef (Stats 0 0 0)
  outcome <- catchJust sync (body ref) (pure . Aborted . Errored)
  counts <- readIORef ref
  pure (Report outcome counts Unstored [])

failure :: Maybe Bool -> Row -> Result
failure emit r = Failures (FailureOutcome r.origin (if emit == Just False then Nothing else Just token) Nothing (Captured r.evidence) :| [])
  where token = makeReplayToken version r.origin (Tape.encode (map value r.choices))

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
      finish r = do
        let xs = map value r.choices
            confirm phase vs = do
              row <- call phase (Replay vs) False
              unless (row.verdict == Fail && row.origin == r.origin && map value row.choices == vs)
                (throwIO (Invalid "unstable failure"))
              pure row
        replicateM_ 5 (confirm "unreported" xs)
        best <- case r.choices of
          [IntNode lo hi x] | Shrink `elem` active -> do
            y <- Shrink.integer lo hi x $ \n lower -> do
              -- The coarse branch-shape probe populates the cache before adoption.
              let coarse = lo == 0 && x <= 10 && n == 0
              row <- call "shrink" (Replay [Tape.Number n]) (lower && not coarse)
              pure (row.verdict == Fail && row.origin == r.origin)
            pure [Tape.Number y]
          _ -> pure xs
        failure opts.printBlob <$> confirm "final" best
      integerGroup xs@(_:_:_) = traverse (\case
        IntNode l h x -> Just ((l,h),x)
        _ -> Nothing) xs
      integerGroup _ = Nothing
      propose root seen (xs,n)
        | n <= (0 :: Int) = (Nothing,root,([],0))
        | otherwise =
          let (ys,next) = Stream.copyPair xs root
              more = (xs,n-1)
          in case ys of
            Just vs | Set.notMember vs seen -> (Just (map Tape.Number vs), next, more)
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
                 | Just xs <- integerGroup r.choices ->
                     let more = if v >= 9 && isNothing prefix then (xs,5) else remaining
                     in generate next (v+1) i (Set.insert (map snd xs) seen) more
                 | otherwise -> generate next (v+1) i seen remaining
            Rejected | v < 10 && i+1 >= 50 && not suppressed -> pure (Aborted (UnhealthyInput "filter_too_much"))
                     | i+1 > 458+100*v -> pure (if v == 0 then GaveUp "unsatisfiable" else Ok)
                     | otherwise -> generate next v (i+1) seen remaining
            Fail -> finish r
            Interrupted -> throwIO (Invalid "unexpected overrun")
  when (budget <= 0 || active `notElem` [[Generate],[Generate,Shrink]] ||
        opts.derandomize == Just True || opts.reportMultipleFailures == Just True)
    (throwIO (Invalid "unsupported settings"))
  initial <- case opts.seed of Just (SeedFixed n) -> pure n; _ -> randomIO
  generate (Stream.root initial) 0 0 Set.empty ([],0)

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
