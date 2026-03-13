module Main (main) where

import CabalDepGraph (scaffoldReady)
import CabalDepGraph.Output.Types
    ( ColorMode (..)
    , OutputFormat (..)
    )
import CabalDepGraph.Types
    ( AppError (..)
    , Delta (..)
    , DeltaAnnotation (..)
    , DeltaRange (..)
    , EvolutionPoint (..)
    , mkCommitSHA
    , mkModuleCount
    , mkPackageName
    , mkRev
    , unModuleCount
    )
import Control.Monad (forM_)
import Data.Either (isLeft, isRight)
import Data.Time.Clock (UTCTime (..))
import Data.Time.Calendar (fromGregorian)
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

    describe "CabalDepGraph.Types" $ do
        describe "mkCommitSHA" $ do
            -- cabal-graph-9mb.8.1: mkCommitSHA validates exactly 40 lowercase hex chars
            it "rejects non-hex chars (invalid input -> Left)" $
                mkCommitSHA "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"
                    `shouldSatisfy` isLeft

            it "rejects wrong-length SHA (too short -> Left)" $
                mkCommitSHA "abc123"
                    `shouldSatisfy` isLeft

            it "accepts valid 40-char lowercase hex (-> Right)" $
                mkCommitSHA "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2"
                    `shouldSatisfy` isRight

        describe "mkModuleCount" $ do
            -- cabal-graph-9mb.8.1: mkModuleCount clamps negatives to zero
            it "clamps negative value to zero" $
                unModuleCount (mkModuleCount (-5)) `shouldBe` 0

            it "preserves non-negative value unchanged" $
                unModuleCount (mkModuleCount 42) `shouldBe` 42

    -- cabal-graph-9mb.8.2: exhaustive constructor checks for sum types
    describe "Sum type exhaustiveness" $ do
        describe "DeltaRange" $ do
            it "covers DefaultDelta" $
                deltaRangeLabel DefaultDelta `shouldBe` "DefaultDelta"
            it "covers ExplicitBase" $
                deltaRangeLabel (ExplicitBase (mkRev "main"))
                    `shouldBe` "ExplicitBase"
            it "covers ExplicitRange" $
                deltaRangeLabel (ExplicitRange (mkRev "v1") (mkRev "v2"))
                    `shouldBe` "ExplicitRange"

        describe "DeltaAnnotation" $ do
            it "covers New" $
                deltaAnnotationLabel New `shouldBe` "New"
            it "covers Removed" $
                deltaAnnotationLabel Removed `shouldBe` "Removed"
            it "covers Changed" $
                deltaAnnotationLabel Changed `shouldBe` "Changed"
            it "covers Unchanged" $
                deltaAnnotationLabel Unchanged `shouldBe` "Unchanged"

        describe "OutputFormat" $ do
            it "covers Terminal" $
                outputFormatLabel (Terminal Auto) `shouldBe` "Terminal"
            it "covers Json" $
                outputFormatLabel Json `shouldBe` "Json"
            it "covers Html" $
                outputFormatLabel Html `shouldBe` "Html"

        describe "AppError" $ do
            it "covers UnknownPackage" $
                appErrorLabel (UnknownPackage (mkPackageName "x") [])
                    `shouldBe` "UnknownPackage"
            it "covers DuplicatePackage" $
                appErrorLabel (DuplicatePackage (mkPackageName "x") "a" "b")
                    `shouldBe` "DuplicatePackage"
            it "covers CabalParseError" $
                appErrorLabel (CabalParseError "f" "e")
                    `shouldBe` "CabalParseError"
            it "covers GitError" $
                appErrorLabel (GitError "e")
                    `shouldBe` "GitError"
            it "covers InvalidRevision" $
                appErrorLabel (InvalidRevision (mkRev "r") "e")
                    `shouldBe` "InvalidRevision"
            it "covers NoBaseBranch" $
                appErrorLabel NoBaseBranch
                    `shouldBe` "NoBaseBranch"
            it "covers MutuallyExclusiveFlags" $
                appErrorLabel (MutuallyExclusiveFlags "a" "b")
                    `shouldBe` "MutuallyExclusiveFlags"
            it "covers LintWithoutThresholds" $
                appErrorLabel LintWithoutThresholds
                    `shouldBe` "LintWithoutThresholds"
            it "covers EvolutionNotSupported" $
                appErrorLabel (EvolutionNotSupported "e")
                    `shouldBe` "EvolutionNotSupported"

    -- cabal-graph-9mb.8.2: Functor laws
    describe "Functor laws" $ do
        describe "Delta" $ do
            it "identity: fmap id x == x" $
                fmap id (Delta (1 :: Int) 2) `shouldBe` Delta 1 2
            it "composition: fmap (g . f) x == (fmap g . fmap f) x" $
                let f = (+ 10) :: Int -> Int
                    g = (* 2) :: Int -> Int
                    x = Delta (3 :: Int) 7
                in  fmap (g . f) x `shouldBe` (fmap g . fmap f) x

        describe "EvolutionPoint" $ do
            it "identity: fmap id x == x" $
                fmap id sampleEP `shouldBe` sampleEP
            it "composition: fmap (g . f) x == (fmap g . fmap f) x" $
                let f = (+ 10) :: Int -> Int
                    g = (* 2) :: Int -> Int
                in  fmap (g . f) sampleEP `shouldBe` (fmap g . fmap f) sampleEP

------------------------------------------------------------------------
-- Helpers: exhaustive labellers (compiler enforces completeness via
-- -Wincomplete-uni-patterns)
------------------------------------------------------------------------

deltaRangeLabel :: DeltaRange -> String
deltaRangeLabel DefaultDelta        = "DefaultDelta"
deltaRangeLabel (ExplicitBase _)    = "ExplicitBase"
deltaRangeLabel (ExplicitRange _ _) = "ExplicitRange"

deltaAnnotationLabel :: DeltaAnnotation -> String
deltaAnnotationLabel New       = "New"
deltaAnnotationLabel Removed   = "Removed"
deltaAnnotationLabel Changed   = "Changed"
deltaAnnotationLabel Unchanged = "Unchanged"

outputFormatLabel :: OutputFormat -> String
outputFormatLabel (Terminal _) = "Terminal"
outputFormatLabel Json         = "Json"
outputFormatLabel Html         = "Html"

appErrorLabel :: AppError -> String
appErrorLabel (UnknownPackage _ _)       = "UnknownPackage"
appErrorLabel DuplicatePackage {}         = "DuplicatePackage"
appErrorLabel (CabalParseError _ _)      = "CabalParseError"
appErrorLabel (GitError _)               = "GitError"
appErrorLabel (InvalidRevision _ _)      = "InvalidRevision"
appErrorLabel NoBaseBranch               = "NoBaseBranch"
appErrorLabel (MutuallyExclusiveFlags _ _) = "MutuallyExclusiveFlags"
appErrorLabel LintWithoutThresholds      = "LintWithoutThresholds"
appErrorLabel (EvolutionNotSupported _)  = "EvolutionNotSupported"

-- | Sample EvolutionPoint for functor law tests.
sampleEP :: EvolutionPoint Int
sampleEP =
    let sha = either (error "impossible: hardcoded valid SHA") id
                (mkCommitSHA "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2")
        epoch = UTCTime (fromGregorian 2024 1 1) 0
    in  EvolutionPoint sha epoch 42
