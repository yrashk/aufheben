module Main where

import BasicProperties qualified
import FloatProperties qualified
import Control.Monad
import Control.Monad.IO.Class
import Data.Bits qualified as Bits
import Data.ByteString qualified as BS
import Data.Function
import Data.Int
import Data.IORef
import Data.List (isSubsequenceOf, sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import GHC.Float (castDoubleToWord64,float2Double)
import Hegel.Runner qualified as R
import Data.List.NonEmpty qualified as NE
import Data.Text qualified as T
import Data.Word
import Hegel qualified as H
import Hegel.Gen qualified as G
import Test.Hspec
import TestSupport

main :: IO ()
main = hspec $ do
  describe "Zizek basic properties" BasicProperties.spec
  describe "Cloned streams" $ do
    let opts = H.def{H.seed=Just (H.SeedFixed 1452554), H.testCases=Just 32}
    it "keeps changes across passes until both integer fields can move" $ do
      accepted <- newIORef []
      let config = opts{H.seed=Just (H.SeedFixed 4692518261526596897),H.testCases=Just 33}
          observe "shrink" [R.CloneNode [R.IntNode _ _ x,R.IntNode _ _ y] _] _ True =
            modifyIORef' accepted ((x,y):)
          observe _ _ _ _ = pure ()
      H.Failures _ <- H.result <$> R.checkWith observe config (do
        child <- H.clone
        H.inChild child $ do
          x <- H.forAll (G.integer (-30) 30)
          y <- H.forAll (G.integer (-30) 30)
          H.assert (x+y < 1 || x+y > 2) "window")
      moves <- reverse <$> readIORef accepted
      moves `shouldSatisfy` isSubsequenceOf [(-2,4),(-2,3),(-1,2)]
    it "saves repeated bytes across the old 1,024-byte limit" $ do
      let repeated prefix offset top = prefix + Bits.shiftL prefix (8*offset) + Bits.bit top
          record x = R.consumedBlob [R.IntNode x x x]
      record (repeated 0x01000100010001000100 1004 8112) `shouldBe`
        "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER"
      record (repeated 91020243411355680035258945 4050 32680) `shouldBe`
        "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
    it "limits the code length alphabet to seven bits for a signed list" $ do
      let xs = [-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983, -8, 12456, 27038, -2876, -371, 6469, 2019, -407, -29, -20379, -24741, 335, -981, -32768, 20419, -571, 17403, 8989, -3263]
      R.consumedBlob (map (R.IntNode (-32768) 32767) xs) `shouldBe`
        "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
    it "encodes lazy matches and wide child tapes byte for byte" $ do
      let number = R.IntNode 0 (Bits.bit 1010)
          child xs = R.CloneNode xs []
          x = Bits.bit 480
          y = Bits.bit 1007
          wrapped = iterate (\xs -> [child xs]) [number y,number (y+1)] !! 4
      R.consumedBlob [child [number x,number (x+1)]] `shouldBe` "AXicpcwxDQBACMDA9pNf8IR/W5DgAG7oWIH/OkRy4yxkzwI8IgCa"
      R.consumedBlob (replicate 2 (child [number x])) `shouldBe` "AXicrcwxEQAACMPAlDsWPOHfFnhoM2T8Alo/ZvFSyjk/LgCf"
      R.consumedBlob wrapped `shouldBe` "AXicxc6xEQAABMXQfHcaSzM6hcYEUrw6AlwXG4jkudoJ8VjRNe8CLg=="
    it "keeps sibling slots in creation order and evidence in draw order" $ do
      let first = R.CloneNode [R.IntNode 0 10 3] []
          second = R.CloneNode [R.BoolNode 0.5 True] []
          blob = R.consumedBlob [first,second,R.IntNode 0 10 6]
          body = do
            a <- H.clone
            b <- H.clone
            flag <- H.inChild b (H.forAll (G.build G.bool))
            x <- H.forAll (G.integer 0 10)
            y <- H.inChild a (H.forAll (G.integer 0 10))
            H.assert (not flag || x+y /= 9) "sibling order"
      events <- newIORef []
      let observe _ xs _ _ = writeIORef events xs
      H.Failures fs <- H.result <$> R.replayBlob observe blob body
      H.Captured evidence <- pure (NE.head fs).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["True","6","3"]
      (R.consumedBlob <$> readIORef events) `shouldReturn` blob
    it "shrinks a grandchild, replays the token and detects a changed threshold" $ do
      let body limit = do
            child <- H.clone
            nested <- H.inChild child H.clone
            x <- H.inChild nested (H.forAll (G.integer 0 100))
            H.assert (x < limit) "nested"
      H.Failures fs <- H.result <$> H.check opts (body 4)
      Just token <- pure (NE.head fs).failureReplayToken
      H.Failures same <- H.result <$> H.replay opts token (body 4)
      H.Captured evidence <- pure (NE.head same).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["4"]
      H.Failures changed <- H.result <$> H.replay opts token (body 5)
      H.Diverged divergence <- pure (NE.head changed).failureEvidence
      divergence.replayReason `shouldBe` H.DidNotReproduce
    it "rejects child handles retained across callbacks" $ do
      ref <- newIORef Nothing
      H.Aborted (H.Errored _) <- H.result <$> H.check opts (do
        old <- liftIO (readIORef ref)
        case old of
          Nothing -> H.clone >>= liftIO . writeIORef ref . Just
          Just child -> H.inChild child (void (H.forAll (G.integer 0 1))))
      pure ()
  describe "Zizek floating-point generators" FloatProperties.spec
  describe "Floating choices" $ do
    let opts = H.def{H.seed=Just (H.SeedFixed 1452096), H.testCases=Just 128}
    it "applies typed bounds and permits overriding exclusive endpoints" $ H.check_ opts $ do
      x <- H.forAll (G.float & G.exclusiveMin 1 & G.min (-1) & G.exclusiveMax 1 & G.build)
      y <- H.forAll (G.double & G.disallowInfinity & G.disallowNan & G.build)
      H.assert (x >= -1 && x < 1 && not (isNaN y || isInfinite y)) "bounds"
    it "rejects a positive-zero lower bound above negative zero" $ do
      H.Aborted (H.Errored _) <- H.result <$> H.check opts
        (void (H.forAll (G.double & G.min 0 & G.max (-0.0) & G.build)))
      pure ()
    it "keeps payloads and zero signs through the raw tape codec" $ do
      let inf = 1/0
      forM_ [0,0x8000000000000000,0x7ff0000000000123,0xfff8000000000123] $ \bits -> do
        events <- newIORef []
        let nodes = [R.FloatNode (-inf) inf (encodeFloat 1 (-1074)) True True bits]
            observe _ xs _ _ = writeIORef events xs
        H.Failures fs <- H.result <$> R.replayBlob observe (R.consumedBlob nodes) (do
          x <- H.forAll (G.build G.double)
          H.assert (castDoubleToWord64 x /= bits) "payload")
        readIORef events `shouldReturn` nodes
        case (NE.head fs).failureEvidence of
          H.Captured _ -> pure ()
          _ -> expectationFailure "raw bits changed"
    it "replays the raw choice before narrowing and rejects a changed predicate" $ do
      let blob = "AAEAAAACNQXqTEdiT84="
          body changed = do
            x <- H.forAll (G.build G.float)
            H.assert (changed || castDoubleToWord64 (float2Double x) /= 0x47ed891d20000000) "projection"
      H.Failures fs <- H.result <$> R.replayBlob (\_ _ _ _ -> pure ()) blob (body False)
      Just token <- pure (NE.head fs).failureReplayToken
      H.Failures changed <- H.result <$> H.replay opts token (body True)
      case (NE.head changed).failureEvidence of
        H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
        _ -> expectationFailure "changed predicate reproduced"
  describe "Opaque byte and scalar choices" $ do
    let opts = H.def{H.seed=Just (H.SeedFixed 1452059), H.testCases=Just 128}
    it "distinguishes an unused text suffix from a consumed non-scalar word" $ do
      let replay blob consume = do
            H.Failures fs <- H.result <$> R.replayBlob (\_ _ _ _ -> pure ()) blob (do
              _ <- H.forAll (G.build G.bool)
              when consume (void (H.forAll (G.text Nothing 1 1)))
              H.assert False "fail")
            pure (NE.head fs).failureEvidence
      -- A true flag followed by a surrogate endpoint or an out-of-range word.
      forM_ ["AAIAAAABAQQBAAAAANgAAA==", "AAIAAAABAQQBAAAA/98AAA==",
             "AAIAAAABAQQBAAAAAAARAA==", "AAIAAAABAQQBAAAA/////w=="] $ \blob -> do
        H.Captured _ <- replay blob False
        H.Diverged (H.ReplayDivergence H.ReplayOverran) <- replay blob True
        pure ()
      H.Diverged (H.ReplayDivergence (H.InvalidReplayBlob _)) <- replay "AAIAAAABAQQBAAAAANgA" False
      pure ()
    it "counts bytes and Unicode scalars independently" $ H.check_ opts $ do
      b <- H.forAll (G.binary 255 514)
      s <- H.forAll (G.text (Just "a!0🙂🙂") 2 12)
      H.assert (BS.length b >= 255 && BS.length b <= 514) "byte length"
      H.assert (T.length s >= 2 && T.length s <= 12 && T.all (`elem` ("a!0🙂" :: String)) s) "alphabet"
    it "splits surrogates and includes and excludes individual scalars" $ H.check_ opts $ do
      c <- H.forAll (G.characters 0xd7ff 0xe001 0x10ffff "A" "\xe000")
      H.assert (c `elem` ("A\xd7ff\xe001" :: String)) "character range"
    it "does not double-count two inclusions inside a wider interval" $ do
      events <- newIORef []
      let observe _ nodes _ _ = modifyIORef' events (nodes:)
          s = H.def{H.seed=Just (H.SeedFixed 2148698493665118744), H.testCases=Just 1}
      H.Ok <- H.result <$> R.checkWith observe s (void (H.forAll (G.characters 0 64 127 "09" "")))
      readIORef events `shouldReturn` [[R.StringNode 1 1 [(0,64)] "\x04"]]
    it "replays opaque bytes and supplementary scalars, then rechecks the predicate" $ do
      events <- newIORef []
      let observe _ nodes _ _ = modifyIORef' events (nodes:)
          bytes = BS.pack [0,255]
          tape = [R.BytesNode 2 2 bytes,R.StringNode 1 1 [(128578,128578)] "🙂"]
          body changed = do
            b <- H.forAll (G.binary 2 2)
            c <- H.forAll (G.characters 128578 128578 0x10ffff "" "")
            H.assert (changed || b /= bytes || c /= '🙂') "opaque replay"
      H.Failures fs <- H.result <$> R.replayBlob observe (R.consumedBlob tape) (body False)
      readIORef events `shouldReturn` [tape]
      Just token <- pure (NE.head fs).failureReplayToken
      H.Failures changed <- H.result <$> H.replay opts token (body True)
      case (NE.head changed).failureEvidence of
        H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
        _ -> expectationFailure "changed predicate reproduced"
    it "stops after one empty alphabet without recording a choice" $ do
      events <- newIORef []
      let observe _ nodes _ _ = modifyIORef' events (nodes:)
      H.Ok <- H.result <$> R.checkWith observe opts (void (H.forAll (G.text (Just "") 0 5)))
      readIORef events `shouldReturn` [[]]
  describe "Network and UUID choices" $ do
    let opts = H.def{H.seed=Just (H.SeedFixed 1452032), H.testCases=Just 128}
    it "keeps the final IPv4 subnet and singleton in unsigned range" $ do
      H.check_ opts $ do
        x <- H.forAll (G.ipv4Network 0xfffffffe 31)
        y <- H.forAll (G.ipv4Network 0xffffffff 32)
        H.assert (x >= 0xfffffffe && y == maxBound) "upper subnet"
      H.Aborted (H.Errored _) <- H.result <$> H.check opts (void (H.forAll (G.ipv4Network 1 24)))
      pure ()
    it "draws both families while keeping IPv6 in 128 bits" $ do
      families <- newIORef Set.empty
      H.check_ opts $ do
        address <- H.forAll G.ipAddress
        case address of
          G.IPv4 _ -> liftIO (modifyIORef' families (Set.insert False))
          G.IPv6 x -> do
            liftIO (modifyIORef' families (Set.insert True))
            H.assert (0 <= x && x < Bits.bit 128) "IPv6"
      readIORef families `shouldReturn` Set.fromList [False,True]
    it "sets the UUID version and variant while preserving the original choices" $ do
      forM_ [1..5] $ \version -> H.check_ opts $ do
        x <- H.forAll (G.uuid (Just version) False)
        H.assert (Bits.shiftR x 76 `mod` 16 == toInteger version) "version"
        H.assert (Bits.shiftR x 62 `mod` 4 == 2) "variant"
      events <- newIORef []
      let observe _ nodes _ _ = modifyIORef' events (nodes:)
          property target = do
            x <- H.forAll (G.uuid (Just 4) False)
            H.assert (x /= target) "uuid"
          packed = Bits.shiftL 4 76 + Bits.bit 63
      H.Failures fs <- H.result <$> R.checkWith observe opts (property packed)
      Just token <- pure (NE.head fs).failureReplayToken
      nodes:_ <- readIORef events
      nodes `shouldBe` replicate 2 (R.IntNode 0 (Bits.bit 64-1) 0)
      H.Failures changed <- H.result <$> H.replay H.def token (property 0)
      H.Diverged divergence <- pure (NE.head changed).failureEvidence
      divergence.replayReason `shouldBe` H.DidNotReproduce
    it "uses the explicit nil branch and remaps an unversioned zero pair to one" $ do
      values <- newIORef []
      H.check_ opts $ do
        x <- H.forAll (G.uuid Nothing False)
        y <- H.forAll (G.uuid Nothing True)
        H.assert (x > 0 && x < Bits.bit 128) "non-nil UUID"
        liftIO (modifyIORef' values ((x,y):))
      examples <- reverse <$> readIORef values
      take 1 examples `shouldBe` [(1,1)]
      any ((==0) . snd) examples `shouldBe` True
  describe "Counted integer draws" $ do
    it "keeps one positive reading" $ mapM_ (\seed -> do
      let opts = H.def{H.seed=Just (H.SeedFixed seed), H.testCases=Just 1}
      H.Failures fs <- H.result <$> H.check opts (do
        xs <- H.forAll (G.counted 10 False)
        H.assert (sum xs == 0) "total")
      H.Captured evidence <- pure (NE.head fs).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["[1]"]) [38,275]
    it "shrinks a filtered sum to zero readings" $ do
      let opts = H.def{H.seed=Just (H.SeedFixed 275), H.testCases=Just 1}
      H.Failures fs <- H.result <$> H.check opts (do
        xs <- H.forAll (G.counted 10 False)
        H.assume (sum xs `mod` 13 == 0)
        H.assert (sum xs > 13) "total")
      H.Captured evidence <- pure (NE.head fs).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["[]"]
    it "confirms the first failing total without shrinking" $ do
      let opts = H.def{H.seed=Just (H.SeedFixed 275), H.testCases=Just 1, H.phases=Just [H.Generate]}
          meter shared = do
            xs <- H.forAll (G.counted 10 shared)
            H.assert (sum xs < 13) "total"
      calls <- newIORef []
      let observe phase _ _ _ = modifyIORef' calls (phase:)
      H.Failures fs <- H.result <$> R.checkWith observe opts (meter False)
      H.Captured evidence <- pure (NE.head fs).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["[7,3,3]"]
      reverse <$> readIORef calls `shouldReturn` ["generate","unreported","unreported","unreported","unreported","final"]
      H.check_ opts (meter True)
    it "sums only the readings consumed by the replay" $ do
      let blob = "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="
      H.Failures fs <- H.result <$> R.replayBlob (\_ _ _ _ -> pure ()) blob (do
        xs <- H.forAll (G.counted 8 True)
        H.assume (sum xs `mod` 7 == 0)
        H.assert (sum xs /= 7) "exactly seven")
      H.Captured evidence <- pure (NE.head fs).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["[3,4]"]
    it "replays a short suffix with a wide maximum" $ do
      let blob = "AXicY2YAAi5GIMEEoRghlCIAAlUASQ=="
          runBound hi = R.replayBlob (\_ _ _ _ -> pure ()) blob $ do
            xs <- H.forAll (G.counted hi True)
            H.assert (xs /= [1,33]) "two readings"
      H.Failures fs <- H.result <$> runBound 66
      H.Captured evidence <- pure (NE.head fs).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["[1,33]"]
      H.Failures changed <- H.result <$> runBound 65
      H.Diverged _ <- pure (NE.head changed).failureEvidence
      pure ()
    it "scales each element bound by the actual count" $ do
      let opts = H.def{H.seed=Just (H.SeedFixed 1452031), H.testCases=Just 256}
      H.check_ opts $ do
        xs <- H.forAll (G.counted 65 True)
        let n = toInteger (length xs)
        H.assert (n <= 65 && all (\x -> x >= 0 && x*n <= 65) xs) "sized suffix"
    it "discovers the first failing count after rejection and replays the suffix" $ do
      let opts = H.def{H.seed=Just (H.SeedFixed 55), H.testCases=Just 32}
          check threshold = do
            xs <- H.forAll (G.counted 6 True)
            H.assume (length xs `mod` 3 == 0)
            H.assert (length xs < threshold) "multiple of three"
      H.Failures fs <- H.result <$> H.check opts (check 1)
      Just token <- pure (NE.head fs).failureReplayToken
      H.Failures same <- H.result <$> H.replay H.def token (check 1)
      H.Captured evidence <- pure (NE.head same).failureEvidence
      map H.noteText evidence.notes `shouldBe` ["[0,0,0]"]
      H.Failures changed <- H.result <$> H.replay H.def token (check 4)
      H.Diverged divergence <- pure (NE.head changed).failureEvidence
      divergence.replayReason `shouldBe` H.DidNotReproduce
    it "records duplicate reductions before deleting the whole suffix" $ do
      events <- newIORef []
      let opts = H.def{H.seed=Just (H.SeedFixed 16), H.testCases=Just 1}
          observe _ xs _ accepted = modifyIORef' events ((xs,accepted):)
      H.Failures _ <- H.result <$> R.checkWith observe opts (do
        _ <- H.forAll (G.counted 11 False)
        H.assert False "always")
      trace <- reverse <$> readIORef events
      length trace `shouldBe` 74
      [n | (R.IntNode _ _ n:_,True) <- trace] `shouldBe` [11,11,11,0]
  describe "Recursive binary trees" $ do
    it "replays a completed leaf discarded before the failing pair" $ do
      let blob = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
          g = G.binaryTree 2 11 (G.integer (-3) 3) (+)
          property expected = H.forAll g >>= \x -> H.assert (x /= expected) "tree"
      events <- newIORef []
      let observe _ xs _ _ = modifyIORef' events (xs:)
      H.Failures fs <- H.result <$> R.replayBlob observe blob (property 3)
      Just token <- pure (NE.head fs).failureReplayToken
      [nodes] <- readIORef events
      length nodes `shouldBe` 11
      nodes !! 4 `shouldBe` R.ContinuationNode 0.5 False True
      R.consumedBlob nodes `shouldBe` blob
      H.Failures changed <- H.result <$> H.replay H.def token (property (-2))
      case (NE.head changed).failureEvidence of
        H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
        other -> fail (show other)
    it "retains the target in the root span when copying child draws" $ do
      let opts = H.def{H.seed=Just (H.SeedFixed 3812040369152456223), H.testCases=Just 12}
      results <- newIORef []
      H.check_ opts $ do
        x <- H.forAll (G.binaryTree 1 127 (G.integer 1 1) (+))
        liftIO $ modifyIORef' results (x:)
      xs <- readIORef results
      length xs `shouldBe` 12
      take 1 xs `shouldBe` [1]
    it "limits leaves and depth across fresh draws" $ do
      let opts = H.def{H.seed=Just (H.SeedFixed 1451970), H.testCases=Just 256}
          leaf = pure (1::Int,0::Int)
          combine (n,x) (m,y) = (n+m,1+max x y)
      H.check_ opts $ do
        (count,depth) <- H.forAll (G.binaryTree 5 7 leaf combine)
        H.assert (1 <= count && count <= 7 && depth <= 5) "tree limits"
  describe "Native scalar behavior" $ do
    let s = H.def{H.seed=Just (H.SeedFixed 19), H.testCases=Just 64}
        threshold t = do
          x <- H.forAll (G.integer 0 255)
          H.assume (even x)
          H.assert (x < t) "threshold"
        requireFailure r = case H.result r of
          H.Failures fs -> pure (NE.head fs)
          _ -> fail (show r)
    it "mutates compatible pairs before deriving the last interval" $ do
      let bit = H.forAll (G.integer 0 1)
          dependent = do
            a <- bit
            b <- bit
            c <- H.forAll (G.integer (min a b) (max a b))
            H.assert (min a b <= c && c <= max a b) "outside dependent interval"
      events <- newIORef []
      let observe _ xs _ _ = modifyIORef' events (xs:)
      H.Ok <- H.result <$> R.checkWith observe
        s{H.seed=Just (H.SeedFixed 15755400384264957320),H.testCases=Just 11} dependent
      history <- reverse <$> readIORef events
      drop 9 history `shouldBe`
        [[R.IntNode 0 1 1, R.IntNode 0 1 0, R.IntNode 0 1 0],
         [R.IntNode 0 1 1, R.IntNode 0 1 1, R.IntNode 1 1 1]]
      -- A recorded [0,0,1] is invalid when the last interval becomes [0,0].
      f <- requireFailure =<< H.check s (do
        forM_ [0,0,1] $ \x -> H.forAll (G.integer x x)
        H.assert False "fail")
      Just token <- pure f.failureReplayToken
      stale <- requireFailure =<< H.replay s token (dependent >> H.assert False "fail")
      case stale.failureEvidence of
        H.Diverged (H.ReplayDivergence H.ReplayOverran) -> pure ()
        _ -> expectationFailure (show stale)
    it "writes the reference dynamic block for a 65-byte integer" $ do
      let x = 2^(511::Int)+2
      f <- requireFailure =<< H.check s (H.forAll (G.integer x x) >> H.assert False "wide")
      Just token <- pure f.failureReplayToken
      last (T.splitOn ":" (H.encodeReplayToken token)) `shouldBe` "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw=="
    it "shrinks and round-trips generated thresholds" $ H.check_ s $ do
      t <- H.forAll (G.integer 1 50)
      liftIO $ do
        r <- H.check s (threshold t)
        f <- requireFailure r
        let expected = [T.pack (show (t + mod t 2))]
        map noteText (failureNotes r.result) `shouldBe` expected
        Just token <- pure f.failureReplayToken
        let text = H.encodeReplayToken token
        H.decodeReplayToken text `shouldBe` Right token
        again <- H.replay s token (threshold t)
        map noteText (failureNotes again.result) `shouldBe` expected
        stale <- requireFailure =<< H.replay s token (threshold 256)
        case stale.failureEvidence of
          H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
          _ -> expectationFailure (show stale)
    it "reduces integer pairs and replays against a changed sum threshold" $ do
      let failsAt t = do
            xs <- H.forAll (G.list 2 2 (G.integer 0 9))
            H.assert (sum xs < t) "sum"
      forM_ [0..15] $ \seed -> do
        r <- H.check s{H.seed=Just (H.SeedFixed seed),H.testCases=Just 128} (failsAt 12)
        map noteText (failureNotes r.result) `shouldBe` ["[3,9]"]
        f <- requireFailure r
        Just token <- pure f.failureReplayToken
        again <- H.replay s token (failsAt 12)
        map noteText (failureNotes again.result) `shouldBe` ["[3,9]"]
        fixed <- requireFailure =<< H.replay s token (failsAt 13)
        case fixed.failureEvidence of
          H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
          _ -> expectationFailure (show fixed)
    it "keeps both interrupted deletions and adopts a cached failing pair silently" $ do
      events <- newIORef []
      let observe phase xs verdict ok = modifyIORef' events ((phase,xs,verdict,ok):)
      r <- R.checkWith observe s{H.seed=Just (H.SeedFixed 0),H.testCases=Just 32} $ do
        xs <- H.forAll (G.list 2 2 (G.integer 0 5))
        H.assert (sum xs < 1) "sum"
      history <- reverse <$> readIORef events
      history !! 7 `shouldBe` ("shrink",[R.IntNode 0 5 0,R.IntNode 0 5 1],R.Fail,False)
      take 2 (drop 10 history) `shouldBe` replicate 2 ("shrink",[R.IntNode 0 5 1],R.Interrupted,False)
      [() | (_,_,_,True) <- history] `shouldBe` []
      map noteText (failureNotes r.result) `shouldBe` ["[0,1]"]
    it "counts pair improvements separately from unsuccessful probes" $ do
      events <- newIORef []
      let hi = 2^(60::Int)
          observe phase _ _ ok = when (phase == "shrink") $ modifyIORef' events (ok:)
      r <- R.checkWith observe s{H.seed=Just (H.SeedFixed 17511437125488159440),H.testCases=Just 31} $ do
        xs <- H.forAll (G.list 2 2 (G.integer 0 hi))
        H.assert (sum xs <= hi) "sum"
      attempts <- readIORef events
      length attempts `shouldBe` 1092
      length (filter id attempts) `shouldBe` 500
      take 1 attempts `shouldBe` [True]
      map noteText (failureNotes r.result) `shouldBe` ["[33554432,1152921504573292545]"]
    it "keeps the repeated interruption after deleting down to the minimum" $ do
      events <- newIORef []
      let observe phase nodes verdict ok = modifyIORef' events ((phase,nodes,verdict,ok):)
      r <- R.checkWith observe s{H.seed=Just (H.SeedFixed 12128749746589158075),H.testCases=Just 1} $ do
        xs <- H.forAll (G.list 2 10 (G.integer 0 1))
        H.assert (sum xs == 0) "sum"
      history <- reverse <$> readIORef events
      let marker = R.ContinuationNode (1-1/6) True True
      take 2 (drop 18 history) `shouldBe`
        replicate 2 ("shrink",[marker,R.IntNode 0 1 1,marker],R.Interrupted,False)
      map noteText (failureNotes r.result) `shouldBe` ["[0,1]"]
    it "redistributes variable list failures and changes replay thresholds" $ do
      forM_ [0..11] $ \seed -> do
        let failsAt t = do
              xs <- H.forAll (G.list (fromIntegral (seed `mod` 3)) 5 (G.integer 0 6))
              H.assert (sum xs < t) "sum"
        r <- H.check s{H.seed=Just (H.SeedFixed seed),H.testCases=Just 128} (failsAt 13)
        map noteText (failureNotes r.result) `shouldBe` ["[1,6,6]"]
        f <- requireFailure r
        Just token <- pure f.failureReplayToken
        again <- H.replay s token (failsAt 13)
        map noteText (failureNotes again.result) `shouldBe` ["[1,6,6]"]
        fixed <- requireFailure =<< H.replay s token (failsAt 14)
        case fixed.failureEvidence of
          H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
          _ -> expectationFailure (show fixed)
    it "keeps a productive individual pass ahead of idle group lowering after deletion" $ do
      events <- newIORef []
      let observe _ nodes _ _ = modifyIORef' events ([x | R.IntNode _ _ x <- nodes]:)
      r <- R.checkWith observe s{H.seed=Just (H.SeedFixed 1451900),H.testCases=Just 3} $ do
        xs <- H.forAll (G.list 3 5 (G.integer 0 3))
        H.assert (sum xs < 9) "sum"
      history <- reverse <$> readIORef events
      length history `shouldBe` 198
      take 3 (drop 130 history) `shouldBe` [[3,3,3],[3,0,3],[3,1,3]]
      history !! 136 `shouldBe` [1,1,1]
      map noteText (failureNotes r.result) `shouldBe` ["[3,3,3]"]
    it "checks forced marker windows for minima from three through five" $ do
      forM_ [(3,4,1,1,1451872,1,35,22),
             (4,7,4,3,668900221,3,123,88),
             (5,8,4,4,8622777460,8,146,88)] $
        \(lo,hi,bound,limit,seed,budget,calls,interruptions) -> do
          events <- newIORef []
          let observe _ _ verdict _ = modifyIORef' events (verdict:)
          r <- R.checkWith observe s{H.seed=Just (H.SeedFixed seed),H.testCases=Just budget} $ do
            xs <- H.forAll (G.list lo hi (G.integer 0 bound))
            H.assert (sum xs < limit) "sum"
          history <- readIORef events
          length history `shouldBe` calls
          length (filter (== R.Interrupted) history) `shouldBe` interruptions
          let expected = replicate (lo-1) 0 ++ [limit]
          map noteText (failureNotes r.result) `shouldBe` [T.pack (show expected)]
    it "rejects malformed and incompatible replay tokens" $ do
      forM_ ["hegel-replay:other:61:AAAA","hegel-replay:aufheben-haskell-0.1:61:bad!"] $ \txt -> do
        Right tok <- pure (H.decodeReplayToken txt)
        f <- requireFailure =<< H.replay s tok (threshold 10)
        case f.failureEvidence of
          H.Diverged _ -> pure ()
          _ -> expectationFailure (show f)
    it "uses the full bounded range for each type" $ H.check_ s $ do
      a <- H.forAll (G.int8 & G.min 126 & G.build)
      b <- H.forAll (G.word8 & G.min 254 & G.build)
      c <- H.forAll (G.int64 & G.max (minBound+1) & G.build)
      d <- H.forAll (G.word64 & G.min (maxBound-1) & G.build)
      H.assert (a >= 126 && b >= 254 && c <= (minBound::Int64)+1 && d >= (maxBound::Word64)-1) "bounds"
    it "distinguishes health checks and exhaustion" $ do
      let body = H.forAll (G.build G.bool) >> H.discard
      H.Aborted (H.UnhealthyInput _) <- H.result <$> H.check s body
      H.GaveUp _ <- H.result <$> H.check s{H.suppressHealthCheck=Just [H.FilterTooMuch]} body
      pure ()
    it "observes the coarse probe separately from cached adoption" $ do
      forM_ [(0,10,False),(4,11,True)] $ \(seed,initial,accepted) -> do
        events <- newIORef []
        let observe phase xs _ ok = modifyIORef' events ((phase,xs,ok):)
        r <- R.checkWith observe s{H.seed=Just (H.SeedFixed seed),H.testCases=Just 1} $ do
          _ <- H.forAll (G.integer 0 12)
          H.assert False "always fails"
        history <- reverse <$> readIORef events
        take 1 history `shouldBe` [("generate",[R.IntNode 0 12 initial],False)]
        take 1 (drop 6 history) `shouldBe` [("shrink",[R.IntNode 0 12 0],accepted)]
        map noteText (failureNotes r.result) `shouldBe` ["0"]
    it "preserves large inverse-CDF values exactly" $ do
      forM_ [(-144115188075855872,-2251799813685248,5988766288984018548,7,-7289662261634493),
             (-4611686018427387904,-9007199254740992,14876075230990966752,6,-53823880805467624)] $
        \(lo,hi,seed,index,expected) -> do
          draws <- newIORef []
          H.check_ s{H.seed=Just (H.SeedFixed seed),H.testCases=Just 8} $ do
            x <- H.forAll (G.integer lo hi)
            liftIO $ modifyIORef' draws (x:)
          xs <- reverse <$> readIORef draws
          xs !! index `shouldBe` expected
    it "checks the neighbor before the next magnitude pass" $ do
      events <- newIORef []
      let observe _ xs _ _ = modifyIORef' events (xs:)
      r <- R.checkWith observe s{H.seed=Just (H.SeedFixed 52),H.testCases=Just 1} $ do
        x <- H.forAll (G.integer (-170) (-1))
        H.assume (rem x 5 == 0)
        H.assert (x > -26) "reflected"
      history <- reverse <$> readIORef events
      take 3 (drop 41 history) `shouldBe` [[R.IntNode (-170) (-1) x] | x <- [-35,-34,-3]]
      map noteText (failureNotes r.result) `shouldBe` ["-30"]
  describe "Nested collection generation" $ do
    let opts = H.def{H.seed=Just (H.SeedFixed 7681369316327190686),H.testCases=Just 31}
        flag = G.build G.bool
    it "copies a whole pair in the reduced records regression" $ do
      draws <- newIORef []
      let pair = G.grouped "pair" ((,) <$> flag <*> flag)
      H.check_ opts $ do
        xs <- H.forAll (G.list 0 2 pair)
        liftIO $ modifyIORef' draws (xs:)
      rows <- reverse <$> readIORef draws
      rows !! 12 `shouldBe` [(True,False),(True,False)]
    it "omits length markers for fixed lists and stops after an empty tape" $ do
      events <- newIORef []
      let observe _ xs _ _ = modifyIORef' events (xs:)
      H.Ok <- H.result <$> R.checkWith observe opts (void (H.forAll (G.list 0 0 flag)))
      readIORef events `shouldReturn` [[]]
    it "retains forced continuation flags and replays a list failure" $ do
      let g = G.list 1 2 (G.integer 0 5)
          body = H.forAll g >> H.assert False "always fails"
      events <- newIORef []
      let observe _ xs _ _ = modifyIORef' events (xs:)
      H.Failures fs <- H.result <$> R.checkWith observe opts body
      Just token <- pure (NE.head fs).failureReplayToken
      (final:_) <- readIORef events
      final `shouldBe` [R.ContinuationNode 0.6 True True,R.IntNode 0 5 0,
                            R.ContinuationNode 0.6 False False]
      H.Failures replayed <- H.result <$> H.replay opts token body
      (NE.head replayed).failureReplayToken `shouldBe` Just token
      H.Failures changed <- H.result <$> H.replay opts token (void (H.forAll g))
      case (NE.head changed).failureEvidence of
        H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
        _ -> expectationFailure "changed predicate reproduced"
    it "keeps nested alternatives within their bounds" $ do
      let leaf = G.oneOf [G.constant 0,G.sampledFrom [1,3],G.integer 4 6]
      H.check_ opts{H.testCases=Just 128} $ do
        xs <- H.forAll (G.list 2 5 leaf)
        H.assert (length xs >= 2 && length xs <= 5 && all (`elem` [0,1,3,4,5,6]) xs) "bounds"
    it "preserves all five attempts before interrupting a fixed distinct draw" $ do
      events <- newIORef []
      let observe _ xs verdict _ = modifyIORef' events ((xs,verdict):)
          body = void $ H.forAll (G.uniqueList 2 2 (G.integer 0 0))
      r <- R.checkWith observe opts body
      H.Aborted (H.UnhealthyInput "filter_too_much") <- pure r.result
      r.stats.invalid `shouldBe` 50
      readIORef events `shouldReturn` replicate 50 (replicate 5 (R.IntNode 0 0 0),R.Interrupted)
    it "distinguishes adjacent large integers in sets and unique lists" $ do
      let lo = 2^(64::Int)
          element = G.integer lo (lo+1)
          expected = Set.fromList [lo,lo+1]
      H.check_ opts $ do
        xs <- H.forAll (G.uniqueList 2 2 element)
        ys <- H.forAll (G.set 2 2 element)
        H.assert (length xs == 2 && Set.fromList xs == expected && ys == expected) "precision"
    it "forces a stop after duplicate exhaustion and preserves retries on replay" $ do
      events <- newIORef []
      let observe _ xs _ _ = modifyIORef' events (xs:)
          g = G.uniqueList 1 3 (G.integer 0 0)
          body = H.forAll g >>= \xs -> H.assert (xs /= [0]) "singleton"
      H.Ok <- H.result <$> R.checkWith observe opts{H.testCases=Just 100} (void (H.forAll g))
      history <- readIORef events
      let marker = R.ContinuationNode (1-1/3)
          value = R.IntNode 0 0 0
          tape = [marker True True,value] ++ concat (replicate 4 [marker False True,value]) ++ [marker True False]
      history `shouldContain` [tape]
      H.Failures fs <- H.result <$> R.replayBlob observe (R.consumedBlob tape) body
      Just token <- pure (NE.head fs).failureReplayToken
      H.Failures replayed <- H.result <$> H.replay opts token body
      (NE.head replayed).failureReplayToken `shouldBe` Just token
      H.Failures changed <- H.result <$> H.replay opts token (void (H.forAll g))
      case (NE.head changed).failureEvidence of
        H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
        _ -> expectationFailure "changed predicate reproduced"
    it "retains rejected filter choices without copying an interruption" $ do
      events <- newIORef []
      let observe _ xs verdict _ = modifyIORef' events ((xs,verdict):)
          filtered = G.suchThat (G.integer (-5) 5) odd
          settings = opts{H.seed=Just (H.SeedFixed 8316709377438139648),H.testCases=Just 64}
      H.Ok <- H.result <$> R.checkWith observe settings (H.forAll filtered >>= \x -> H.assert (odd x) "filter")
      history <- reverse <$> readIORef events
      take 2 (drop 43 history) `shouldBe`
        [(map (R.IntNode (-5) 5) [0,4,-4], R.Interrupted),([R.IntNode (-5) 5 3], R.Pass)]
    it "exhausts a suppressed impossible filter after three attempts per case" $ do
      let reject = G.suchThat (G.integer 0 0) odd
      r <- H.check opts{H.suppressHealthCheck=Just [H.FilterTooMuch]} (void (H.forAll reject))
      H.GaveUp _ <- pure r.result
      r.stats.invalid `shouldBe` 459
    it "draws dependent lists using the native generator monad" $ do
      let sized = do
            n <- G.integer 0 8
            (n,) <$> replicateM (fromInteger n) flag
      H.check_ opts $ do
        (n,values) <- H.forAll sized
        H.assert (toInteger (length values) == n) "wrong length"
    it "samples positions without dropping equal values or scrambling subsequences" $ do
      let population = [3,2,2,1,1,3,3] :: [Int]
      H.check_ opts $ do
        shuffled <- H.forAll (G.permutation population)
        subset <- H.forAll (G.subsequence 3 12 population)
        H.assert (sort shuffled == sort population) "multiplicity"
        H.assert (length subset >= 3 && subset `isSubsequenceOf` population) "subsequence"
    it "replays interleaved key offsets and values up to dictionary capacity" $ do
      let marker = R.ContinuationNode 0.6
          tape = [marker True True, R.IntNode 0 1 1, R.BoolNode 0.5 False,
                  marker False True, R.IntNode 0 0 0, R.BoolNode 0.5 True]
          g = G.dictionary 1 2 ['a','b'] flag
          body = do
            values <- H.forAll g
            H.assert (values /= Map.fromList [('a',True),('b',False)]) "dict"
      events <- newIORef []
      let observe _ xs _ _ = modifyIORef' events (xs:)
      H.Failures fs <- H.result <$> R.replayBlob observe (R.consumedBlob tape) body
      readIORef events `shouldReturn` [tape]
      Just token <- pure (NE.head fs).failureReplayToken
      H.Failures changed <- H.result <$> H.replay opts token (void (H.forAll g))
      case (NE.head changed).failureEvidence of
        H.Diverged (H.ReplayDivergence H.DidNotReproduce) -> pure ()
        _ -> expectationFailure "changed dictionary predicate reproduced"
