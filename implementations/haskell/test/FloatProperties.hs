-- SPDX-License-Identifier: MPL-2.0
-- The two float groups from MercuryTechnologies/zizek revision 603eec1c,
-- tests/unit/StandardGenerators.hs, with only the module and imports narrowed.
module FloatProperties (spec) where

import Data.Function ((&))
import GHC.Float (castDoubleToWord64, castFloatToWord32, castWord32ToFloat, castWord64ToDouble)
import Hegel (prop)
import Hegel.Gen qualified as Gen
import Hegel.Property (check_, forEach)
import Hegel.Settings (Settings (..), defaultSettings)
import Test.Hspec

spec :: Spec
spec = do
  describe "Gen.double" $ do
    it "draws Double values" $ do
      check_ (defaultSettings {testCases = Just 1}) $ forEach (Gen.double & Gen.build) $ \_ -> pure ()

    it "respects min and max bounds" $ do
      prop (Gen.double & Gen.min (-2.0) & Gen.max 3.0 & Gen.build) $ \x ->
        x `shouldSatisfy` (\v -> v >= -2.0 && v <= 3.0)

    it "respects min bound" $ do
      prop (Gen.double & Gen.min 0.0 & Gen.build) $ \x ->
        x `shouldSatisfy` (>= 0.0)

    it "respects max bound" $ do
      prop (Gen.double & Gen.max 0.0 & Gen.build) $ \x ->
        x `shouldSatisfy` (<= 0.0)

    it "generates exact value when min equals max" $ do
      prop (Gen.double & Gen.min 3.14 & Gen.max 3.14 & Gen.build) $ \x ->
        x `shouldBe` 3.14

    it "never produces an exclusive bound" $ do
      prop (Gen.double & Gen.exclusiveMin 0 & Gen.exclusiveMax 1 & Gen.build) $ \x ->
        x `shouldSatisfy` (\v -> v > 0 && v < 1)

    it "excludes a bound with no opposite bound" $ do
      prop (Gen.double & Gen.exclusiveMin 0 & Gen.build) $ \x ->
        x `shouldSatisfy` (> 0)

    it "leaves only the value between two adjacent exclusive bounds" $ do
      let lo = 1.0 :: Double
          mid = castWord64ToDouble (castDoubleToWord64 lo + 1)
          hi = castWord64ToDouble (castDoubleToWord64 lo + 2)
      prop (Gen.double & Gen.exclusiveMin lo & Gen.exclusiveMax hi & Gen.build) $ \x ->
        x `shouldBe` mid

    it "lets the last bound-setting modifier win" $ do
      prop (Gen.double & Gen.exclusiveMin 0 & Gen.min 0 & Gen.max 0 & Gen.build) $ \x ->
        x `shouldBe` 0
      prop (Gen.double & Gen.min 0 & Gen.exclusiveMin 5 & Gen.max 6 & Gen.build) $ \x ->
        x `shouldSatisfy` (> 5)
      prop (Gen.double & Gen.exclusiveMax 1 & Gen.max 1 & Gen.min 1 & Gen.build) $ \x ->
        x `shouldBe` 1

  describe "Gen.float" $ do
    it "never produces an exclusive bound" $ do
      prop (Gen.float & Gen.exclusiveMin 0 & Gen.exclusiveMax 1 & Gen.build) $ \x ->
        x `shouldSatisfy` (\v -> v > 0 && v < 1)

    it "leaves only the value between two adjacent exclusive bounds" $ do
      let lo = 1.0 :: Float
          mid = castWord32ToFloat (castFloatToWord32 lo + 1)
          hi = castWord32ToFloat (castFloatToWord32 lo + 2)
      prop (Gen.float & Gen.exclusiveMin lo & Gen.exclusiveMax hi & Gen.build) $ \x ->
        x `shouldBe` mid

    it "draws Float values" $ do
      check_ (defaultSettings {testCases = Just 1}) $ forEach (Gen.float & Gen.build) $ \_ -> pure ()
