module TestSupport (failureNotes,noteKind,noteText) where
import Data.Foldable
import Hegel.Report

failureNotes :: Result -> [Note]
failureNotes (Failures fs) = concat [r.notes | f <- toList fs, Captured r <- [f.failureEvidence]]
failureNotes _ = []
