module Main (main) where

import CabalDepGraph (scaffoldReady)
import Control.Monad (forM_)
import System.Directory (doesDirectoryExist, doesFileExist)
import Test.Hspec

main :: IO ()
main = hspec spec

spec :: Spec
spec = describe "CabalDepGraph scaffold" $ do
    -- | GRAPH_CONSTRUCTION-NFR-002: "The system SHALL include criterion benchmarks..."
    -- | tasks.md 1.1: scaffold library+exe+test+bench
    it "scaffold is ready" $
        scaffoldReady `shouldBe` True

    -- | GRAPH_CONSTRUCTION-SC-006: well-formed cabal files parse
    -- | GRAPH_CONSTRUCTION-SC-008/009/010: conditional + test-suite deps
    -- | GRAPH_CONSTRUCTION-SC-011/012: internal + external deps
    -- | GRAPH_CONSTRUCTION-SC-013/014: module declarations (zero and non-zero)
    describe "test fixtures" $ do
        -- fixture directories must exist
        forM_ ["chain", "star", "diamond", "isolated", "empty"] $ \dir ->
            it ("fixture dir exists: test/fixtures/" <> dir) $ do
                exists <- doesDirectoryExist ("test/fixtures/" <> dir)
                exists `shouldBe` True

        -- chain topology: a -> b -> c -> d
        forM_ ["a.cabal", "b.cabal", "c.cabal", "d.cabal"] $ \f ->
            it ("chain file exists: test/fixtures/chain/" <> f) $ do
                exists <- doesFileExist ("test/fixtures/chain/" <> f)
                exists `shouldBe` True

        -- star topology: leaf1/2/3 -> center
        forM_ ["center.cabal", "leaf1.cabal", "leaf2.cabal", "leaf3.cabal"] $ \f ->
            it ("star file exists: test/fixtures/star/" <> f) $ do
                exists <- doesFileExist ("test/fixtures/star/" <> f)
                exists `shouldBe` True

        -- diamond topology: root -> left/right -> core
        forM_ ["root.cabal", "left.cabal", "right.cabal", "core.cabal"] $ \f ->
            it ("diamond file exists: test/fixtures/diamond/" <> f) $ do
                exists <- doesFileExist ("test/fixtures/diamond/" <> f)
                exists `shouldBe` True

        -- isolated topology: no internal deps
        forM_ ["iso1.cabal", "iso2.cabal", "iso3.cabal"] $ \f ->
            it ("isolated file exists: test/fixtures/isolated/" <> f) $ do
                exists <- doesFileExist ("test/fixtures/isolated/" <> f)
                exists `shouldBe` True

        -- empty: only a .gitkeep sentinel
        it "empty dir has .gitkeep" $ do
            exists <- doesFileExist "test/fixtures/empty/.gitkeep"
            exists `shouldBe` True
