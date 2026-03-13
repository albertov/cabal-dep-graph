module Main (main) where

import CabalDepGraph (scaffoldReady)
import Test.Hspec

main :: IO ()
main = hspec spec

spec :: Spec
spec = describe "CabalDepGraph scaffold" $ do
    -- \| GRAPH_CONSTRUCTION-NFR-002: "The system SHALL include criterion benchmarks..."
    -- \| tasks.md 1.1: scaffold library+exe+test+bench
    it "scaffold is ready" $
        scaffoldReady `shouldBe` True
