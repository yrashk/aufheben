module Hegel.Report where

import Control.Exception
import Data.List.NonEmpty (NonEmpty)
import Data.Text (Text)
import Hegel.Replay

data Stats = Stats { valid, invalid, failing :: !Int } deriving Show
data Report = Report { result :: Result, stats :: Stats, reproduction :: Reproduction,
                       engineOutput :: [Text] } deriving Show
data Reproduction = Unstored | Unreproducible deriving (Eq,Show)
data Result = Ok | Failures (NonEmpty FailureOutcome) | GaveUp Text | Aborted Abort deriving Show
data Abort = Errored SomeException | UnhealthyInput Text deriving Show
data FailureOutcome = FailureOutcome
  { failureOrigin :: Text, failureReplayToken :: Maybe ReplayToken,
    failureCaveat :: Maybe Text, failureEvidence :: FailureEvidenceStatus } deriving Show
data FailureEvidenceStatus = Captured FailureEvidence | Uncaptured | Diverged ReplayDivergence deriving Show
data FailureEvidence = FailureEvidence { message :: Text, notes :: [Note] } deriving Show
newtype ReplayDivergence = ReplayDivergence { replayReason :: ReplayReason } deriving (Show,Eq)
data ReplayReason = DidNotReproduce | ReplayOverran | ChangedOrigin Text
                  | InvalidReplayBlob Text | IncompatibleVersions Text Text deriving (Show,Eq)
data Note = Note { noteKind :: NoteKind, noteText :: Text } deriving Show
data NoteKind = Drawn | Annotation deriving (Eq,Show)
isDrawn :: NoteKind -> Bool
isDrawn = (==Drawn)
newtype PropertyFailed = PropertyFailed Report deriving Show
instance Exception PropertyFailed
