{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE OverloadedRecordDot #-}
module Main where

import Control.Monad (unless)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString.Lazy.Char8 qualified as BS
import Data.Function ((&))
import Data.IORef
import Data.List.NonEmpty qualified as NE
import Data.Text qualified as T
import Hegel qualified as H
import Hegel.Gen qualified as G
import System.IO

get :: J.FromJSON a => J.Object -> J.Key -> a -> a
get o k fallback = case KM.lookup k o of
    Nothing -> fallback
    Just v -> case J.fromJSON v of
        J.Success x -> x
        J.Error e -> error e

event :: J.Value -> T.Text -> J.Value
event values verdict = J.object ["draws" J..= values, "verdict" J..= verdict]

body :: IORef [J.Value] -> J.Object -> H.Property ()
body ref p = do
    liftIO $ modifyIORef' ref (event (J.toJSON ([] :: [Int])) "interrupted" :)
    let n k = get p k (0 :: Int)
        ints a b = G.int & G.min a & G.max b & G.build
        gen = ints (n "lo") (n "hi")
        single x = (J.toJSON [x], x)
    (values, x) <- case get p "kind" ("" :: T.Text) of
        "integer" -> single <$> H.forAll gen
        "boolean" -> do
            b <- H.forAll (G.bool & G.build)
            pure (J.toJSON [b], 0)
        "weighted" -> do
            b <- H.forAll (G.bool & G.weighted (get p "p" 0.5) & G.build)
            pure (J.toJSON [b], 0)
        "affine" -> single <$> H.forAll (fmap (\v -> v * n "scale" + n "offset") gen)
        "dependent" -> do
            a <- H.forAll gen
            b <- H.forAll gen
            c <- H.forAll (ints (min a b) (max a b))
            pure (J.toJSON [a,b,c], a)
        "list" -> do
            xs <- H.forAll (G.list gen & G.minSize (n "minimum") & G.maxSize (n "maximum") & G.build)
            pure (J.toJSON [xs], sum xs)
        _ -> error "unsupported program"
    let reject = (get p "even_only" False && odd x) || x `rem` get p "multiple_of" 1 /= 0
        failed = KM.member "fail_at" p && x >= n "fail_at" && x <= get p "fail_through" x
        verdict = if reject then "reject" else if failed then "fail" else "pass"
    liftIO $ modifyIORef' ref (\es -> event values verdict : drop 1 es)
    H.assume (not reject)
    H.assert (not failed) "baseline counterexample"

settings :: H.Settings
settings = H.def { H.database = Just H.DatabaseDisabled, H.derandomize = Just False,
                   H.phases = Just [H.Generate, H.Shrink], H.verbosity = Just H.Quiet,
                   H.reportMultipleFailures = Just False, H.printBlob = Just True }

run :: T.Text -> J.Object -> IO J.Value
run envelope req = do
    ref <- newIORef []
    let p = get req "program" KM.empty
        s = settings { H.seed = Just (H.SeedFixed (get req "seed" 0)),
                       H.testCases = Just (get req "budget" 1),
                       H.suppressHealthCheck = Just [H.FilterTooMuch | get p "suppress_filter" False] }
        prop = body ref p
    report <- if KM.member "blob" req then do
        let token = H.decodeReplayToken (envelope <> get req "blob" "")
        H.replay s (either (error . show) id token) prop
      else H.check s prop
    events <- reverse <$> readIORef ref
    let status :: T.Text
        status = case report.result of
            H.Ok -> "pass"
            H.Failures failures -> case (NE.head failures).failureEvidence of
                H.Diverged _ -> "diverged"
                _ -> "fail"
            H.GaveUp _ -> "unsatisfiable"
            H.Aborted (H.UnhealthyInput _) -> "health_check"
            H.Aborted err -> T.pack (show err)
    pure (J.object ["trace" J..= events, "status" J..= status])

main :: IO ()
main = do
    hSetBuffering stdout LineBuffering
    -- Learn the actual origin and engine version for this assertion from a
    -- one-case failure. Every replay replaces the probe blob with the fixture.
    ref <- newIORef []
    probe <- H.check settings {H.testCases = Just 1, H.seed = Just (H.SeedFixed 1)}
        (body ref (KM.fromList [("kind", J.String "integer"),("fail_at", J.toJSON (0 :: Int))]))
    let H.Failures fs = probe.result
        Just token = (NE.head fs).failureReplayToken
        (envelope, _) = T.breakOnEnd ":" (H.encodeReplayToken token)
    BS.putStrLn (J.encode (J.object ["core" J..= H.replayTokenVersion token]))
    let loop = do
            done <- isEOF
            unless done $ do
                line <- getLine
                req <- either fail pure (J.eitherDecode (BS.pack line))
                run envelope req >>= BS.putStrLn . J.encode
                loop
    loop
