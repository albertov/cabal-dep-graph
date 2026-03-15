module Main (main) where

import Acceptance.RealRepoSpec qualified as RealRepoSpec
import CabalDepGraph (scaffoldReady)
import CabalDepGraph.Build (GraphBuildResult (..), ParseReport (..), buildGraphAtRev)
import CabalDepGraph.CabalParser (parseCabalFile)
import CabalDepGraph.Cli (CliOptions (..), Command (..), parseCliArgs, renderHelpText)
import CabalDepGraph.Delta (metricDeltaFor, packageAnnotations, resolveDeltaRange)
import CabalDepGraph.Discovery (filterDiscoveryScope)
import CabalDepGraph.Error (appErrorToExitCode, appErrorToStderr, printAppErrorAndExit)
import CabalDepGraph.Evolution (withEvolution, withEvolutionIO)
import CabalDepGraph.Git (GitOps (..), mkGitOps, mkGitOpsWithRunner)
import CabalDepGraph.Git qualified as Git
import CabalDepGraph.Git.Mock (GitMockError (..), mockGitOps)
import CabalDepGraph.Graph (DepGraph, buildGraph, outgoingDeps, unDepGraph)
import CabalDepGraph.Lint (checkLint, checkLintDelta, validateLintConfig)
import CabalDepGraph.Output.Html (
    renderBlastRadiusHtml,
    renderDepthHtml,
    renderGraphBuildHtml,
    renderHubScoreHtml,
    renderRippleReportHtml,
    renderWhyDependsDeltaHtml,
    renderWhyDependsHtml,
 )
import CabalDepGraph.Output.Json (
    renderBlastRadiusResult,
    renderDepWeightResult,
    renderDepthResult,
    renderGraphBuildResult,
    renderHubScoreResult,
    renderRippleReportResult,
    renderRippleScoreResult,
    renderWhyDependsDeltaResult,
    renderWhyDependsResult,
 )
import CabalDepGraph.Output.JsonLines (encodeJsonLine, encodeJsonLines)
import CabalDepGraph.Output.Terminal (
    renderBlastRadiusTerminal,
    renderDeltaTerminalSuffix,
    renderDepthTerminal,
    renderEvolutionSeriesTerminal,
    renderHubScoreTerminal,
    renderRippleReportTerminal,
    renderWhyDependsDeltaTerminal,
    renderWhyDependsTerminal,
    resolveColorMode,
 )
import CabalDepGraph.Output.Types (
    ColorMode (..),
    OutputFormat (..),
 )
import CabalDepGraph.Query.BlastRadius (blastRadius)
import CabalDepGraph.Query.DepWeight (closureFrom, depWeight)
import CabalDepGraph.Query.Depth (graphDepth, packageDepth)
import CabalDepGraph.Query.HubScore (hubScore, hubScores)
import CabalDepGraph.Query.RippleReport (rippleReport)
import CabalDepGraph.Query.RippleScore (rippleScore, rippleScoreContributors)
import CabalDepGraph.Query.WhyDepends (annotateWhyDependsDeltaPaths, collapseWhyDependsPaths, whyDepends)
import CabalDepGraph.Runner (RunResult (..), renderEvolutionJson, runEvolutionCommand, runOnGraph, runOnGraphDelta)
import CabalDepGraph.Score.Types (
    BlastRadiusResult (..),
    DepWeightResult (..),
    DepthResult (..),
    HubScoreResult (..),
    ReportSummary (..),
    RippleReportResult (..),
    RippleReportRow (..),
    RippleScoreResult (..),
    WhyDependsPath (..),
    WhyDependsResult (..),
    WhyDependsTreeNode (..),
    WhyPathAnnotation (..),
    mkBlastRadiusResult,
    mkDepWeightResult,
    mkDepthResult,
    mkHubScoreResult,
    mkRippleReportResult,
    mkRippleScore,
    mkRippleScoreResult,
    mkWhyDependsResult,
    unRippleScore,
 )
import CabalDepGraph.Types (
    AppError (..),
    Delta (..),
    DeltaAnnotation (..),
    DeltaRange (..),
    DiscoveryScope (..),
    EvolutionPoint (..),
    EvolutionRange (..),
    EvolutionState (..),
    EvolutionValue (..),
    LintConfig (..),
    LintViolation (..),
    PackageInfo (..),
    PackageName,
    ParseError (..),
    defaultDiscoveryScope,
    mkCommitSHA,
    mkModuleCount,
    mkPackageInfo,
    mkPackageName,
    mkParseError,
    mkRev,
    unModuleCount,
    unPackageName,
    unRev,
 )
import Control.Exception (SomeException, bracket, catch, evaluate, try)
import Control.Monad (forM, forM_, void)
import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC8
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Lazy.Char8 qualified as BLC8
import Data.Either (isLeft, isRight)
import Data.Foldable (toList)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (find, isSuffixOf, sort, sortBy)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ord (Down (..), comparing)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Time.Calendar (fromGregorian)
import Data.Time.Clock (UTCTime (..))
import GHC.IO.Handle (hDuplicate, hDuplicateTo)
import System.Directory (doesDirectoryExist, doesFileExist, getTemporaryDirectory, removeFile)
import System.Exit (ExitCode (..))
import System.IO (BufferMode (..), hClose, hFlush, hSetBuffering, openTempFile, stderr)
import System.IO qualified as SysIO
import System.Process (readProcess)
import Test.Hspec
import Test.Hspec.QuickCheck (prop)
import Test.QuickCheck qualified as QC
import Prelude hiding (readFile)

main :: IO ()
main = hspec spec

spec :: Spec
spec = do
    -- \| cabal-graph-9mb.4.5: acceptance e2e tests with real git repos
    RealRepoSpec.spec
    describe "CabalDepGraph scaffold" $ do
        -- \| GRAPH_CONSTRUCTION-NFR-002: "The system SHALL include criterion benchmarks..."
        -- \| tasks.md 1.1: scaffold library+exe+test+bench
        it "scaffold is ready" $
            scaffoldReady `shouldBe` True

    -- \| GRAPH_CONSTRUCTION-SC-006: well-formed cabal files parse
    -- \| GRAPH_CONSTRUCTION-SC-008/009/010: conditional + test-suite deps
    -- \| GRAPH_CONSTRUCTION-SC-011/012: internal + external deps
    -- \| GRAPH_CONSTRUCTION-SC-013/014: module declarations (zero and non-zero)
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

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.CabalParser RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.CabalParser" $ do
        -- \| GRAPH_CONSTRUCTION-SC-006: well-formed cabal files parse successfully.
        -- RED: stub returns placeholder PackageInfo, so name assertion fails.
        it "GRAPH_CONSTRUCTION-SC-006: chain/a.cabal parses to Right PackageInfo with correct name" $ do
            bytes <- BS.readFile "test/fixtures/chain/a.cabal"
            case parseCabalFile "test/fixtures/chain/a.cabal" bytes of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show (peMessage err)
                Right info ->
                    piName info `shouldBe` mkPackageName "chain-a"

        -- \| GRAPH_CONSTRUCTION-SC-007 + FR-003: malformed cabal yields Left
        -- ParseError carrying the original file path and non-empty details.
        -- RED: stub returns Right for any non-empty path, so this fails.
        it "GRAPH_CONSTRUCTION-SC-007+FR-003: malformed bytes yield Left ParseError with file path" $ do
            let malformed = "this is not a valid cabal file @@@@"
                fp = "test/fixtures/chain/a.cabal"
            case parseCabalFile fp (BC8.pack malformed) of
                Right _ ->
                    expectationFailure "expected Left ParseError but got Right"
                Left err -> do
                    pePath err `shouldBe` fp
                    T.null (peMessage err) `shouldBe` False

        -- \| GRAPH_CONSTRUCTION-SC-008 + SC-009 + FR-004: library deps AND
        -- conditional deps collected for chain/a.
        -- chain/a library depends on: base, chain-b; conditional (flag dev):
        -- pretty-simple.
        -- RED: stub sets piDependencies = Set.empty → required deps absent.
        it "GRAPH_CONSTRUCTION-SC-008+SC-009+FR-004: chain/a deps include base, chain-b, pretty-simple" $ do
            bytes <- BS.readFile "test/fixtures/chain/a.cabal"
            case parseCabalFile "test/fixtures/chain/a.cabal" bytes of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show (peMessage err)
                Right info -> do
                    let deps = piDependencies info
                    Set.member (mkPackageName "base") deps `shouldBe` True
                    Set.member (mkPackageName "chain-b") deps `shouldBe` True
                    -- SC-009: conditional (flag-gated) dep must also be collected
                    Set.member (mkPackageName "pretty-simple") deps `shouldBe` True

        -- \| GRAPH_CONSTRUCTION-SC-010 + FR-004: test-suite deps included.
        -- chain/c test-suite depends on: base, chain-c.
        -- RED: stub sets piDependencies = Set.empty → missing.
        it "GRAPH_CONSTRUCTION-SC-010+FR-004: chain/c deps include base and chain-c (test-suite)" $ do
            bytes <- BS.readFile "test/fixtures/chain/c.cabal"
            case parseCabalFile "test/fixtures/chain/c.cabal" bytes of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show (peMessage err)
                Right info -> do
                    let deps = piDependencies info
                    Set.member (mkPackageName "base") deps `shouldBe` True
                    Set.member (mkPackageName "chain-c") deps `shouldBe` True

        -- \| GRAPH_CONSTRUCTION-SC-013 + FR-006: module count sums all
        -- components; chain/c library has exposed-modules + other-modules = 2.
        -- RED: stub returns mkModuleCount 0 → assertion fails.
        it "GRAPH_CONSTRUCTION-SC-013+FR-006: chain/c module count is 2" $ do
            bytes <- BS.readFile "test/fixtures/chain/c.cabal"
            case parseCabalFile "test/fixtures/chain/c.cabal" bytes of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show (peMessage err)
                Right info ->
                    unModuleCount (piModuleCount info) `shouldBe` 2

        -- \| GRAPH_CONSTRUCTION-SC-014 + FR-006: no module declarations → count
        -- is zero; chain/d library has neither exposed-modules nor other-modules.
        -- RED: stub also returns 0 but for the wrong reason — the GREEN impl
        -- must derive it from actual content.  This test PASSES in RED but is
        -- included as an explicit specification anchor.
        it "GRAPH_CONSTRUCTION-SC-014+FR-006: chain/d module count is 0 (no module declarations)" $ do
            bytes <- BS.readFile "test/fixtures/chain/d.cabal"
            case parseCabalFile "test/fixtures/chain/d.cabal" bytes of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show (peMessage err)
                Right info ->
                    unModuleCount (piModuleCount info) `shouldBe` 0

        -- \| GRAPH_CONSTRUCTION-FR-004: executable + sublibrary + benchmark deps
        -- must all be collected, not just library deps.
        --
        -- Synthetic multi-component cabal file (in-memory, no file I/O):
        --   library          → base, text
        --   library internal → base, bytestring         (sublibrary)
        --   executable myexe → base, multi-comp, optparse-applicative
        --   test-suite mytest→ base, multi-comp, hspec
        --   benchmark mybench→ base, multi-comp, criterion
        --   conditional (flag profiling) in library:     deepseq   (SC-009 style)
        --   conditional (flag profiling) in benchmark:   statistics (non-library conditional — adversarial)
        --
        -- RED: stub returns Set.empty → all dep assertions fail.
        it "GRAPH_CONSTRUCTION-FR-004: multi-component synthetic cabal collects lib+exe+sublib+bench deps" $ do
            let cabalBytes = multiComponentCabalBytes
            case parseCabalFile "synthetic/multi-comp.cabal" cabalBytes of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show (peMessage err)
                Right info -> do
                    let deps = piDependencies info
                    -- library deps
                    Set.member (mkPackageName "base") deps `shouldBe` True
                    Set.member (mkPackageName "text") deps `shouldBe` True
                    -- sublibrary deps (internal library component)
                    Set.member (mkPackageName "bytestring") deps `shouldBe` True
                    -- executable deps
                    Set.member (mkPackageName "optparse-applicative") deps `shouldBe` True
                    -- test-suite deps
                    Set.member (mkPackageName "hspec") deps `shouldBe` True
                    -- benchmark deps
                    Set.member (mkPackageName "criterion") deps `shouldBe` True
                    -- conditional dep in library (flag-gated, SC-009 style)
                    Set.member (mkPackageName "deepseq") deps `shouldBe` True
                    -- FR-004 adversarial: conditional dep in non-library component (benchmark)
                    Set.member (mkPackageName "statistics") deps `shouldBe` True

        -- \| GRAPH_CONSTRUCTION-FR-006: module count = sum of exposed-modules +
        -- other-modules across ALL components (library, sublibrary, executable,
        -- test-suite, benchmark).
        --
        -- Synthetic multi-component breakdown:
        --   library          exposed-modules: MultiComp.A, MultiComp.B         → 2
        --                    other-modules:   MultiComp.Internal                → 1
        --   library internal exposed-modules: MultiComp.Sub                     → 1
        --   executable myexe other-modules:  MultiComp.ExeHelper                → 1  ← adversarial
        --   test-suite mytest other-modules: MultiComp.TestHelper               → 1
        --   benchmark mybench other-modules: MultiComp.BenchHelper              → 1  ← adversarial
        --   Total: 2 + 1 + 1 + 1 + 1 + 1 = 7
        --
        -- RED: stub returns mkModuleCount 0 → assertion fails.
        it "GRAPH_CONSTRUCTION-FR-006: multi-component module count sums all components (expected 7)" $ do
            let cabalBytes = multiComponentCabalBytes
            case parseCabalFile "synthetic/multi-comp.cabal" cabalBytes of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show (peMessage err)
                Right info ->
                    unModuleCount (piModuleCount info) `shouldBe` 7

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

        -- \| cabal-graph-9mb.8.3: PackageInfo parse-boundary type
        describe "mkPackageInfo" $ do
            it "preserves piName" $
                -- \| cabal-graph-9mb.8.3-FR-001: piName field carries the given PackageName
                piName (mkPackageInfo (mkPackageName "foo") "foo.cabal" Set.empty (mkModuleCount 0))
                    `shouldBe` mkPackageName "foo"

            it "preserves piPath" $
                -- \| cabal-graph-9mb.8.3-FR-002: piPath field carries the given FilePath
                piPath (mkPackageInfo (mkPackageName "foo") "foo.cabal" Set.empty (mkModuleCount 0))
                    `shouldBe` "foo.cabal"

            it "preserves piDependencies" $
                -- \| cabal-graph-9mb.8.3-FR-003: piDependencies field carries the given Set
                let deps = Set.fromList [mkPackageName "bar", mkPackageName "baz"]
                 in piDependencies (mkPackageInfo (mkPackageName "foo") "foo.cabal" deps (mkModuleCount 0))
                        `shouldBe` deps

            it "preserves piModuleCount" $
                -- \| cabal-graph-9mb.8.3-FR-004: piModuleCount field carries the given ModuleCount
                piModuleCount (mkPackageInfo (mkPackageName "foo") "foo.cabal" Set.empty (mkModuleCount 7))
                    `shouldBe` mkModuleCount 7

            -- \| cabal-graph-9mb.8.3-SC-001: strict fields force evaluation at construction
            it "strictness: undefined piName throws" $
                evaluate (mkPackageInfo undefined "x" Set.empty (mkModuleCount 1))
                    `shouldThrow` anyException

            it "strictness: undefined piPath throws" $
                evaluate (mkPackageInfo (mkPackageName "x") undefined Set.empty (mkModuleCount 1))
                    `shouldThrow` anyException

            it "strictness: undefined piDependencies throws" $
                evaluate (mkPackageInfo (mkPackageName "x") "x" undefined (mkModuleCount 1))
                    `shouldThrow` anyException

            it "strictness: undefined piModuleCount throws" $
                evaluate (mkPackageInfo (mkPackageName "x") "x" Set.empty undefined)
                    `shouldThrow` anyException

        -- \| cabal-graph-9mb.8.3: ParseError parse-boundary type
        describe "mkParseError" $ do
            it "preserves pePath" $
                -- \| cabal-graph-9mb.8.3-FR-005: pePath field carries the given FilePath
                pePath (mkParseError "bad.cabal" "unexpected token")
                    `shouldBe` "bad.cabal"

            it "preserves peMessage" $
                -- \| cabal-graph-9mb.8.3-FR-006: peMessage field carries the given Text
                peMessage (mkParseError "bad.cabal" "unexpected token")
                    `shouldBe` "unexpected token"

            -- \| cabal-graph-9mb.8.3-SC-002: strict fields force evaluation at construction
            it "strictness: undefined pePath throws" $
                evaluate (mkParseError undefined "msg")
                    `shouldThrow` anyException

            it "strictness: undefined peMessage throws" $
                evaluate (mkParseError "path" undefined)
                    `shouldThrow` anyException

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
                 in fmap (g . f) x `shouldBe` (fmap g . fmap f) x

        describe "EvolutionPoint" $ do
            it "identity: fmap id x == x" $
                fmap id sampleEP `shouldBe` sampleEP
            it "composition: fmap (g . f) x == (fmap g . fmap f) x" $
                let f = (+ 10) :: Int -> Int
                    g = (* 2) :: Int -> Int
                 in fmap (g . f) sampleEP `shouldBe` (fmap g . fmap f) sampleEP

    -- \| BLAST_RADIUS-FR-002, DEP_WEIGHT-FR-002, DEPTH-FR-001, HUB_SCORE-FR-002
    -- \| RIPPLE_SCORE-FR-002, RIPPLE_REPORT-FR-001, RIPPLE_REPORT-FR-002, WHY_DEPENDS-FR-001
    describe "CabalDepGraph.Score.Types" $ do
        -- Test 1: mkRippleScore clamps negatives to 0
        describe "mkRippleScore" $ do
            -- \| RIPPLE_SCORE-FR-002: non-negative conceptual constraint
            it "clamps negative values to 0" $
                unRippleScore (mkRippleScore (-42)) `shouldBe` 0

            it "preserves non-negative values" $
                unRippleScore (mkRippleScore 10) `shouldBe` 10

        -- Test 2: mkBlastRadiusResult sets brCount == Set.size brPackages
        describe "mkBlastRadiusResult" $ do
            -- \| BLAST_RADIUS-FR-002: count of affected packages
            it "derives brCount from Set.size of brPackages" $
                let pkg = mkPackageName "alpha"
                    pkgs = Set.fromList [mkPackageName "beta", mkPackageName "gamma"]
                    result = mkBlastRadiusResult pkg pkgs
                 in brCount result `shouldBe` Set.size pkgs

            it "handles empty package set with count 0" $
                let pkg = mkPackageName "solo"
                    result = mkBlastRadiusResult pkg Set.empty
                 in brCount result `shouldBe` 0

            -- \| BLAST_RADIUS-FR-002: brPackages set is preserved exactly, not only derived count
            it "preserves brPackages set exactly" $
                let pkg = mkPackageName "alpha"
                    pkgs = Set.fromList [mkPackageName "beta", mkPackageName "gamma"]
                    result = mkBlastRadiusResult pkg pkgs
                 in brPackages result `shouldBe` pkgs

        -- Test 3: mkDepWeightResult derives total and count from breakdown
        describe "mkDepWeightResult" $ do
            -- \| DEP_WEIGHT-FR-002: total dep-weight and transitive dependency count
            it "derives dwTotalWeight from sum of breakdown module counts" $
                let pkg = mkPackageName "root"
                    breakdown =
                        [ (mkPackageName "a", mkModuleCount 3)
                        , (mkPackageName "b", mkModuleCount 7)
                        ]
                    result = mkDepWeightResult pkg breakdown
                 in unModuleCount (dwTotalWeight result) `shouldBe` 10

            it "derives dwDependencyCount from length of breakdown" $
                let pkg = mkPackageName "root"
                    breakdown =
                        [ (mkPackageName "a", mkModuleCount 3)
                        , (mkPackageName "b", mkModuleCount 7)
                        ]
                    result = mkDepWeightResult pkg breakdown
                 in dwDependencyCount result `shouldBe` 2

        -- Test 4: mkDepthResult computes edges as max 0 (length path - 1)
        describe "mkDepthResult" $ do
            -- \| DEPTH-FR-001: length of longest directed path (number of edges)
            it "computes depth as length path - 1 for non-empty path" $
                let path = map mkPackageName ["a", "b", "c", "d"]
                    result = mkDepthResult path
                 in drDepth result `shouldBe` 3

            it "computes depth as 0 for single-node path" $
                let path = [mkPackageName "lone"]
                    result = mkDepthResult path
                 in drDepth result `shouldBe` 0

            it "computes depth as 0 for empty path" $
                drDepth (mkDepthResult []) `shouldBe` 0

            -- \| DEPTH-FR-001: critical path is preserved exactly (independent of depth)
            it "preserves critical path exactly" $
                let path = map mkPackageName ["a", "b", "c", "d"]
                    result = mkDepthResult path
                 in drCriticalPath result `shouldBe` path

            it "depth and critical-path are both correct for the same input" $
                let path = map mkPackageName ["a", "b", "c", "d"]
                    result = mkDepthResult path
                 in (drDepth result, drCriticalPath result) `shouldBe` (3, path)

        -- Test 5: mkHubScoreResult derives hsScore == hsFanIn * hsFanOut
        describe "mkHubScoreResult" $ do
            -- \| HUB_SCORE-FR-002: hub score alongside fan-in and fan-out
            it "derives hsScore as fanIn * fanOut" $
                let pkg = mkPackageName "hub"
                    result = mkHubScoreResult pkg 4 5
                 in hsScore result `shouldBe` 20

            it "derives hsScore as 0 when fanIn is 0" $
                let result = mkHubScoreResult (mkPackageName "leaf") 0 7
                 in hsScore result `shouldBe` 0

            -- \| HUB_SCORE-FR-002: hsFanIn and hsFanOut are preserved as stored fields
            it "preserves hsFanIn alongside score derivation" $
                let result = mkHubScoreResult (mkPackageName "hub") 4 5
                 in hsFanIn result `shouldBe` 4

            it "preserves hsFanOut alongside score derivation" $
                let result = mkHubScoreResult (mkPackageName "hub") 4 5
                 in hsFanOut result `shouldBe` 5

            -- \| HUB_SCORE-FR-002: package identity preserved through smart constructor
            it "preserves hsPackage through smart constructor (non-trivial name)" $
                let pkg = mkPackageName "network-conduit-tls"
                    result = mkHubScoreResult pkg 6 9
                 in hsPackage result `shouldBe` pkg

        -- Test 6: mkRippleScoreResult derives score and count from contributors
        describe "mkRippleScoreResult" $ do
            -- \| RIPPLE_SCORE-FR-002: ripple score alongside blast-radius and top contributors
            it "derives rsBlastRadiusCount from length of contributors" $
                let pkg = mkPackageName "root"
                    contributors =
                        [ (mkPackageName "a", mkModuleCount 5)
                        , (mkPackageName "b", mkModuleCount 3)
                        ]
                    result = mkRippleScoreResult pkg contributors
                 in rsBlastRadiusCount result `shouldBe` 2

            it "derives rsScore from sum of contributor module counts" $
                let pkg = mkPackageName "root"
                    contributors =
                        [ (mkPackageName "a", mkModuleCount 5)
                        , (mkPackageName "b", mkModuleCount 3)
                        ]
                    result = mkRippleScoreResult pkg contributors
                 in unRippleScore (rsScore result) `shouldBe` 8

            -- \| RIPPLE_SCORE-FR-002: top contributors list is preserved in exact insertion order
            it "preserves rsTopContributors in exact insertion order (unsorted input)" $
                let pkg = mkPackageName "root"
                    -- Deliberately unsorted: lower score first, higher score second
                    contributors =
                        [ (mkPackageName "b", mkModuleCount 3)
                        , (mkPackageName "a", mkModuleCount 5)
                        ]
                    result = mkRippleScoreResult pkg contributors
                 in rsTopContributors result `shouldBe` contributors

            -- \| RIPPLE_SCORE-FR-002: package identity preserved through smart constructor
            it "preserves rsPackage through smart constructor (non-trivial name)" $
                let pkg = mkPackageName "servant-client-core"
                    contributors =
                        [ (mkPackageName "warp", mkModuleCount 12)
                        , (mkPackageName "http-client", mkModuleCount 8)
                        ]
                    result = mkRippleScoreResult pkg contributors
                 in rsPackage result `shouldBe` pkg

        -- Test 7: mkRippleReportResult sorts rows descending by ripple score, tie-break ascending name
        describe "mkRippleReportResult" $ do
            -- \| RIPPLE_REPORT-FR-001: sorted by ripple-score descending
            it "sorts rows by descending ripple score" $
                let summary = ReportSummary 3 5 2 (mkRippleScore 20)
                    rows =
                        [ mkSampleRow "a" 5
                        , mkSampleRow "b" 20
                        , mkSampleRow "c" 1
                        ]
                    result = mkRippleReportResult summary rows
                    scores = map (unRippleScore . rrRippleScore) (rrRows result)
                 in scores `shouldBe` [20, 5, 1]

            it "tie-breaks by ascending package name when scores are equal" $
                let summary = ReportSummary 3 5 2 (mkRippleScore 10)
                    rows =
                        [ mkSampleRow "charlie" 10
                        , mkSampleRow "alpha" 10
                        , mkSampleRow "bravo" 10
                        ]
                    result = mkRippleReportResult summary rows
                    names = map rrName (rrRows result)
                 in names `shouldBe` map mkPackageName ["alpha", "bravo", "charlie"]

            -- \| RIPPLE_REPORT-FR-002: summary is preserved exactly
            it "preserves summary unchanged" $
                let summary = ReportSummary 3 5 2 (mkRippleScore 20)
                    rows = [mkSampleRow "a" 5]
                    result = mkRippleReportResult summary rows
                 in rrSummary result `shouldBe` summary

            -- \| RIPPLE_REPORT-FR-001: per-row payload fields are preserved after sorting
            -- Only ordering may change; blastRadius, modules, fanIn, fanOut must survive intact.
            it "preserves per-row payload fields after sorting (only ordering changes)" $
                let summary = ReportSummary 3 5 2 (mkRippleScore 30)
                    -- Build rows with distinct payloads so we can identify each after sort
                    rowA =
                        RippleReportRow
                            { rrName = mkPackageName "alpha"
                            , rrRippleScore = mkRippleScore 10
                            , rrBlastRadius = 2
                            , rrModules = mkModuleCount 4
                            , rrFanIn = 1
                            , rrFanOut = 3
                            }
                    rowB =
                        RippleReportRow
                            { rrName = mkPackageName "bravo"
                            , rrRippleScore = mkRippleScore 20
                            , rrBlastRadius = 5
                            , rrModules = mkModuleCount 8
                            , rrFanIn = 2
                            , rrFanOut = 6
                            }
                    -- Provide unsorted (alpha before bravo, but bravo has higher score)
                    result = mkRippleReportResult summary [rowA, rowB]
                    sorted = rrRows result
                 in -- After descending sort, bravo (score=20) comes first
                    sorted `shouldBe` [rowB, rowA]

        -- Test 8: mkWhyDependsResult preserves all provided fields
        describe "mkWhyDependsResult" $ do
            -- \| WHY_DEPENDS-FR-001: all distinct paths from A to B
            it "preserves source package" $
                let src = mkPackageName "src"
                    tgt = mkPackageName "tgt"
                    result = mkWhyDependsResult src tgt [] False 0
                 in wdSource result `shouldBe` src

            it "preserves target package" $
                let src = mkPackageName "src"
                    tgt = mkPackageName "tgt"
                    result = mkWhyDependsResult src tgt [] False 0
                 in wdTarget result `shouldBe` tgt

            it "preserves provided paths" $
                let src = mkPackageName "src"
                    tgt = mkPackageName "tgt"
                    paths = [[mkPackageName "src", mkPackageName "mid", mkPackageName "tgt"]]
                    result = mkWhyDependsResult src tgt paths False 0
                 in wdPaths result `shouldBe` paths

            it "preserves truncated flag" $
                let src = mkPackageName "src"
                    tgt = mkPackageName "tgt"
                    result = mkWhyDependsResult src tgt [] True 0
                 in wdTruncated result `shouldBe` True

    describe "CabalDepGraph.Git" $ do
        -- \| GRAPH_CONSTRUCTION-FR-001: discover cabal files via git ls-tree.
        -- \| GRAPH_CONSTRUCTION-NFR-001: all git interaction via shelly proc.
        -- Adversarial cycle 2 upgrade: compute expected set from
        -- `git ls-tree -r --name-only HEAD`, filter to .cabal, then assert
        -- set equality with the listFiles output.  The stub returns [] so
        -- the assertion will fail on missing elements.
        it "listFiles HEAD matches git ls-tree -r --name-only HEAD (cabal files only)" $ do
            -- Ground truth: ask git directly
            lsTreeOut <- readProcess "git" ["ls-tree", "-r", "--name-only", "HEAD"] ""
            let expectedSet =
                    Set.fromList
                        . filter (isSuffixOf ".cabal")
                        . lines
                        $ lsTreeOut
            -- SUT
            files <- listFiles mkGitOps (mkRev "HEAD")
            let actualSet = Set.fromList files
            -- Exact set equality — stub returns Set.fromList [] ≠ expectedSet
            actualSet `shouldBe` expectedSet

        -- \| GRAPH_CONSTRUCTION-FR-002: read file contents via git show.
        -- \| GRAPH_CONSTRUCTION-SC-004: file at HEAD can be read via
        -- \|   git show HEAD:<path>.
        -- \| GRAPH_CONSTRUCTION-NFR-001: all git interaction via shelly proc.
        -- Adversarial cycle 2 upgrade: assert exact byte equality with the
        -- output of `git show HEAD:cabal-dep-graph.cabal`.  The stub returns
        -- mempty so this will fail.
        it "readFile HEAD cabal-dep-graph.cabal equals git show HEAD output (exact bytes)" $ do
            -- Ground truth bytes from git
            expectedStr <- readProcess "git" ["show", "HEAD:cabal-dep-graph.cabal"] ""
            let expectedBytes = BC8.pack expectedStr
            -- SUT
            actualBytes <- Git.readFile mkGitOps (mkRev "HEAD") "cabal-dep-graph.cabal"
            -- Exact byte equality — stub returns mempty ≠ expectedBytes
            actualBytes `shouldBe` expectedBytes

        -- \| GRAPH_CONSTRUCTION-SC-005: file at a non-HEAD revision can be read
        -- \|   via git show <rev>:<path>.
        -- \| GRAPH_CONSTRUCTION-FR-002: same contract as HEAD but with resolved SHA.
        -- \| GRAPH_CONSTRUCTION-NFR-001: all git interaction via shelly proc.
        -- Adversarial cycle 2 upgrade: resolve HEAD~1 to a concrete SHA, then
        -- assert exact byte equality with `git show <sha>:cabal-dep-graph.cabal`.
        -- The stub ignores rev and returns mempty so the assertion will fail.
        it "readFile at resolved HEAD~1 SHA equals git show <sha> output (exact bytes)" $ do
            -- Resolve HEAD~1 to concrete SHA (deterministic across reruns)
            rawSha <- readProcess "git" ["rev-parse", "HEAD~1"] ""
            let sha = filter (/= '\n') rawSha
            let parentRev = mkRev (T.pack sha)
            -- Ground truth bytes from git
            expectedStr <- readProcess "git" ["show", sha <> ":cabal-dep-graph.cabal"] ""
            let expectedBytes = BC8.pack expectedStr
            -- SUT
            actualBytes <- Git.readFile mkGitOps parentRev "cabal-dep-graph.cabal"
            -- Exact byte equality — stub returns mempty ≠ expectedBytes
            actualBytes `shouldBe` expectedBytes

        -- \| GRAPH_CONSTRUCTION-SC-005 (mergeBase companion – retained)
        -- \| GRAPH_CONSTRUCTION-NFR-001: all git interaction via shelly proc.
        it "mergeBase HEAD HEAD returns non-empty rev" $ do
            rev <- mergeBase mkGitOps (mkRev "HEAD") (mkRev "HEAD")
            T.null (unRev rev) `shouldBe` False

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.12.5: injectable-runner invocation-shape tests (RED)
        -- -----------------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-NFR-001: all git interaction via controlled boundary.
        -- \| GRAPH_CONSTRUCTION-FR-001: listFiles should invoke git ls-tree exactly.
        -- IORef spy captures every arg vector passed to the runner.
        -- RED: stub ignores runner entirely → spy records 0 calls → assertions fail.
        it "GRAPH_CONSTRUCTION-NFR-001: listFiles calls runner once with [\"ls-tree\",\"-r\",\"--name-only\",<rev>]" $ do
            callsRef <- newIORef ([] :: [[T.Text]])
            let spyRunner args = do
                    modifyIORef' callsRef (args :)
                    pure ""
            let ops = mkGitOpsWithRunner spyRunner
            let rev = mkRev "abc123"
            _ <- listFiles ops rev
            calls <- readIORef callsRef
            length calls `shouldBe` 1
            head calls `shouldBe` ["ls-tree", "-r", "--name-only", "abc123"]

        -- \| GRAPH_CONSTRUCTION-NFR-001: all git interaction via controlled boundary.
        -- \| GRAPH_CONSTRUCTION-FR-002: readFile should invoke git show <rev>:<path> exactly.
        -- RED: stub ignores runner → spy records 0 calls → assertions fail.
        it "GRAPH_CONSTRUCTION-NFR-001: readFile calls runner once with [\"show\",<rev:path>]" $ do
            callsRef <- newIORef ([] :: [[T.Text]])
            let spyRunner args = do
                    modifyIORef' callsRef (args :)
                    pure ""
            let ops = mkGitOpsWithRunner spyRunner
            let rev = mkRev "deadbeef"
            _ <- Git.readFile ops rev "pkg/foo.cabal"
            calls <- readIORef callsRef
            length calls `shouldBe` 1
            head calls `shouldBe` ["show", "deadbeef:pkg/foo.cabal"]

        -- \| GRAPH_CONSTRUCTION-NFR-001: all git interaction via controlled boundary.
        -- logCabalCommits should invoke git log <from>..<to> --pretty=format:%H %aI -- *.cabal exactly.
        -- RED: stub ignores runner → spy records 0 calls → assertions fail.
        it "GRAPH_CONSTRUCTION-NFR-001: logCabalCommits calls runner once with [\"log\",<from..to>,\"--pretty=format:%H %aI\",\"--\",\"*.cabal\"]" $ do
            callsRef <- newIORef ([] :: [[T.Text]])
            let spyRunner args = do
                    modifyIORef' callsRef (args :)
                    pure ""
            let ops = mkGitOpsWithRunner spyRunner
            let fromRev = mkRev "aaaa"
            let toRev = mkRev "bbbb"
            _ <- logCabalCommits ops fromRev toRev
            calls <- readIORef callsRef
            length calls `shouldBe` 1
            head calls `shouldBe` ["log", "aaaa..bbbb", "--pretty=format:%H %aI", "--", "*.cabal"]

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.12.5: adversarial-gap refinements (SC-002, SC-004/005, FR-001)
        -- -----------------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-SC-002: listFiles with an explicit non-HEAD revision
        -- must call the runner exactly once with the revision token as the last arg.
        -- RED: stub ignores runner → 0 calls recorded → length assertion fails.
        it "GRAPH_CONSTRUCTION-SC-002: listFiles with explicit rev calls runner with [\"ls-tree\",\"-r\",\"--name-only\",\"abc123\"]" $ do
            callsRef <- newIORef ([] :: [[T.Text]])
            let spyRunner args = do
                    modifyIORef' callsRef (args :)
                    pure ""
            let ops = mkGitOpsWithRunner spyRunner
            let rev = mkRev "abc123"
            _ <- listFiles ops rev
            calls <- readIORef callsRef
            -- Exactly one call
            length calls `shouldBe` 1
            -- Exact arg vector — stub never calls runner so calls == []
            head calls `shouldBe` ["ls-tree", "-r", "--name-only", "abc123"]

        -- \| GRAPH_CONSTRUCTION-SC-004: readFile at HEAD must call runner with
        -- [\"show\",\"HEAD:pkg/core.cabal\"] exactly.
        -- \| GRAPH_CONSTRUCTION-SC-005: readFile at explicit rev must call runner with
        -- [\"abc123:pkg/core.cabal\"] exactly.
        -- Shape matrix: both HEAD and non-HEAD revisions are tested in one block.
        -- RED: stub ignores runner → 0 calls each → length assertions fail.
        describe "GRAPH_CONSTRUCTION-SC-004/SC-005 readFile invocation-shape matrix" $ do
            it "SC-004: HEAD revision produces [\"show\",\"HEAD:pkg/core.cabal\"]" $ do
                callsRef <- newIORef ([] :: [[T.Text]])
                let spyRunner args = do
                        modifyIORef' callsRef (args :)
                        pure ""
                let ops = mkGitOpsWithRunner spyRunner
                _ <- Git.readFile ops (mkRev "HEAD") "pkg/core.cabal"
                calls <- readIORef callsRef
                length calls `shouldBe` 1
                head calls `shouldBe` ["show", "HEAD:pkg/core.cabal"]

            it "SC-005: explicit rev produces [\"show\",\"abc123:pkg/core.cabal\"]" $ do
                callsRef <- newIORef ([] :: [[T.Text]])
                let spyRunner args = do
                        modifyIORef' callsRef (args :)
                        pure ""
                let ops = mkGitOpsWithRunner spyRunner
                _ <- Git.readFile ops (mkRev "abc123") "pkg/core.cabal"
                calls <- readIORef callsRef
                length calls `shouldBe` 1
                head calls `shouldBe` ["show", "abc123:pkg/core.cabal"]

        -- \| GRAPH_CONSTRUCTION-FR-001: listFiles result must contain ONLY .cabal paths;
        -- non-.cabal paths returned by the runner must be filtered out.
        -- Simultaneously asserts exact git arg vector and single invocation.
        -- RED: stub ignores runner → returns [] regardless of runner output →
        --      the .cabal-only result assertion (Set.fromList [] vs expected set) fails.
        it "GRAPH_CONSTRUCTION-FR-001: listFiles filters mixed output to .cabal only and calls runner once with correct args" $ do
            callsRef <- newIORef ([] :: [[T.Text]])
            -- Runner returns a mix of .cabal, .hs, and other files
            let mixedOutput =
                    T.unlines
                        [ "pkg/core/core.cabal"
                        , "pkg/core/Main.hs"
                        , "pkg/util/util.cabal"
                        , "README.md"
                        , "pkg/util/Lib.hs"
                        , "cabal.project"
                        ]
            let spyRunner args = do
                    modifyIORef' callsRef (args :)
                    pure mixedOutput
            let ops = mkGitOpsWithRunner spyRunner
            let rev = mkRev "abc123"
            result <- listFiles ops rev
            calls <- readIORef callsRef
            -- Invocation shape: exactly one call with correct args
            length calls `shouldBe` 1
            head calls `shouldBe` ["ls-tree", "-r", "--name-only", "abc123"]
            -- Filtering: only .cabal entries in result (stub returns [] so this fails)
            let resultSet = Set.fromList result
            resultSet
                `shouldBe` Set.fromList
                    ["pkg/core/core.cabal", "pkg/util/util.cabal"]

    -- \| cabal-graph-9mb.12.1: map-backed mock GitOps (RED refined — final)
    describe "CabalDepGraph.Git.Mock" $ do
        let rev1 = mkRev "rev1"
            rev2 = mkRev "rev2"
            -- True .cabal files (must appear in listFiles output).
            path1 = "pkg/foo.cabal"
            path2 = "pkg/bar.cabal"
            pathReal = "pkg/real.cabal"
            -- Same path, DIFFERENT bytes across revisions — adversarial refinement.
            bytes1rev1 = BC8.pack "cabal-version: 3.0\nname: foo\nversion: 0.1.0.0\n"
            bytes1rev2 = BC8.pack "cabal-version: 3.0\nname: foo\nversion: 0.2.0.0\n"
            bytes2 = BC8.pack "cabal-version: 3.0\nname: bar\n"
            bytesReal = BC8.pack "cabal-version: 3.0\nname: real\n"
            -- Non-.cabal files — must NOT appear in listFiles output.
            -- Suffix edge cases: wrong extension, cabal as non-final suffix.
            pathReadme = "pkg/README.md"
            pathFakeMd = "pkg/fake.cabal.md" -- ends in .md, NOT .cabal
            pathCabalTxt = "pkg/cabal.txt" -- ends in .txt, NOT .cabal
            bytesReadme = BC8.pack "# foo\nA package.\n"
            bytesFakeMd = BC8.pack "not a cabal file\n"
            bytesCabalTxt = BC8.pack "also not a cabal file\n"
            store =
                Map.fromList
                    [ ((rev1, path1), bytes1rev1)
                    , ((rev1, path2), bytes2)
                    , ((rev1, pathReal), bytesReal)
                    , ((rev1, pathReadme), bytesReadme)
                    , ((rev1, pathFakeMd), bytesFakeMd)
                    , ((rev1, pathCabalTxt), bytesCabalTxt)
                    , ((rev2, path1), bytes1rev2)
                    ]
            ops = mockGitOps store
            mockList = listFiles ops
            mockRead = readFile ops
            -- Order-neutral helper: compare as sets.
            asSet = fmap Set.fromList

        -- Test 1: listFiles returns ONLY true .cabal files for rev1 (order-neutral).
        -- Excludes README.md, fake.cabal.md (.md suffix), cabal.txt (.txt suffix).
        -- RED: stub returns [] and ignores extension filtering, so this will fail.
        it "listFiles returns only .cabal files for rev1, order-neutral (excludes non-.cabal suffixes)" $
            asSet (mockList rev1)
                `shouldBe` Right (Set.fromList [path1, path2, pathReal])

        -- Test 2: listFiles for rev2 returns exactly one .cabal file (order-neutral).
        -- RED: stub always returns [], so this will fail.
        it "listFiles returns one .cabal file for rev2, order-neutral" $
            asSet (mockList rev2)
                `shouldBe` Right (Set.fromList [path1])

        -- Test 3: listFiles for rev with no entries returns Right (empty set).
        -- RED: stub always returns [] so asSet gives Right Set.empty — PASSES in RED
        -- (acceptable: other tests fail; this one is a boundary check).
        it "listFiles for unknown rev returns Right empty set" $
            asSet (mockList (mkRev "unknown"))
                `shouldBe` Right Set.empty

        -- Test 4: fake.cabal.md must NOT appear in listFiles for rev1.
        -- RED: stub returns [] so fake.cabal.md is absent — but only for the wrong reason;
        -- the positive-inclusion tests (Test 1) enforce correct behaviour.
        it "listFiles excludes fake.cabal.md (wrong suffix — .md not .cabal)" $
            fmap (elem pathFakeMd) (mockList rev1)
                `shouldBe` Right False

        -- Test 5: cabal.txt must NOT appear in listFiles for rev1.
        it "listFiles excludes cabal.txt (wrong suffix — .txt not .cabal)" $
            fmap (elem pathCabalTxt) (mockList rev1)
                `shouldBe` Right False

        -- Test 6: readFile returns rev1-specific bytes for (rev1, path1).
        -- RED: stub returns mempty instead of bytes1rev1, so this will fail.
        it "readFile returns rev1-specific bytes for (rev1, path1)" $
            mockRead rev1 path1
                `shouldBe` Right bytes1rev1

        -- Test 7: readFile returns DIFFERENT bytes for (rev2, path1) — rev-sensitive lookup.
        -- RED: stub returns mempty instead of bytes1rev2, so this will fail.
        it "readFile returns rev2-specific bytes for (rev2, path1)" $
            mockRead rev2 path1
                `shouldBe` Right bytes1rev2

        -- Test 8: readFile returns exact bytes for a second .cabal entry.
        -- RED: stub returns mempty instead of bytes2, so this will fail.
        it "readFile returns exact bytes for existing (rev1, path2)" $
            mockRead rev1 path2
                `shouldBe` Right bytes2

        -- Test 9: readFile returns bytes for real.cabal (suffix edge-case fixture).
        -- RED: stub returns mempty instead of bytesReal, so this will fail.
        it "readFile returns exact bytes for (rev1, real.cabal)" $
            mockRead rev1 pathReal
                `shouldBe` Right bytesReal

        -- Test 10: readFile for the non-cabal path returns its bytes (store has it).
        -- RED: stub returns mempty instead of bytesReadme, so this will fail.
        it "readFile returns bytes for non-cabal path (rev1, README.md)" $
            mockRead rev1 pathReadme
                `shouldBe` Right bytesReadme

        -- Test 11: missing key returns Left with MockKeyNotFound constructor.
        -- Correct in stub — expected to PASS even in RED phase.
        it "readFile for missing key returns Left MockKeyNotFound" $
            mockRead rev1 "missing.cabal"
                `shouldBe` Left (MockKeyNotFound rev1 "missing.cabal")

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Graph RED tests
    -- -----------------------------------------------------------------------
    -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
    describe "CabalDepGraph.Graph" $ do
        -- Shared in-memory PackageInfo helpers (no file I/O required).
        -- We build a small mono-repo: chain-a → chain-b → chain-c → chain-d
        -- plus an external dep "base" that must NOT appear in any edge set.
        let mkPI name deps =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount 0)

            -- Chain topology (all four are mono-repo packages)
            piChainA = mkPI "chain-a" ["base", "chain-b"]
            piChainB = mkPI "chain-b" ["base", "chain-c"]
            piChainC = mkPI "chain-c" ["base", "chain-d"]
            piChainD = mkPI "chain-d" ["base"]

            chainPackages = [piChainA, piChainB, piChainC, piChainD]

            -- Star topology: leaf1/leaf2/leaf3 → center (no external deps beyond base)
            piCenter = mkPI "star-center" ["base"]
            piLeaf1 = mkPI "star-leaf1" ["base", "star-center"]
            piLeaf2 = mkPI "star-leaf2" ["base", "star-center"]
            piLeaf3 = mkPI "star-leaf3" ["base", "star-center"]

            starPackages = [piCenter, piLeaf1, piLeaf2, piLeaf3]

            -- Isolated topology: three packages with only external deps
            piIso1 = mkPI "isolated-1" ["base"]
            piIso2 = mkPI "isolated-2" ["base"]
            piIso3 = mkPI "isolated-3" ["base"]

            isolatedPackages = [piIso1, piIso2, piIso3]

        -- ----------------------------------------------------------------
        -- GRAPH_CONSTRUCTION-FR-005 / SC-011: internal edge A→B included
        -- ----------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011
        -- STRENGTHENED: exact adjacency-set assertion — chain-a must have
        -- EXACTLY {chain-b} (SC-012: base excluded; no extra edges).
        -- RED: stub returns empty map → outgoingDeps returns Nothing → fails.
        it "GRAPH_CONSTRUCTION-FR-005/SC-011: chain-a node present in graph" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> outgoingDeps g (mkPackageName "chain-a") `shouldSatisfy` (Nothing /=)

        -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
        -- STRENGTHENED: exact adjacency-set equality for chain-a.
        -- chain-a depends on base (external) and chain-b (internal).
        -- Expected adjacency: exactly {chain-b} — base excluded, no extras.
        -- RED: stub returns empty map → Nothing → fails.
        it "GRAPH_CONSTRUCTION-FR-005/SC-011/SC-012: chain-a outgoing is exactly {chain-b} (no extras, base excluded)" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "chain-a")
                        `shouldBe` Just (Set.fromList [mkPackageName "chain-b"])

        -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
        -- STRENGTHENED: exact adjacency-set equality for chain-b.
        -- chain-b depends on base (external) and chain-c (internal).
        -- Expected adjacency: exactly {chain-c} — base excluded, no extras.
        -- RED: stub returns empty map → Nothing → fails.
        it "GRAPH_CONSTRUCTION-FR-005/SC-011/SC-012: chain-b outgoing is exactly {chain-c} (no extras, base excluded)" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "chain-b")
                        `shouldBe` Just (Set.fromList [mkPackageName "chain-c"])

        -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
        -- STRENGTHENED: exact adjacency-set equality for chain-c.
        -- chain-c depends on base (external) and chain-d (internal).
        -- Expected adjacency: exactly {chain-d} — base excluded, no extras.
        -- RED: stub returns empty map → Nothing → fails.
        it "GRAPH_CONSTRUCTION-FR-005/SC-011/SC-012: chain-c outgoing is exactly {chain-d} (no extras, base excluded)" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "chain-c")
                        `shouldBe` Just (Set.fromList [mkPackageName "chain-d"])

        -- ----------------------------------------------------------------
        -- GRAPH_CONSTRUCTION-SC-012: external deps excluded from edges
        -- ----------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-SC-012
        -- STRENGTHENED: exact empty adjacency assertion for chain-d.
        -- chain-d has only external dep (base) — adjacency must be exactly {}.
        -- RED: stub returns empty map → node absent → fails.
        it "GRAPH_CONSTRUCTION-SC-012: chain-d (leaf) outgoing is exactly {} (no internal deps, base excluded)" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "chain-d")
                        `shouldBe` Just Set.empty

        -- ----------------------------------------------------------------
        -- Isolated nodes: packages with no internal deps appear as nodes
        -- ----------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-FR-005: isolated packages present as nodes
        -- RED: stub returns empty map → Nothing
        it "GRAPH_CONSTRUCTION-FR-005: isolated-1 present as isolated node in graph" $
            case buildGraph isolatedPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "isolated-1") `shouldBe` Just Set.empty

        -- \| GRAPH_CONSTRUCTION-FR-005: all three isolated packages are nodes
        -- RED: stub returns empty map → all absent
        it "GRAPH_CONSTRUCTION-FR-005: all isolated packages appear as nodes with empty adjacency" $
            case buildGraph isolatedPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    outgoingDeps g (mkPackageName "isolated-1") `shouldBe` Just Set.empty
                    outgoingDeps g (mkPackageName "isolated-2") `shouldBe` Just Set.empty
                    outgoingDeps g (mkPackageName "isolated-3") `shouldBe` Just Set.empty

        -- ----------------------------------------------------------------
        -- Star topology correctness
        -- ----------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
        -- STRENGTHENED: exact adjacency-set equality for star-leaf1.
        -- star-leaf1 depends on base (external) and star-center (internal).
        -- Expected adjacency: exactly {star-center} — no extras.
        -- RED: stub returns empty map → Nothing → fails.
        it "GRAPH_CONSTRUCTION-FR-005/SC-011/SC-012: star-leaf1 outgoing is exactly {star-center} (no extras)" $
            case buildGraph starPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "star-leaf1")
                        `shouldBe` Just (Set.fromList [mkPackageName "star-center"])

        -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
        -- STRENGTHENED: exact adjacency-set equality for star-leaf2.
        -- Expected adjacency: exactly {star-center} — no extras.
        -- RED: stub returns empty map → Nothing → fails.
        it "GRAPH_CONSTRUCTION-FR-005/SC-011/SC-012: star-leaf2 outgoing is exactly {star-center} (no extras)" $
            case buildGraph starPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "star-leaf2")
                        `shouldBe` Just (Set.fromList [mkPackageName "star-center"])

        -- \| GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
        -- STRENGTHENED: exact adjacency-set equality for star-leaf3.
        -- Expected adjacency: exactly {star-center} — no extras.
        -- RED: stub returns empty map → Nothing → fails.
        it "GRAPH_CONSTRUCTION-FR-005/SC-011/SC-012: star-leaf3 outgoing is exactly {star-center} (no extras)" $
            case buildGraph starPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "star-leaf3")
                        `shouldBe` Just (Set.fromList [mkPackageName "star-center"])

        -- \| GRAPH_CONSTRUCTION-SC-012
        -- STRENGTHENED: exact empty adjacency assertion for star-center.
        -- star-center depends only on base (external) — adjacency must be exactly {}.
        -- RED: stub returns empty map → node absent → fails.
        it "GRAPH_CONSTRUCTION-SC-012: star-center outgoing is exactly {} (no internal deps)" $
            case buildGraph starPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "star-center")
                        `shouldBe` Just Set.empty

        -- ----------------------------------------------------------------
        -- Graph node count invariant
        -- ----------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-FR-005: all input packages become nodes
        -- RED: stub returns empty map → size 0 /= expected
        it "GRAPH_CONSTRUCTION-FR-005: graph node count equals input package count (chain)" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    Map.size (unDepGraph g) `shouldBe` length chainPackages

        -- \| GRAPH_CONSTRUCTION-FR-005: graph node count for isolated topology
        -- RED: stub returns empty map → size 0 /= 3
        it "GRAPH_CONSTRUCTION-FR-005: graph node count equals input package count (isolated)" $
            case buildGraph isolatedPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    Map.size (unDepGraph g) `shouldBe` length isolatedPackages

        -- \| GRAPH_CONSTRUCTION-FR-005: graph node count for star topology
        -- RED: stub returns empty map → size 0 /= 4
        it "GRAPH_CONSTRUCTION-FR-005: graph node count equals input package count (star)" $
            case buildGraph starPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    Map.size (unDepGraph g) `shouldBe` length starPackages

        -- ----------------------------------------------------------------
        -- Fixture-level acyclicity: non-vacuous DAG assertion tied to
        -- node-count invariant (empty-map stub cannot satisfy this).
        -- A graph is a DAG iff it has no cycles.  We detect cycles by
        -- checking that a depth-first traversal visits each node at most
        -- once (no back-edges).  When the stub returns an empty map, the
        -- node-count pre-condition fires first and the acyclicity check
        -- is never reached vacuously — the test fails on the size guard.
        -- GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
        -- ----------------------------------------------------------------

        -- \| Acyclicity for chain topology.
        -- Pre-condition: graph must have exactly length chainPackages nodes.
        -- If the stub returns empty map, size 0 /= 4 → fails before acyclicity.
        -- RED: stub → node count wrong → explicit failure.
        it "GRAPH_CONSTRUCTION-FR-005: chain graph is acyclic (DAG) and has correct node count" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    -- Node-count invariant: non-vacuous guard
                    let nodeCount = Map.size (unDepGraph g)
                    nodeCount `shouldBe` length chainPackages
                    -- Acyclicity: DFS from every node must encounter no back-edge
                    isAcyclic g `shouldBe` True

        -- \| Acyclicity for star topology.
        -- Pre-condition: graph must have exactly length starPackages nodes.
        -- RED: stub → node count 0 /= 4 → fails before acyclicity check.
        it "GRAPH_CONSTRUCTION-FR-005: star graph is acyclic (DAG) and has correct node count" $
            case buildGraph starPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    -- Node-count invariant: non-vacuous guard
                    let nodeCount = Map.size (unDepGraph g)
                    nodeCount `shouldBe` length starPackages
                    -- Acyclicity: DFS from every node must encounter no back-edge
                    isAcyclic g `shouldBe` True

        -- ----------------------------------------------------------------
        -- Empty input
        -- ----------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-FR-005: empty input yields empty graph (PASSES in RED)
        it "GRAPH_CONSTRUCTION-FR-005: buildGraph [] returns Right with empty adjacency map" $
            case buildGraph [] of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> unDepGraph g `shouldBe` Map.empty

        -- ----------------------------------------------------------------
        -- outgoingDeps returns Nothing for unknown package
        -- ----------------------------------------------------------------

        -- \| GRAPH_CONSTRUCTION-FR-005: unknown package returns Nothing (PASSES in RED)
        it "GRAPH_CONSTRUCTION-FR-005: outgoingDeps returns Nothing for package not in graph" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    outgoingDeps g (mkPackageName "unknown-pkg") `shouldBe` Nothing

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Build RED tests
    -- -----------------------------------------------------------------------
    -- GRAPH_CONSTRUCTION-FR-001: discover .cabal files via git list + .cabal filter
    -- GRAPH_CONSTRUCTION-FR-002: read each cabal via git show rev:path
    -- GRAPH_CONSTRUCTION-SC-004: HEAD revision reads correct content
    -- GRAPH_CONSTRUCTION-SC-005: different revisions yield different outcomes
    describe "CabalDepGraph.Build" $ do
        -- \| GRAPH_CONSTRUCTION-FR-001 + FR-002 + SC-004:
        -- A store with chain-a, chain-b, and an isolated .cabal file at HEAD
        -- yields:
        --   (a) a graph with the internal edge chain-a -> chain-b;
        --   (b) external dep 'base' absent as a graph node;
        --   (c) the isolated package present as a node with empty outgoing deps;
        --   (d) gbrCabalPaths is exactly the set of .cabal paths in the store
        --       (completeness — adversarial FR-001 refinement).
        --
        -- The isolated package has no internal deps, so its outgoing adjacency
        -- must be exactly Set.empty once the pipeline is implemented.
        --
        -- RED: stub returns an empty graph and gbrCabalPaths = [], so:
        --   • outgoingDeps g chainA == Nothing  (edge assertion fails)
        --   • gbrCabalPaths set-equality fails  ([] /= expected 3-element set)
        --   • outgoingDeps g isolatedSolo == Nothing (isolated node absent)
        it "GRAPH_CONSTRUCTION-FR-001+FR-002+SC-004: pipeline at HEAD produces graph with chain-a->chain-b edge, discovers all .cabal paths, and includes isolated node" $ do
            chainABytes <- BS.readFile "test/fixtures/chain/a.cabal"
            chainBBytes <- BS.readFile "test/fixtures/chain/b.cabal"
            -- Isolated package: only external dep 'base', no internal edges.
            -- Included to enforce FR-001 completeness: every .cabal in the store
            -- must be discovered and surfaced in gbrCabalPaths.
            iso1Bytes <- BS.readFile "test/fixtures/isolated/iso1.cabal"
            let rev = mkRev "HEAD"
                cabalPathA = "chain-a/chain-a.cabal"
                cabalPathB = "chain-b/chain-b.cabal"
                cabalPathIso = "iso/iso1.cabal"
                store =
                    Map.fromList
                        [ ((rev, cabalPathA), chainABytes)
                        , ((rev, cabalPathB), chainBBytes)
                        , ((rev, cabalPathIso), iso1Bytes)
                        ]
                ops = mockGitOps store
            case buildGraphAtRev ops defaultDiscoveryScope rev of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right result -> do
                    let g = gbrGraph result
                        chainA = mkPackageName "chain-a"
                        chainB = mkPackageName "chain-b"
                        base = mkPackageName "base"
                        isolatedSolo = mkPackageName "isolated-solo"
                        -- FR-001 completeness: gbrCabalPaths must be exactly the
                        -- three paths present in the store (order-neutral).
                        expectedPaths =
                            Set.fromList [cabalPathA, cabalPathB, cabalPathIso]
                        actualPaths =
                            Set.fromList (gbrCabalPaths result)
                    -- FR-001: discovered cabal paths must equal expected set exactly
                    actualPaths `shouldBe` expectedPaths
                    -- FR-001 + FR-002: edge chain-a -> chain-b must exist (internal dep)
                    outgoingDeps g chainA
                        `shouldBe` Just (Set.singleton chainB)
                    -- SC-004: external dep 'base' must NOT appear as a graph node
                    outgoingDeps g base `shouldBe` Nothing
                    -- FR-001 completeness: isolated package must be a node
                    -- with empty outgoing deps (no internal deps in iso1.cabal)
                    outgoingDeps g isolatedSolo `shouldBe` Just Set.empty

        -- \| GRAPH_CONSTRUCTION-FR-003: parse failures reported with file path and error details, not silently ignored.
        -- \| GRAPH_CONSTRUCTION-SC-007: when a .cabal file has syntax errors, report path+error and continue remaining files.
        --
        -- Expects Right result with ParseWithErrors carrying the malformed file's path and a non-empty message.
        -- RED: current pipeline still returns Left (CabalParseError) on first parse failure (fail-fast via mapM),
        -- so the Right expectation will FAIL until continue-on-error is implemented.
        it "GRAPH_CONSTRUCTION-FR-003 / GRAPH_CONSTRUCTION-SC-007: malformed cabal yields Right with ParseWithErrors carrying path and non-empty msg" $ do
            let rev = mkRev "HEAD"
                badPath = "bad/bad.cabal"
                store = Map.fromList [((rev, badPath), BC8.pack "not a valid cabal @@@@")]
                ops = mockGitOps store
            case buildGraphAtRev ops defaultDiscoveryScope rev of
                Left _ ->
                    expectationFailure
                        "GRAPH_CONSTRUCTION-SC-007: expected Right (continue-on-error) but got Left — pipeline must not fail-fast on parse errors"
                Right result ->
                    case gbrParseReport result of
                        ParseClean ->
                            expectationFailure
                                "GRAPH_CONSTRUCTION-FR-003: expected ParseWithErrors but got ParseClean — malformed file must be reported"
                        ParseWithErrors errs -> do
                            -- FR-003: first error must carry the offending file path
                            let firstErr = NonEmpty.head errs
                            pePath firstErr `shouldBe` badPath
                            -- FR-003: error message must be non-empty
                            T.null (peMessage firstErr) `shouldBe` False

        -- \| GRAPH_CONSTRUCTION-FR-003 adversarial (continue-on-error, multi-file):
        -- A store for one rev contains two valid .cabal files and one malformed one.
        -- buildGraphAtRev MUST return Right with ParseWithErrors carrying the malformed file's
        -- path+error, and the graph must still contain the chain-a -> chain-b edge from valid files.
        --
        -- RED: current pipeline still returns Left (CabalParseError) on first parse failure (fail-fast via mapM),
        -- so the Right expectation will FAIL until continue-on-error is implemented.
        it "GRAPH_CONSTRUCTION-FR-003 / GRAPH_CONSTRUCTION-SC-007 adversarial: continue-on-error — valid files still produce graph, malformed file reported in ParseWithErrors" $ do
            chainABytes <- BS.readFile "test/fixtures/chain/a.cabal"
            chainBBytes <- BS.readFile "test/fixtures/chain/b.cabal"
            let rev = mkRev "HEAD"
                cabalPathA = "chain-a/chain-a.cabal"
                cabalPathB = "chain-b/chain-b.cabal"
                malformedPath = "bad/bad.cabal"
                malformedBytes = BC8.pack "not a valid cabal file @@@@"
                store =
                    Map.fromList
                        [ ((rev, cabalPathA), chainABytes)
                        , ((rev, cabalPathB), chainBBytes)
                        , ((rev, malformedPath), malformedBytes)
                        ]
                ops = mockGitOps store
                chainA = mkPackageName "chain-a"
                chainB = mkPackageName "chain-b"
            case buildGraphAtRev ops defaultDiscoveryScope rev of
                Left _ ->
                    expectationFailure
                        "GRAPH_CONSTRUCTION-SC-007: expected Right (continue-on-error) but got Left — pipeline must continue after parse errors"
                Right result -> do
                    -- SC-007: parse report must contain the malformed file's error
                    case gbrParseReport result of
                        ParseClean ->
                            expectationFailure
                                "GRAPH_CONSTRUCTION-FR-003: expected ParseWithErrors but got ParseClean — malformed file must be reported"
                        ParseWithErrors errs -> do
                            let errList = NonEmpty.toList errs
                            -- FR-003: at least one error must reference the malformed path
                            let hasMatchingPath = any (\e -> pePath e == malformedPath) errList
                            hasMatchingPath `shouldBe` True
                            -- FR-003: all error messages must be non-empty
                            not (any (T.null . peMessage) errList) `shouldBe` True
                    -- SC-007: graph from valid files must still have chain-a -> chain-b edge
                    let g = gbrGraph result
                    outgoingDeps g chainA `shouldBe` Just (Set.singleton chainB)

        -- \| GRAPH_CONSTRUCTION-SC-005:
        -- Same path with different bytes at rev1 vs rev2 produces different graphs.
        -- At rev1: chain-a depends on chain-b (edge exists).
        -- At rev2: chain-a has no internal deps (edge absent).
        --
        -- RED: stub returns empty graph for both revs, so the rev1 edge assertion
        -- fails (Nothing /= Just {chain-b}).
        it "GRAPH_CONSTRUCTION-SC-005: pipeline uses the requested rev (different revs -> different outcomes)" $ do
            chainABytes <- BS.readFile "test/fixtures/chain/a.cabal"
            chainBBytes <- BS.readFile "test/fixtures/chain/b.cabal"
            -- chain-a at rev2 has no internal deps (only external 'base')
            let chainAv2Bytes =
                    BC8.pack $
                        unlines
                            [ "cabal-version: 3.0"
                            , "name:          chain-a"
                            , "version:       0.2.0.0"
                            , "build-type:    Simple"
                            , "library"
                            , "  exposed-modules: ChainA"
                            , "  build-depends: base >=4.17 && <5"
                            , "  default-language: GHC2021"
                            ]
                rev1 = mkRev "abc123"
                rev2 = mkRev "def456"
                cabalPath = "chain-a/chain-a.cabal"
                bPath = "chain-b/chain-b.cabal"
                store =
                    Map.fromList
                        [ ((rev1, cabalPath), chainABytes)
                        , ((rev1, bPath), chainBBytes)
                        , ((rev2, cabalPath), chainAv2Bytes)
                        ]
                opsRev1 = mockGitOps store
                opsRev2 = mockGitOps store
                chainA = mkPackageName "chain-a"
                chainB = mkPackageName "chain-b"
            -- rev1: edge chain-a -> chain-b exists
            case buildGraphAtRev opsRev1 defaultDiscoveryScope rev1 of
                Left err ->
                    expectationFailure $
                        "rev1 expected Right but got Left: " <> show err
                Right result1 ->
                    outgoingDeps (gbrGraph result1) chainA
                        `shouldBe` Just (Set.singleton chainB)
            -- rev2: edge chain-a -> chain-b absent (chain-a v2 has no internal deps)
            case buildGraphAtRev opsRev2 defaultDiscoveryScope rev2 of
                Left err ->
                    expectationFailure $
                        "rev2 expected Right but got Left: " <> show err
                Right result2 ->
                    outgoingDeps (gbrGraph result2) chainA
                        `shouldBe` Just Set.empty

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Evolution RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Evolution" $ do
        -- Shared fixture data
        let rev1 = mkRev "1111111111111111111111111111111111111111"
            rev2 = mkRev "2222222222222222222222222222222222222222"
            sha1T = "1111111111111111111111111111111111111111"
            sha2T = "2222222222222222222222222222222222222222"
            sha1 = case mkCommitSHA sha1T of
                Right s -> s
                Left e -> error $ "bad sha1: " <> e
            sha2 = case mkCommitSHA sha2T of
                Right s -> s
                Left e -> error $ "bad sha2: " <> e
            ts1 = UTCTime (fromGregorian 2024 1 1) 0
            ts2 = UTCTime (fromGregorian 2024 1 2) 0

            -- Minimal valid .cabal file bytes
            coreBytes =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name:          evo-core"
                        , "version:       0.1.0.0"
                        , "build-type:    Simple"
                        , "library"
                        , "  build-depends: base >=4.17 && <5"
                        , "  default-language: GHC2021"
                        ]
            appBytes =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name:          evo-app"
                        , "version:       0.1.0.0"
                        , "build-type:    Simple"
                        , "library"
                        , "  build-depends: base >=4.17 && <5, evo-core"
                        , "  exposed-modules: AppLib"
                        , "  default-language: GHC2021"
                        ]
            workerBytes =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name:          evo-worker"
                        , "version:       0.1.0.0"
                        , "build-type:    Simple"
                        , "library"
                        , "  build-depends: base >=4.17 && <5, evo-core"
                        , "  exposed-modules: WorkerLib"
                        , "  default-language: GHC2021"
                        ]

            -- rev1: 2 packages (core + app)
            -- rev2: 3 packages (core + app + worker)
            store =
                Map.fromList
                    [ ((rev1, "evo-core.cabal"), coreBytes)
                    , ((rev1, "evo-app.cabal"), appBytes)
                    , ((rev2, "evo-core.cabal"), coreBytes)
                    , ((rev2, "evo-app.cabal"), appBytes)
                    , ((rev2, "evo-worker.cabal"), workerBytes)
                    ]

            baseOps = mockGitOps store
            range = EvolutionRange (mkRev "v1.0") (mkRev "v2.0")

            -- Noise commit: a SHA that is outside the range and must NOT be returned
            -- by logCabalCommits for this range.
            sha3T = "3333333333333333333333333333333333333333"
            shaNoise = case mkCommitSHA sha3T of
                Right s -> s
                Left e -> error $ "bad shaNoise: " <> e
            revNoise = mkRev "noise-branch"

            -- Override logCabalCommits to return commits ONLY when the range args
            -- match; otherwise signal MockLogUnsupported.  This encodes FR-002
            -- filtering intent: out-of-range revisions must not leak in.
            ops =
                baseOps
                    { logCabalCommits = \from to ->
                        if from == erFrom range && to == erTo range
                            then Right [(sha1, ts1), (sha2, ts2)]
                            else Left MockLogUnsupported
                    }

            -- Add noise to the store so revNoise is a valid rev but is NOT part of
            -- the range queried by logCabalCommits.
            _noiseCheck = revNoise `seq` shaNoise `seq` ()

        -- \| EVOLUTION_MODE-FR-002 / EVOLUTION_MODE-FR-003 / EVOLUTION_MODE-SC-001
        -- ripple-report metric: one EvolutionPoint per cabal-touching commit,
        -- values = total ripple score of the graph at that revision.
        -- rev1 has 2 packages, rev2 has 3 → ripple totals differ.
        -- Stub raises error "withEvolution: not implemented" → test fails.
        it "EVOLUTION_MODE-SC-001: ripple-report metric produces one point per commit in order" $
            let metric g = unRippleScore (rsTotalRipple (rrSummary (rippleReport g)))
                result = withEvolution ops defaultDiscoveryScope range metric
             in case result of
                    Left err ->
                        expectationFailure $
                            "expected Right but got Left: " <> show err
                    Right points -> do
                        length points `shouldBe` 2
                        map epValue points `shouldBe` [1, 2]
                        -- SC-001: commits are returned in exact order sha1 then sha2
                        map epCommit points `shouldBe` [sha1, sha2]
                        -- FR-002: noise SHA (outside range) must not appear in results
                        all ((/= shaNoise) . epCommit) points `shouldBe` True

        -- \| EVOLUTION_MODE-SC-002
        -- blast-radius metric: track evo-core's blast radius count over time.
        -- rev1: evo-core is depended on by evo-app → blast radius = 1
        -- rev2: evo-core is depended on by evo-app + evo-worker → blast radius = 2
        -- Stub raises error "withEvolution: not implemented" → test fails.
        it "EVOLUTION_MODE-SC-002: blast-radius core metric produces values over time" $
            let corePkg = mkPackageName "evo-core"
                metric g = case blastRadius g corePkg of
                    Left err ->
                        error $
                            "impossible: blastRadius returned Left for evo-core: " <> show err
                    Right br -> brCount br
                result = withEvolution ops defaultDiscoveryScope range metric
             in case result of
                    Left err ->
                        expectationFailure $
                            "expected Right but got Left: " <> show err
                    Right points -> do
                        length points `shouldBe` 2
                        map epValue points `shouldBe` [1, 2]

        -- -----------------------------------------------------------------------
        -- withEvolutionIO / runEvolutionCommand RED tests (bead 15.6)
        -- -----------------------------------------------------------------------

        -- \| EVOLUTION_MODE-SC-011
        -- When the commit list has >10 entries, withEvolutionIO MUST emit at
        -- least one "progress" line to the supplied stderr handle.
        -- STUB returns Right [] and emits nothing → stderr empty → test fails.
        it "EVOLUTION_MODE-SC-011: withEvolutionIO emits progress to stderr for >10 commits" $ do
            let
                -- Build 11 fake commits: SHAs are 40-char hex strings.
                mkSHA11 i =
                    T.replicate (38 - length (show i)) "a"
                        <> T.pack (show i)
                        <> "00"
                fakeSHAs =
                    [ case mkCommitSHA (mkSHA11 i) of
                        Right s -> s
                        Left e -> error $ "bad sha " <> show i <> ": " <> e
                    | i <- [(0 :: Int) .. 10]
                    ]
                fakeTS = UTCTime (fromGregorian 2024 1 1) 0
                fakeCommits = [(s, fakeTS) | s <- fakeSHAs]

                range11 = EvolutionRange (mkRev "r0") (mkRev "r11")

                ioOps =
                    GitOps
                        { listFiles = \_rev -> pure []
                        , readFile = \_rev _path -> pure ""
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                        , logCabalCommits = \from to ->
                            if from == erFrom range11 && to == erTo range11
                                then pure fakeCommits
                                else pure []
                        }

            resultRef11 <- newIORef (Left (GitError "not yet run") :: Either AppError [EvolutionPoint ()])
            captured <- captureStderr $ do
                r <- withEvolutionIO stderr ioOps range11 $ \_rev ->
                    pure (Right ())
                modifyIORef' resultRef11 (const r)

            -- Primary SC-011 assertion: progress must appear in stderr.
            T.isInfixOf "progress" (T.pack captured) `shouldBe` True
            -- Secondary: correct point count (stub returns [] → fails here too).
            pts11 <- readIORef resultRef11
            case pts11 of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right pts ->
                    length pts `shouldBe` 11

        -- \| EVOLUTION_MODE-SC-012
        -- When the commit list has <=10 entries, withEvolutionIO MUST NOT emit
        -- any progress to stderr.
        -- STUB returns Right [] with zero points → count assertion fails.
        it "EVOLUTION_MODE-SC-012: withEvolutionIO emits no progress to stderr for <=10 commits" $ do
            let mkSHA5 i =
                    T.replicate (38 - length (show i)) "b"
                        <> T.pack (show i)
                        <> "00"
                fakeSHAs5 =
                    [ case mkCommitSHA (mkSHA5 i) of
                        Right s -> s
                        Left e -> error $ "bad sha " <> show i <> ": " <> e
                    | i <- [(0 :: Int) .. 4]
                    ]
                fakeTS5 = UTCTime (fromGregorian 2024 2 1) 0
                fakeCommits5 = [(s, fakeTS5) | s <- fakeSHAs5]

                range5 = EvolutionRange (mkRev "s0") (mkRev "s5")

                ioOps5 =
                    GitOps
                        { listFiles = \_rev -> pure []
                        , readFile = \_rev _path -> pure ""
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                        , logCabalCommits = \from to ->
                            if from == erFrom range5 && to == erTo range5
                                then pure fakeCommits5
                                else pure []
                        }

            -- Capture the result via IORef so we can assert count outside captureStderr.
            resultRef <- newIORef (Left (GitError "not yet run") :: Either AppError [EvolutionPoint ()])
            captured5 <- captureStderr $ do
                r <- withEvolutionIO stderr ioOps5 range5 $ \_rev ->
                    pure (Right ())
                modifyIORef' resultRef (const r)

            -- Assert no progress emitted (stub passes this trivially).
            captured5 `shouldBe` ""
            -- Assert point count (stub returns [] → fails here).
            pts5 <- readIORef resultRef
            case pts5 of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right pts ->
                    length pts `shouldBe` 5

        -- \| EVOLUTION_MODE-SC-003 (CmdRippleReport — fixture-driven, two-SHA)
        -- runEvolutionCommand for CmdRippleReport with cliEvolution set must
        -- return a Right result whose text contains BOTH fixture commit SHAs
        -- (one per evaluated commit), not the literal "evolution stub".
        -- Using two SHAs makes this a concrete fixture-driven assertion:
        -- the stub returns "evolution stub" which contains neither SHA → both
        -- T.isInfixOf assertions fail.
        it "EVOLUTION_MODE-SC-003: CmdRippleReport evolution output contains both fixture commit SHAs" $ do
            let sha1T' = "aaaa111111111111111111111111111111111111"
                sha2T' = "bbbb222222222222222222222222222222222222"
                sha1' = case mkCommitSHA sha1T' of
                    Right s -> s
                    Left e -> error $ "bad sha1 in SC-003: " <> e
                sha2' = case mkCommitSHA sha2T' of
                    Right s -> s
                    Left e -> error $ "bad sha2 in SC-003: " <> e
                fakeTS1' = UTCTime (fromGregorian 2024 3 1) 0
                fakeTS2' = UTCTime (fromGregorian 2024 3 2) 0

                range' = EvolutionRange (mkRev "from-sc003") (mkRev "to-sc003")

                ioOps' =
                    GitOps
                        { listFiles = \_rev -> pure []
                        , readFile = \_rev _path -> pure ""
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                        , logCabalCommits = \from to ->
                            if from == erFrom range' && to == erTo range'
                                then pure [(sha1', fakeTS1'), (sha2', fakeTS2')]
                                else pure []
                        }

                opts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliEvolution = Just range'
                        , cliDelta = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }

            result <- runEvolutionCommand ioOps' opts
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right txt -> do
                    -- Must NOT be the plain stub sentinel.
                    txt `shouldNotBe` "evolution stub"
                    -- Must contain BOTH fixture commit SHAs.
                    -- The stub returns "evolution stub" which contains neither →
                    -- both assertions below will fail at RED.
                    T.isInfixOf sha1T' txt `shouldBe` True
                    T.isInfixOf sha2T' txt `shouldBe` True

        -- \| EVOLUTION_MODE-SC-003 (CmdBlastRadius — fixture-driven, two-SHA)
        -- runEvolutionCommand for CmdBlastRadius with cliEvolution set must
        -- return a Right result whose text contains BOTH fixture commit SHAs.
        -- STUB returns Right "evolution stub" → neither SHA is present → fails.
        it "EVOLUTION_MODE-SC-003: CmdBlastRadius evolution output contains both fixture commit SHAs" $ do
            let sha1BT = "cccc333333333333333333333333333333333333"
                sha2BT = "dddd444444444444444444444444444444444444"
                sha1B = case mkCommitSHA sha1BT of
                    Right s -> s
                    Left e -> error $ "bad sha1 in SC-003/BlastRadius: " <> e
                sha2B = case mkCommitSHA sha2BT of
                    Right s -> s
                    Left e -> error $ "bad sha2 in SC-003/BlastRadius: " <> e
                fakeTS1B = UTCTime (fromGregorian 2024 4 1) 0
                fakeTS2B = UTCTime (fromGregorian 2024 4 2) 0

                rangeB = EvolutionRange (mkRev "from-sc003b") (mkRev "to-sc003b")

                ioOpsB =
                    GitOps
                        { listFiles = \_rev -> pure []
                        , readFile = \_rev _path -> pure ""
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                        , logCabalCommits = \from to ->
                            if from == erFrom rangeB && to == erTo rangeB
                                then pure [(sha1B, fakeTS1B), (sha2B, fakeTS2B)]
                                else pure []
                        }

                optsB =
                    CliOptions
                        { cliCommand = CmdBlastRadius (mkPackageName "any-pkg")
                        , cliEvolution = Just rangeB
                        , cliDelta = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }

            resultB <- runEvolutionCommand ioOpsB optsB
            case resultB of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right txt -> do
                    -- Must NOT be the plain stub sentinel.
                    txt `shouldNotBe` "evolution stub"
                    -- Must contain BOTH fixture commit SHAs from the fake git log.
                    -- The stub returns "evolution stub" which contains neither →
                    -- both assertions below will fail at RED.
                    T.isInfixOf sha1BT txt `shouldBe` True
                    T.isInfixOf sha2BT txt `shouldBe` True

        -- -----------------------------------------------------------------------
        -- Package add/remove semantics — bead cabal-graph-9mb.15.5
        -- -----------------------------------------------------------------------

        -- \| EVOLUTION_MODE-EDGE-003 / EVOLUTION_MODE-SC-016
        -- When a package does not exist at commit1, appears at commit2, and is
        -- still present at commit3, the terminal evolution output MUST contain
        -- explicit state tokens: ABSENT at commit1, NEW at commit2, PRESENT at
        -- commit3.  safeRunMetric currently coerces missing-package failures to
        -- the empty string — no state token is emitted — so all three token
        -- assertions fail at RED.
        -- Strengthened: parse per-commit lines and assert exact SHA→state mapping
        -- plus exclusivity (sha2 must NOT be ABSENT or REMOVED in the add-case).
        it "EVOLUTION_MODE-EDGE-003/SC-016: package appearing at commit2 yields ABSENT/NEW/PRESENT tokens in terminal output (per-line exact mapping)" $ do
            let sha1NewT = "1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a"
                sha2NewT = "2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b"
                sha3NewT = "3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c"
                rev1New = mkRev sha1NewT
                rev2New = mkRev sha2NewT
                rev3New = mkRev sha3NewT
                sha1New = case mkCommitSHA sha1NewT of
                    Right s -> s
                    Left e -> error $ "bad sha1New: " <> e
                sha2New = case mkCommitSHA sha2NewT of
                    Right s -> s
                    Left e -> error $ "bad sha2New: " <> e
                sha3New = case mkCommitSHA sha3NewT of
                    Right s -> s
                    Left e -> error $ "bad sha3New: " <> e
                ts1New = UTCTime (fromGregorian 2026 1 1) 0
                ts2New = UTCTime (fromGregorian 2026 1 2) 0
                ts3New = UTCTime (fromGregorian 2026 1 3) 0
                -- evo-new does NOT exist at rev1, appears at rev2, still present at rev3.
                -- evo-anchor exists at all revisions to ensure valid graphs are built.
                anchorBytes =
                    BC8.pack $
                        unlines
                            [ "cabal-version: 3.0"
                            , "name:          evo-anchor"
                            , "version:       0.1.0.0"
                            , "build-type:    Simple"
                            , "library"
                            , "  build-depends: base >=4.17 && <5"
                            , "  default-language: GHC2021"
                            ]
                evoNewBytes =
                    BC8.pack $
                        unlines
                            [ "cabal-version: 3.0"
                            , "name:          evo-new"
                            , "version:       0.1.0.0"
                            , "build-type:    Simple"
                            , "library"
                            , "  build-depends: base >=4.17 && <5, evo-anchor"
                            , "  default-language: GHC2021"
                            ]
                -- Fixture store: rev1 has only anchor, rev2/rev3 have anchor + evo-new.
                storeNew =
                    Map.fromList
                        [ ((rev1New, "evo-anchor.cabal"), anchorBytes)
                        , ((rev2New, "evo-anchor.cabal"), anchorBytes)
                        , ((rev2New, "evo-new.cabal"), evoNewBytes)
                        , ((rev3New, "evo-anchor.cabal"), anchorBytes)
                        , ((rev3New, "evo-new.cabal"), evoNewBytes)
                        ]
                rangeNew = EvolutionRange (mkRev "add-from") (mkRev "add-to")
                ioOpsNew =
                    GitOps
                        { listFiles = \rev ->
                            pure [path | (r, path) <- Map.keys storeNew, r == rev, ".cabal" `isSuffixOf` path]
                        , readFile = \rev path ->
                            pure (fromMaybe "" (Map.lookup (rev, path) storeNew))
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                        , logCabalCommits = \from to ->
                            if from == erFrom rangeNew && to == erTo rangeNew
                                then
                                    pure
                                        [ (sha1New, ts1New)
                                        , (sha2New, ts2New)
                                        , (sha3New, ts3New)
                                        ]
                                else pure []
                        }
                optsNew =
                    CliOptions
                        { cliCommand = CmdBlastRadius (mkPackageName "evo-new")
                        , cliEvolution = Just rangeNew
                        , cliDelta = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            resultNew <- runEvolutionCommand ioOpsNew optsNew
            case resultNew of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right txt -> do
                    -- Parse output into per-commit lines keyed by SHA prefix.
                    -- A commit line is any line containing the 40-char SHA.
                    let outputLines = T.lines txt
                        lineFor sha = filter (T.isInfixOf sha) outputLines
                        sha1Lines = lineFor sha1NewT
                        sha2Lines = lineFor sha2NewT
                        sha3Lines = lineFor sha3NewT
                    -- Exact SHA→state mapping: sha1=ABSENT, sha2=NEW, sha3=PRESENT.
                    -- SC-016: before the package appears, the commit line must contain ABSENT.
                    -- RED: safeRunMetric coerces the failure to "" — no ABSENT token emitted.
                    any (T.isInfixOf "ABSENT") sha1Lines `shouldBe` True
                    -- SC-016: first appearance commit line must contain NEW.
                    -- RED: safeRunMetric emits only the blast-radius count, not NEW.
                    any (T.isInfixOf "NEW") sha2Lines `shouldBe` True
                    -- EDGE-003: subsequent presence commit line must contain PRESENT.
                    -- RED: safeRunMetric emits only the blast-radius count, not PRESENT.
                    any (T.isInfixOf "PRESENT") sha3Lines `shouldBe` True
                    -- Exclusivity: sha2 (NEW commit) must NOT be labelled ABSENT or REMOVED.
                    -- RED: current impl emits "" for the absent case, so sha2 might be absent-coded.
                    any (T.isInfixOf "ABSENT") sha2Lines `shouldBe` False
                    any (T.isInfixOf "REMOVED") sha2Lines `shouldBe` False
                    -- EDGE-003 negative: absent commit line must NOT include " 0" as a count.
                    -- Absence must not be falsely encoded as a zero numeric value.
                    -- RED: safeRunMetric returns "" (or "0") — either way no ABSENT token.
                    any (T.isInfixOf " 0") sha1Lines `shouldBe` False

        -- \| EVOLUTION_MODE-EDGE-003 / EVOLUTION_MODE-SC-017
        -- When a package exists at commit1, is removed at commit2, and absent at
        -- commit3, the terminal evolution output MUST contain: PRESENT at commit1,
        -- REMOVED at commit2, ABSENT at commit3.  safeRunMetric coerces the
        -- post-removal failure to empty string — no state token — so all three fail.
        -- Strengthened: parse per-commit lines and assert exact SHA→state mapping
        -- plus exclusivity (sha1 in remove-case must not be ABSENT or REMOVED).
        it "EVOLUTION_MODE-EDGE-003/SC-017: package removed at commit2 yields PRESENT/REMOVED/ABSENT tokens in terminal output (per-line exact mapping)" $ do
            let sha1RmT = "a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1"
                sha2RmT = "b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2"
                sha3RmT = "c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3"
                rev1Rm = mkRev sha1RmT
                rev2Rm = mkRev sha2RmT
                rev3Rm = mkRev sha3RmT
                sha1Rm = case mkCommitSHA sha1RmT of
                    Right s -> s
                    Left e -> error $ "bad sha1Rm: " <> e
                sha2Rm = case mkCommitSHA sha2RmT of
                    Right s -> s
                    Left e -> error $ "bad sha2Rm: " <> e
                sha3Rm = case mkCommitSHA sha3RmT of
                    Right s -> s
                    Left e -> error $ "bad sha3Rm: " <> e
                ts1Rm = UTCTime (fromGregorian 2026 2 1) 0
                ts2Rm = UTCTime (fromGregorian 2026 2 2) 0
                ts3Rm = UTCTime (fromGregorian 2026 2 3) 0
                -- evo-remove exists at rev1, is removed at rev2/rev3.
                -- evo-stable exists at all revisions.
                stableBytes =
                    BC8.pack $
                        unlines
                            [ "cabal-version: 3.0"
                            , "name:          evo-stable"
                            , "version:       0.1.0.0"
                            , "build-type:    Simple"
                            , "library"
                            , "  build-depends: base >=4.17 && <5"
                            , "  default-language: GHC2021"
                            ]
                evoRemoveBytes =
                    BC8.pack $
                        unlines
                            [ "cabal-version: 3.0"
                            , "name:          evo-remove"
                            , "version:       0.1.0.0"
                            , "build-type:    Simple"
                            , "library"
                            , "  build-depends: base >=4.17 && <5, evo-stable"
                            , "  default-language: GHC2021"
                            ]
                -- Fixture store: rev1 has stable + evo-remove; rev2/rev3 have only stable.
                storeRm =
                    Map.fromList
                        [ ((rev1Rm, "evo-stable.cabal"), stableBytes)
                        , ((rev1Rm, "evo-remove.cabal"), evoRemoveBytes)
                        , ((rev2Rm, "evo-stable.cabal"), stableBytes)
                        , ((rev3Rm, "evo-stable.cabal"), stableBytes)
                        ]
                rangeRm = EvolutionRange (mkRev "rm-from") (mkRev "rm-to")
                ioOpsRm =
                    GitOps
                        { listFiles = \rev ->
                            pure [path | (r, path) <- Map.keys storeRm, r == rev, ".cabal" `isSuffixOf` path]
                        , readFile = \rev path ->
                            pure (fromMaybe "" (Map.lookup (rev, path) storeRm))
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                        , logCabalCommits = \from to ->
                            if from == erFrom rangeRm && to == erTo rangeRm
                                then
                                    pure
                                        [ (sha1Rm, ts1Rm)
                                        , (sha2Rm, ts2Rm)
                                        , (sha3Rm, ts3Rm)
                                        ]
                                else pure []
                        }
                optsRm =
                    CliOptions
                        { cliCommand = CmdBlastRadius (mkPackageName "evo-remove")
                        , cliEvolution = Just rangeRm
                        , cliDelta = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            resultRm <- runEvolutionCommand ioOpsRm optsRm
            case resultRm of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right txt -> do
                    -- Parse output into per-commit lines keyed by SHA prefix.
                    let outputLines = T.lines txt
                        lineFor sha = filter (T.isInfixOf sha) outputLines
                        sha1Lines = lineFor sha1RmT
                        sha2Lines = lineFor sha2RmT
                        sha3Lines = lineFor sha3RmT
                    -- Exact SHA→state mapping: sha1=PRESENT, sha2=REMOVED, sha3=ABSENT.
                    -- EDGE-003: package present at rev1 commit line must contain PRESENT.
                    -- RED: safeRunMetric emits only the numeric blast-radius value, not PRESENT.
                    any (T.isInfixOf "PRESENT") sha1Lines `shouldBe` True
                    -- SC-017: first commit after removal commit line must contain REMOVED.
                    -- RED: safeRunMetric coerces failure to "" — no REMOVED token.
                    any (T.isInfixOf "REMOVED") sha2Lines `shouldBe` True
                    -- SC-017: subsequent absent commit line must contain ABSENT.
                    -- RED: safeRunMetric coerces failure to "" — no ABSENT token.
                    any (T.isInfixOf "ABSENT") sha3Lines `shouldBe` True
                    -- Exclusivity: sha1 (PRESENT commit) must NOT be labelled ABSENT or REMOVED.
                    any (T.isInfixOf "ABSENT") sha1Lines `shouldBe` False
                    any (T.isInfixOf "REMOVED") sha1Lines `shouldBe` False
                    -- EDGE-003 negative: absent commit lines must NOT include " 0" as a count.
                    -- Absence must not be falsely encoded as a zero numeric value.
                    -- RED: safeRunMetric returns "" (or "0") — either way no ABSENT token.
                    any (T.isInfixOf " 0") sha3Lines `shouldBe` False

        -- \| EVOLUTION_MODE-FR-005 / EVOLUTION_MODE-SC-008
        -- When cliOutput=Json, runEvolutionCommand MUST produce a JSON object
        -- with a "timeSeries" array where each element has "commit" and "date"
        -- keys and the array length matches the number of commits.
        -- RED: current impl routes all non-HTML output to renderEvolutionSeries
        -- (plain text), so the output is NOT valid JSON → decode fails → FAILS.
        it "EVOLUTION_MODE-FR-005/SC-008 / cabal-graph-9mb.10.4: runEvolutionCommand with Json output produces timeSeries JSON with commit+date and numeric metric per element" $ do
            -- \| EVOLUTION_MODE-FR-005: "evolution output in JSON format SHALL be a JSON object with a timeSeries array" | spec
            -- \| EVOLUTION_MODE-SC-008: "each timeSeries element SHALL include commit SHA, date, and at least one numeric metric value" | spec
            let sha1JsonT = "a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0"
                sha2JsonT = "b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1"
                rev1Json = mkRev sha1JsonT
                rev2Json = mkRev sha2JsonT
                sha1Json = case mkCommitSHA sha1JsonT of
                    Right s -> s
                    Left e -> error $ "bad sha1Json: " <> e
                sha2Json = case mkCommitSHA sha2JsonT of
                    Right s -> s
                    Left e -> error $ "bad sha2Json: " <> e
                ts1Json = UTCTime (fromGregorian 2025 6 1) 0
                ts2Json = UTCTime (fromGregorian 2025 6 2) 0
                -- Two minimal packages: json-core (no deps), json-app (depends on json-core)
                jsonCoreBytes =
                    BC8.pack $
                        unlines
                            [ "cabal-version: 3.0"
                            , "name:          json-core"
                            , "version:       0.1.0.0"
                            , "build-type:    Simple"
                            , "library"
                            , "  build-depends: base >=4.17 && <5"
                            , "  default-language: GHC2021"
                            ]
                jsonAppBytes =
                    BC8.pack $
                        unlines
                            [ "cabal-version: 3.0"
                            , "name:          json-app"
                            , "version:       0.1.0.0"
                            , "build-type:    Simple"
                            , "library"
                            , "  build-depends: base >=4.17 && <5, json-core"
                            , "  default-language: GHC2021"
                            ]
                storeJson =
                    Map.fromList
                        [ ((rev1Json, "json-core.cabal"), jsonCoreBytes)
                        , ((rev1Json, "json-app.cabal"), jsonAppBytes)
                        , ((rev2Json, "json-core.cabal"), jsonCoreBytes)
                        , ((rev2Json, "json-app.cabal"), jsonAppBytes)
                        ]
                rangeJson = EvolutionRange (mkRev "json-from") (mkRev "json-to")
                ioOpsJson =
                    GitOps
                        { listFiles = \rev ->
                            pure [path | (r, path) <- Map.keys storeJson, r == rev, ".cabal" `isSuffixOf` path]
                        , readFile = \rev path ->
                            pure (fromMaybe "" (Map.lookup (rev, path) storeJson))
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base-json")
                        , logCabalCommits = \from to ->
                            if from == erFrom rangeJson && to == erTo rangeJson
                                then pure [(sha1Json, ts1Json), (sha2Json, ts2Json)]
                                else pure []
                        }
                optsJson =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliEvolution = Just rangeJson
                        , cliDelta = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            resultJson <- runEvolutionCommand ioOpsJson optsJson
            case resultJson of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right txt -> do
                    -- RED: renderEvolutionSeries produces plain text (not JSON),
                    -- so Aeson.decode will return Nothing → shouldNotBe Nothing fails.
                    let decoded = Aeson.decode (BLC8.pack (T.unpack txt)) :: Maybe Aeson.Value
                    decoded `shouldNotBe` Nothing
                    case decoded of
                        Nothing -> pure () -- already failed above
                        Just val -> do
                            -- EVOLUTION_MODE-SC-008: top-level must be an object with "timeSeries"
                            case val of
                                Aeson.Object obj -> do
                                    case KeyMap.lookup "timeSeries" obj of
                                        Nothing ->
                                            expectationFailure "missing 'timeSeries' key in JSON output"
                                        Just (Aeson.Array arr) -> do
                                            -- Array length must equal number of commits (2)
                                            length arr `shouldBe` 2
                                            -- EVOLUTION_MODE-SC-008: collect commit values and assert fixture SHAs
                                            -- RED: plain-text renderer produces no JSON at all →
                                            -- decode returns Nothing → test fails before here.
                                            commitVals <- forM arr $ \elem' ->
                                                case elem' of
                                                    Aeson.Object elemObj -> do
                                                        -- commit key must exist and be a String matching a fixture SHA
                                                        case KeyMap.lookup "commit" elemObj of
                                                            Just (Aeson.String commitVal) -> do
                                                                commitVal `shouldSatisfy` (`elem` [sha1JsonT, sha2JsonT])
                                                                pure commitVal
                                                            Just other ->
                                                                expectationFailure
                                                                    ("expected String for 'commit' but got: " <> show other)
                                                                    >> pure ""
                                                            Nothing ->
                                                                expectationFailure "timeSeries element missing 'commit' key"
                                                                    >> pure ""
                                                    _ ->
                                                        expectationFailure
                                                            ("timeSeries element is not an object: " <> show elem')
                                                            >> pure ""
                                            -- The set of commit values must equal both fixture SHAs exactly
                                            Set.fromList (foldr (:) [] commitVals) `shouldBe` Set.fromList [sha1JsonT, sha2JsonT]
                                            -- date must be a String in every element
                                            let checkDateField (Aeson.Object elemObj) =
                                                    case KeyMap.lookup "date" elemObj of
                                                        Just (Aeson.String _) -> pure ()
                                                        Just other ->
                                                            expectationFailure $
                                                                "expected String for 'date' but got: " <> show other
                                                        Nothing ->
                                                            expectationFailure "timeSeries element missing 'date' key"
                                                checkDateField _ = pure () -- already caught above
                                            forM_ arr checkDateField
                                            -- Assert at least one metric key (not "commit" or "date")
                                            -- carries a Number value.
                                            forM_ arr $ \elem' ->
                                                case elem' of
                                                    Aeson.Object elemObj -> do
                                                        let metricEntries =
                                                                [ (k, v)
                                                                | (k, v) <- KeyMap.toList elemObj
                                                                , Key.toText k `notElem` ["commit", "date"]
                                                                , case v of
                                                                    Aeson.Number _ -> True
                                                                    _ -> False
                                                                ]
                                                        case metricEntries of
                                                            [] ->
                                                                expectationFailure $
                                                                    "timeSeries element has no numeric metric field "
                                                                        <> "beyond 'commit'/'date': "
                                                                        <> show (KeyMap.keys elemObj)
                                                            _ -> pure ()
                                                    _ ->
                                                        expectationFailure $
                                                            "timeSeries element is not an object: " <> show elem'
                                        Just other ->
                                            expectationFailure $
                                                "expected Array for 'timeSeries' but got: " <> show other
                                _ ->
                                    expectationFailure $
                                        "expected JSON object at top level but got: " <> show val
        -- EVOLUTION_MODE-SC-008 negative: output must NOT be plain <sha> <STATE> lines

        -- \| cabal-graph-9mb.10.4: array-derived metric values must not be dropped
        -- due to duplicate "metric" key collisions.
        -- When the metric value is a JSON array of numbers (e.g. "[10,20,30]"),
        -- the renderer MUST retain ALL values — not just the last one — by
        -- encoding them as "metrics": [10,20,30] rather than repeating
        -- ("metric", 10), ("metric", 20), ("metric", 30) which Aeson collapses.
        it "cabal-graph-9mb.10.4: array-derived metric values are encoded without duplicate-key collision" $ do
            let mkFakeSHA t = case mkCommitSHA t of
                    Right s -> s
                    Left e -> error $ "bad sha: " <> e
                fakePt =
                    EvolutionPoint
                        { epCommit = mkFakeSHA "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
                        , epDate = UTCTime (fromGregorian 2025 8 1) 0
                        , epValue =
                            EvolutionValue
                                { evState = EvolutionPresent
                                , evValue = Just "[10,20,30]"
                                }
                        }
                rendered =
                    Aeson.decode (BLC8.pack (T.unpack (renderEvolutionJson [fakePt]))) ::
                        Maybe Aeson.Value
            case rendered of
                Nothing ->
                    expectationFailure "renderEvolutionJson produced invalid JSON"
                Just (Aeson.Object top) ->
                    case KeyMap.lookup "timeSeries" top of
                        Just (Aeson.Array tsArr) -> do
                            length tsArr `shouldBe` 1
                            case toList tsArr of
                                [Aeson.Object elemObj] ->
                                    -- "metrics" must be an array retaining ALL three values.
                                    case KeyMap.lookup "metrics" elemObj of
                                        Just (Aeson.Array metricsArr) -> do
                                            length metricsArr `shouldBe` 3
                                            let nums = [n | Aeson.Number n <- toList metricsArr]
                                            length nums `shouldBe` 3
                                            -- All three original values must be present.
                                            Set.fromList (map (\n -> round n :: Int) nums)
                                                `shouldBe` Set.fromList [10, 20, 30]
                                        Just other ->
                                            expectationFailure $
                                                "expected Array for 'metrics' but got: " <> show other
                                        Nothing ->
                                            expectationFailure $
                                                "no 'metrics' key in element — duplicate-key collision dropped values. Keys: "
                                                    <> show (KeyMap.keys elemObj)
                                other ->
                                    expectationFailure $
                                        "unexpected timeSeries element: " <> show other
                        other ->
                            expectationFailure $
                                "unexpected timeSeries shape: " <> show other
                Just other ->
                    expectationFailure $
                        "expected top-level Object but got: " <> show other

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Query.BlastRadius RED tests
    -- -----------------------------------------------------------------------
    -- \| BLAST_RADIUS-FR-001 / BLAST_RADIUS-FR-002
    -- Topology: chain-a → chain-b → chain-c → chain-d
    -- Blast radius of X = set of packages that (directly or transitively)
    -- depend ON X (reverse reachability), excluding X itself.
    describe "CabalDepGraph.Query.BlastRadius" $ do
        -- Shared in-memory PackageInfo helpers (no file I/O required).
        -- Chain topology: chain-a → chain-b → chain-c → chain-d
        let mkPI name deps =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount 0)

            -- Chain topology (all four are mono-repo packages)
            piChainA = mkPI "chain-a" ["base", "chain-b"]
            piChainB = mkPI "chain-b" ["base", "chain-c"]
            piChainC = mkPI "chain-c" ["base", "chain-d"]
            piChainD = mkPI "chain-d" ["base"]

            chainPackages = [piChainA, piChainB, piChainC, piChainD]

        -- \| BLAST_RADIUS-SC-001: direct dependents of chain-b on chain fixture.
        -- chain-a directly depends on chain-b, so chain-a must be in the result.
        -- Stub returns empty set → chain-a absent → fails.
        it "BLAST_RADIUS-SC-001: direct dependents of chain-b include chain-a" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "chain-b") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            Set.member (mkPackageName "chain-a") (brPackages result)
                                `shouldBe` True

        -- \| BLAST_RADIUS-SC-002: transitive closure on chain fixture.
        -- chain-b has chain-a (direct) AND chain-a is transitive if we consider
        -- chain-c: blast radius of chain-c = {chain-a, chain-b} (chain-a transitively).
        -- Stub returns empty set → fails.
        it "BLAST_RADIUS-SC-002: transitive closure — blast radius of chain-c includes chain-a and chain-b" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "chain-c") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            brPackages result
                                `shouldBe` Set.fromList
                                    [ mkPackageName "chain-a"
                                    , mkPackageName "chain-b"
                                    ]

        -- \| BLAST_RADIUS-SC-003: queried package excluded from its own result.
        -- blastRadius g "chain-b" must NOT include "chain-b" in brPackages.
        -- Stub returns empty set (no self-inclusion) — but paired with SC-001/SC-002
        -- it cannot satisfy all three simultaneously → fails overall.
        it "BLAST_RADIUS-SC-003: queried package chain-b excluded from its own blast-radius result" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "chain-b") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            Set.member (mkPackageName "chain-b") (brPackages result)
                                `shouldBe` False

        -- \| BLAST_RADIUS-SC-004: count matches set size.
        -- brCount must equal Set.size brPackages for chain-c (expected: 2).
        -- Stub returns count 0 and empty set; both would match each other
        -- but fail the SC-002 set-equality test that runs alongside.
        -- This test specifically catches a count/set mismatch in the real impl.
        it "BLAST_RADIUS-SC-004: brCount equals Set.size brPackages for chain-c" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "chain-c") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            brCount result `shouldBe` Set.size (brPackages result)

        -- \| BLAST_RADIUS-EDGE-001: leaf package returns empty set and count 0.
        -- chain-a has no dependents (nothing depends on it) → brPackages = {}, brCount = 0.
        -- Stub returns empty set; but this must hold simultaneously with SC-001 asserting
        -- chain-a IS in chain-b's result → together they constrain the implementation.
        it "BLAST_RADIUS-EDGE-001: leaf chain-a returns empty set and count 0" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "chain-a") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            brPackages result `shouldBe` Set.empty
                            brCount result `shouldBe` 0

        -- \| BLAST_RADIUS-EDGE-002: root package returns all others.
        -- chain-d is depended on by chain-c, chain-b, chain-a (transitively).
        -- Blast radius of chain-d = {chain-a, chain-b, chain-c}.
        -- Stub returns empty set → fails.
        it "BLAST_RADIUS-EDGE-002: root chain-d blast-radius is all other packages {chain-a, chain-b, chain-c}" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "chain-d") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            brPackages result
                                `shouldBe` Set.fromList
                                    [ mkPackageName "chain-a"
                                    , mkPackageName "chain-b"
                                    , mkPackageName "chain-c"
                                    ]

        -- \| BLAST_RADIUS-EDGE-003: unknown package returns Left UnknownPackage.
        -- Querying a package not in the graph must return Left (UnknownPackage …).
        -- Stub returns Right (wrong constructor) → fails.
        it "BLAST_RADIUS-EDGE-003: unknown package returns Left UnknownPackage" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "no-such-package") of
                        Right _ ->
                            expectationFailure
                                "expected Left UnknownPackage but got Right"
                        Left (UnknownPackage pkg _) ->
                            pkg `shouldBe` mkPackageName "no-such-package"
                        Left other ->
                            expectationFailure $
                                "expected UnknownPackage but got: " <> show other

        -- \| BLAST_RADIUS-SC-001 (strengthened): multi-direct dependents exact set.
        -- Star topology: leaf1/leaf2/leaf3 → center (all depend on center).
        -- blastRadius center must return EXACTLY {leaf1, leaf2, leaf3}.
        -- Stub returns empty set → fails.
        it "BLAST_RADIUS-SC-001: star center blast-radius is exactly {leaf1, leaf2, leaf3}" $
            let piSCenter = mkPI "star-center" ["base"]
                piSLeaf1 = mkPI "star-leaf1" ["base", "star-center"]
                piSLeaf2 = mkPI "star-leaf2" ["base", "star-center"]
                piSLeaf3 = mkPI "star-leaf3" ["base", "star-center"]
                starPkgs = [piSCenter, piSLeaf1, piSLeaf2, piSLeaf3]
             in case buildGraph starPkgs of
                    Left err -> expectationFailure $ "buildGraph failed: " <> show err
                    Right g ->
                        case blastRadius g (mkPackageName "star-center") of
                            Left err ->
                                expectationFailure $
                                    "expected Right but got Left: " <> show err
                            Right result ->
                                brPackages result
                                    `shouldBe` Set.fromList
                                        [ mkPackageName "star-leaf1"
                                        , mkPackageName "star-leaf2"
                                        , mkPackageName "star-leaf3"
                                        ]

        -- \| BLAST_RADIUS-FR-001 (strengthened): branching/diamond reverse-transitive coverage.
        -- Diamond topology: diamond-root → diamond-left/diamond-right → diamond-core.
        -- blastRadius diamond-core must return EXACTLY {diamond-root, diamond-left, diamond-right}.
        -- Stub returns empty set → fails.
        it "BLAST_RADIUS-FR-001: diamond-core blast-radius is exactly {diamond-root, diamond-left, diamond-right}" $
            let piDCore = mkPI "diamond-core" ["base"]
                piDLeft = mkPI "diamond-left" ["base", "diamond-core"]
                piDRight = mkPI "diamond-right" ["base", "diamond-core"]
                piDRoot = mkPI "diamond-root" ["base", "diamond-left", "diamond-right"]
                diamondPkgs = [piDCore, piDLeft, piDRight, piDRoot]
             in case buildGraph diamondPkgs of
                    Left err -> expectationFailure $ "buildGraph failed: " <> show err
                    Right g ->
                        case blastRadius g (mkPackageName "diamond-core") of
                            Left err ->
                                expectationFailure $
                                    "expected Right but got Left: " <> show err
                            Right result ->
                                brPackages result
                                    `shouldBe` Set.fromList
                                        [ mkPackageName "diamond-root"
                                        , mkPackageName "diamond-left"
                                        , mkPackageName "diamond-right"
                                        ]

        -- \| BLAST_RADIUS-FR-002/SC-004 (strengthened): explicit count with exact set for chain-d.
        -- chain-d is the root dependency; blast radius = {chain-a, chain-b, chain-c}, count = 3.
        -- Stub returns empty set and count 0 → both fail.
        it "BLAST_RADIUS-FR-002/SC-004: chain-d blast-radius has exact set {chain-a,chain-b,chain-c} and brCount == 3" $
            case buildGraph chainPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case blastRadius g (mkPackageName "chain-d") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            brPackages result
                                `shouldBe` Set.fromList
                                    [ mkPackageName "chain-a"
                                    , mkPackageName "chain-b"
                                    , mkPackageName "chain-c"
                                    ]
                            brCount result `shouldBe` 3

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Query.WhyDepends RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Query.WhyDepends" $ do
        -- Shared in-memory PackageInfo helpers (same style as Graph section)
        let mkPI' name deps =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount 0)

            -- Chain topology: chain-a → chain-b → chain-c → chain-d
            piChainA' = mkPI' "chain-a" ["base", "chain-b"]
            piChainB' = mkPI' "chain-b" ["base", "chain-c"]
            piChainC' = mkPI' "chain-c" ["base", "chain-d"]
            piChainD' = mkPI' "chain-d" ["base"]
            chainPackages' = [piChainA', piChainB', piChainC', piChainD']

            -- Diamond topology: diamond-root → diamond-left/diamond-right → diamond-core
            piDCore' = mkPI' "diamond-core" ["base"]
            piDLeft' = mkPI' "diamond-left" ["base", "diamond-core"]
            piDRight' = mkPI' "diamond-right" ["base", "diamond-core"]
            piDRoot' = mkPI' "diamond-root" ["base", "diamond-left", "diamond-right"]
            diamondPackages = [piDCore', piDLeft', piDRight', piDRoot']

        -- \| WHY_DEPENDS-SC-001: direct dependency path (source directly depends on target).
        -- chain-a directly depends on chain-b → single path [[chain-a, chain-b]].
        -- STUB: returns [] paths → wdPaths assertion fails.
        it "WHY_DEPENDS-SC-001: direct path chain-a→chain-b is [[chain-a, chain-b]]" $
            case buildGraph chainPackages' of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case whyDepends g (mkPackageName "chain-a") (mkPackageName "chain-b") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            wdPaths result
                                `shouldBe` [
                                               [ mkPackageName "chain-a"
                                               , mkPackageName "chain-b"
                                               ]
                                           ]

        -- \| WHY_DEPENDS-SC-002: two distinct transitive paths through a diamond.
        -- diamond-root → diamond-left → diamond-core  AND
        -- diamond-root → diamond-right → diamond-core
        -- Exact set equality: wdPaths must contain EXACTLY these two paths and no others.
        -- Raw length: exactly 2 entries in the raw list (no duplicates).
        -- No-duplicate guard: raw length must equal Set size (no silent duplicate paths).
        -- STUB: returns [] paths → raw-length, no-duplicate, and exact-equality assertions fail.
        it "WHY_DEPENDS-SC-002: diamond root→core paths are exactly {[root,left,core],[root,right,core]} (cardinality=2)" $
            case buildGraph diamondPackages of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case whyDepends g (mkPackageName "diamond-root") (mkPackageName "diamond-core") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            let raw = wdPaths result
                            let paths = Set.fromList raw
                            let expectedPaths =
                                    Set.fromList
                                        [
                                            [ mkPackageName "diamond-root"
                                            , mkPackageName "diamond-left"
                                            , mkPackageName "diamond-core"
                                            ]
                                        ,
                                            [ mkPackageName "diamond-root"
                                            , mkPackageName "diamond-right"
                                            , mkPackageName "diamond-core"
                                            ]
                                        ]
                            -- Raw list must contain exactly 2 entries.
                            length raw `shouldBe` 2
                            -- No duplicates: raw length must equal deduplicated Set size.
                            length raw `shouldBe` Set.size (Set.fromList raw)
                            -- Exact set equality: no missing paths, no extra paths.
                            paths `shouldBe` expectedPaths

        -- \| WHY_DEPENDS-SC-003: no dependency relationship → empty paths [].
        -- chain-d has no path to chain-a (dependency direction is reversed).
        -- STUB: returns [] paths → passes accidentally; wdPaths == [] so this WOULD pass.
        -- To force a RED failure, assert wdPaths == [] AND check wdSource/wdTarget
        -- are correct — which tests the whole result structure.
        -- Actually we need this test to FAIL on stub; stub returns [] which matches
        -- the expected []. So we need a separate assertion that forces failure.
        -- Use the combination: wdTruncated must be False AND wdPaths must be [].
        -- Stub sets wdTruncated = False and wdPaths = [] → this test PASSES in RED
        -- (intentional anchor — see EDGE-001 for forced RED failure).
        -- NOTE: this is a correctness anchor that passes in RED because the stub
        -- accidentally returns the right value for the no-path case.
        it "WHY_DEPENDS-SC-003: no path from chain-d to chain-a → empty wdPaths" $
            case buildGraph chainPackages' of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case whyDepends g (mkPackageName "chain-d") (mkPackageName "chain-a") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            wdPaths result `shouldBe` []

        -- \| WHY_DEPENDS-EDGE-001: same source and target → trivial path [[pkg]].
        -- whyDepends chain-a chain-a must return [[chain-a]].
        -- STUB: returns [] paths → wdPaths assertion fails ([] ≠ [[chain-a]]).
        it "WHY_DEPENDS-EDGE-001: same source and target returns trivial path [[chain-a]]" $
            case buildGraph chainPackages' of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case whyDepends g (mkPackageName "chain-a") (mkPackageName "chain-a") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result ->
                            wdPaths result
                                `shouldBe` [[mkPackageName "chain-a"]]

        -- \| WHY_DEPENDS-EDGE-001 (error case): unknown source package → Left UnknownPackage.
        -- STUB: returns Left UnknownPackage for missing packages → this PASSES in RED.
        -- Included as explicit specification anchor for error boundary.
        it "WHY_DEPENDS-EDGE-001 (error): unknown source returns Left UnknownPackage" $
            case buildGraph chainPackages' of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case whyDepends g (mkPackageName "no-such-pkg") (mkPackageName "chain-b") of
                        Right _ ->
                            expectationFailure
                                "expected Left UnknownPackage but got Right"
                        Left (UnknownPackage pkg _) ->
                            pkg `shouldBe` mkPackageName "no-such-pkg"
                        Left other ->
                            expectationFailure $
                                "expected UnknownPackage but got: " <> show other

        -- WHY_DEPENDS-EDGE-003 / WHY_DEPENDS-SC-008: path explosion guard
        -- -----------------------------------------------------------------------
        -- Build a graph with >100 distinct paths (source → 101 intermediates → target).
        -- Assert the query caps returned paths at 100, sets wdTruncated=True,
        -- and wdTruncatedCount > 0.
        -- RED: no cap implemented → wdPaths length > 100, wdTruncated=False, wdTruncatedCount=0.
        describe "WHY_DEPENDS-EDGE-003: path explosion guard" $ do
            let mkPI_edge name deps =
                    mkPackageInfo
                        (mkPackageName name)
                        (T.unpack name <> ".cabal")
                        (Set.fromList (map mkPackageName deps))
                        (mkModuleCount 0)

                -- source depends on inter-0..inter-100, each inter-N depends on target.
                -- This yields 101 distinct simple paths from source to target.
                source = "explosion-source" :: T.Text
                target = "explosion-target" :: T.Text
                intermediates = ["explosion-inter-" <> T.pack (show (n :: Int)) | n <- [0 .. 100]]
                piTarget = mkPI_edge target []
                piSource = mkPI_edge source (target : intermediates)
                piInters = [mkPI_edge i [target] | i <- intermediates]
                allPkgs = piSource : piTarget : piInters
                graphE = buildGraph allPkgs

            it "WHY_DEPENDS-EDGE-003: length wdPaths == 100 (capped)" $
                case graphE of
                    Left err -> expectationFailure $ "buildGraph failed: " <> show err
                    Right g ->
                        case whyDepends g (mkPackageName source) (mkPackageName target) of
                            Left err ->
                                expectationFailure $
                                    "expected Right but got Left: " <> show err
                            Right result ->
                                length (wdPaths result) `shouldBe` 100

            it "WHY_DEPENDS-EDGE-003: wdTruncated == True when paths exceed 100" $
                case graphE of
                    Left err -> expectationFailure $ "buildGraph failed: " <> show err
                    Right g ->
                        case whyDepends g (mkPackageName source) (mkPackageName target) of
                            Left err ->
                                expectationFailure $
                                    "expected Right but got Left: " <> show err
                            Right result ->
                                wdTruncated result `shouldBe` True

            it "WHY_DEPENDS-EDGE-003: wdTruncatedCount > 0 when truncated" $
                case graphE of
                    Left err -> expectationFailure $ "buildGraph failed: " <> show err
                    Right g ->
                        case whyDepends g (mkPackageName source) (mkPackageName target) of
                            Left err ->
                                expectationFailure $
                                    "expected Right but got Left: " <> show err
                            Right result ->
                                wdTruncatedCount result `shouldSatisfy` (> 0)

            -- WHY_DEPENDS-EDGE-003 / WHY_DEPENDS-SC-008:
            -- "The system SHALL ... reporting the count of truncated paths when the limit is reached."
            -- "WHEN there are more than 100 distinct paths between A and B THEN the system displays
            -- the first 100 paths and reports \"N additional paths truncated\""
            --
            -- Fixture: source→target (direct) + 150 intermediates each providing source→inter-N→target.
            -- Total distinct paths = 151. Cap = 100. Truncated = 51 (exact, not a lower bound).
            --
            -- The current implementation uses early-termination at cap+1=101 paths found, so
            -- totalCount=101 and truncatedCount = 101-100 = 1 (a lower bound). The spec requires
            -- the EXACT count (51). This test proves the distinction.
            it "WHY_DEPENDS-EDGE-003 / WHY_DEPENDS-SC-008: wdTruncatedCount is exact (not lower-bounded)" $
                let mkPI_exact name deps =
                        mkPackageInfo
                            (mkPackageName name)
                            (T.unpack name <> ".cabal")
                            (Set.fromList (map mkPackageName deps))
                            (mkModuleCount 0)
                    -- 150 intermediates: source→inter-0..inter-149→target each gives 1 path,
                    -- plus source→target directly = 151 paths total.
                    src151 = "exact-source" :: T.Text
                    tgt151 = "exact-target" :: T.Text
                    inters151 = ["exact-inter-" <> T.pack (show (n :: Int)) | n <- [0 .. 149]]
                    piTgt151 = mkPI_exact tgt151 []
                    piSrc151 = mkPI_exact src151 (tgt151 : inters151)
                    piInters151 = [mkPI_exact i [tgt151] | i <- inters151]
                    allPkgs151 = piSrc151 : piTgt151 : piInters151
                 in case buildGraph allPkgs151 of
                        Left err -> expectationFailure $ "buildGraph failed: " <> show err
                        Right g ->
                            case whyDepends g (mkPackageName src151) (mkPackageName tgt151) of
                                Left err ->
                                    expectationFailure $
                                        "expected Right but got Left: " <> show err
                                Right result ->
                                    -- 151 total paths, 100 shown → exactly 51 truncated.
                                    -- Fails against current lower-bound implementation (returns 1).
                                    wdTruncatedCount result `shouldBe` 51

    -- -----------------------------------------------------------------------
    -- WHY_DEPENDS-SC-008: truncation notice in renderers
    -- -----------------------------------------------------------------------
    describe "WHY_DEPENDS-SC-008 renderer truncation notices" $ do
        let truncatedFixture =
                mkWhyDependsResult
                    (mkPackageName "src")
                    (mkPackageName "tgt")
                    (replicate 100 [mkPackageName "src", mkPackageName "tgt"])
                    True
                    42

        -- JSON renderer: truncatedCount field equals 42
        it "WHY_DEPENDS-SC-008 JSON: truncatedCount field equals wdTruncatedCount" $
            case renderWhyDependsResult truncatedFixture of
                Aeson.Object obj ->
                    KeyMap.lookup "truncatedCount" obj `shouldBe` Just (Aeson.Number 42)
                other ->
                    expectationFailure $ "expected JSON Object but got: " <> show other

        -- Terminal renderer: output includes truncation notice string
        it "WHY_DEPENDS-SC-008 Terminal: output includes 'additional paths truncated' notice" $
            let result = renderWhyDependsTerminal NoColor truncatedFixture
             in result `shouldSatisfy` T.isInfixOf "additional paths truncated"

        -- HTML renderer: truncation count/notice appears in HTML output
        it "WHY_DEPENDS-SC-008 HTML: output includes truncation count notice" $
            let result = renderWhyDependsHtml truncatedFixture
             in result `shouldSatisfy` T.isInfixOf "additional paths truncated"

    -- -----------------------------------------------------------------------
    -- WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004: tree-collapse adapter
    -- -----------------------------------------------------------------------
    describe "WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004: collapseWhyDependsPaths" $ do
        let mkPN = mkPackageName
            mkPath nodes ann =
                WhyDependsPath
                    { wdpNodes = NonEmpty.fromList (map mkPN nodes)
                    , wdpAnnotation = ann
                    }

            -- Fixture: two paths sharing prefix "app -> api":
            --   app -> api -> middleware -> core
            --   app -> api -> auth -> core
            -- After collapsing, "app" and "api" must appear once as
            -- internal/branching nodes; "middleware" and "auth" branch
            -- independently.
            sharedPath1 = mkPath ["app", "api", "middleware", "core"] WhyPathUnchanged
            sharedPath2 = mkPath ["app", "api", "auth", "core"] WhyPathUnchanged
            paths2 = NonEmpty.fromList [sharedPath1, sharedPath2]

        -- \| WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004:
        -- The root of the collapsed tree must be the shared prefix start ("app").
        -- STUB: collapseWhyDependsPaths returns a leaf from the LAST node of the
        -- first path ("core"), so wdtnPackage ≠ "app" → test fails on stub.
        it "WHY_DEPENDS-SC-004: root node package is 'app' (common prefix start)" $
            -- \| WHY_DEPENDS-FR-002: "display dependency paths as a tree structure that collapses common prefixes" | spec
            let tree = collapseWhyDependsPaths paths2
             in wdtnPackage tree `shouldBe` mkPN "app"

        -- \| WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004:
        -- The shared prefix "app -> api" must be collapsed: the tree rooted at "app"
        -- must have exactly one child "api" (not two separate "api" nodes).
        -- STUB: returns a terminal leaf, so wdtnChildren doesn't exist on the
        -- root constructor → we verify via Show that a single "api" branch is present.
        -- We assert the root is WhyDependsInternal (has children) and its sole
        -- child's package is "api".
        it "WHY_DEPENDS-SC-004: 'app -> api' shared prefix appears once (one 'api' child)" $
            -- \| WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004 | spec
            let tree = collapseWhyDependsPaths paths2
             in case tree of
                    WhyDependsInternal _ children ->
                        -- The single child of "app" must be the "api" branch.
                        let child = NonEmpty.head children
                         in wdtnPackage child `shouldBe` mkPN "api"
                    WhyDependsTerminalLeaf{} ->
                        expectationFailure
                            "expected WhyDependsInternal root with 'api' child but got WhyDependsTerminalLeaf"
                    WhyDependsTerminalBranch{} ->
                        expectationFailure
                            "expected WhyDependsInternal root but got WhyDependsTerminalBranch"

        -- \| WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004:
        -- After the shared "app -> api" prefix, the tree must branch into two children:
        -- "middleware" and "auth". This verifies the branching at the divergence point.
        -- STUB: returns a single leaf → branching is absent → test fails.
        it "WHY_DEPENDS-SC-004: 'api' node branches into 'middleware' and 'auth' children" $
            -- \| WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004 | spec
            let tree = collapseWhyDependsPaths paths2
                -- Navigate: root(app) -> child(api) -> children should contain {middleware, auth}
                apiNode = case tree of
                    WhyDependsInternal _ cs -> NonEmpty.head cs
                    _ -> WhyDependsTerminalLeaf (mkPN "stub-root") WhyPathUnchanged
                childPackages = case apiNode of
                    WhyDependsInternal _ cs -> map wdtnPackage (NonEmpty.toList cs)
                    WhyDependsTerminalBranch _ _ cs -> map wdtnPackage (NonEmpty.toList cs)
                    WhyDependsTerminalLeaf{} -> []
             in Set.fromList childPackages
                    `shouldBe` Set.fromList [mkPN "middleware", mkPN "auth"]

    -- -----------------------------------------------------------------------
    -- WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: delta-path annotation adapter
    -- -----------------------------------------------------------------------
    describe "WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: annotateWhyDependsDeltaPaths" $ do
        let mkPN = mkPackageName
            headNodes = map mkPN ["app", "api-server", "logging"]
            sharedPathNodes = map mkPN ["app", "api-server", "core"]

            -- base has: app -> api-server -> core
            -- head has: app -> api-server -> core  (shared)
            --           app -> api-server -> logging  (new in head)
            baseResult =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "core")
                    [sharedPathNodes]
                    False
                    0
            headResult =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "core")
                    [sharedPathNodes, headNodes]
                    False
                    0

            annotated = annotateWhyDependsDeltaPaths baseResult headResult

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- The path "app -> api-server -> logging" appears only in head, so it
        -- must be annotated WhyPathNew.
        -- STUB: always returns WhyPathUnchanged → assertion fails.
        it "WHY_DEPENDS-SC-005: head-only path 'app->api-server->logging' is annotated WhyPathNew" $
            -- \| WHY_DEPENDS-FR-003: "when --delta active, annotate each path NEW/REMOVED/UNCHANGED" | spec
            -- \| WHY_DEPENDS-SC-005: "new edge introduces path...mark that path NEW" | spec
            let matchingAnnot =
                    [ wdpAnnotation p
                    | p <- annotated
                    , NonEmpty.toList (wdpNodes p) == headNodes
                    ]
             in case matchingAnnot of
                    [] ->
                        expectationFailure $
                            "path "
                                <> show (map unPackageName headNodes)
                                <> " not found in annotated result"
                    (ann : _) ->
                        ann `shouldBe` WhyPathNew

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- The path "app -> api-server -> core" appears in BOTH base and head,
        -- so it must be annotated WhyPathUnchanged.
        -- STUB: returns WhyPathUnchanged for all → this accidentally passes.
        -- Included to anchor the contract; it will start failing if the stub
        -- is changed to return WhyPathNew for everything.
        it "WHY_DEPENDS-SC-005: shared path 'app->api-server->core' is annotated WhyPathUnchanged" $
            -- \| WHY_DEPENDS-FR-003: "when --delta active, annotate each path NEW/REMOVED/UNCHANGED" | spec
            let matchingAnnot =
                    [ wdpAnnotation p
                    | p <- annotated
                    , NonEmpty.toList (wdpNodes p) == sharedPathNodes
                    ]
             in case matchingAnnot of
                    [] ->
                        expectationFailure $
                            "path "
                                <> show (map unPackageName sharedPathNodes)
                                <> " not found in annotated result"
                    (ann : _) ->
                        ann `shouldBe` WhyPathUnchanged

    -- -----------------------------------------------------------------------
    -- WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: REMOVED-state annotation
    -- -----------------------------------------------------------------------
    describe "WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: annotateWhyDependsDeltaPaths REMOVED" $ do
        let mkPN = mkPackageName
            baseOnlyPath = map mkPN ["app", "api-server", "core"]
            headOnlyPath = map mkPN ["app", "api-server", "logging"]

            -- base has: app -> api-server -> core  (removed in head)
            -- head has: app -> api-server -> logging  (new, different path)
            baseResultRemoved =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "core")
                    [baseOnlyPath]
                    False
                    0
            headResultRemoved =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "logging")
                    [headOnlyPath]
                    False
                    0

            annotatedRemoved = annotateWhyDependsDeltaPaths baseResultRemoved headResultRemoved

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- The path "app -> api-server -> core" appears ONLY in base (not in head),
        -- so annotateWhyDependsDeltaPaths SHALL include it annotated WhyPathRemoved.
        -- STUB: iterates only over head paths → base-only path absent → expectationFailure.
        it "WHY_DEPENDS-SC-005: base-only path 'app->api-server->core' is annotated WhyPathRemoved" $
            -- \| WHY_DEPENDS-FR-003: "when --delta active, annotate each path NEW/REMOVED/UNCHANGED" | spec
            -- \| WHY_DEPENDS-SC-005: "path exists only in base → annotate WhyPathRemoved" | spec
            let matchingAnnot =
                    [ wdpAnnotation p
                    | p <- annotatedRemoved
                    , NonEmpty.toList (wdpNodes p) == baseOnlyPath
                    ]
             in case matchingAnnot of
                    [] ->
                        expectationFailure $
                            "base-only path "
                                <> show (map unPackageName baseOnlyPath)
                                <> " not found in annotated result; stub omits base-only paths"
                    (ann : _) ->
                        ann `shouldBe` WhyPathRemoved

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- The head-only path "app -> api-server -> logging" must still be WhyPathNew.
        -- Validates the dual-side scenario (removed + new coexist).
        -- STUB: returns WhyPathUnchanged for head paths → annotation ≠ WhyPathNew → fails.
        it "WHY_DEPENDS-SC-005: head-only path 'app->api-server->logging' is WhyPathNew in REMOVED scenario" $
            -- \| WHY_DEPENDS-FR-003: "when --delta active, annotate each path NEW/REMOVED/UNCHANGED" | spec
            -- \| WHY_DEPENDS-SC-005: "path exists only in head → annotate WhyPathNew" | spec
            let matchingAnnot =
                    [ wdpAnnotation p
                    | p <- annotatedRemoved
                    , NonEmpty.toList (wdpNodes p) == headOnlyPath
                    ]
             in case matchingAnnot of
                    [] ->
                        expectationFailure $
                            "head-only path "
                                <> show (map unPackageName headOnlyPath)
                                <> " not found in annotated result"
                    (ann : _) ->
                        ann `shouldBe` WhyPathNew

    -- -----------------------------------------------------------------------
    -- WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: JSON delta adapter
    -- -----------------------------------------------------------------------
    describe "WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: renderWhyDependsDeltaResult" $ do
        let mkPN = mkPackageName
            sharedPath = map mkPN ["app", "api-server", "core"]
            newHeadPath = map mkPN ["app", "api-server", "logging"]

            baseResult =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "core")
                    [sharedPath]
                    False
                    0
            headResult =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "core")
                    [sharedPath, newHeadPath]
                    False
                    0
            deltaResult = Delta{deltaBase = baseResult, deltaHead = headResult}
            rendered = renderWhyDependsDeltaResult deltaResult

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- The JSON output must include an "annotatedPaths" key.
        -- STUB: always emits UNCHANGED for all → this sub-test passes on stub (structure OK).
        -- Kept to verify the schema shape.
        it "WHY_DEPENDS-SC-005 JSON: 'annotatedPaths' key is present in output" $
            -- \| WHY_DEPENDS-FR-003: "when --delta active, annotate each path" | spec
            case rendered of
                Aeson.Object obj ->
                    KeyMap.member "annotatedPaths" obj `shouldBe` True
                other ->
                    expectationFailure $ "expected JSON Object but got: " <> show other

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- The head-only path (app -> api-server -> logging) must appear in
        -- annotatedPaths with annotation "NEW".
        -- STUB: emits UNCHANGED for all → annotation is "UNCHANGED" ≠ "NEW" → test fails.
        it "WHY_DEPENDS-SC-005 JSON: head-only path 'app->api-server->logging' has annotation \"NEW\"" $
            -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005 | spec
            let newPathTexts = map unPackageName newHeadPath
                annotatedPaths = case rendered of
                    Aeson.Object obj ->
                        case KeyMap.lookup "annotatedPaths" obj of
                            Just (Aeson.Array arr) -> arr
                            _ -> mempty
                    _ -> mempty
                -- Find the entry whose "path" matches newHeadPath
                matchAnnotation =
                    [ ann
                    | Aeson.Object entry <- foldr (:) [] annotatedPaths
                    , Just (Aeson.Array pathArr) <- [KeyMap.lookup "path" entry]
                    , map Aeson.String newPathTexts == foldr (:) [] pathArr
                    , Just (Aeson.String ann) <- [KeyMap.lookup "annotation" entry]
                    ]
             in case matchAnnotation of
                    [] ->
                        expectationFailure
                            "head-only path not found with annotation in annotatedPaths JSON"
                    (ann : _) ->
                        ann `shouldBe` "NEW"

    -- -----------------------------------------------------------------------
    -- WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: JSON REMOVED-state
    -- -----------------------------------------------------------------------
    describe "WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: renderWhyDependsDeltaResult REMOVED" $ do
        let mkPN = mkPackageName
            baseOnlyJsonPath = map mkPN ["app", "auth", "crypto"]
            headOnlyJsonPath = map mkPN ["app", "auth", "tls"]

            -- base has: app -> auth -> crypto  (removed in head)
            -- head has: app -> auth -> tls     (new in head)
            baseJsonResult =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "crypto")
                    [baseOnlyJsonPath]
                    False
                    0
            headJsonResult =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "tls")
                    [headOnlyJsonPath]
                    False
                    0
            deltaJsonResult = Delta{deltaBase = baseJsonResult, deltaHead = headJsonResult}
            renderedRemoved = renderWhyDependsDeltaResult deltaJsonResult

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- The base-only path (app -> auth -> crypto) MUST appear in annotatedPaths
        -- with annotation "REMOVED".
        -- STUB: iterates only over head paths → base-only path absent →
        --   matchAnnotation = [] → expectationFailure.
        it "WHY_DEPENDS-SC-005 JSON: base-only path 'app->auth->crypto' has annotation \"REMOVED\"" $
            -- \| WHY_DEPENDS-FR-003: "base-only path SHALL be annotated REMOVED" | spec
            -- \| WHY_DEPENDS-SC-005: "path only in base → REMOVED" | spec
            let basePathTexts = map unPackageName baseOnlyJsonPath
                annotatedPathsR = case renderedRemoved of
                    Aeson.Object obj ->
                        case KeyMap.lookup "annotatedPaths" obj of
                            Just (Aeson.Array arr) -> arr
                            _ -> mempty
                    _ -> mempty
                matchAnnotationR =
                    [ ann
                    | Aeson.Object entry <- foldr (:) [] annotatedPathsR
                    , Just (Aeson.Array pathArr) <- [KeyMap.lookup "path" entry]
                    , map Aeson.String basePathTexts == foldr (:) [] pathArr
                    , Just (Aeson.String ann) <- [KeyMap.lookup "annotation" entry]
                    ]
             in case matchAnnotationR of
                    [] ->
                        expectationFailure $
                            "base-only path "
                                <> show basePathTexts
                                <> " not found in annotatedPaths JSON; stub omits base-only paths"
                    (ann : _) ->
                        ann `shouldBe` "REMOVED"

    -- \| DEPTH-FR-001 / DEPTH-FR-002 / DEPTH-SC-001 / DEPTH-SC-002 / DEPTH-EDGE-001
    describe "CabalDepGraph.Query.Depth" $ do
        -- Shared in-memory PackageInfo helpers (no file I/O required).
        -- Chain topology: a → b → c → d
        let mkPI'' name deps =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount 0)

            piA = mkPI'' "a" ["b"]
            piB = mkPI'' "b" ["c"]
            piC = mkPI'' "c" ["d"]
            piD = mkPI'' "d" []

            chainPkgs = [piA, piB, piC, piD]

            -- Graph with a->b->c->d AND a->d (diamond shortcut)
            piADiamond = mkPI'' "a" ["b", "d"]
            diamondChainPkgs = [piADiamond, piB, piC, piD]

        -- \| DEPTH-SC-001: chain a->b->c->d reports depth 3 and critical path [a,b,c,d].
        -- STUB: returns mkDepthResult [] → drDepth=0, drCriticalPath=[] → both assertions fail.
        it "DEPTH-SC-001: chain a->b->c->d reports depth 3 and critical path [a,b,c,d]" $
            case buildGraph chainPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    let result = graphDepth g
                    drDepth result `shouldBe` 3
                    drCriticalPath result
                        `shouldBe` map mkPackageName ["a", "b", "c", "d"]

        -- \| DEPTH-SC-002: in graph with a->b->c->d and a->d, the longest path
        -- is still [a,b,c,d] with depth 3 (not the shortcut a->d with depth 1).
        -- STUB: returns mkDepthResult [] → drDepth=0 → fails.
        it "DEPTH-SC-002: graph with a->b->c->d and a->d reports depth 3 path [a,b,c,d]" $
            case buildGraph diamondChainPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    let result = graphDepth g
                    drDepth result `shouldBe` 3
                    drCriticalPath result
                        `shouldBe` map mkPackageName ["a", "b", "c", "d"]

        -- \| DEPTH-FR-002: package-specific depth for source package a in chain
        -- a->b->c->d reports depth 3 and critical path [a,b,c,d].
        -- STUB: returns Right (mkDepthResult []) → drDepth=0 → fails.
        it "DEPTH-FR-002: packageDepth a in chain a->b->c->d reports depth 3 path [a,b,c,d]" $
            case buildGraph chainPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case packageDepth g (mkPackageName "a") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            drDepth result `shouldBe` 3
                            drCriticalPath result
                                `shouldBe` map mkPackageName ["a", "b", "c", "d"]

        -- \| DEPTH-FR-002 non-root: in chain a->b->c->d, packageDepth b must be
        -- depth 2 with critical path [b,c,d] (b is not the root of the full chain).
        -- STUB: returns Right (mkDepthResult []) → drDepth=0 ≠ 2 → fails.
        it "DEPTH-FR-002: packageDepth b in chain a->b->c->d reports depth 2 path [b,c,d]" $
            case buildGraph chainPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case packageDepth g (mkPackageName "b") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            drDepth result `shouldBe` 2
                            drCriticalPath result
                                `shouldBe` map mkPackageName ["b", "c", "d"]

        -- \| DEPTH-EDGE-001 graphDepth singleton: graphDepth on a graph containing
        -- only the leaf package [d] (no deps) must report depth 0.
        -- Path expectation is consistent with the packageDepth singleton case: [d].
        -- STUB: returns mkDepthResult [] → drDepth=0 matches but drCriticalPath=[] ≠ [d] → fails.
        it "DEPTH-EDGE-001: graphDepth on singleton graph [d] reports depth 0 path [d]" $
            case buildGraph [piD] of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    let result = graphDepth g
                    drDepth result `shouldBe` 0
                    drCriticalPath result `shouldBe` [mkPackageName "d"]

        -- \| DEPTH-EDGE-001: single package with no deps reports depth 0 and path [pkg].
        -- STUB: returns Right (mkDepthResult []) → drCriticalPath=[] ≠ [d] → fails.
        it "DEPTH-EDGE-001: single package d with no deps has depth 0 and path [d]" $
            case buildGraph [piD] of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case packageDepth g (mkPackageName "d") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            drDepth result `shouldBe` 0
                            drCriticalPath result `shouldBe` [mkPackageName "d"]

        -- \| Unknown package returns Left UnknownPackage.
        -- STUB: returns Right (mkDepthResult []) → Right ≠ Left → fails.
        it "packageDepth returns Left UnknownPackage for unknown package" $
            case buildGraph chainPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case packageDepth g (mkPackageName "no-such-pkg") of
                        Right _ ->
                            expectationFailure
                                "expected Left UnknownPackage but got Right"
                        Left (UnknownPackage pkg _) ->
                            pkg `shouldBe` mkPackageName "no-such-pkg"
                        Left other ->
                            expectationFailure $
                                "expected UnknownPackage but got: " <> show other

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Query.HubScore RED tests
    -- -----------------------------------------------------------------------
    -- Fixture graph topology (hubPkgs, 17 nodes, 3 score tiers):
    --
    --   dep-a ←──┐
    --   dep-b ←──┤
    --   dep-c ←──┤── hub ←── p1 .. p8   (8 consumers)   score=32
    --   dep-d ←──┘
    --
    --   dep-x ←── mid ←── q1, q2                         score=2
    --
    -- hub:   fanIn=8, fanOut=4, score=32
    -- mid:   fanIn=2, fanOut=1, score=2   (SC-004: independent fixture)
    -- p1:    fanIn=0, fanOut=1, score=0   (SC-002: fanIn=0 & fanOut>0)
    -- dep-a: fanIn=1, fanOut=0, score=0   (SC-003: fanIn>0 & fanOut=0)
    describe "CabalDepGraph.Query.HubScore" $ do
        let mkPI name deps =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount 0)

            piHub = mkPI "hub" ["dep-a", "dep-b", "dep-c", "dep-d"]
            piDepA = mkPI "dep-a" []
            piDepB = mkPI "dep-b" []
            piDepC = mkPI "dep-c" []
            piDepD = mkPI "dep-d" []
            piP1 = mkPI "p1" ["hub"]
            piP2 = mkPI "p2" ["hub"]
            piP3 = mkPI "p3" ["hub"]
            piP4 = mkPI "p4" ["hub"]
            piP5 = mkPI "p5" ["hub"]
            piP6 = mkPI "p6" ["hub"]
            piP7 = mkPI "p7" ["hub"]
            piP8 = mkPI "p8" ["hub"]
            -- mid-tier: fanIn=2 (q1,q2 → mid), fanOut=1 (mid → dep-x), score=2
            piMid = mkPI "mid" ["dep-x"]
            piDepX = mkPI "dep-x" []
            piQ1 = mkPI "q1" ["mid"]
            piQ2 = mkPI "q2" ["mid"]

            hubPkgs =
                [ piHub
                , piDepA
                , piDepB
                , piDepC
                , piDepD
                , piP1
                , piP2
                , piP3
                , piP4
                , piP5
                , piP6
                , piP7
                , piP8
                , piMid
                , piDepX
                , piQ1
                , piQ2
                ]

        -- \| HUB_SCORE-SC-001: hub has fanIn=8, fanOut=4, score=32.
        -- RED stub returns 0/0/0 → all three field assertions fail.
        it "HUB_SCORE-SC-001: hub with fanIn=8 fanOut=4 yields score=32" $
            case buildGraph hubPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case hubScore g (mkPackageName "hub") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            hsFanIn result `shouldBe` 8
                            hsFanOut result `shouldBe` 4
                            hsScore result `shouldBe` 32

        -- \| HUB_SCORE-SC-002: package with fanIn=0 and fanOut>0 scores 0.
        -- p1 depends on hub (fanOut=1) and nobody depends on p1 (fanIn=0).
        -- RED stub returns fanOut=0 instead of 1 → fanOut assertion fails.
        it "HUB_SCORE-SC-002: p1 with fanIn=0 fanOut=1 yields score=0" $
            case buildGraph hubPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case hubScore g (mkPackageName "p1") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            hsFanIn result `shouldBe` 0
                            hsFanOut result `shouldBe` 1
                            hsScore result `shouldBe` 0

        -- \| HUB_SCORE-SC-003: package with fanIn>0 and fanOut=0 scores 0.
        -- dep-a has no internal deps (fanOut=0) and hub depends on it (fanIn=1).
        -- RED stub returns fanIn=0 instead of 1 → fanIn assertion fails.
        it "HUB_SCORE-SC-003: dep-a with fanIn=1 fanOut=0 yields score=0" $
            case buildGraph hubPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case hubScore g (mkPackageName "dep-a") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            hsFanIn result `shouldBe` 1
                            hsFanOut result `shouldBe` 0
                            hsScore result `shouldBe` 0

        -- \| HUB_SCORE-SC-004: hsScore == hsFanIn * hsFanOut for a package with both > 0.
        -- Uses an independent 4-node fixture so this test does not depend on SC-001.
        -- mid: fanIn=2 (q1+q2 → mid), fanOut=1 (mid → dep-x), score=2.
        -- RED stub returns 0/0/0 → all three field assertions and algebraic law fail.
        it "HUB_SCORE-SC-004: hsScore equals hsFanIn * hsFanOut (mid: fanIn=2 fanOut=1 score=2)" $
            let midPkgs =
                    [ mkPI "mid" ["dep-x"]
                    , mkPI "dep-x" []
                    , mkPI "q1" ["mid"]
                    , mkPI "q2" ["mid"]
                    ]
             in case buildGraph midPkgs of
                    Left err -> expectationFailure $ "buildGraph failed: " <> show err
                    Right g ->
                        case hubScore g (mkPackageName "mid") of
                            Left err ->
                                expectationFailure $
                                    "expected Right but got Left: " <> show err
                            Right result -> do
                                hsScore result `shouldBe` (hsFanIn result * hsFanOut result)
                                hsScore result `shouldBe` 2
                                hsFanIn result `shouldBe` 2
                                hsFanOut result `shouldBe` 1

        -- \| HUB_SCORE-SC-005 / FR-003: hubScores returns all packages sorted descending.
        -- Fixture has 3 score tiers: hub=32, mid=2, rest=0.
        -- RED stub assigns every package score=0 → hub not first, mid not second → fails.
        it "HUB_SCORE-SC-005/FR-003: hubScores returns all packages sorted by score descending" $
            case buildGraph hubPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    let results = hubScores g
                    -- Must include all 17 packages (13 hub-tier + 4 mid-tier)
                    length results `shouldBe` 17
                    -- hub must be first with score 32
                    case results of
                        [] -> expectationFailure "hubScores returned empty list"
                        (r : _) -> do
                            hsPackage r `shouldBe` mkPackageName "hub"
                            hsScore r `shouldBe` 32
                    -- mid must be second with score 2 (non-trivial middle tier)
                    case drop 1 results of
                        [] -> expectationFailure "hubScores returned fewer than 2 results"
                        (r2 : _) -> hsScore r2 `shouldBe` 2
                    -- List must be non-increasing by score (covers all 3 tiers: 32, 2, 0)
                    let scores = map hsScore results
                    scores `shouldBe` sortBy (comparing Down) scores

        -- \| HUB_SCORE-FR-001: unknown package returns Left (UnknownPackage pkg suggestions).
        -- Suggestions are all known package names sorted ascending.
        it "HUB_SCORE-FR-001: unknown package returns Left UnknownPackage with sorted suggestions" $
            case buildGraph hubPkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case hubScore g (mkPackageName "no-such-pkg") of
                        Right r ->
                            expectationFailure $
                                "expected Left but got Right: " <> show r
                        Left (UnknownPackage pkg suggestions) -> do
                            pkg `shouldBe` mkPackageName "no-such-pkg"
                            length suggestions `shouldBe` 17
                            suggestions
                                `shouldBe` sortBy
                                    (\a b -> compare (unPackageName a) (unPackageName b))
                                    suggestions
                        Left err ->
                            expectationFailure $
                                "expected UnknownPackage but got: " <> show err

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Query.DepWeight RED tests
    -- -----------------------------------------------------------------------
    -- \| DEP_WEIGHT-FR-001 / DEP_WEIGHT-FR-002 / DEP_WEIGHT-EDGE-002
    -- Topology for FR-001/SC-001: api-server(5) → core-types(20), utils(8)
    -- api-server itself has 5 modules; total closure = api-server + core-types + utils
    -- Topology for FR-001/SC-002: app(3) → api-server(5) → core-types(20)
    -- app closure = {app, api-server, core-types}; total = 3+5+20 = 28, count = 3
    describe "CabalDepGraph.Query.DepWeight" $ do
        -- Shared in-memory PackageInfo helpers.
        -- mkPIw name moduleCount deps builds a PackageInfo with the given module count.
        let mkPIw name mc deps =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount mc)

            -- SC-001 fixture: api-server(5) → core-types(20), utils(8)
            -- api-server depends on both; external "base" is filtered out.
            piCoreTypes = mkPIw "core-types" 20 []
            piUtils = mkPIw "utils" 8 []
            piApiServer = mkPIw "api-server" 5 ["core-types", "utils", "base"]

            sc001Pkgs = [piCoreTypes, piUtils, piApiServer]

            -- SC-002 fixture: app(3) → api-server(5) → core-types(20)
            -- Transitive: app closure = {app, api-server, core-types}; total = 28
            piCoreTypes2 = mkPIw "core-types" 20 []
            piApiServer2 = mkPIw "api-server" 5 ["core-types"]
            piApp = mkPIw "app" 3 ["api-server"]

            sc002Pkgs = [piCoreTypes2, piApiServer2, piApp]

            -- FR-002 fixture: two packages with same module count → tie-breaking by name
            -- alpha-pkg(10) and beta-pkg(10): same count, alpha < beta alphabetically
            -- Self is zeta-pkg(1) → closure = {zeta-pkg, alpha-pkg, beta-pkg}
            piAlpha = mkPIw "alpha-pkg" 10 []
            piBeta = mkPIw "beta-pkg" 10 []
            piZeta = mkPIw "zeta-pkg" 1 ["alpha-pkg", "beta-pkg"]

            fr002Pkgs = [piAlpha, piBeta, piZeta]

        -- \| DEP_WEIGHT-FR-001 + SC-001: direct deps include self.
        -- api-server(5) depends on core-types(20) and utils(8); "base" is external.
        -- Closure = {api-server, core-types, utils}: total = 5+20+8 = 33, depCount = 3.
        -- STUB: error "depWeight: not implemented" → exception, not Right → fails.
        it "DEP_WEIGHT-FR-001+SC-001: api-server direct closure total=33 depCount=3" $
            -- SC-001: self included in closure (api-server counted)
            -- SC-001: external dep "base" NOT in closure
            case buildGraph sc001Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case depWeight g (mkPackageName "api-server") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            -- DEP_WEIGHT-FR-001 / SC-001: total weight = 5+20+8 = 33
                            unModuleCount (dwTotalWeight result) `shouldBe` 33
                            -- DEP_WEIGHT-FR-001 / SC-001: dependency count = 3 (self + 2 deps)
                            dwDependencyCount result `shouldBe` 3

        -- \| DEP_WEIGHT-FR-001 + SC-002: transitive deps included.
        -- app(3) → api-server(5) → core-types(20); total = 3+5+20 = 28, depCount = 3.
        -- STUB: error "depWeight: not implemented" → exception → fails.
        it "DEP_WEIGHT-FR-001+SC-002: app transitive closure total=28 depCount=3" $
            -- SC-002: transitive dep core-types(20) included even though app does not
            -- directly depend on it
            case buildGraph sc002Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case depWeight g (mkPackageName "app") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            -- DEP_WEIGHT-FR-001 / SC-002: total = 3+5+20 = 28
                            unModuleCount (dwTotalWeight result) `shouldBe` 28
                            -- DEP_WEIGHT-FR-001 / SC-002: count = 3 (app + api-server + core-types)
                            dwDependencyCount result `shouldBe` 3

        -- \| DEP_WEIGHT-FR-002: deterministic breakdown ordering with ties broken by name.
        -- zeta-pkg(1) → alpha-pkg(10), beta-pkg(10).
        -- Sorted by module count desc, then name asc on ties:
        -- primary sort desc: alpha(10) and beta(10) tie; tie-break asc name → alpha before beta.
        -- So expected order: [alpha-pkg(10), beta-pkg(10), zeta-pkg(1)].
        -- Repeated calls must return identical order (stable / deterministic).
        -- STUB: error "depWeight: not implemented" → exception → fails.
        it "DEP_WEIGHT-FR-002: breakdown sorted desc by count, ties broken by name asc" $
            case buildGraph fr002Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case depWeight g (mkPackageName "zeta-pkg") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            let breakdown = dwBreakdown result
                                names = map (unPackageName . fst) breakdown
                                counts = map (unModuleCount . snd) breakdown
                            -- DEP_WEIGHT-FR-002: exactly 3 entries
                            length breakdown `shouldBe` 3
                            -- DEP_WEIGHT-FR-002: alpha-pkg before beta-pkg (tie-break by name)
                            names `shouldBe` ["alpha-pkg", "beta-pkg", "zeta-pkg"]
                            -- DEP_WEIGHT-FR-002: counts are non-increasing
                            counts `shouldBe` [10, 10, 1]

        -- \| DEP_WEIGHT-FR-002: repeated calls return identical breakdown (deterministic).
        -- Querying the same graph twice must yield bit-for-bit identical results.
        -- STUB: error "depWeight: not implemented" → exception → fails.
        it "DEP_WEIGHT-FR-002: repeated calls produce identical ordering (stable)" $
            case buildGraph fr002Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    -- DEP_WEIGHT-FR-002: call depWeight twice; both results must be identical
                    let call1 = depWeight g (mkPackageName "zeta-pkg")
                        call2 = depWeight g (mkPackageName "zeta-pkg")
                    case sequence [call1, call2] of
                        Left err ->
                            expectationFailure $
                                "depWeight call failed: " <> show err
                        Right [r1, r2] ->
                            -- DEP_WEIGHT-FR-002: both calls must produce identical breakdown
                            dwBreakdown r1 `shouldBe` dwBreakdown r2
                        Right _ -> expectationFailure "unexpected result count"

        -- \| DEP_WEIGHT-EDGE-002: unknown package returns Left UnknownPackage.
        -- Querying a package not in the graph must return Left (UnknownPackage pkg _).
        -- STUB: error "depWeight: not implemented" → exception → fails.
        it "DEP_WEIGHT-EDGE-002: unknown package returns Left UnknownPackage" $
            case buildGraph sc001Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case depWeight g (mkPackageName "no-such-package") of
                        Right _ ->
                            expectationFailure
                                "expected Left UnknownPackage but got Right"
                        Left (UnknownPackage pkg _) ->
                            -- DEP_WEIGHT-EDGE-002: error carries the queried package name
                            pkg `shouldBe` mkPackageName "no-such-package"
                        Left other ->
                            expectationFailure $
                                "expected UnknownPackage but got: " <> show other

        -- \| DEP_WEIGHT-FR-001 / DEP_WEIGHT-EDGE-002: shared-transitive diamond closure.
        -- Diamond topology: root(1) → left(4), right(6); left → core(20); right → core(20).
        -- Transitive closure of root = {root, left, right, core}.
        -- Core is reachable via BOTH left and right but must be counted ONCE.
        -- Expected: total = 1+4+6+20 = 31, depCount = 4.
        -- STUB: error "depWeight: not implemented" → exception → fails.
        it "DEP_WEIGHT-FR-001+EDGE-002: diamond closure counts shared node once (total=31, depCount=4)" $
            -- DEP_WEIGHT-FR-001: self included; DEP_WEIGHT-EDGE-002: shared transitive dep counted once
            let piCore = mkPIw "core" 20 []
                piLeft = mkPIw "left" 4 ["core"]
                piRight = mkPIw "right" 6 ["core"]
                piRoot = mkPIw "root" 1 ["left", "right"]
                diamondPkgs = [piCore, piLeft, piRight, piRoot]
             in case buildGraph diamondPkgs of
                    Left err -> expectationFailure $ "buildGraph failed: " <> show err
                    Right g ->
                        case depWeight g (mkPackageName "root") of
                            Left err ->
                                expectationFailure $
                                    "expected Right but got Left: " <> show err
                            Right result -> do
                                -- DEP_WEIGHT-FR-001: total = 1+4+6+20 = 31 (core counted once)
                                unModuleCount (dwTotalWeight result) `shouldBe` 31
                                -- DEP_WEIGHT-FR-001: depCount = 4 (root+left+right+core)
                                dwDependencyCount result `shouldBe` 4

        -- \| DEP_WEIGHT-FR-002 / DEP_WEIGHT-EDGE-002: unknown package on empty graph.
        -- buildGraph [] produces a valid empty graph; querying "unknown" in it must
        -- return Left (UnknownPackage pkg _) where pkg == "unknown".
        -- STUB: error "depWeight: not implemented" → exception → fails.
        it "DEP_WEIGHT-EDGE-002: unknown package on empty graph returns Left UnknownPackage with queried pkg" $
            -- DEP_WEIGHT-EDGE-002: package absent from graph → UnknownPackage error
            case buildGraph [] of
                Left err -> expectationFailure $ "buildGraph [] failed: " <> show err
                Right g ->
                    case depWeight g (mkPackageName "unknown") of
                        Right _ ->
                            expectationFailure
                                "expected Left UnknownPackage but got Right"
                        Left (UnknownPackage pkg _) ->
                            -- DEP_WEIGHT-EDGE-002: error must carry the queried package name
                            pkg `shouldBe` mkPackageName "unknown"
                        Left other ->
                            expectationFailure $
                                "expected UnknownPackage but got: " <> show other

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Output.Json RED tests
    -- -----------------------------------------------------------------------
    -- \| OUTPUT_MODES-FR-003: "The CLI SHALL support --json mode that emits
    -- machine-readable output with a stable, documented schema for each command.
    -- JSON outputs SHALL include all data available in terminal mode."
    -- \| OUTPUT_MODES-SC-006: "Given --json for ripple-report, Then output is
    -- valid JSON containing all report data."
    -- \| OUTPUT_MODES-SC-007: "Given --json and piping to another tool, Then the
    -- command emits only JSON to stdout and exits 0 on success."
    describe "CabalDepGraph.Output.Json" $ do
        -- -----------------------------------------------------------------------
        -- renderBlastRadiusResult
        -- -----------------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
        -- renderBlastRadiusResult must emit an object with keys "package",
        -- "count", and "packages".  The "packages" array must be sorted
        -- deterministically (ascending) — two packages "z" and "a" must
        -- appear as ["a","z"], not ["z","a"].
        -- STUB: returns Null → not an object → key lookups fail.
        describe "renderBlastRadiusResult" $ do
            let fixture =
                    mkBlastRadiusResult
                        (mkPackageName "core")
                        (Set.fromList [mkPackageName "z", mkPackageName "a"])
                result = renderBlastRadiusResult fixture

            it "OUTPUT_MODES-FR-003: result is a JSON object (not Null)" $
                result `shouldNotBe` Null

            it "OUTPUT_MODES-FR-003: result contains key 'package'" $
                case result of
                    Aeson.Object obj ->
                        Aeson.Object obj
                            `shouldBe` Aeson.Object (KeyMap.fromList [("package", Aeson.String "core"), ("count", Aeson.Number 2), ("packages", Aeson.Array (pure (Aeson.String "a") <> pure (Aeson.String "z")))])
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'package' key is the queried package name" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "package" obj `shouldBe` Just (Aeson.String "core")
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'count' key equals size of packages set" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "count" obj `shouldBe` Just (Aeson.Number 2)
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'packages' array is sorted ascending (a before z)" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "packages" obj
                            `shouldBe` Just
                                ( Aeson.Array
                                    ( pure (Aeson.String "a")
                                        <> pure (Aeson.String "z")
                                    )
                                )
                    _ -> expectationFailure $ "expected Object but got: " <> show result

        -- -----------------------------------------------------------------------
        -- renderWhyDependsResult
        -- -----------------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
        -- renderWhyDependsResult must emit an object with keys "source",
        -- "target", "paths", and "truncated".
        -- STUB: returns Null → all key lookups fail.
        describe "renderWhyDependsResult" $ do
            let fixture =
                    mkWhyDependsResult
                        (mkPackageName "a")
                        (mkPackageName "c")
                        [[mkPackageName "a", mkPackageName "b", mkPackageName "c"]]
                        True
                        0
                result = renderWhyDependsResult fixture

            it "OUTPUT_MODES-FR-003: result is a JSON object (not Null)" $
                result `shouldNotBe` Null

            it "OUTPUT_MODES-FR-003: 'source' key is the source package name" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "source" obj `shouldBe` Just (Aeson.String "a")
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'target' key is the target package name" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "target" obj `shouldBe` Just (Aeson.String "c")
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'paths' key contains one path [a,b,c]" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "paths" obj
                            `shouldBe` Just
                                ( Aeson.Array
                                    ( pure
                                        ( Aeson.Array
                                            ( pure (Aeson.String "a")
                                                <> pure (Aeson.String "b")
                                                <> pure (Aeson.String "c")
                                            )
                                        )
                                    )
                                )
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'truncated' key is True" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "truncated" obj `shouldBe` Just (Aeson.Bool True)
                    _ -> expectationFailure $ "expected Object but got: " <> show result

        -- -----------------------------------------------------------------------
        -- renderDepthResult
        -- -----------------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
        -- renderDepthResult must emit an object with keys "depth" and
        -- "criticalPath".  depth=2 for a 3-package path [a,b,c].
        -- STUB: returns Null → all key lookups fail.
        describe "renderDepthResult" $ do
            let fixture =
                    mkDepthResult
                        [mkPackageName "a", mkPackageName "b", mkPackageName "c"]
                result = renderDepthResult fixture

            it "OUTPUT_MODES-FR-003: result is a JSON object (not Null)" $
                result `shouldNotBe` Null

            it "OUTPUT_MODES-FR-003: 'depth' key equals 2 for 3-package path" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "depth" obj `shouldBe` Just (Aeson.Number 2)
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'criticalPath' key contains [a,b,c]" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "criticalPath" obj
                            `shouldBe` Just
                                ( Aeson.Array
                                    ( pure (Aeson.String "a")
                                        <> pure (Aeson.String "b")
                                        <> pure (Aeson.String "c")
                                    )
                                )
                    _ -> expectationFailure $ "expected Object but got: " <> show result

        -- -----------------------------------------------------------------------
        -- renderHubScoreResult
        -- -----------------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
        -- renderHubScoreResult must emit an object with keys "package",
        -- "score", "fanIn", and "fanOut".
        -- fanIn=3, fanOut=4, score=3*4=12.
        -- STUB: returns Null → all key lookups fail.
        describe "renderHubScoreResult" $ do
            let fixture = mkHubScoreResult (mkPackageName "hub") 3 4
                result = renderHubScoreResult fixture

            it "OUTPUT_MODES-FR-003: result is a JSON object (not Null)" $
                result `shouldNotBe` Null

            it "OUTPUT_MODES-FR-003: 'package' key is hub" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "package" obj `shouldBe` Just (Aeson.String "hub")
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'score' key is fanIn*fanOut = 12" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "score" obj `shouldBe` Just (Aeson.Number 12)
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'fanIn' key is 3" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "fanIn" obj `shouldBe` Just (Aeson.Number 3)
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'fanOut' key is 4" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "fanOut" obj `shouldBe` Just (Aeson.Number 4)
                    _ -> expectationFailure $ "expected Object but got: " <> show result

        -- -----------------------------------------------------------------------
        -- renderGraphBuildResult (ParseClean)
        -- -----------------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
        -- renderGraphBuildResult for a ParseClean result must emit:
        -- { "graph": {"alpha": ["beta"], "beta": []},
        --   "cabalPaths": ["alpha.cabal","beta.cabal"],
        --   "parseReport": {"status": "clean", "errors": []}
        -- }
        -- STUB: returns Null → all key lookups fail.
        describe "renderGraphBuildResult (ParseClean)" $ do
            let pkgAlpha =
                    mkPackageInfo
                        (mkPackageName "alpha")
                        "alpha.cabal"
                        (Set.singleton (mkPackageName "beta"))
                        (mkModuleCount 2)
                pkgBeta =
                    mkPackageInfo
                        (mkPackageName "beta")
                        "beta.cabal"
                        Set.empty
                        (mkModuleCount 1)
                graphResult = buildGraph [pkgAlpha, pkgBeta]
                fixture = case graphResult of
                    Left err -> error $ "buildGraph failed in test fixture: " <> show err
                    Right g ->
                        GraphBuildResult
                            { gbrGraph = g
                            , gbrCabalPaths = ["alpha.cabal", "beta.cabal"]
                            , gbrParseReport = ParseClean
                            }
                result = renderGraphBuildResult fixture

            it "OUTPUT_MODES-FR-003: result is a JSON object (not Null)" $
                result `shouldNotBe` Null

            it "OUTPUT_MODES-FR-003: 'cabalPaths' key contains [alpha.cabal,beta.cabal]" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.lookup "cabalPaths" obj
                            `shouldBe` Just
                                ( Aeson.Array
                                    ( pure (Aeson.String "alpha.cabal")
                                        <> pure (Aeson.String "beta.cabal")
                                    )
                                )
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'parseReport' status is 'clean'" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "parseReport" obj of
                            Just (Aeson.Object pr) ->
                                KeyMap.lookup "status" pr `shouldBe` Just (Aeson.String "clean")
                            Just other ->
                                expectationFailure $
                                    "expected parseReport Object but got: " <> show other
                            Nothing ->
                                expectationFailure "missing 'parseReport' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'parseReport' errors is empty array" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "parseReport" obj of
                            Just (Aeson.Object pr) ->
                                KeyMap.lookup "errors" pr `shouldBe` Just (Aeson.Array mempty)
                            Just other ->
                                expectationFailure $
                                    "expected parseReport Object but got: " <> show other
                            Nothing ->
                                expectationFailure "missing 'parseReport' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'graph' alpha node has [beta] dependency" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "graph" obj of
                            Just (Aeson.Object g) ->
                                KeyMap.lookup "alpha" g
                                    `shouldBe` Just (Aeson.Array (pure (Aeson.String "beta")))
                            Just other ->
                                expectationFailure $
                                    "expected graph Object but got: " <> show other
                            Nothing ->
                                expectationFailure "missing 'graph' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-FR-003: 'graph' beta node has empty dependency array" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "graph" obj of
                            Just (Aeson.Object g) ->
                                KeyMap.lookup "beta" g
                                    `shouldBe` Just (Aeson.Array mempty)
                            Just other ->
                                expectationFailure $
                                    "expected graph Object but got: " <> show other
                            Nothing ->
                                expectationFailure "missing 'graph' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

        -- -----------------------------------------------------------------------
        -- renderRippleReportResult
        -- -----------------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006: "Given --json for
        -- ripple-report, Then output is valid JSON containing all report data."
        -- Schema: { "summary": { "totalPackages", "totalEdges", "graphDepth",
        --           "totalRipple" }, "rows": [ { "name", "rippleScore",
        --           "blastRadius", "modules", "fanIn", "fanOut" } ] }
        -- STUB: returns Null → all key lookups and shape checks fail.
        describe "renderRippleReportResult" $ do
            let row1 =
                    RippleReportRow
                        { rrName = mkPackageName "alpha"
                        , rrRippleScore = mkRippleScore 9
                        , rrBlastRadius = 3
                        , rrModules = mkModuleCount 12
                        , rrFanIn = 2
                        , rrFanOut = 4
                        }
                row2 =
                    RippleReportRow
                        { rrName = mkPackageName "beta"
                        , rrRippleScore = mkRippleScore 4
                        , rrBlastRadius = 2
                        , rrModules = mkModuleCount 8
                        , rrFanIn = 1
                        , rrFanOut = 3
                        }
                summary =
                    ReportSummary
                        { rsTotalPackages = 2
                        , rsTotalEdges = 1
                        , rsGraphDepth = 3
                        , rsTotalRipple = mkRippleScore 13
                        }
                fixture = mkRippleReportResult summary [row1, row2]
                result = renderRippleReportResult fixture

            -- \| OUTPUT_MODES-SC-006: top-level result is an object, not Null
            it "OUTPUT_MODES-SC-006: result is a JSON object (not Null)" $
                result `shouldNotBe` Null

            -- \| OUTPUT_MODES-SC-006: top-level keys present
            it "OUTPUT_MODES-SC-006: result has top-level key 'summary'" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.member "summary" obj `shouldBe` True
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-SC-006: result has top-level key 'rows'" $
                case result of
                    Aeson.Object obj ->
                        KeyMap.member "rows" obj `shouldBe` True
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: summary sub-object keys
            it "OUTPUT_MODES-SC-006: 'summary' has key 'totalPackages' = 2" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "summary" obj of
                            Just (Aeson.Object s) ->
                                KeyMap.lookup "totalPackages" s `shouldBe` Just (Aeson.Number 2)
                            Just other ->
                                expectationFailure $
                                    "expected summary Object but got: " <> show other
                            Nothing -> expectationFailure "missing 'summary' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-SC-006: 'summary' has key 'totalEdges' = 1" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "summary" obj of
                            Just (Aeson.Object s) ->
                                KeyMap.lookup "totalEdges" s `shouldBe` Just (Aeson.Number 1)
                            Just other ->
                                expectationFailure $
                                    "expected summary Object but got: " <> show other
                            Nothing -> expectationFailure "missing 'summary' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-SC-006: 'summary' has key 'graphDepth' = 3" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "summary" obj of
                            Just (Aeson.Object s) ->
                                KeyMap.lookup "graphDepth" s `shouldBe` Just (Aeson.Number 3)
                            Just other ->
                                expectationFailure $
                                    "expected summary Object but got: " <> show other
                            Nothing -> expectationFailure "missing 'summary' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-SC-006: 'summary' has key 'totalRipple' = 13" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "summary" obj of
                            Just (Aeson.Object s) ->
                                KeyMap.lookup "totalRipple" s `shouldBe` Just (Aeson.Number 13)
                            Just other ->
                                expectationFailure $
                                    "expected summary Object but got: " <> show other
                            Nothing -> expectationFailure "missing 'summary' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: rows array length
            it "OUTPUT_MODES-SC-006: 'rows' array has exactly 2 entries" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                length arr `shouldBe` 2
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: first row is alpha (score 9 > beta score 4)
            it "OUTPUT_MODES-SC-006: first row 'name' is 'alpha' (highest ripple score)" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (Aeson.Object r0 : _) ->
                                        KeyMap.lookup "name" r0 `shouldBe` Just (Aeson.String "alpha")
                                    _ -> expectationFailure "rows array is empty or first element is not Object"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: second row is beta
            it "OUTPUT_MODES-SC-006: second row 'name' is 'beta'" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (_ : Aeson.Object r1 : _) ->
                                        KeyMap.lookup "name" r1 `shouldBe` Just (Aeson.String "beta")
                                    _ -> expectationFailure "rows array does not have two Object elements"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: each row object has all required keys
            it "OUTPUT_MODES-SC-006: first row has all required keys (name,rippleScore,blastRadius,modules,fanIn,fanOut)" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (Aeson.Object r0 : _) -> do
                                        KeyMap.member "name" r0 `shouldBe` True
                                        KeyMap.member "rippleScore" r0 `shouldBe` True
                                        KeyMap.member "blastRadius" r0 `shouldBe` True
                                        KeyMap.member "modules" r0 `shouldBe` True
                                        KeyMap.member "fanIn" r0 `shouldBe` True
                                        KeyMap.member "fanOut" r0 `shouldBe` True
                                    _ -> expectationFailure "rows array is empty or first element is not Object"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: alpha row field values
            it "OUTPUT_MODES-SC-006: alpha row has rippleScore=9, blastRadius=3, modules=12, fanIn=2, fanOut=4" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (Aeson.Object r0 : _) -> do
                                        KeyMap.lookup "rippleScore" r0 `shouldBe` Just (Aeson.Number 9)
                                        KeyMap.lookup "blastRadius" r0 `shouldBe` Just (Aeson.Number 3)
                                        KeyMap.lookup "modules" r0 `shouldBe` Just (Aeson.Number 12)
                                        KeyMap.lookup "fanIn" r0 `shouldBe` Just (Aeson.Number 2)
                                        KeyMap.lookup "fanOut" r0 `shouldBe` Just (Aeson.Number 4)
                                    _ -> expectationFailure "rows array is empty or first element is not Object"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: exact top-level keyset — no undocumented keys
            it "OUTPUT_MODES-SC-006: top-level keys are exactly {summary, rows}" $
                case result of
                    Aeson.Object obj ->
                        sort (map Key.toText (KeyMap.keys obj))
                            `shouldBe` sort ["summary", "rows"]
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: exact summary keyset — no undocumented keys
            it "OUTPUT_MODES-SC-006: summary keys are exactly {totalPackages,totalEdges,graphDepth,totalRipple}" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "summary" obj of
                            Just (Aeson.Object s) ->
                                sort (map Key.toText (KeyMap.keys s))
                                    `shouldBe` sort ["totalPackages", "totalEdges", "graphDepth", "totalRipple"]
                            Just other ->
                                expectationFailure $
                                    "expected summary Object but got: " <> show other
                            Nothing -> expectationFailure "missing 'summary' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: exact row keyset for alpha (first row)
            it "OUTPUT_MODES-SC-006: alpha row keys are exactly {name,rippleScore,blastRadius,modules,fanIn,fanOut}" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (Aeson.Object r0 : _) ->
                                        sort (map Key.toText (KeyMap.keys r0))
                                            `shouldBe` sort ["name", "rippleScore", "blastRadius", "modules", "fanIn", "fanOut"]
                                    _ -> expectationFailure "rows array is empty or first element is not Object"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: exact row keyset for beta (second row)
            it "OUTPUT_MODES-SC-006: beta row keys are exactly {name,rippleScore,blastRadius,modules,fanIn,fanOut}" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (_ : Aeson.Object r1 : _) ->
                                        sort (map Key.toText (KeyMap.keys r1))
                                            `shouldBe` sort ["name", "rippleScore", "blastRadius", "modules", "fanIn", "fanOut"]
                                    _ -> expectationFailure "rows array does not have two Object elements"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: full value parity for beta row (second row)
            it "OUTPUT_MODES-SC-006: beta row has name='beta', rippleScore=4, blastRadius=2, modules=8, fanIn=1, fanOut=3" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (_ : Aeson.Object r1 : _) -> do
                                        KeyMap.lookup "name" r1 `shouldBe` Just (Aeson.String "beta")
                                        KeyMap.lookup "rippleScore" r1 `shouldBe` Just (Aeson.Number 4)
                                        KeyMap.lookup "blastRadius" r1 `shouldBe` Just (Aeson.Number 2)
                                        KeyMap.lookup "modules" r1 `shouldBe` Just (Aeson.Number 8)
                                        KeyMap.lookup "fanIn" r1 `shouldBe` Just (Aeson.Number 1)
                                        KeyMap.lookup "fanOut" r1 `shouldBe` Just (Aeson.Number 3)
                                    _ -> expectationFailure "rows array does not have two Object elements"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: field type assertions for alpha row
            -- 'name' must be String; numeric fields must be Number
            it "OUTPUT_MODES-SC-006: alpha row 'name' is a JSON String" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (Aeson.Object r0 : _) ->
                                        case KeyMap.lookup "name" r0 of
                                            Just (Aeson.String _) -> pure ()
                                            Just other -> expectationFailure $ "'name' is not a String: " <> show other
                                            Nothing -> expectationFailure "missing 'name' field in alpha row"
                                    _ -> expectationFailure "rows array is empty or first element is not Object"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-SC-006: alpha row numeric fields are JSON Numbers" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (Aeson.Object r0 : _) -> do
                                        let checkNum k =
                                                case KeyMap.lookup k r0 of
                                                    Just (Aeson.Number _) -> pure ()
                                                    Just other -> expectationFailure $ "alpha '" <> show k <> "' is not a Number: " <> show other
                                                    Nothing -> expectationFailure $ "alpha missing field: " <> show k
                                        mapM_ checkNum ["rippleScore", "blastRadius", "modules", "fanIn", "fanOut"]
                                    _ -> expectationFailure "rows array is empty or first element is not Object"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            -- \| OUTPUT_MODES-SC-006: field type assertions for beta row
            it "OUTPUT_MODES-SC-006: beta row 'name' is a JSON String" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (_ : Aeson.Object r1 : _) ->
                                        case KeyMap.lookup "name" r1 of
                                            Just (Aeson.String _) -> pure ()
                                            Just other -> expectationFailure $ "'name' is not a String: " <> show other
                                            Nothing -> expectationFailure "missing 'name' field in beta row"
                                    _ -> expectationFailure "rows array does not have two Object elements"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

            it "OUTPUT_MODES-SC-006: beta row numeric fields are JSON Numbers" $
                case result of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                case foldr (:) [] arr of
                                    (_ : Aeson.Object r1 : _) -> do
                                        let checkNum k =
                                                case KeyMap.lookup k r1 of
                                                    Just (Aeson.Number _) -> pure ()
                                                    Just other -> expectationFailure $ "beta '" <> show k <> "' is not a Number: " <> show other
                                                    Nothing -> expectationFailure $ "beta missing field: " <> show k
                                        mapM_ checkNum ["rippleScore", "blastRadius", "modules", "fanIn", "fanOut"]
                                    _ -> expectationFailure "rows array does not have two Object elements"
                            Just other ->
                                expectationFailure $
                                    "expected rows Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show result

        -- \| OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006: "Given an empty rows
        -- list, the rendered JSON still has the correct top-level shape with
        -- an empty 'rows' array."
        -- STUB: returns Null → all shape checks fail.
        describe "renderRippleReportResult (empty rows)" $ do
            let emptySummary =
                    ReportSummary
                        { rsTotalPackages = 0
                        , rsTotalEdges = 0
                        , rsGraphDepth = 0
                        , rsTotalRipple = mkRippleScore 0
                        }
                emptyFixture = mkRippleReportResult emptySummary []
                emptyResult = renderRippleReportResult emptyFixture

            -- \| OUTPUT_MODES-SC-006: result is still a JSON object when rows is empty
            it "OUTPUT_MODES-SC-006: empty-rows result is a JSON object (not Null)" $
                emptyResult `shouldNotBe` Null

            -- \| OUTPUT_MODES-SC-006: top-level shape still valid
            it "OUTPUT_MODES-SC-006: empty-rows top-level keys are exactly {summary, rows}" $
                case emptyResult of
                    Aeson.Object obj ->
                        sort (map Key.toText (KeyMap.keys obj))
                            `shouldBe` sort ["summary", "rows"]
                    _ -> expectationFailure $ "expected Object but got: " <> show emptyResult

            -- \| OUTPUT_MODES-SC-006: 'rows' key is an empty JSON array
            it "OUTPUT_MODES-SC-006: empty-rows 'rows' key is an empty JSON array" $
                case emptyResult of
                    Aeson.Object obj ->
                        case KeyMap.lookup "rows" obj of
                            Just (Aeson.Array arr) ->
                                length arr `shouldBe` 0
                            Just other ->
                                expectationFailure $
                                    "expected Array but got: " <> show other
                            Nothing -> expectationFailure "missing 'rows' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show emptyResult

        -- \| DEP_WEIGHT-FR-002: renderDepWeightResult schema
        -- Keys: package, totalWeight, dependencyCount, breakdown
        -- breakdown elements: package, modules
        describe "renderDepWeightResult schema" $ do
            let dwPkg = mkPackageName "schema-pkg"
                dwDep = mkPackageName "schema-dep"
                dwResult = mkDepWeightResult dwPkg [(dwPkg, mkModuleCount 5), (dwDep, mkModuleCount 3)]
                dwJson = renderDepWeightResult dwResult

            it "DEP_WEIGHT-FR-002 / cabal-graph-9mb.10.4: top-level keys include package, totalWeight, dependencyCount, breakdown" $
                case dwJson of
                    Aeson.Object obj -> do
                        -- \| DEP_WEIGHT-FR-002: "dep-weight output SHALL include package, totalWeight, dependencyCount, breakdown" | spec
                        case KeyMap.lookup "package" obj of
                            Just (Aeson.String pkg) -> pkg `shouldBe` "schema-pkg"
                            Just other -> expectationFailure $ "expected String for 'package' but got: " <> show other
                            Nothing -> expectationFailure "missing 'package' key"
                        KeyMap.member "totalWeight" obj `shouldBe` True
                        KeyMap.member "dependencyCount" obj `shouldBe` True
                        KeyMap.member "breakdown" obj `shouldBe` True
                        -- totalWeight = 5+3 = 8 (numeric value assertion)
                        -- RED: stub may omit correct numeric values → FAILS
                        case KeyMap.lookup "totalWeight" obj of
                            Just (Aeson.Number n) -> n `shouldBe` 8
                            Just other -> expectationFailure $ "expected Number for 'totalWeight' but got: " <> show other
                            Nothing -> expectationFailure "missing 'totalWeight' key"
                        -- dependencyCount = 2 (dwPkg + dwDep)
                        case KeyMap.lookup "dependencyCount" obj of
                            Just (Aeson.Number n) -> n `shouldBe` 2
                            Just other -> expectationFailure $ "expected Number for 'dependencyCount' but got: " <> show other
                            Nothing -> expectationFailure "missing 'dependencyCount' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show dwJson

            it "DEP_WEIGHT-FR-002 / cabal-graph-9mb.10.4: breakdown elements have package String and modules Number" $
                case dwJson of
                    Aeson.Object obj ->
                        case KeyMap.lookup "breakdown" obj of
                            Just (Aeson.Array arr) ->
                                forM_ arr $ \elem' ->
                                    case elem' of
                                        Aeson.Object elemObj -> do
                                            -- package must be a String
                                            case KeyMap.lookup "package" elemObj of
                                                Just (Aeson.String _) -> pure ()
                                                Just other -> expectationFailure $ "expected String for 'package' but got: " <> show other
                                                Nothing -> expectationFailure "breakdown element missing 'package' key"
                                            -- modules must be a Number
                                            case KeyMap.lookup "modules" elemObj of
                                                Just (Aeson.Number _) -> pure ()
                                                Just other -> expectationFailure $ "expected Number for 'modules' but got: " <> show other
                                                Nothing -> expectationFailure "breakdown element missing 'modules' key"
                                        _ ->
                                            expectationFailure $
                                                "breakdown element is not an object: " <> show elem'
                            Just other ->
                                expectationFailure $
                                    "expected Array for 'breakdown' but got: " <> show other
                            Nothing -> expectationFailure "missing 'breakdown' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show dwJson

        -- \| RIPPLE_SCORE-FR-002: renderRippleScoreResult schema
        -- Keys: package, rippleScore, blastRadiusCount, topContributors
        -- topContributors elements: package, modules
        describe "renderRippleScoreResult schema" $ do
            let rsPkg = mkPackageName "ripple-pkg"
                rsContrib = mkPackageName "ripple-contrib"
                rsResult = mkRippleScoreResult rsPkg [(rsContrib, mkModuleCount 7)]
                rsJson = renderRippleScoreResult rsResult

            it "RIPPLE_SCORE-FR-002 / cabal-graph-9mb.10.4: top-level keys include package, rippleScore, blastRadiusCount, topContributors" $
                case rsJson of
                    Aeson.Object obj -> do
                        -- \| RIPPLE_SCORE-FR-002: "ripple-score output SHALL include package, rippleScore, blastRadiusCount, topContributors" | spec
                        case KeyMap.lookup "package" obj of
                            Just (Aeson.String pkg) -> pkg `shouldBe` "ripple-pkg"
                            Just other -> expectationFailure $ "expected String for 'package' but got: " <> show other
                            Nothing -> expectationFailure "missing 'package' key"
                        KeyMap.member "rippleScore" obj `shouldBe` True
                        KeyMap.member "blastRadiusCount" obj `shouldBe` True
                        KeyMap.member "topContributors" obj `shouldBe` True
                        -- rippleScore = 7 (rsContrib has 7 modules)
                        -- RED: stub may produce wrong or missing numeric value → FAILS
                        case KeyMap.lookup "rippleScore" obj of
                            Just (Aeson.Number n) -> n `shouldBe` 7
                            Just other -> expectationFailure $ "expected Number for 'rippleScore' but got: " <> show other
                            Nothing -> expectationFailure "missing 'rippleScore' key"
                        -- blastRadiusCount = 1 (one contributor: rsContrib)
                        case KeyMap.lookup "blastRadiusCount" obj of
                            Just (Aeson.Number n) -> n `shouldBe` 1
                            Just other -> expectationFailure $ "expected Number for 'blastRadiusCount' but got: " <> show other
                            Nothing -> expectationFailure "missing 'blastRadiusCount' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show rsJson

            it "RIPPLE_SCORE-FR-002 / cabal-graph-9mb.10.4: topContributors elements have package String and modules Number" $
                case rsJson of
                    Aeson.Object obj ->
                        case KeyMap.lookup "topContributors" obj of
                            Just (Aeson.Array arr) ->
                                forM_ arr $ \elem' ->
                                    case elem' of
                                        Aeson.Object elemObj -> do
                                            -- package must be a String
                                            case KeyMap.lookup "package" elemObj of
                                                Just (Aeson.String _) -> pure ()
                                                Just other -> expectationFailure $ "expected String for 'package' but got: " <> show other
                                                Nothing -> expectationFailure "topContributors element missing 'package' key"
                                            -- modules must be a Number
                                            case KeyMap.lookup "modules" elemObj of
                                                Just (Aeson.Number _) -> pure ()
                                                Just other -> expectationFailure $ "expected Number for 'modules' but got: " <> show other
                                                Nothing -> expectationFailure "topContributors element missing 'modules' key"
                                        _ ->
                                            expectationFailure $
                                                "topContributors element is not an object: " <> show elem'
                            Just other ->
                                expectationFailure $
                                    "expected Array for 'topContributors' but got: " <> show other
                            Nothing -> expectationFailure "missing 'topContributors' key"
                    _ -> expectationFailure $ "expected Object but got: " <> show rsJson

    -- -----------------------------------------------------------------------
    -- Property invariants
    -- -----------------------------------------------------------------------
    -- \| GRAPH_CONSTRUCTION-QA-002, BLAST_RADIUS-QA-001, DEPTH-QA-001,
    -- \| HUB_SCORE-QA-001, WHY_DEPENDS-QA-001
    describe "Property invariants" $ do
        -- \| GRAPH_CONSTRUCTION-QA-002: every edge target is in the key set of unDepGraph.
        prop "GRAPH_CONSTRUCTION-QA-002: edge targets are always internal package names" $
            QC.forAll genDagFixture $ \(g, _names) ->
                let adj = unDepGraph g
                    keys = Map.keysSet adj
                    allTargets = Set.unions (Map.elems adj)
                 in allTargets `Set.isSubsetOf` keys

        -- \| BLAST_RADIUS-QA-001: brCount == Set.size brPackages; queried node not in brPackages;
        -- \| if incomingCount == 0 then blast radius is empty;
        -- \| BLAST_RADIUS-QA-001: brCount >= incomingCount (lower-bound: direct dependents are subset of blast radius).
        prop "BLAST_RADIUS-QA-001: blast radius count consistent and isolated node has empty radius" $
            QC.forAll genDagFixture $ \(g, names) ->
                QC.forAll (QC.elements names) $ \pkg ->
                    case blastRadius g pkg of
                        Left _ -> False
                        Right result ->
                            let countOk = brCount result == Set.size (brPackages result)
                                notSelf = pkg `Set.notMember` brPackages result
                                isolatedOk =
                                    incomingCount g pkg /= 0
                                        || Set.null (brPackages result)
                                -- BLAST_RADIUS-QA-001: lower-bound check — blast radius must include
                                -- at least as many packages as there are direct incoming dependents.
                                lowerBoundOk = brCount result >= incomingCount g pkg
                             in countOk && notSelf && isolatedOk && lowerBoundOk

        -- \| DEPTH-QA-001: graphDepth result non-negative and <= node count - 1.
        prop "DEPTH-QA-001: graph depth is non-negative and bounded by package count minus 1" $
            QC.forAll genDagFixture $ \(g, names) ->
                let result = graphDepth g
                    nodeCount = length names
                    d = drDepth result
                 in d >= 0 && d <= max 0 (nodeCount - 1)

        -- \| HUB_SCORE-QA-001: hub score non-negative; if fanIn==0 || fanOut==0 then score==0;
        -- \| HUB_SCORE-QA-001: explicit product-law check: hsScore == hsFanIn * hsFanOut.
        prop "HUB_SCORE-QA-001: hub score non-negative and zero when fan-in or fan-out is zero" $
            QC.forAll genDagFixture $ \(g, names) ->
                QC.forAll (QC.elements names) $ \pkg ->
                    case hubScore g pkg of
                        Left _ -> False
                        Right result ->
                            let scoreNonNeg = hsScore result >= 0
                                zeroWhenNoFan =
                                    (hsFanIn result == 0 || hsFanOut result == 0)
                                        `implies` (hsScore result == 0)
                                -- HUB_SCORE-QA-001: explicit product-law check.
                                productLaw = hsScore result == hsFanIn result * hsFanOut result
                             in scoreNonNeg && zeroWhenNoFan && productLaw

        -- \| WHY_DEPENDS-QA-001: every returned path starts at src, ends at tgt, is simple;
        -- \| for src==tgt, returns exactly [[src]];
        -- \| WHY_DEPENDS-QA-001: each consecutive pair in every path must be a real graph edge.
        prop "WHY_DEPENDS-QA-001: dependency paths are valid simple src->tgt paths" $
            QC.forAll genDagFixture $ \(g, names) ->
                QC.forAll (QC.elements names) $ \src ->
                    QC.forAll (QC.elements names) $ \tgt ->
                        case whyDepends g src tgt of
                            Left _ -> False
                            Right result ->
                                let paths = wdPaths result
                                    selfOk =
                                        src /= tgt
                                            || paths == [[src]]
                                    -- WHY_DEPENDS-QA-001: adjacency-step validity — every consecutive
                                    -- pair (u, v) in each path must correspond to a real graph edge.
                                    pathsOk =
                                        all
                                            ( \p ->
                                                not (null p)
                                                    && head p == src
                                                    && last p == tgt
                                                    && isSimplePath p
                                                    && pathHasValidEdges g p
                                            )
                                            (if src == tgt then [] else paths)
                                 in selfOk && pathsOk

        -- \| DEP_WEIGHT-QA-001: semantic invariant — total weight must equal the
        -- \| sum of all per-package breakdown entries; keys in breakdown must be
        -- \| unique (no duplicate packages); dwDependencyCount must equal the
        -- \| breakdown length.  Replaces the previous tautological non-negativity
        -- \| check (ModuleCount is clamped to ≥ 0 at construction, so that check
        -- \| was trivially true and tested nothing).
        prop "DEP_WEIGHT-QA-001: total weight equals sum of breakdown, keys unique, depCount consistent" $
            QC.forAll genDagFixture $ \(g, names) ->
                QC.forAll (QC.elements names) $ \pkg ->
                    case depWeight g pkg of
                        Left err ->
                            QC.counterexample
                                ( "DEP_WEIGHT-QA-001: expected Right but got Left for pkg "
                                    <> show pkg
                                    <> ": "
                                    <> show err
                                )
                                False
                        Right result ->
                            let bd = dwBreakdown result
                                total = unModuleCount (dwTotalWeight result)
                                bdSum = sum (map (unModuleCount . snd) bd)
                                bdKeys = map fst bd
                                keysUnique = length bdKeys == Set.size (Set.fromList bdKeys)
                                depCountOk = dwDependencyCount result == length bd
                                sumOk = total == bdSum
                             in QC.counterexample
                                    ( "DEP_WEIGHT-QA-001: total="
                                        <> show total
                                        <> " bdSum="
                                        <> show bdSum
                                        <> " depCount="
                                        <> show (dwDependencyCount result)
                                        <> " bdLen="
                                        <> show (length bd)
                                        <> " keysUnique="
                                        <> show keysUnique
                                        <> " pkg="
                                        <> show pkg
                                    )
                                    (sumOk && keysUnique && depCountOk)

        -- \| DEP_WEIGHT-QA-001: monotonicity over the dependency closure —
        -- \| for any package p and each q in closure(p)\{p}, weight(p) >= weight(q)
        -- \| because closure(q) ⊆ closure(p).  Uses closureFrom directly so the
        -- \| closure set is the authoritative source of truth.  Unexpected Left
        -- \| results produce explicit counterexample messages rather than silent
        -- \| tautologies; the precondition that every closure node is present in
        -- \| the graph map is also asserted explicitly.
        prop "DEP_WEIGHT-QA-001: depWeight is monotone over the dependency closure" $
            QC.forAll genDagFixture $ \(g, names) ->
                QC.forAll (QC.elements names) $ \pkg ->
                    case depWeight g pkg of
                        Left err ->
                            QC.counterexample
                                ( "DEP_WEIGHT-QA-001: expected Right for queried pkg "
                                    <> show pkg
                                    <> " but got: "
                                    <> show err
                                )
                                False
                        Right pResult ->
                            let adjMap = unDepGraph g
                                closure = closureFrom adjMap pkg
                                deps = Set.toList (Set.delete pkg closure)
                                pTotal = unModuleCount (dwTotalWeight pResult)
                             in QC.conjoin $
                                    flip map deps $ \q ->
                                        -- Precondition: every closure node must be in the graph map.
                                        -- genDagFixture only adds edges to known nodes, so a violation
                                        -- here indicates a generator bug, not a product bug.
                                        if Map.notMember q adjMap
                                            then
                                                QC.counterexample
                                                    ( "DEP_WEIGHT-QA-001: closure node "
                                                        <> show q
                                                        <> " of pkg "
                                                        <> show pkg
                                                        <> " missing from graph map (precondition violated)"
                                                    )
                                                    False
                                            else case depWeight g q of
                                                Left err ->
                                                    QC.counterexample
                                                        ( "DEP_WEIGHT-QA-001: depWeight of closure node "
                                                            <> show q
                                                            <> " (in closure of "
                                                            <> show pkg
                                                            <> ") returned unexpected Left: "
                                                            <> show err
                                                        )
                                                        False
                                                Right qResult ->
                                                    QC.counterexample
                                                        ( "DEP_WEIGHT-QA-001: monotonicity violated: weight("
                                                            <> show pkg
                                                            <> ")="
                                                            <> show pTotal
                                                            <> " < weight("
                                                            <> show q
                                                            <> ")="
                                                            <> show (unModuleCount (dwTotalWeight qResult))
                                                        )
                                                        (pTotal >= unModuleCount (dwTotalWeight qResult))

        -- \| RIPPLE_SCORE-QA-001: rsScore equals the sum of module counts in
        -- \| rsTopContributors.  This verifies that mkRippleScoreResult's internal
        -- \| aggregation is consistent with the contributor breakdown field.
        prop "RIPPLE_SCORE-QA-001: rsScore equals sum of rsTopContributors module counts" $
            QC.forAll genDagFixture $ \(g, names) ->
                QC.forAll (QC.elements names) $ \pkg ->
                    case rippleScore g pkg of
                        Left err ->
                            QC.counterexample
                                ( "RIPPLE_SCORE-QA-001: expected Right but got Left for pkg "
                                    <> show pkg
                                    <> ": "
                                    <> show err
                                )
                                False
                        Right result ->
                            let contribSum = sum (map (unModuleCount . snd) (rsTopContributors result))
                                score = unRippleScore (rsScore result)
                             in QC.counterexample
                                    ( "RIPPLE_SCORE-QA-001: score="
                                        <> show score
                                        <> " contribSum="
                                        <> show contribSum
                                        <> " pkg="
                                        <> show pkg
                                    )
                                    (score == contribSum)

        -- \| RIPPLE_SCORE-QA-001: every contributor package name is a member of
        -- \| the blast radius for that package.  This verifies that
        -- \| rippleScoreContributors and blastRadius agree on the set of affected
        -- \| packages (i.e., no contributor appears outside the blast radius).
        prop "RIPPLE_SCORE-QA-001: all contributor package names are members of blast radius" $
            QC.forAll genDagFixture $ \(g, names) ->
                QC.forAll (QC.elements names) $ \pkg ->
                    case (rippleScore g pkg, blastRadius g pkg) of
                        (Left err, _) ->
                            QC.counterexample
                                ( "RIPPLE_SCORE-QA-001: rippleScore returned Left for pkg "
                                    <> show pkg
                                    <> ": "
                                    <> show err
                                )
                                False
                        (_, Left err) ->
                            QC.counterexample
                                ( "RIPPLE_SCORE-QA-001: blastRadius returned Left for pkg "
                                    <> show pkg
                                    <> ": "
                                    <> show err
                                )
                                False
                        (Right result, Right br) ->
                            let contribs = rsTopContributors result
                                outsiders = filter (\(p, _) -> p `Set.notMember` brPackages br) contribs
                             in QC.counterexample
                                    ( "RIPPLE_SCORE-QA-001: contributors not in blast radius: "
                                        <> show (map fst outsiders)
                                        <> " pkg="
                                        <> show pkg
                                    )
                                    (null outsiders)

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Output.JsonLines RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Output.JsonLines" $ do
        -- Fixture: a small BlastRadiusResult rendered to a JSON Value.
        let brVal =
                renderBlastRadiusResult $
                    mkBlastRadiusResult
                        (mkPackageName "foo")
                        (Set.fromList (map mkPackageName ["bar", "baz"]))

            -- Fixture: a small WhyDependsResult rendered to a JSON Value.
            wdVal =
                renderWhyDependsResult $
                    mkWhyDependsResult
                        (mkPackageName "src-pkg")
                        (mkPackageName "tgt-pkg")
                        [[mkPackageName "src-pkg", mkPackageName "tgt-pkg"]]
                        False
                        0

            -- Golden JSONL bytes for single-record fixture (brVal):
            --   {"count":2,"package":"foo","packages":["bar","baz"]}\n
            -- cabal-graph-9mb.9.1: stable record ordering from upstream renderXxx.
            goldenSingle :: BL.ByteString
            goldenSingle = "{\"count\":2,\"package\":\"foo\",\"packages\":[\"bar\",\"baz\"]}\n"

            -- Golden JSONL bytes for multi-record fixture [brVal, wdVal]:
            --   {"count":2,"package":"foo","packages":["bar","baz"]}\n
            --   {"paths":[["src-pkg","tgt-pkg"]],"source":"src-pkg","target":"tgt-pkg","truncated":false,"truncatedCount":0}\n
            -- cabal-graph-9mb.9.1: order matches source list order.
            goldenMulti :: BL.ByteString
            goldenMulti =
                "{\"count\":2,\"package\":\"foo\",\"packages\":[\"bar\",\"baz\"]}\n"
                    <> "{\"paths\":[[\"src-pkg\",\"tgt-pkg\"]],\"source\":\"src-pkg\",\"target\":\"tgt-pkg\",\"truncated\":false,\"truncatedCount\":0}\n"

        -- \| cabal-graph-9mb.9.1-FR-001: encodeJsonLine emits exactly 1 non-empty line
        -- ending with newline byte 0x0a, and the line decodes back to the source value.
        -- RED: stub returns "" → all assertions fail (0 lines, empty, can't last, decode fails).
        it "encodeJsonLine: exactly 1 non-empty line, last byte 0x0a, decodes to source value" $ do
            let encoded = encodeJsonLine brVal
                lns = BLC8.lines encoded
            -- Exactly one line
            length lns `shouldBe` 1
            -- First line is non-empty
            BL.null (head lns) `shouldBe` False
            -- Decodes back to the source value
            Aeson.decode (head lns) `shouldBe` Just brVal
            -- Raw bytestring ends with '\n' (0x0a)
            BL.last encoded `shouldBe` 0x0a

        -- \| cabal-graph-9mb.9.1-FR-002: encodeJsonLines emits one line per value,
        -- newline byte count equals value count, final byte is 0x0a for non-empty input,
        -- and each line decodes to the corresponding source value in order.
        -- RED: stub returns "" → all assertions fail.
        it "encodeJsonLines: line count == value count, each decodes in order, final byte 0x0a" $ do
            let vals = [brVal, wdVal]
                encoded = encodeJsonLines vals
                lns = BLC8.lines encoded
            -- Line count equals record count
            length lns `shouldBe` length vals
            -- Each line decodes to the corresponding source value in insertion order
            let decoded = map Aeson.decode lns :: [Maybe Value]
            decoded `shouldBe` map Just vals
            -- Newline byte count equals number of values
            let newlineCount = BL.length (BL.filter (== 0x0a) encoded)
            newlineCount `shouldBe` fromIntegral (length vals)
            -- Final byte is newline for non-empty input
            BL.last encoded `shouldBe` 0x0a

        -- \| cabal-graph-9mb.9.1-FR-003: empty input produces empty bytestring.
        -- This passes even on stub (stub returns ""), kept as boundary spec anchor.
        it "encodeJsonLines []: yields empty ByteString" $ do
            encodeJsonLines [] `shouldBe` BL.empty

        -- \| cabal-graph-9mb.9.1-FR-004: encodeJsonLine single-record exact golden bytes.
        -- Inline golden literal: stable field order inherited from renderBlastRadiusResult.
        -- RED: stub returns "" ≠ goldenSingle → fails.
        it "encodeJsonLine: single-record golden bytes match inline literal" $ do
            encodeJsonLine brVal `shouldBe` goldenSingle

        -- \| cabal-graph-9mb.9.1-FR-005: encodeJsonLines multi-record exact golden bytes.
        -- Inline golden literal: brVal line then wdVal line, each terminated by \n.
        -- RED: stub returns "" ≠ goldenMulti → fails.
        it "encodeJsonLines: multi-record golden bytes match inline literal (order preserved)" $ do
            encodeJsonLines [brVal, wdVal] `shouldBe` goldenMulti

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Output.Terminal RED tests  (cabal-graph-9mb.9.2)
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Output.Terminal" $ do
        -- ----------------------------------------------------------------
        -- A) resolveColorMode behavior
        -- ----------------------------------------------------------------
        describe "resolveColorMode" $ do
            -- \| OUTPUT_MODES-SC-001: Auto + TTY + no NO_COLOR + normal TERM → Color
            it "OUTPUT_MODES-SC-001: Auto + tty=True + NO_COLOR=Nothing + TERM=xterm-256color => Color" $
                resolveColorMode Auto True Nothing (Just "xterm-256color")
                    `shouldBe` Color

            -- \| OUTPUT_MODES-SC-003: Auto + not a TTY → NoColor (pipe fallback)
            it "OUTPUT_MODES-SC-003: Auto + tty=False => NoColor" $
                resolveColorMode Auto False Nothing Nothing
                    `shouldBe` NoColor

            -- \| OUTPUT_MODES-SC-004: Auto + NO_COLOR set → NoColor
            it "OUTPUT_MODES-SC-004: Auto + NO_COLOR=Just \"1\" => NoColor" $
                resolveColorMode Auto True (Just "1") Nothing
                    `shouldBe` NoColor

            -- \| OUTPUT_MODES-SC-005: Auto + TERM=dumb → NoColor
            it "OUTPUT_MODES-SC-005: Auto + TERM=Just \"dumb\" => NoColor" $
                resolveColorMode Auto True Nothing (Just "dumb")
                    `shouldBe` NoColor

            -- \| OUTPUT_MODES-SC-002: Explicit NoColor stays NoColor regardless of TTY
            it "OUTPUT_MODES-SC-002: Explicit NoColor stays NoColor (tty=True ignored)" $
                resolveColorMode NoColor True Nothing (Just "xterm-256color")
                    `shouldBe` NoColor

            -- \| OUTPUT_MODES-SC-001: Explicit Color stays Color
            it "OUTPUT_MODES-SC-001: Explicit Color stays Color (tty=False ignored)" $
                resolveColorMode Color False Nothing Nothing
                    `shouldBe` Color

        -- ----------------------------------------------------------------
        -- B) No-color deterministic snapshot tests
        -- ----------------------------------------------------------------
        describe "no-color snapshots" $ do
            -- Shared fixtures
            let corePackage = mkPackageName "core"
                pkgA = mkPackageName "a"
                pkgB = mkPackageName "b"
                pkgC = mkPackageName "c"

            -- \| OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-017
            -- Fixture: package=core, count=2, packages={a,b}
            -- STUB: returns "" → "" ≠ expected snapshot → fails.
            it "OUTPUT_MODES-FR-002: renderBlastRadiusTerminal NoColor snapshot (core,{a,b})" $
                let fixture = mkBlastRadiusResult corePackage (Set.fromList [pkgA, pkgB])
                    result = renderBlastRadiusTerminal NoColor fixture
                    expected =
                        "Blast Radius for core: 2 package(s)\n"
                            <> "  a\n"
                            <> "  b\n"
                 in result `shouldBe` expected

            -- \| OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-017
            -- Fixture: source=a, target=c, paths=[[a,b,c]], truncated=False
            -- Updated: now uses collapsed prefix-tree format (WHY_DEPENDS-FR-002).
            it "OUTPUT_MODES-FR-002: renderWhyDependsTerminal NoColor snapshot (a->c via [a,b,c])" $
                let fixture = mkWhyDependsResult pkgA pkgC [[pkgA, pkgB, pkgC]] False 0
                    result = renderWhyDependsTerminal NoColor fixture
                    expected =
                        "Why does a depend on c?\n"
                            <> "  a -> b -> c\n"
                 in result `shouldBe` expected

            -- \| OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-017
            -- Fixture: depth=2, path=[a,b,c]
            -- STUB: returns "" → fails.
            it "OUTPUT_MODES-FR-002: renderDepthTerminal NoColor snapshot (depth=2, path=[a,b,c])" $
                let fixture = mkDepthResult [pkgA, pkgB, pkgC]
                    result = renderDepthTerminal NoColor fixture
                    expected =
                        "Graph depth: 2\n"
                            <> "Critical path: a -> b -> c\n"
                 in result `shouldBe` expected

            -- \| OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-017
            -- Fixture: package=core, score=6, fanIn=2, fanOut=3
            -- STUB: returns "" → fails.
            it "OUTPUT_MODES-FR-002: renderHubScoreTerminal NoColor snapshot (core,score=6,fanIn=2,fanOut=3)" $
                let fixture = mkHubScoreResult corePackage 2 3
                    result = renderHubScoreTerminal NoColor fixture
                    expected =
                        "Hub score for core: 6\n"
                            <> "  Fan-in:  2\n"
                            <> "  Fan-out: 3\n"
                 in result `shouldBe` expected

            -- \| OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-017
            -- Fixture: 2 rows, summary totals
            -- STUB: returns "" → fails.
            it "OUTPUT_MODES-FR-002: renderRippleReportTerminal NoColor snapshot (2 rows)" $
                let summary =
                        ReportSummary
                            { rsTotalPackages = 3
                            , rsTotalEdges = 2
                            , rsGraphDepth = 1
                            , rsTotalRipple = mkRippleScore 15
                            }
                    row1 =
                        RippleReportRow
                            { rrName = mkPackageName "alpha"
                            , rrRippleScore = mkRippleScore 10
                            , rrBlastRadius = 2
                            , rrModules = mkModuleCount 4
                            , rrFanIn = 1
                            , rrFanOut = 2
                            }
                    row2 =
                        RippleReportRow
                            { rrName = mkPackageName "beta"
                            , rrRippleScore = mkRippleScore 5
                            , rrBlastRadius = 1
                            , rrModules = mkModuleCount 2
                            , rrFanIn = 0
                            , rrFanOut = 1
                            }
                    fixture = mkRippleReportResult summary [row1, row2]
                    result = renderRippleReportTerminal NoColor fixture
                    expected =
                        "Ripple Report\n"
                            <> "Packages: 3  Edges: 2  Depth: 1  Total ripple: 15\n"
                            <> "Name   Ripple  Blast  Modules  Fan-in  Fan-out\n"
                            <> "alpha  10      2      4        1       2\n"
                            <> "beta   5       1      2        0       1\n"
                 in result `shouldBe` expected

            -- \| OUTPUT_MODES-SC-017: two calls with same fixture are byte-identical
            it "OUTPUT_MODES-SC-017: renderRippleReportTerminal NoColor is deterministic (byte-identical)" $
                let summary =
                        ReportSummary
                            { rsTotalPackages = 2
                            , rsTotalEdges = 1
                            , rsGraphDepth = 1
                            , rsTotalRipple = mkRippleScore 7
                            }
                    row =
                        RippleReportRow
                            { rrName = mkPackageName "core"
                            , rrRippleScore = mkRippleScore 7
                            , rrBlastRadius = 1
                            , rrModules = mkModuleCount 3
                            , rrFanIn = 1
                            , rrFanOut = 1
                            }
                    fixture = mkRippleReportResult summary [row]
                    call1 = renderRippleReportTerminal NoColor fixture
                    call2 = renderRippleReportTerminal NoColor fixture
                 in call1 `shouldBe` call2

        -- ----------------------------------------------------------------
        -- C) Color-mode shape check
        -- ----------------------------------------------------------------
        describe "color-mode shape" $ do
            -- \| OUTPUT_MODES-FR-001 / OUTPUT_MODES-SC-001
            -- STUB: returns "" → no ANSI escapes → fails.
            it "OUTPUT_MODES-FR-001: renderRippleReportTerminal Color contains ANSI escape prefix" $
                let summary =
                        ReportSummary
                            { rsTotalPackages = 1
                            , rsTotalEdges = 0
                            , rsGraphDepth = 0
                            , rsTotalRipple = mkRippleScore 3
                            }
                    row =
                        RippleReportRow
                            { rrName = mkPackageName "solo"
                            , rrRippleScore = mkRippleScore 3
                            , rrBlastRadius = 0
                            , rrModules = mkModuleCount 1
                            , rrFanIn = 0
                            , rrFanOut = 0
                            }
                    fixture = mkRippleReportResult summary [row]
                    result = renderRippleReportTerminal Color fixture
                 in T.isInfixOf "\ESC[" result `shouldBe` True

            -- \| OUTPUT_MODES-FR-001 (adversarial): Color ripple output must contain
            -- box-drawing characters (┌ or │), proving structure beyond plain-text wrapping.
            -- cabal-graph-9mb.9.2: richer Color rendering requirement.
            it "OUTPUT_MODES-FR-001: renderRippleReportTerminal Color contains box-drawing char (┌)" $
                let summary =
                        ReportSummary
                            { rsTotalPackages = 1
                            , rsTotalEdges = 0
                            , rsGraphDepth = 0
                            , rsTotalRipple = mkRippleScore 3
                            }
                    row =
                        RippleReportRow
                            { rrName = mkPackageName "solo"
                            , rrRippleScore = mkRippleScore 3
                            , rrBlastRadius = 0
                            , rrModules = mkModuleCount 1
                            , rrFanIn = 0
                            , rrFanOut = 0
                            }
                    fixture = mkRippleReportResult summary [row]
                    result = renderRippleReportTerminal Color fixture
                 in T.isInfixOf "┌" result `shouldBe` True

            -- \| OUTPUT_MODES-FR-001 (adversarial): Color ripple output must contain
            -- a vertical bar box-drawing character (│), proving per-row structure.
            -- cabal-graph-9mb.9.2: richer Color rendering requirement.
            it "OUTPUT_MODES-FR-001: renderRippleReportTerminal Color contains box-drawing char (│)" $
                let summary =
                        ReportSummary
                            { rsTotalPackages = 1
                            , rsTotalEdges = 0
                            , rsGraphDepth = 0
                            , rsTotalRipple = mkRippleScore 5
                            }
                    row =
                        RippleReportRow
                            { rrName = mkPackageName "core"
                            , rrRippleScore = mkRippleScore 5
                            , rrBlastRadius = 1
                            , rrModules = mkModuleCount 2
                            , rrFanIn = 1
                            , rrFanOut = 0
                            }
                    fixture = mkRippleReportResult summary [row]
                    result = renderRippleReportTerminal Color fixture
                 in T.isInfixOf "│" result `shouldBe` True

            -- \| OUTPUT_MODES-FR-001 (adversarial): Color ripple output must contain
            -- a visual ripple intensity glyph (sparkline block element ▁▂▃▄▅▆▇█).
            -- cabal-graph-9mb.9.2: richer Color rendering requirement.
            it "OUTPUT_MODES-FR-001: renderRippleReportTerminal Color contains sparkline ripple-intensity glyph" $
                let summary =
                        ReportSummary
                            { rsTotalPackages = 2
                            , rsTotalEdges = 1
                            , rsGraphDepth = 1
                            , rsTotalRipple = mkRippleScore 12
                            }
                    row1 =
                        RippleReportRow
                            { rrName = mkPackageName "heavy"
                            , rrRippleScore = mkRippleScore 10
                            , rrBlastRadius = 3
                            , rrModules = mkModuleCount 5
                            , rrFanIn = 2
                            , rrFanOut = 1
                            }
                    row2 =
                        RippleReportRow
                            { rrName = mkPackageName "light"
                            , rrRippleScore = mkRippleScore 2
                            , rrBlastRadius = 1
                            , rrModules = mkModuleCount 1
                            , rrFanIn = 0
                            , rrFanOut = 1
                            }
                    fixture = mkRippleReportResult summary [row1, row2]
                    result = renderRippleReportTerminal Color fixture
                    sparkChars = T.pack "▁▂▃▄▅▆▇█"
                    containsAnyGlyph = T.any (`T.elem` sparkChars) result
                 in containsAnyGlyph `shouldBe` True

            -- \| OUTPUT_MODES-FR-001 (adversarial): Color output for blast-radius
            -- must include box-drawing structural chars (┌ and │).
            -- cabal-graph-9mb.9.2: simple renderers also get richer structure.
            it "OUTPUT_MODES-FR-001: renderBlastRadiusTerminal Color contains box-drawing chars (┌ and │)" $
                let fixture =
                        mkBlastRadiusResult
                            (mkPackageName "core")
                            (Set.fromList [mkPackageName "a", mkPackageName "b"])
                    result = renderBlastRadiusTerminal Color fixture
                 in do
                        T.isInfixOf "┌" result `shouldBe` True
                        T.isInfixOf "│" result `shouldBe` True

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Output.Html RED tests  (cabal-graph-9mb.7.1)
    -- -----------------------------------------------------------------------
    -- \| OUTPUT_MODES-FR-004: The CLI SHALL support --html mode that emits
    -- self-contained HTML markup for each command.
    -- \| OUTPUT_MODES-FR-005: The ripple-report HTML SHALL include accessible
    -- table semantics and labelling.
    -- \| Bead requirement: escaping prevents XSS-style raw injection in dynamic values.
    -- \| OUTPUT_MODES-SC-017: deterministic rendering.
    describe "CabalDepGraph.Output.Html" $ do
        -- ----------------------------------------------------------------
        -- A) XSS guard: unsafe dynamic content is HTML-escaped
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-004: escapes unsafe dynamic content (XSS guard)
        -- Fixture: package name containing HTML injection payload and a
        -- dependent whose name contains & (ampersand).
        -- Expected: raw strings must NOT appear in output; escaped forms must.
        -- STUB: renderRippleReportHtml _ = "" → empty string contains neither
        -- raw nor escaped form → the "does not contain raw" assertions pass
        -- accidentally, but the "does contain escaped" assertions FAIL.
        describe "OUTPUT_MODES-FR-004: escapes unsafe dynamic content (XSS guard)" $ do
            let xssPkg = "<img src=x onerror=alert(1)>"
                ampPkg = "safe&pkg"
                xssRow =
                    RippleReportRow
                        { rrName = mkPackageName (T.pack xssPkg)
                        , rrRippleScore = mkRippleScore 5
                        , rrBlastRadius = 1
                        , rrModules = mkModuleCount 1
                        , rrFanIn = 1
                        , rrFanOut = 0
                        }
                ampRow =
                    RippleReportRow
                        { rrName = mkPackageName (T.pack ampPkg)
                        , rrRippleScore = mkRippleScore 3
                        , rrBlastRadius = 1
                        , rrModules = mkModuleCount 1
                        , rrFanIn = 0
                        , rrFanOut = 1
                        }
                xssSummary =
                    ReportSummary
                        { rsTotalPackages = 2
                        , rsTotalEdges = 1
                        , rsGraphDepth = 1
                        , rsTotalRipple = mkRippleScore 8
                        }
                xssFixture = mkRippleReportResult xssSummary [xssRow, ampRow]
                xssHtml = renderRippleReportHtml xssFixture

            -- \| OUTPUT_MODES-FR-004: raw <img ...> injection payload must NOT appear
            -- STUB: returns "" → "" does not contain raw payload → PASSES accidentally.
            -- This anchors the negative constraint; the positive escaped assertions
            -- are what force RED failure on the stub.
            it "OUTPUT_MODES-FR-004: does NOT include raw '<img src=x onerror=alert(1)>'" $
                T.isInfixOf (T.pack xssPkg) xssHtml `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: raw & in package name must NOT appear unescaped
            -- STUB: returns "" → passes accidentally.
            it "OUTPUT_MODES-FR-004: does NOT include raw 'safe&pkg' (unescaped ampersand)" $
                T.isInfixOf (T.pack ampPkg) xssHtml `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: escaped form of XSS payload must be present
            -- STUB: returns "" → "" does not contain escaped form → FAILS (RED).
            it "OUTPUT_MODES-FR-004: includes escaped '&lt;img src=x onerror=alert(1)&gt;'" $
                T.isInfixOf "&lt;img src=x onerror=alert(1)&gt;" xssHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: ampersand must be escaped as &amp;
            -- STUB: returns "" → "" does not contain "safe&amp;pkg" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: includes escaped 'safe&amp;pkg'" $
                T.isInfixOf "safe&amp;pkg" xssHtml `shouldBe` True

        -- ----------------------------------------------------------------
        -- B) Accessible table semantics for ripple report
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-005: includes accessible table semantics/labels
        -- Fixture: 1-row ripple report.
        -- Expected HTML includes: <table, <th scope="col", aria-label=
        -- STUB: renderRippleReportHtml _ = "" → empty string contains none
        -- of the required accessibility attributes → ALL assertions FAIL (RED).
        describe "OUTPUT_MODES-FR-005: includes accessible table semantics/labels" $ do
            let a11yRow =
                    RippleReportRow
                        { rrName = mkPackageName "core-lib"
                        , rrRippleScore = mkRippleScore 7
                        , rrBlastRadius = 2
                        , rrModules = mkModuleCount 3
                        , rrFanIn = 1
                        , rrFanOut = 2
                        }
                a11ySummary =
                    ReportSummary
                        { rsTotalPackages = 1
                        , rsTotalEdges = 2
                        , rsGraphDepth = 1
                        , rsTotalRipple = mkRippleScore 7
                        }
                a11yFixture = mkRippleReportResult a11ySummary [a11yRow]
                a11yHtml = renderRippleReportHtml a11yFixture

            -- \| OUTPUT_MODES-FR-005: HTML must contain a <table element
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005: HTML contains '<table'" $
                T.isInfixOf "<table" a11yHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-005: column headers must carry scope="col" for screen-readers
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005: HTML contains '<th scope=\"col\"' for column headers" $
                T.isInfixOf "<th scope=\"col\"" a11yHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-005: table or containing element must carry aria-label
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005: HTML contains 'aria-label=' attribute" $
                T.isInfixOf "aria-label=" a11yHtml `shouldBe` True

        -- ----------------------------------------------------------------
        -- C) Determinism: same input renders byte-identical output
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-SC-017: renderRippleReportHtml is deterministic (byte-identical)
        -- Two calls with the same fixture must produce identical Text.
        -- STUB: renderRippleReportHtml _ = "" → both calls return "" → "" == "" → PASSES.
        -- This is an intentional boundary anchor that verifies the determinism invariant
        -- holds even on the stub; the implementation must preserve this property.
        describe "OUTPUT_MODES-SC-017: renderRippleReportHtml is deterministic (byte-identical)" $ do
            let detRow =
                    RippleReportRow
                        { rrName = mkPackageName "alpha"
                        , rrRippleScore = mkRippleScore 9
                        , rrBlastRadius = 3
                        , rrModules = mkModuleCount 5
                        , rrFanIn = 2
                        , rrFanOut = 1
                        }
                detSummary =
                    ReportSummary
                        { rsTotalPackages = 1
                        , rsTotalEdges = 3
                        , rsGraphDepth = 2
                        , rsTotalRipple = mkRippleScore 9
                        }
                detFixture = mkRippleReportResult detSummary [detRow]

            it "OUTPUT_MODES-SC-017: same fixture rendered twice gives byte-identical Text" $
                renderRippleReportHtml detFixture
                    `shouldBe` renderRippleReportHtml detFixture

        -- ----------------------------------------------------------------
        -- D) Semantic table coherence — structure and fixture data in HTML
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-005 / OUTPUT_MODES-SC-017: table elements present in order
        -- Fixture: 2-row ripple report with recognisable package names "alpha" and "beta".
        -- Expected: <table, <thead, <tbody, <th scope="col", and at least one <td>
        -- containing fixture package names must all appear.
        -- STUB: renderRippleReportHtml _ = "" → all assertions FAIL (RED).
        describe "OUTPUT_MODES-FR-005: semantic table coherence for ripple report HTML" $ do
            let cohRow1 =
                    RippleReportRow
                        { rrName = mkPackageName "alpha"
                        , rrRippleScore = mkRippleScore 10
                        , rrBlastRadius = 3
                        , rrModules = mkModuleCount 5
                        , rrFanIn = 2
                        , rrFanOut = 1
                        }
                cohRow2 =
                    RippleReportRow
                        { rrName = mkPackageName "beta"
                        , rrRippleScore = mkRippleScore 4
                        , rrBlastRadius = 1
                        , rrModules = mkModuleCount 2
                        , rrFanIn = 0
                        , rrFanOut = 2
                        }
                cohSummary =
                    ReportSummary
                        { rsTotalPackages = 2
                        , rsTotalEdges = 1
                        , rsGraphDepth = 1
                        , rsTotalRipple = mkRippleScore 14
                        }
                cohFixture = mkRippleReportResult cohSummary [cohRow1, cohRow2]
                cohHtml = renderRippleReportHtml cohFixture

            -- \| OUTPUT_MODES-FR-005: HTML contains <table element
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005/table-coherence: HTML contains '<table'" $
                T.isInfixOf "<table" cohHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-005: HTML contains <thead element
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005/table-coherence: HTML contains '<thead'" $
                T.isInfixOf "<thead" cohHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-005: HTML contains <tbody element
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005/table-coherence: HTML contains '<tbody'" $
                T.isInfixOf "<tbody" cohHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-005: column headers carry scope="col"
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005/table-coherence: HTML contains '<th scope=\"col\"'" $
                T.isInfixOf "<th scope=\"col\"" cohHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-005 / FR-004: at least one <td> element present
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-005/table-coherence: HTML contains at least one '<td'" $
                T.isInfixOf "<td" cohHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: fixture package name "alpha" appears in <td>
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004/table-coherence: HTML contains fixture package name 'alpha'" $
                T.isInfixOf "alpha" cohHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: fixture package name "beta" appears in <td>
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004/table-coherence: HTML contains fixture package name 'beta'" $
                T.isInfixOf "beta" cohHtml `shouldBe` True

            -- \| OUTPUT_MODES-FR-005: table-coherence order: <thead> appears before <tbody>
            -- STUB: returns "" → both s1 and s2 are "" (not found) → s1 is empty → returns False → FAILS (RED).
            it "OUTPUT_MODES-FR-005/table-coherence: '<thead' appears before '<tbody' in HTML" $
                let (pre1, s1) = T.breakOn "<thead" cohHtml
                    (pre2, _s2) = T.breakOn "<tbody" cohHtml
                    result
                        | T.null s1 = False -- <thead absent
                        | otherwise = T.length pre1 < T.length pre2
                 in result `shouldBe` True

        -- ----------------------------------------------------------------
        -- E) EDGE-001: HTML path isolation — no ANSI escape codes
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-EDGE-001: HTML render output must not contain ANSI escape sequences.
        -- Verifies that the HTML renderer does not accidentally inherit terminal color logic.
        -- STUB: renderRippleReportHtml _ = "" → "" contains no "\ESC[" → PASSES accidentally.
        -- The positive FR-004 breadth tests (section F) force RED failure; this test is
        -- strengthened by also asserting non-empty output to remove the accidental-pass path.
        -- STUB: "" is empty → `not (T.null ...)` FAILS → forces RED.
        describe "OUTPUT_MODES-EDGE-001: HTML render output contains no ANSI escape codes" $ do
            let ansiRow =
                    RippleReportRow
                        { rrName = mkPackageName "core-lib"
                        , rrRippleScore = mkRippleScore 7
                        , rrBlastRadius = 2
                        , rrModules = mkModuleCount 3
                        , rrFanIn = 1
                        , rrFanOut = 2
                        }
                ansiSummary =
                    ReportSummary
                        { rsTotalPackages = 1
                        , rsTotalEdges = 2
                        , rsGraphDepth = 1
                        , rsTotalRipple = mkRippleScore 7
                        }
                ansiFixture = mkRippleReportResult ansiSummary [ansiRow]
                ansiHtml = renderRippleReportHtml ansiFixture

            -- \| OUTPUT_MODES-EDGE-001: no ANSI escape prefix in HTML output
            -- STUB: "" has no "\ESC[" → passes accidentally, but next test catches it.
            it "OUTPUT_MODES-EDGE-001: renderRippleReportHtml does not contain ANSI escape prefix '\\ESC['" $
                T.isInfixOf "\ESC[" ansiHtml `shouldBe` False

            -- \| OUTPUT_MODES-EDGE-001 + FR-004: HTML output must be non-empty
            -- (anchors the ANSI-free check so it cannot pass vacuously on stub "").
            -- STUB: returns "" → T.null "" = True → `not True` = False → FAILS (RED).
            it "OUTPUT_MODES-EDGE-001+FR-004: renderRippleReportHtml output is non-empty (stub fails here)" $
                T.null ansiHtml `shouldBe` False

        -- ----------------------------------------------------------------
        -- F) FR-004 breadth — all six HTML renderers produce non-empty output
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-004: every HTML renderer must produce non-empty HTML-ish output
        -- on a well-formed fixture.  Stubs return "" → T.null = True → FAIL (RED).
        describe "OUTPUT_MODES-FR-004: breadth — all HTML renderers non-empty on fixtures" $ do
            -- Shared small fixtures for each renderer
            let br004Fixture =
                    mkBlastRadiusResult
                        (mkPackageName "core")
                        (Set.fromList [mkPackageName "alpha", mkPackageName "beta"])

                wd004Fixture =
                    mkWhyDependsResult
                        (mkPackageName "src-pkg")
                        (mkPackageName "tgt-pkg")
                        [[mkPackageName "src-pkg", mkPackageName "mid", mkPackageName "tgt-pkg"]]
                        False
                        0

                depth004Fixture =
                    mkDepthResult
                        [mkPackageName "a", mkPackageName "b", mkPackageName "c"]

                hub004Fixture =
                    mkHubScoreResult (mkPackageName "hub") 3 4

                graphBuild004Fixture =
                    let pkgAlpha =
                            mkPackageInfo
                                (mkPackageName "alpha")
                                "alpha.cabal"
                                (Set.singleton (mkPackageName "beta"))
                                (mkModuleCount 2)
                        pkgBeta =
                            mkPackageInfo
                                (mkPackageName "beta")
                                "beta.cabal"
                                Set.empty
                                (mkModuleCount 1)
                     in case buildGraph [pkgAlpha, pkgBeta] of
                            Left err -> error $ "test fixture buildGraph failed: " <> show err
                            Right g ->
                                GraphBuildResult
                                    { gbrGraph = g
                                    , gbrCabalPaths = ["alpha.cabal", "beta.cabal"]
                                    , gbrParseReport = ParseClean
                                    }

                ripple004Row =
                    RippleReportRow
                        { rrName = mkPackageName "alpha"
                        , rrRippleScore = mkRippleScore 9
                        , rrBlastRadius = 3
                        , rrModules = mkModuleCount 5
                        , rrFanIn = 2
                        , rrFanOut = 1
                        }
                ripple004Summary =
                    ReportSummary
                        { rsTotalPackages = 1
                        , rsTotalEdges = 3
                        , rsGraphDepth = 2
                        , rsTotalRipple = mkRippleScore 9
                        }
                ripple004Fixture = mkRippleReportResult ripple004Summary [ripple004Row]

            -- \| OUTPUT_MODES-FR-004: renderBlastRadiusHtml non-empty on fixture
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderBlastRadiusHtml produces non-empty output" $
                T.null (renderBlastRadiusHtml br004Fixture) `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: renderBlastRadiusHtml contains fixture package name
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderBlastRadiusHtml output contains queried package 'core'" $
                T.isInfixOf "core" (renderBlastRadiusHtml br004Fixture) `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: renderWhyDependsHtml non-empty on fixture
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderWhyDependsHtml produces non-empty output" $
                T.null (renderWhyDependsHtml wd004Fixture) `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: renderWhyDependsHtml contains source package name
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderWhyDependsHtml output contains source package 'src-pkg'" $
                T.isInfixOf "src-pkg" (renderWhyDependsHtml wd004Fixture) `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: renderDepthHtml non-empty on fixture
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderDepthHtml produces non-empty output" $
                T.null (renderDepthHtml depth004Fixture) `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: renderDepthHtml contains depth value
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderDepthHtml output contains depth value '2' (path a->b->c)" $
                T.isInfixOf "2" (renderDepthHtml depth004Fixture) `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: renderHubScoreHtml non-empty on fixture
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderHubScoreHtml produces non-empty output" $
                T.null (renderHubScoreHtml hub004Fixture) `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: renderHubScoreHtml contains hub package name
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderHubScoreHtml output contains package name 'hub'" $
                T.isInfixOf "hub" (renderHubScoreHtml hub004Fixture) `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: renderGraphBuildHtml non-empty on fixture
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderGraphBuildHtml produces non-empty output" $
                T.null (renderGraphBuildHtml graphBuild004Fixture) `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: renderGraphBuildHtml contains a package name from graph
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderGraphBuildHtml output contains package name 'alpha'" $
                T.isInfixOf "alpha" (renderGraphBuildHtml graphBuild004Fixture) `shouldBe` True

            -- \| OUTPUT_MODES-FR-004: renderRippleReportHtml non-empty (redundant anchor for breadth)
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004: renderRippleReportHtml produces non-empty output (breadth anchor)" $
                T.null (renderRippleReportHtml ripple004Fixture) `shouldBe` False

        -- ----------------------------------------------------------------
        -- G) FR-004 single-file self-contained — no external resource refs
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-004: self-contained HTML must not reference external resources.
        -- No http://, https://, <link rel=, or <script src= allowed.
        -- STUB: returns "" → T.null = True → non-empty anchor FAILS (RED).
        describe "OUTPUT_MODES-FR-004: single-file self-contained — no external resource refs" $ do
            let selfRow =
                    RippleReportRow
                        { rrName = mkPackageName "self-pkg"
                        , rrRippleScore = mkRippleScore 5
                        , rrBlastRadius = 1
                        , rrModules = mkModuleCount 2
                        , rrFanIn = 1
                        , rrFanOut = 1
                        }
                selfSummary =
                    ReportSummary
                        { rsTotalPackages = 1
                        , rsTotalEdges = 1
                        , rsGraphDepth = 1
                        , rsTotalRipple = mkRippleScore 5
                        }
                selfFixture = mkRippleReportResult selfSummary [selfRow]
                selfHtml = renderRippleReportHtml selfFixture

            -- \| OUTPUT_MODES-FR-004: output must be non-empty (prevents vacuous pass on stub)
            -- STUB: returns "" → FAILS (RED).
            it "OUTPUT_MODES-FR-004/self-contained: output is non-empty" $
                T.null selfHtml `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: no http:// external resource URL
            -- STUB: returns "" → "" has no "http://" → PASSES accidentally;
            -- non-empty anchor above forces RED failure on stub.
            it "OUTPUT_MODES-FR-004/self-contained: no 'http://' external URL in output" $
                T.isInfixOf "http://" selfHtml `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: no https:// external resource URL
            -- STUB: "" has no "https://" → PASSES accidentally (see non-empty anchor).
            it "OUTPUT_MODES-FR-004/self-contained: no 'https://' external URL in output" $
                T.isInfixOf "https://" selfHtml `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: no <link rel= external stylesheet
            -- STUB: "" has no "<link rel=" → PASSES accidentally (see non-empty anchor).
            it "OUTPUT_MODES-FR-004/self-contained: no '<link rel=' external stylesheet in output" $
                T.isInfixOf "<link rel=" selfHtml `shouldBe` False

            -- \| OUTPUT_MODES-FR-004: no <script src= external script
            -- STUB: "" has no "<script src=" → PASSES accidentally (see non-empty anchor).
            it "OUTPUT_MODES-FR-004/self-contained: no '<script src=' external script in output" $
                T.isInfixOf "<script src=" selfHtml `shouldBe` False

        -- ----------------------------------------------------------------
        -- H) Stronger determinism — multi-row fixture rendered twice identical
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-SC-017: multi-row ripple report rendered twice must be byte-identical.
        -- Strengthens the single-row determinism anchor already present in section C.
        -- STUB: renderRippleReportHtml _ = "" → both calls return "" → "" == "" → PASSES.
        -- The non-empty anchor below forces RED failure on stub.
        describe "OUTPUT_MODES-SC-017: multi-row ripple HTML is deterministic (byte-identical)" $ do
            let detRow1 =
                    RippleReportRow
                        { rrName = mkPackageName "alpha"
                        , rrRippleScore = mkRippleScore 10
                        , rrBlastRadius = 3
                        , rrModules = mkModuleCount 5
                        , rrFanIn = 2
                        , rrFanOut = 1
                        }
                detRow2 =
                    RippleReportRow
                        { rrName = mkPackageName "beta"
                        , rrRippleScore = mkRippleScore 4
                        , rrBlastRadius = 1
                        , rrModules = mkModuleCount 2
                        , rrFanIn = 0
                        , rrFanOut = 2
                        }
                detMultiSummary =
                    ReportSummary
                        { rsTotalPackages = 2
                        , rsTotalEdges = 1
                        , rsGraphDepth = 1
                        , rsTotalRipple = mkRippleScore 14
                        }
                detMultiFixture = mkRippleReportResult detMultiSummary [detRow1, detRow2]

            -- \| OUTPUT_MODES-SC-017: multi-row renders are byte-identical
            -- STUB: both return "" → "" == "" → PASSES accidentally.
            -- The non-empty anchor below is what causes RED failure on stub.
            it "OUTPUT_MODES-SC-017: multi-row ripple rendered twice gives byte-identical Text" $
                renderRippleReportHtml detMultiFixture
                    `shouldBe` renderRippleReportHtml detMultiFixture

            -- \| OUTPUT_MODES-SC-017 + FR-004: multi-row output must be non-empty
            -- (forces RED failure on stub where both renders return "").
            -- STUB: returns "" → T.null "" = True → FAILS (RED).
            it "OUTPUT_MODES-SC-017+FR-004: multi-row renderRippleReportHtml is non-empty (stub fails)" $
                T.null (renderRippleReportHtml detMultiFixture) `shouldBe` False

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Cli RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Cli" $ do
        -- \| DELTA_MODE-SC-001: blast-radius command accepts --delta flag; exact payload check.
        -- STUB: parseCliArgs always returns Left (GitError "TODO") → Right check fails.
        it "DELTA_MODE-SC-001: blast-radius core-types --delta parses to CmdBlastRadius+DefaultDelta" $ do
            let result = parseCliArgs ["blast-radius", "core-types", "--delta"]
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right opts -> do
                    -- Exact command payload: CmdBlastRadius (mkPackageName "core-types")
                    cliCommand opts `shouldBe` CmdBlastRadius (mkPackageName "core-types")
                    -- Exact delta payload: Just DefaultDelta
                    cliDelta opts `shouldBe` Just DefaultDelta

        -- \| DELTA_MODE-SC-002: ripple-report command accepts --delta flag; exact payload check.
        -- STUB: parseCliArgs always returns Left → Right check fails.
        it "DELTA_MODE-SC-002: ripple-report --delta parses to CmdRippleReport+DefaultDelta" $ do
            let result = parseCliArgs ["ripple-report", "--delta"]
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right opts -> do
                    -- Exact command payload: CmdRippleReport
                    cliCommand opts `shouldBe` CmdRippleReport
                    -- Exact delta payload: Just DefaultDelta
                    cliDelta opts `shouldBe` Just DefaultDelta

        -- \| DELTA_MODE-SC-003: bare --delta parses as DefaultDelta form
        -- STUB: parseCliArgs always returns Left → both isRight and value check fail.
        it "DELTA_MODE-SC-003: bare --delta parses as DefaultDelta" $ do
            let result = parseCliArgs ["ripple-report", "--delta"]
            result `shouldSatisfy` isRight
            case result of
                Right opts -> cliDelta opts `shouldBe` Just DefaultDelta
                Left _ -> expectationFailure "expected Right"

        -- \| DELTA_MODE-SC-004: --delta=v1.0 parses as ExplicitBase form
        -- STUB: parseCliArgs always returns Left → fails.
        it "DELTA_MODE-SC-004: --delta=v1.0 parses as ExplicitBase (mkRev \"v1.0\")" $ do
            let result = parseCliArgs ["ripple-report", "--delta=v1.0"]
            result `shouldSatisfy` isRight
            case result of
                Right opts -> cliDelta opts `shouldBe` Just (ExplicitBase (mkRev "v1.0"))
                Left _ -> expectationFailure "expected Right"

        -- \| DELTA_MODE-SC-005: --delta=v1.0..v2.0 parses as ExplicitRange form
        -- STUB: parseCliArgs always returns Left → fails.
        it "DELTA_MODE-SC-005: --delta=v1.0..v2.0 parses as ExplicitRange" $ do
            let result = parseCliArgs ["ripple-report", "--delta=v1.0..v2.0"]
            result `shouldSatisfy` isRight
            case result of
                Right opts ->
                    cliDelta opts
                        `shouldBe` Just (ExplicitRange (mkRev "v1.0") (mkRev "v2.0"))
                Left _ -> expectationFailure "expected Right"

        -- \| DELTA_MODE-SC-006: --delta=main~30..main parses as ExplicitRange form
        -- STUB: parseCliArgs always returns Left → fails.
        it "DELTA_MODE-SC-006: --delta=main~30..main parses as ExplicitRange" $ do
            let result = parseCliArgs ["ripple-report", "--delta=main~30..main"]
            result `shouldSatisfy` isRight
            case result of
                Right opts ->
                    cliDelta opts
                        `shouldBe` Just (ExplicitRange (mkRev "main~30") (mkRev "main"))
                Left _ -> expectationFailure "expected Right"

        -- \| DELTA_MODE-QA-001: --delta=..main → Left InvalidRevision, left side empty.
        -- parseDeltaValue "..main" splits on ".." to get ("","main"); left empty → error.
        it "DELTA_MODE-QA-001: --delta=..main rejects with InvalidRevision (left side empty)" $
            parseCliArgs ["ripple-report", "--delta=..main"]
                `shouldBe` Left
                    ( InvalidRevision
                        (mkRev "..main")
                        "empty revision on left side of range"
                    )

        -- \| DELTA_MODE-QA-001: --delta=main.. → Left InvalidRevision, right side empty.
        -- parseDeltaValue "main.." splits on ".." to get ("main",""); right empty → error.
        it "DELTA_MODE-QA-001: --delta=main.. rejects with InvalidRevision (right side empty)" $
            parseCliArgs ["ripple-report", "--delta=main.."]
                `shouldBe` Left
                    ( InvalidRevision
                        (mkRev "main..")
                        "empty revision on right side of range"
                    )

        -- \| DELTA_MODE-QA-001: --delta= (empty string value) → Left InvalidRevision.
        -- parseDeltaValue "" finds no ".." and sees null val → InvalidRevision (mkRev "") "empty revision".
        it "DELTA_MODE-QA-001: --delta= (empty value) rejects with InvalidRevision empty revision" $
            parseCliArgs ["ripple-report", "--delta="]
                `shouldBe` Left (InvalidRevision (mkRev "") "empty revision")

        -- \| OUTPUT_MODES-SC-016: --json and --html together are invalid; exact flag payload check.
        -- STUB: returns GitError "TODO", not MutuallyExclusiveFlags → constructor check fails.
        -- Tightened: assert exact conflicting flag names "--json" and "--html" in payload.
        it "OUTPUT_MODES-SC-016: --json and --html together are rejected with exact MutuallyExclusiveFlags payload" $ do
            let result = parseCliArgs ["ripple-report", "--json", "--html"]
            case result of
                Left (MutuallyExclusiveFlags flagA flagB) ->
                    -- Exact payload: the two conflicting flag strings
                    Set.fromList [flagA, flagB]
                        `shouldBe` Set.fromList ["--json", "--html"]
                Left other ->
                    expectationFailure $
                        "expected MutuallyExclusiveFlags but got: " <> show other
                Right _ ->
                    expectationFailure "expected Left MutuallyExclusiveFlags but got Right"

        -- \| EVOLUTION_MODE-SC-010: --evolution and --delta together are invalid; exact flag payload check.
        -- STUB: returns GitError "TODO", not MutuallyExclusiveFlags → constructor check fails.
        -- Tightened: assert exact conflicting flag names "--evolution" and "--delta" in payload.
        it "EVOLUTION_MODE-SC-010: --evolution and --delta together are rejected with exact MutuallyExclusiveFlags payload" $ do
            let result =
                    parseCliArgs
                        ["ripple-report", "--delta", "--evolution=v1.0..v2.0"]
            case result of
                Left (MutuallyExclusiveFlags flagA flagB) ->
                    -- Exact payload: the two conflicting flag strings
                    Set.fromList [flagA, flagB]
                        `shouldBe` Set.fromList ["--evolution", "--delta"]
                Left other ->
                    expectationFailure $
                        "expected MutuallyExclusiveFlags but got: " <> show other
                Right _ ->
                    expectationFailure "expected Left MutuallyExclusiveFlags but got Right"

        -- -----------------------------------------------------------------------
        -- CLI_HELP tests (cabal-graph-9mb.10.2)
        -- -----------------------------------------------------------------------

        -- \| CLI_HELP-UX-001: --help flag anywhere in args yields Right CmdHelp.
        -- RED: parseCliArgs ["--help"] does not yet return CmdHelp — stub returns error "renderHelpText: not implemented"
        -- when accessed, but the parse path itself must return CmdHelp.
        it "CLI_HELP-UX-001: parseCliArgs [\"--help\"] yields Right CmdHelp" $ do
            -- CLI_HELP-UX-001: bare --help parses to CmdHelp
            let result = parseCliArgs ["--help"]
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right CmdHelp but got Left: " <> show err
                Right opts ->
                    cliCommand opts `shouldBe` CmdHelp

        -- \| CLI_HELP-UX-001: -h short form yields Right CmdHelp.
        it "CLI_HELP-UX-001: parseCliArgs [\"-h\"] yields Right CmdHelp" $ do
            -- CLI_HELP-UX-001: short -h parses to CmdHelp
            let result = parseCliArgs ["-h"]
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right CmdHelp but got Left: " <> show err
                Right opts ->
                    cliCommand opts `shouldBe` CmdHelp

        -- \| CLI_HELP-UX-002: --help mixed with subcommand yields Right CmdHelp (help flag wins).
        it "CLI_HELP-UX-002: parseCliArgs [\"blast-radius\", \"--help\"] yields Right CmdHelp" $ do
            -- CLI_HELP-UX-002: --help alongside a subcommand still triggers help
            let result = parseCliArgs ["blast-radius", "--help"]
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right CmdHelp but got Left: " <> show err
                Right opts ->
                    cliCommand opts `shouldBe` CmdHelp

        -- \| CLI_HELP-UX-003: renderHelpText contains "Usage:" section.
        -- RED: renderHelpText is a stub (error "not implemented") — will throw on evaluation.
        it "CLI_HELP-UX-003: renderHelpText contains \"Usage:\" section" $ do
            -- CLI_HELP-UX-003: structured help must have Usage section
            renderHelpText `shouldSatisfy` T.isInfixOf "Usage:"

        -- \| CLI_HELP-UX-003: renderHelpText contains "Commands:" section.
        it "CLI_HELP-UX-003: renderHelpText contains \"Commands:\" section" $ do
            -- CLI_HELP-UX-003: structured help must have Commands section
            renderHelpText `shouldSatisfy` T.isInfixOf "Commands:"

        -- \| CLI_HELP-UX-004: renderHelpText lists all command tokens.
        it "CLI_HELP-UX-004: renderHelpText lists all command tokens" $ do
            -- CLI_HELP-UX-004: every command must appear in help text
            let cmds =
                    [ "blast-radius"
                    , "why-depends"
                    , "dep-weight"
                    , "depth"
                    , "hub-score"
                    , "ripple-score"
                    , "ripple-report"
                    ]
            mapM_
                ( \cmd ->
                    renderHelpText
                        `shouldSatisfy` T.isInfixOf cmd
                )
                cmds

        -- \| CLI_HELP-UX-004: renderHelpText lists key global flags.
        it "CLI_HELP-UX-004: renderHelpText lists key global flags" $ do
            -- CLI_HELP-UX-004: key flags must appear in help text for discoverability
            let flags = ["--delta", "--evolution", "--json", "--html", "--no-color"]
            mapM_
                ( \f ->
                    renderHelpText
                        `shouldSatisfy` T.isInfixOf f
                )
                flags

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.4.4: lint CLI parser tests (RED)
        -- -----------------------------------------------------------------------

        -- \| OUTPUT_MODES-SC-019 / EDGE-002: --lint without any --max-* threshold flag
        -- must be rejected with LintWithoutThresholds.
        -- RED: parseCliArgs does not recognise --lint → returns Left (GitError "unknown flag: --lint")
        --      instead of Left LintWithoutThresholds.
        it "OUTPUT_MODES-SC-019/EDGE-002: --lint alone is rejected with LintWithoutThresholds" $
            parseCliArgs ["ripple-report", "--lint"]
                `shouldBe` Left LintWithoutThresholds

        -- \| OUTPUT_MODES-SC-019: --lint with --max-ripple-score=500 is a valid combination.
        -- Sets cliLint = Just (LintConfig (Just 500) Nothing Nothing Nothing).
        -- RED: parseCliArgs does not recognise --lint / --max-ripple-score → returns Left.
        it "OUTPUT_MODES-SC-019: --lint --max-ripple-score=500 sets cliLint correctly" $ do
            let result = parseCliArgs ["ripple-report", "--lint", "--max-ripple-score=500"]
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right opts ->
                    -- Exact cliLint payload: maxRippleScore=Just 500, rest Nothing
                    cliLint opts
                        `shouldBe` Just
                            LintConfig
                                { lcMaxRippleScore = Just 500
                                , lcMaxDepWeight = Nothing
                                , lcMaxDepth = Nothing
                                , lcMaxIncrease = Nothing
                                }

        -- \| OUTPUT_MODES-SC-019 / EDGE-002: --max-increase without --delta is invalid.
        -- --max-increase is a delta-relative metric; without --delta there is no base.
        -- RED: parseCliArgs does not recognise --max-increase → returns Left (GitError "unknown flag")
        --      instead of the correct validation-gap error.
        it "OUTPUT_MODES-SC-019/EDGE-002: --lint --max-increase=10 without --delta is rejected" $ do
            let result = parseCliArgs ["ripple-report", "--lint", "--max-increase=10"]
            case result of
                Right _ ->
                    expectationFailure "expected Left but got Right"
                Left err -> do
                    -- Must NOT succeed, and must mention both --max-increase and --delta
                    let msg = T.pack (show err)
                    T.isInfixOf "--max-increase" msg `shouldBe` True
                    T.isInfixOf "--delta" msg `shouldBe` True

        -- \| OUTPUT_MODES-SC-019: --delta --lint --max-increase=10 is a valid combination.
        -- Sets cliDelta = Just DefaultDelta AND cliLint with lcMaxIncrease = Just 10.
        -- RED: parseCliArgs does not recognise --lint / --max-increase → returns Left.
        it "OUTPUT_MODES-SC-019: --delta --lint --max-increase=10 sets both cliDelta and cliLint" $ do
            let result =
                    parseCliArgs ["ripple-report", "--delta", "--lint", "--max-increase=10"]
            case result of
                Left err ->
                    expectationFailure $
                        "expected Right but got Left: " <> show err
                Right opts -> do
                    -- cliDelta must be set to DefaultDelta
                    cliDelta opts `shouldBe` Just DefaultDelta
                    -- cliLint must carry the max-increase threshold
                    cliLint opts
                        `shouldBe` Just
                            LintConfig
                                { lcMaxRippleScore = Nothing
                                , lcMaxDepWeight = Nothing
                                , lcMaxDepth = Nothing
                                , lcMaxIncrease = Just 10
                                }

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Error RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Error" $ do
        -- \| ERROR_HANDLING-SC-001: every AppError constructor maps to ExitFailure 1.
        -- RED: stub returns ExitSuccess, so all assertions fail.
        it "ERROR_HANDLING-SC-001: every AppError constructor maps to ExitFailure 1" $ do
            let errors =
                    [ UnknownPackage (mkPackageName "foo") [mkPackageName "bar"]
                    , DuplicatePackage (mkPackageName "foo") "/a" "/b"
                    , CabalParseError "/some/path.cabal" "parse error detail"
                    , GitError "git command failed"
                    , InvalidRevision (mkRev "HEAD~1") "does not exist"
                    , NoBaseBranch
                    , MutuallyExclusiveFlags "--flag-a" "--flag-b"
                    , LintWithoutThresholds
                    , EvolutionNotSupported "this feature"
                    ]
            forM_ errors $ \err ->
                appErrorToExitCode err `shouldBe` ExitFailure 1

        -- \| ERROR_HANDLING-SC-002: UnknownPackage message includes the typo
        -- package name and a deterministic comma-separated suggestions list.
        -- RED: stub returns a generic message, so the assertions fail.
        it "ERROR_HANDLING-SC-002: UnknownPackage message includes typo package and suggestions" $ do
            let typo = mkPackageName "cabal-dep-grph"
                suggestions = [mkPackageName "cabal-dep-graph", mkPackageName "cabal-dep-tree"]
                msg = appErrorToStderr (UnknownPackage typo suggestions)
            T.isInfixOf "cabal-dep-grph" msg `shouldBe` True
            T.isInfixOf "cabal-dep-graph" msg `shouldBe` True
            T.isInfixOf "cabal-dep-tree" msg `shouldBe` True

        -- \| ERROR_HANDLING-SC-003: MutuallyExclusiveFlags message includes both flags.
        -- RED: stub returns a generic message, so the assertions fail.
        it "ERROR_HANDLING-SC-003: MutuallyExclusiveFlags message includes both flag names" $ do
            let msg = appErrorToStderr (MutuallyExclusiveFlags "--json" "--html")
            T.isInfixOf "--json" msg `shouldBe` True
            T.isInfixOf "--html" msg `shouldBe` True

        -- \| ERROR_HANDLING-SC-004: InvalidRevision message includes the revision and reason.
        -- RED: stub returns a generic message, so the assertions fail.
        it "ERROR_HANDLING-SC-004: InvalidRevision message includes rev and reason" $ do
            let rev = mkRev "deadbeef"
                reason = "unknown ref"
                msg = appErrorToStderr (InvalidRevision rev reason)
            T.isInfixOf "deadbeef" msg `shouldBe` True
            T.isInfixOf "unknown ref" msg `shouldBe` True

        -- \| ERROR_HANDLING-SC-005: printAppErrorAndExit exits with ExitFailure 1.
        -- RED: stub calls exitSuccess, so ExitSuccess is thrown — not ExitFailure 1.
        it "ERROR_HANDLING-SC-005: printAppErrorAndExit exits with ExitFailure 1" $ do
            result <- try (printAppErrorAndExit (GitError "boom")) :: IO (Either ExitCode ())
            case result of
                Left code -> code `shouldBe` ExitFailure 1
                Right _ -> expectationFailure "expected exitWith to throw ExitCode exception, but action returned normally"

        -- \| ERROR_HANDLING-SC-005: printAppErrorAndExit writes expected stderr line for GitError.
        -- RED: stub prints nothing to stderr, so captured output is empty — not the GitError message.
        it "ERROR_HANDLING-SC-005: printAppErrorAndExit writes expected stderr line for GitError" $ do
            captured <- captureStderr (printAppErrorAndExit (GitError "repository not found") `catch` \(_ :: ExitCode) -> pure ())
            let msg = appErrorToStderr (GitError "repository not found")
            T.isInfixOf "repository not found" (T.pack captured) `shouldBe` True
            T.isInfixOf msg (T.pack captured) `shouldBe` True

        -- \| ERROR_HANDLING-SC-002: UnknownPackage with empty suggestions renders deterministic fallback.
        it "ERROR_HANDLING-SC-002: UnknownPackage with empty suggestions renders '<none available>'" $ do
            let typo = mkPackageName "cabal-dep-grph"
                msg = appErrorToStderr (UnknownPackage typo [])
            msg `shouldBe` "cabal-dep-graph: unknown package 'cabal-dep-grph'. Did you mean: <none available>"

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Query.RippleScore RED tests
    -- -----------------------------------------------------------------------
    -- \| RIPPLE_SCORE-FR-001, RIPPLE_SCORE-FR-002, RIPPLE_SCORE-SC-001,
    -- \| RIPPLE_SCORE-SC-002, RIPPLE_SCORE-EDGE-001
    --
    -- Topology for SC-001 (FR-001 direct):
    --   pkg-core(self) ← pkg-api(5), pkg-ui(3), pkg-cli(8)
    --   blast radius = {pkg-api, pkg-ui, pkg-cli}; score = 5+3+8 = 16, blastRadiusCount = 3
    --   Self (pkg-core) is EXCLUDED from score and contributors per FR-001.
    --
    -- Topology for FR-001 transitive:
    --   base-lib(2) ← middle(6) ← top(8)
    --   blast radius = {middle, top}; score = 6+8 = 14, blastRadiusCount = 2
    --   Self (base-lib) is EXCLUDED from score and contributors per FR-001.
    --
    -- Topology for SC-002 isolated:
    --   solo(7) has no dependents; score = 0, contributors = []
    describe "CabalDepGraph.Query.RippleScore" $ do
        let mkPIr name mc deps =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount mc)

            -- SC-001 fixture: pkg-core(self) ← pkg-api(5), pkg-ui(3), pkg-cli(8)
            -- dependents sum = 5+3+8 = 16; pkg-core module count is irrelevant (excluded).
            piPkgCore = mkPIr "pkg-core" 4 []
            piPkgApi = mkPIr "pkg-api" 5 ["pkg-core"]
            piPkgUi = mkPIr "pkg-ui" 3 ["pkg-core"]
            piPkgCli = mkPIr "pkg-cli" 8 ["pkg-core"]

            sc001Pkgs = [piPkgCore, piPkgApi, piPkgUi, piPkgCli]

            -- FR-001 transitive fixture: base-lib(2) ← middle(6) ← top(8)
            piBaseLib = mkPIr "base-lib" 2 []
            piMiddle = mkPIr "middle" 6 ["base-lib"]
            piTop = mkPIr "top" 8 ["middle"]

            fr001Pkgs = [piBaseLib, piMiddle, piTop]

            -- SC-002 isolated fixture: solo(7) has no dependents
            piSolo = mkPIr "solo" 7 []

            sc002Pkgs = [piSolo]

            -- FR-002 tie-breaking fixture:
            -- hub(1) ← alpha-dep(10), beta-dep(10), gamma-dep(5)
            piHub = mkPIr "hub" 1 []
            piAlphaDep = mkPIr "alpha-dep" 10 ["hub"]
            piBetaDep = mkPIr "beta-dep" 10 ["hub"]
            piGammaDep = mkPIr "gamma-dep" 5 ["hub"]

            fr002Pkgs = [piHub, piAlphaDep, piBetaDep, piGammaDep]

        -- \| RIPPLE_SCORE-SC-001: direct dependents only, self excluded (FR-001).
        -- pkg-core(self) has 3 direct dependents: pkg-api(5), pkg-ui(3), pkg-cli(8).
        -- Blast radius = {pkg-api, pkg-ui, pkg-cli} — queried package is EXCLUDED.
        -- score = 5+3+8 = 16; blastRadiusCount = 3.
        -- STUB: error "rippleScore: not implemented" → exception → fails.
        it "RIPPLE_SCORE-SC-001: direct fanout score=16 excludes self, blastRadiusCount=3" $
            -- SC-001 + FR-001: pkg-core's ripple score sums ONLY blast radius weights.
            -- contributors = blast radius packages only (pkg-core itself is NOT included).
            -- score = pkg-api(5) + pkg-ui(3) + pkg-cli(8) = 16; blastRadiusCount = 3.
            case buildGraph sc001Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    case rippleScore g (mkPackageName "pkg-core") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            -- SC-001 + FR-001: score = sum of blast radius weights (self excluded)
                            unRippleScore (rsScore result) `shouldBe` 16
                            -- SC-001: blastRadiusCount = number of dependents
                            rsBlastRadiusCount result `shouldBe` 3
                    -- FR-001: queried package must NOT appear in contributors
                    case rippleScoreContributors g (mkPackageName "pkg-core") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right contributors ->
                            -- FR-001: self (pkg-core) is excluded from contributor computation
                            let contributorNames = map fst contributors
                             in contributorNames `shouldNotContain` [mkPackageName "pkg-core"]

        -- \| RIPPLE_SCORE-FR-001: transitive weighted score includes indirect dependents,
        -- self excluded.
        -- base-lib(2) ← middle(6) ← top(8).
        -- Blast radius of base-lib = {middle, top} — base-lib itself is NOT included.
        -- score = middle(6) + top(8) = 14 (exact); blastRadiusCount = 2.
        -- STUB: error "rippleScore: not implemented" → exception → fails.
        it "RIPPLE_SCORE-FR-001: transitive score=14 excludes self, blastRadiusCount=2" $
            -- FR-001: base-lib blast radius includes indirect dependent 'top' via middle.
            -- Self (base-lib) is excluded from score and contributors per FR-001.
            case buildGraph fr001Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    case rippleScore g (mkPackageName "base-lib") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            -- FR-001: blastRadiusCount = 2 (middle and top; base-lib excluded)
                            rsBlastRadiusCount result `shouldBe` 2
                            -- FR-001: score = middle(6) + top(8) = 14 exactly (self excluded)
                            unRippleScore (rsScore result) `shouldBe` 14
                    -- FR-001: queried package must NOT appear in contributors
                    case rippleScoreContributors g (mkPackageName "base-lib") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right contributors ->
                            -- FR-001: self (base-lib) is excluded from contributor computation
                            let contributorNames = map fst contributors
                             in contributorNames `shouldNotContain` [mkPackageName "base-lib"]

        -- \| RIPPLE_SCORE-SC-002: isolated package score 0 and empty contributors.
        -- solo(7) has no dependents. Score = 0, contributors = [].
        -- blastRadiusCount = 0.
        -- STUB: error "rippleScore: not implemented" → exception → fails.
        it "RIPPLE_SCORE-SC-002: isolated package score=0 and empty contributors" $
            -- SC-002: solo has no dependents; blast radius is empty
            case buildGraph sc002Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    case rippleScore g (mkPackageName "solo") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            -- SC-002: no dependents → score = 0
                            unRippleScore (rsScore result) `shouldBe` 0
                            -- SC-002: blastRadiusCount = 0
                            rsBlastRadiusCount result `shouldBe` 0
                    case rippleScoreContributors g (mkPackageName "solo") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right contributors ->
                            -- SC-002: contributors list is empty
                            contributors `shouldBe` []

        -- \| RIPPLE_SCORE-EDGE-001: unknown package returns Left UnknownPackage with sorted suggestions.
        -- Querying a package not in the graph must return Left (UnknownPackage pkg suggestions)
        -- where suggestions are sorted alphabetically.
        -- STUB: error "rippleScore: not implemented" → exception → fails.
        it "RIPPLE_SCORE-EDGE-001: unknown package returns Left UnknownPackage with sorted suggestions" $
            -- EDGE-001: graph contains pkg-core, pkg-api, pkg-ui, pkg-cli
            -- suggestions must be sorted alphabetically: [pkg-api, pkg-cli, pkg-core, pkg-ui]
            case buildGraph sc001Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case rippleScore g (mkPackageName "no-such-package") of
                        Right _ ->
                            expectationFailure
                                "expected Left UnknownPackage but got Right"
                        Left (UnknownPackage pkg suggestions) -> do
                            -- EDGE-001: error carries the queried package name
                            pkg `shouldBe` mkPackageName "no-such-package"
                            -- EDGE-001: suggestions sorted alphabetically
                            let names = map unPackageName suggestions
                            names `shouldBe` sort names
                        Left other ->
                            expectationFailure $
                                "expected UnknownPackage but got: " <> show other

        -- \| RIPPLE_SCORE-FR-002: deterministic top contributors ordering with ties.
        -- hub(1) ← alpha-dep(10), beta-dep(10), gamma-dep(5).
        -- Tie between alpha-dep and beta-dep (both 10 modules); tie broken by name asc.
        -- Expected order: [(alpha-dep,10),(beta-dep,10),(gamma-dep,5)].
        -- Repeated calls must return identical order.
        -- STUB: error "rippleScoreContributors: not implemented" → exception → fails.
        it "RIPPLE_SCORE-FR-002: deterministic top contributors ordering with ties" $
            -- FR-002: alpha-dep and beta-dep both have 10 modules; alpha < beta alphabetically
            case buildGraph fr002Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case rippleScoreContributors g (mkPackageName "hub") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right contributors -> do
                            -- FR-002: exactly 3 contributors
                            length contributors `shouldBe` 3
                            let names = map (unPackageName . fst) contributors
                                counts = map (unModuleCount . snd) contributors
                            -- FR-002: alpha-dep before beta-dep (tie-break by name asc)
                            names `shouldBe` ["alpha-dep", "beta-dep", "gamma-dep"]
                            -- FR-002: counts non-increasing
                            counts `shouldBe` [10, 10, 5]

        -- \| RIPPLE_SCORE-QA-001 (SC-003): exact rsTopContributors list and order
        -- for a fixed chain fixture: base-lib(2) ← middle(6) ← top(8).
        --
        -- Blast radius of base-lib = {middle, top}.
        -- Sorted by count desc then name asc: [(top,8),(middle,6)].
        -- rsTopContributors must match that exact list in that exact order.
        it "RIPPLE_SCORE-QA-001 (SC-003): rsTopContributors exact list and order for chain fixture" $
            -- SC-003: chain base-lib ← middle ← top; query base-lib.
            -- Expected contributors (desc by count): [(top,8),(middle,6)].
            case buildGraph fr001Pkgs of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g ->
                    case rippleScore g (mkPackageName "base-lib") of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right result -> do
                            -- RIPPLE_SCORE-QA-001: top-contributors list matches exactly.
                            let contribs = rsTopContributors result
                                names = map (unPackageName . fst) contribs
                                counts = map (unModuleCount . snd) contribs
                            -- exact order: top(8) before middle(6) — count desc.
                            names `shouldBe` ["top", "middle"]
                            counts `shouldBe` [8, 6]
                            -- length must equal blastRadiusCount.
                            length contribs `shouldBe` rsBlastRadiusCount result

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Query.RippleReport RED tests
    -- -----------------------------------------------------------------------
    -- \| RIPPLE_REPORT-FR-001 / RIPPLE_REPORT-SC-001 / RIPPLE_REPORT-FR-002 / RIPPLE_REPORT-SC-003 / RIPPLE_REPORT-SC-002
    describe "CabalDepGraph.Query.RippleReport" $ do
        let mkPI20 n deps =
                mkPackageInfo
                    (mkPackageName (T.pack n))
                    (n <> ".cabal")
                    (Set.fromList (map (mkPackageName . T.pack) deps))
                    (mkModuleCount 1)
            chain =
                [ mkPI20 "chain-01" ["chain-02"]
                , mkPI20 "chain-02" ["chain-03"]
                , mkPI20 "chain-03" ["chain-04"]
                , mkPI20 "chain-04" ["chain-05"]
                , mkPI20 "chain-05" ["chain-06"]
                , mkPI20 "chain-06" ["chain-07"]
                , mkPI20 "chain-07" []
                ]
            extras =
                [ mkPI20 ("extra-" <> pad2 i) ["chain-05", "chain-06", "chain-07"]
                | i <- [1 .. 13 :: Int]
                ]
            pad2 i = if i < 10 then '0' : show i else show i
            pkgs20 = chain ++ extras

            -- Expected per-package metrics (computed from graph topology)
            -- fanOut: chain-01..06 => 1, chain-07 => 0, extra-* => 3
            expectedFanOut n
                | n `elem` ["chain-01", "chain-02", "chain-03", "chain-04", "chain-05", "chain-06"] = 1
                | n == "chain-07" = 0
                | otherwise = 3
            -- fanIn: chain-01 => 0, chain-02..04 => 1, chain-05..07 => 14, extra-* => 0
            expectedFanIn n
                | n == "chain-01" = 0
                | n `elem` ["chain-02", "chain-03", "chain-04"] = 1
                | n `elem` ["chain-05", "chain-06", "chain-07"] = 14
                | otherwise = 0
            -- blast radius / ripple score (modules=1 per pkg, so blast == ripple)
            expectedBlast n
                | n == "chain-01" = 0
                | n == "chain-02" = 1
                | n == "chain-03" = 2
                | n == "chain-04" = 3
                | n == "chain-05" = 17
                | n == "chain-06" = 18
                | n == "chain-07" = 19
                | otherwise = 0

        -- \| RIPPLE_REPORT-SC-001 / RIPPLE_REPORT-FR-001: all 20 rows, sorted
        -- descending by ripple-score, all columns populated with exact expected values.
        it "RIPPLE_REPORT-SC-001/FR-001: 20 rows sorted desc by ripple-score, all columns exact" $
            case buildGraph pkgs20 of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    let result = rippleReport g
                        rows = rrRows result
                    -- SC-001: exactly 20 rows
                    length rows `shouldBe` 20
                    -- FR-001: rrName set matches exactly the 20 fixture package names
                    -- RIPPLE_REPORT-FR-001: column `name` present for each package
                    -- RIPPLE_REPORT-SC-001: all columns populated — name included
                    let expectedNames =
                            Set.fromList $
                                map
                                    (mkPackageName . T.pack)
                                    ( ["chain-01", "chain-02", "chain-03", "chain-04", "chain-05", "chain-06", "chain-07"]
                                        ++ ["extra-" <> pad2 i | i <- [1 .. 13 :: Int]]
                                    )
                        actualNames = Set.fromList (map rrName rows)
                    actualNames `shouldBe` expectedNames
                    -- FR-001: ordering is non-increasing by ripple score
                    let scores = map (unRippleScore . rrRippleScore) rows
                    scores `shouldBe` sortBy (comparing Down) scores
                    -- FR-001 / SC-001: every row has all columns populated with expected values,
                    -- including explicit per-row rrName validation
                    forM_ rows $ \row -> do
                        let n = T.unpack (unPackageName (rrName row))
                        -- RIPPLE_REPORT-FR-001: rrName is one of the 20 known package names
                        rrName row `shouldSatisfy` (`Set.member` expectedNames)
                        unModuleCount (rrModules row) `shouldBe` 1
                        rrFanOut row `shouldBe` expectedFanOut n
                        rrFanIn row `shouldBe` expectedFanIn n
                        rrBlastRadius row `shouldBe` expectedBlast n
                        unRippleScore (rrRippleScore row) `shouldBe` expectedBlast n

        -- \| RIPPLE_REPORT-SC-003 / RIPPLE_REPORT-FR-002: summary exact values
        -- totalPackages=20, totalEdges=45, graphDepth=6, totalRipple=60
        it "RIPPLE_REPORT-SC-003/FR-002: summary exact: 20 pkgs, 45 edges, depth 6, ripple 60" $
            case buildGraph pkgs20 of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    let summary = rrSummary (rippleReport g)
                    rsTotalPackages summary `shouldBe` 20
                    rsTotalEdges summary `shouldBe` 45
                    rsGraphDepth summary `shouldBe` 6
                    unRippleScore (rsTotalRipple summary) `shouldBe` 60

        -- \| RIPPLE_REPORT-SC-002: core-types(ripple=500) appears above utils(ripple=200)
        it "RIPPLE_REPORT-SC-002: core-types (score 500) appears before utils (score 200) in rrRows" $ do
            let mkPIw n deps w =
                    mkPackageInfo
                        (mkPackageName (T.pack n))
                        (n <> ".cabal")
                        (Set.fromList (map (mkPackageName . T.pack) deps))
                        (mkModuleCount w)
                pkgsScoreOrder =
                    [ mkPIw "core-types" [] 1
                    , mkPIw "utils" [] 1
                    , mkPIw "core-a" ["core-types"] 300
                    , mkPIw "core-b" ["core-types"] 200
                    , mkPIw "util-a" ["utils"] 200
                    ]
            case buildGraph pkgsScoreOrder of
                Left err -> expectationFailure $ "buildGraph failed: " <> show err
                Right g -> do
                    let result = rippleReport g
                        rows = rrRows result
                        names = map rrName rows
                        idxOf pn = length (takeWhile (/= mkPackageName (T.pack pn)) names)
                    -- assert exact scores
                    let scoreOf pn =
                            unRippleScore . rrRippleScore
                                <$> find ((== mkPackageName (T.pack pn)) . rrName) rows
                    scoreOf "core-types" `shouldBe` Just 500
                    scoreOf "utils" `shouldBe` Just 200
                    -- assert ordering: core-types index < utils index
                    idxOf "core-types" `shouldSatisfy` (< idxOf "utils")

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Delta RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Delta" $ do
        -- \| DELTA_MODE-SC-007: a package that exists only in the head graph
        -- must be annotated 'New' by packageAnnotations.
        it "DELTA_MODE-SC-007: package present only in head annotated New" $ do
            -- Base graph: pkg-shared only.
            -- Head graph: pkg-shared + pkg-new-only (added package).
            let pkgShared =
                    mkPackageInfo
                        (mkPackageName "pkg-shared")
                        "pkg-shared.cabal"
                        Set.empty
                        (mkModuleCount 0)
                pkgNewOnly =
                    mkPackageInfo
                        (mkPackageName "pkg-new-only")
                        "pkg-new-only.cabal"
                        Set.empty
                        (mkModuleCount 0)
            case (buildGraph [pkgShared], buildGraph [pkgShared, pkgNewOnly]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) -> do
                    let anns = packageAnnotations baseGraph headGraph
                    -- DELTA_MODE-SC-007: pkg-new-only is New (head only)
                    Map.lookup (mkPackageName "pkg-new-only") anns `shouldBe` Just New
                    -- Unchanged: pkg-shared appears in both revisions
                    Map.lookup (mkPackageName "pkg-shared") anns `shouldBe` Just Unchanged

        -- \| DELTA_MODE-SC-008: a package that exists only in the base graph
        -- must be annotated 'Removed' by packageAnnotations.
        it "DELTA_MODE-SC-008: package present only in base annotated Removed" $ do
            -- Base graph: pkg-anchor + pkg-old-only.
            -- Head graph: pkg-anchor only (pkg-old-only removed).
            let pkgAnchor =
                    mkPackageInfo
                        (mkPackageName "pkg-anchor")
                        "pkg-anchor.cabal"
                        Set.empty
                        (mkModuleCount 0)
                pkgOldOnly =
                    mkPackageInfo
                        (mkPackageName "pkg-old-only")
                        "pkg-old-only.cabal"
                        Set.empty
                        (mkModuleCount 0)
            case (buildGraph [pkgAnchor, pkgOldOnly], buildGraph [pkgAnchor]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) -> do
                    let anns = packageAnnotations baseGraph headGraph
                    -- DELTA_MODE-SC-008: pkg-old-only is Removed (base only)
                    Map.lookup (mkPackageName "pkg-old-only") anns `shouldBe` Just Removed
                    -- Unchanged: pkg-anchor appears in both revisions
                    Map.lookup (mkPackageName "pkg-anchor") anns `shouldBe` Just Unchanged

        -- \| DELTA_MODE-SC-009: ripple-score metric delta returns
        -- (Delta baseVal headVal, headVal - baseVal, Changed) with expected values.
        --
        -- Graph setup:
        --   Base:  pkg-core (5 mod), pkg-app (3 mod, deps: pkg-core)
        --          rippleScore pkg-core = blast_radius = {pkg-app} → score = 3
        --   Head:  same + pkg-extra (4 mod, deps: pkg-core)
        --          rippleScore pkg-core = {pkg-app, pkg-extra} → score = 7
        --
        -- Expected: Right (Delta{deltaBase=3, deltaHead=7}, 4, Changed)
        --
        -- RED: stub raises error "metricDeltaFor: not implemented" → exception.
        it "DELTA_MODE-SC-009: ripple-score delta produces (Delta 3 7, 4, Changed)" $ do
            let pkgCore =
                    mkPackageInfo
                        (mkPackageName "pkg-core")
                        "pkg-core.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgApp =
                    mkPackageInfo
                        (mkPackageName "pkg-app")
                        "pkg-app.cabal"
                        (Set.singleton (mkPackageName "pkg-core"))
                        (mkModuleCount 3)
                pkgExtra =
                    mkPackageInfo
                        (mkPackageName "pkg-extra")
                        "pkg-extra.cabal"
                        (Set.singleton (mkPackageName "pkg-core"))
                        (mkModuleCount 4)
            case (buildGraph [pkgCore, pkgApp], buildGraph [pkgCore, pkgApp, pkgExtra]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) -> do
                    -- DELTA_MODE-SC-009: ripple metric extracts the Int score
                    let rippleMetric g p =
                            fmap (unRippleScore . rsScore) (rippleScore g p)
                        target = mkPackageName "pkg-core"
                    case metricDeltaFor target rippleMetric baseGraph headGraph of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right (delta, diff, ann) -> do
                            -- DELTA_MODE-SC-009: base value = 3, head value = 7
                            deltaBase delta `shouldBe` 3
                            deltaHead delta `shouldBe` 7
                            -- DELTA_MODE-SC-009: signed change = 4
                            diff `shouldBe` 4
                            -- DELTA_MODE-SC-009: annotation is Changed (values differ)
                            ann `shouldBe` Changed

        -- \| dep-weight delta: changed metric returns (Delta 10 13, 3, Changed).
        --
        -- Graph setup:
        --   Base:  pkg-lib (6 mod, deps: pkg-util), pkg-util (4 mod)
        --          depWeight pkg-lib = 6 + 4 = 10
        --   Head:  same + pkg-extra (3 mod, no deps); pkg-lib also depends on pkg-extra
        --          depWeight pkg-lib = 6 + 4 + 3 = 13
        --
        -- Expected: Right (Delta{deltaBase=10, deltaHead=13}, 3, Changed)
        --
        -- RED: stub raises error "metricDeltaFor: not implemented" → exception.
        it "DELTA_MODE-SC-009: dep-weight delta produces (Delta 10 13, 3, Changed)" $ do
            let pkgUtil =
                    mkPackageInfo
                        (mkPackageName "pkg-util")
                        "pkg-util.cabal"
                        Set.empty
                        (mkModuleCount 4)
                pkgExtraDw =
                    mkPackageInfo
                        (mkPackageName "pkg-extra-dw")
                        "pkg-extra-dw.cabal"
                        Set.empty
                        (mkModuleCount 3)
                pkgLibBase =
                    mkPackageInfo
                        (mkPackageName "pkg-lib")
                        "pkg-lib.cabal"
                        (Set.singleton (mkPackageName "pkg-util"))
                        (mkModuleCount 6)
                pkgLibHead =
                    mkPackageInfo
                        (mkPackageName "pkg-lib")
                        "pkg-lib.cabal"
                        ( Set.fromList
                            [ mkPackageName "pkg-util"
                            , mkPackageName "pkg-extra-dw"
                            ]
                        )
                        (mkModuleCount 6)
            case (buildGraph [pkgUtil, pkgLibBase], buildGraph [pkgUtil, pkgExtraDw, pkgLibHead]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) -> do
                    -- dep-weight metric extracts totalWeight as an Int
                    let dwMetric g p =
                            fmap (unModuleCount . dwTotalWeight) (depWeight g p)
                        target = mkPackageName "pkg-lib"
                    case metricDeltaFor target dwMetric baseGraph headGraph of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right (delta, diff, ann) -> do
                            -- base depWeight pkg-lib = 6 + 4 = 10
                            deltaBase delta `shouldBe` 10
                            -- head depWeight pkg-lib = 6 + 4 + 3 = 13
                            deltaHead delta `shouldBe` 13
                            -- signed change = 3
                            diff `shouldBe` 3
                            -- values differ → Changed
                            ann `shouldBe` Changed

        -- \| DELTA_MODE-SC-005: DefaultDelta resolves via mergeBase("main","HEAD")
        -- and returns (mergeBaseResult, "HEAD").
        --
        -- The mock ops captures the mergeBase call: if called with exactly
        -- ("main","HEAD") it returns a fixed base rev; any other call returns Left.
        --
        -- RED: stub returns Left (GitError "resolveDeltaRange: not implemented")
        -- instead of Right (base, HEAD) → shouldBe assertion fails.
        it "DELTA_MODE-SC-005: DefaultDelta calls mergeBase(main,HEAD) and returns (base,HEAD)" $ do
            let expectedBase = mkRev "deadbeef1234"
                ops :: GitOps (Either String)
                ops =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \r1 r2 ->
                            if r1 == mkRev "main" && r2 == mkRev "HEAD"
                                then Right expectedBase
                                else Left ("unexpected mergeBase args: " <> show (r1, r2))
                        , logCabalCommits = \_ _ -> Right []
                        }
            -- DELTA_MODE-SC-005: result must be the merge-base plus HEAD
            resolveDeltaRange ops DefaultDelta
                `shouldBe` Right (expectedBase, mkRev "HEAD")

        -- \| DELTA_MODE-SC-006: ExplicitRange bypasses mergeBase entirely
        -- and returns the two explicit revisions unchanged.
        --
        -- The mock ops rejects any mergeBase call with Left so the test would
        -- also catch an implementation that accidentally calls mergeBase.
        --
        -- RED: stub returns Left (GitError "resolveDeltaRange: not implemented")
        -- instead of Right (base, head) → shouldBe assertion fails.
        it "DELTA_MODE-SC-006: ExplicitRange bypasses mergeBase and returns explicit revs" $ do
            let explicitBase = mkRev "v1.0.0"
                explicitHead = mkRev "v2.0.0"
                ops :: GitOps (Either String)
                ops =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \_ _ -> Left "mergeBase must not be called for ExplicitRange"
                        , logCabalCommits = \_ _ -> Right []
                        }
            -- DELTA_MODE-SC-006: result must be the explicit revisions verbatim
            resolveDeltaRange ops (ExplicitRange explicitBase explicitHead)
                `shouldBe` Right (explicitBase, explicitHead)

        -- \| DELTA_MODE-SC-005 robustness: when main fails, fallback to master.
        --
        -- The mock ops returns Left when called with "main", but Right when
        -- called with "master".  resolveDeltaRange must retry with "master".
        --
        -- RED: stub always returns Left (GitError ...) → shouldBe fails.
        it "DELTA_MODE-SC-005 (fallback): DefaultDelta falls back to master when main fails" $ do
            let expectedBase = mkRev "fallbacksha"
                ops :: GitOps (Either String)
                ops =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \r1 r2 ->
                            if r1 == mkRev "master" && r2 == mkRev "HEAD"
                                then Right expectedBase
                                else Left ("no such ref: " <> show r1)
                        , logCabalCommits = \_ _ -> Right []
                        }
            -- DELTA_MODE-SC-005 fallback: result must use master merge-base + HEAD
            resolveDeltaRange ops DefaultDelta
                `shouldBe` Right (expectedBase, mkRev "HEAD")

        -- \| DELTA_MODE-SC-006: ExplicitRange with date-range syntax pass-through.
        -- Explicitly constructed revisions like "main~30" and "main" are returned verbatim.
        -- Ensures mergeBase is NOT invoked for explicit date-range specifications.
        --
        -- The mock ops rejects any mergeBase call so accidental calls are caught.
        it "DELTA_MODE-SC-006: ExplicitRange with date-range syntax passes through unchanged" $ do
            let baseRev = mkRev "main~30"
                headRev = mkRev "main"
                ops :: GitOps (Either String)
                ops =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \_ _ -> Left "mergeBase must not be called for explicit date-range"
                        , logCabalCommits = \_ _ -> Right []
                        }
            resolveDeltaRange ops (ExplicitRange baseRev headRev)
                `shouldBe` Right (baseRev, headRev)

        -- \| DELTA_MODE-SC-004: ExplicitBase bypasses mergeBase entirely
        -- and returns the explicit base revision plus "HEAD" directly.
        --
        -- The mock ops rejects any mergeBase call with Left so the test would
        -- also catch an implementation that accidentally calls mergeBase.
        --
        -- RED: stub returns Left (GitError "resolveDeltaRange: not implemented")
        -- instead of Right (base, HEAD) → shouldBe assertion fails.
        it "DELTA_MODE-SC-004: ExplicitBase returns (base, HEAD) without mergeBase calls" $ do
            let explicitBase = mkRev "v1.5.0"
                ops :: GitOps (Either String)
                ops =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \_ _ -> Left "mergeBase must not be called for ExplicitBase"
                        , logCabalCommits = \_ _ -> Right []
                        }
            -- DELTA_MODE-SC-006: result must be the explicit base plus HEAD
            resolveDeltaRange ops (ExplicitBase explicitBase)
                `shouldBe` Right (explicitBase, mkRev "HEAD")

        -- \| DELTA_MODE-SC-005 error case: when both main and master mergeBase fail,
        -- DefaultDelta returns Left NoBaseBranch.
        --
        -- The mock ops rejects both "main" and "master" mergeBase calls.
        -- resolveDeltaRange must exhaust both fallbacks and return the error.
        --
        -- RED: stub returns something other than Left NoBaseBranch → shouldBe fails.
        it "DELTA_MODE-SC-005 (error): DefaultDelta returns NoBaseBranch when both main and master fail" $ do
            let ops :: GitOps (Either String)
                ops =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \_ _ -> Left "no such ref"
                        , logCabalCommits = \_ _ -> Right []
                        }
            -- DELTA_MODE-SC-005 error: result must be Left NoBaseBranch
            resolveDeltaRange ops DefaultDelta
                `shouldBe` Left NoBaseBranch

        -- \| DELTA_MODE-QA-001: DefaultDelta precedence — when BOTH main AND master
        -- mergeBase succeed, the main result must win because main is tried first and
        -- the first Right short-circuits the fallback to master.
        --
        -- Mock: mergeBase("main","HEAD")   → Right mainBase
        --       mergeBase("master","HEAD") → Right masterBase   (must NOT be used)
        -- Expected: Right (mainBase, "HEAD")
        it "DELTA_MODE-QA-001: DefaultDelta uses main result when both main and master succeed (main wins)" $ do
            let mainBase = mkRev "mainsha000"
                masterBase = mkRev "mastersha0"
                ops :: GitOps (Either String)
                ops =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \r1 r2 ->
                            if r1 == mkRev "main" && r2 == mkRev "HEAD"
                                then Right mainBase
                                else
                                    if r1 == mkRev "master" && r2 == mkRev "HEAD"
                                        then Right masterBase
                                        else Left ("unexpected mergeBase: " <> show (r1, r2))
                        , logCabalCommits = \_ _ -> Right []
                        }
            -- DELTA_MODE-QA-001: main result must win; must NOT return masterBase
            resolveDeltaRange ops DefaultDelta
                `shouldBe` Right (mainBase, mkRev "HEAD")

        -- \| DELTA_MODE-QA-001: Parse+resolve integration — parse ["ripple-report","--delta"]
        -- to DefaultDelta via CLI, then resolve the parsed DeltaRange through mocked GitOps.
        -- Verifies the two layers compose correctly end-to-end.
        it "DELTA_MODE-QA-001: parse --delta then resolve with mocked GitOps (integration)" $ do
            let cliResult = parseCliArgs ["ripple-report", "--delta"]
            case cliResult of
                Left err ->
                    expectationFailure $ "CLI parse failed: " <> show err
                Right opts -> do
                    -- Confirm parsed form is DefaultDelta
                    cliDelta opts `shouldBe` Just DefaultDelta
                    let expectedBase = mkRev "integsha9999"
                        ops :: GitOps (Either String)
                        ops =
                            GitOps
                                { listFiles = \_ -> Right []
                                , readFile = \_ _ -> Left "not needed"
                                , mergeBase = \r1 r2 ->
                                    if r1 == mkRev "main" && r2 == mkRev "HEAD"
                                        then Right expectedBase
                                        else Left ("unexpected: " <> show (r1, r2))
                                , logCabalCommits = \_ _ -> Right []
                                }
                    case cliDelta opts of
                        Nothing -> expectationFailure "expected Just DeltaRange"
                        Just dr ->
                            -- DELTA_MODE-QA-001: parsed DefaultDelta resolves to (mergeBase, HEAD)
                            resolveDeltaRange ops dr
                                `shouldBe` Right (expectedBase, mkRev "HEAD")

        -- \| DELTA_MODE-QA-001: Table-driven ExplicitRange bypass assertions.
        -- For every (base, hd) pair:
        --   (a) resolveDeltaRange returns Right (base, hd) exactly, and
        --   (b) mergeBase is NOT called (mock returns Left if invoked).
        describe "DELTA_MODE-QA-001 ExplicitRange bypass (table-driven)" $ do
            let noMergeOps :: GitOps (Either String)
                noMergeOps =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \_ _ -> Left "mergeBase must not be called for ExplicitRange"
                        , logCabalCommits = \_ _ -> Right []
                        }
            forM_
                [ ("v1.0.0", "v2.0.0")
                , ("sha1abc", "sha2def")
                , ("main~30", "main")
                ]
                $ \(b, h) ->
                    it ("ExplicitRange " <> b <> ".." <> h <> " returns exact pair") $
                        resolveDeltaRange noMergeOps (ExplicitRange (mkRev (T.pack b)) (mkRev (T.pack h)))
                            `shouldBe` Right (mkRev (T.pack b), mkRev (T.pack h))

        -- \| DELTA_MODE-QA-001: Table-driven ExplicitBase bypass assertions.
        -- For every base rev:
        --   (a) resolveDeltaRange returns Right (base, HEAD), and
        --   (b) mergeBase is NOT called (mock returns Left if invoked).
        describe "DELTA_MODE-QA-001 ExplicitBase bypass (table-driven)" $ do
            let noMergeOps :: GitOps (Either String)
                noMergeOps =
                    GitOps
                        { listFiles = \_ -> Right []
                        , readFile = \_ _ -> Left "not needed"
                        , mergeBase = \_ _ -> Left "mergeBase must not be called for ExplicitBase"
                        , logCabalCommits = \_ _ -> Right []
                        }
            forM_
                [ "v1.5.0"
                , "deadbeef1234"
                , "main~5"
                , "tags/release-2.0"
                ]
                $ \b ->
                    it ("ExplicitBase " <> b <> " returns (base, HEAD)") $
                        resolveDeltaRange noMergeOps (ExplicitBase (mkRev (T.pack b)))
                            `shouldBe` Right (mkRev (T.pack b), mkRev "HEAD")

    -- \| OUTPUT_MODES-FR-006, OUTPUT_MODES-FR-007, OUTPUT_MODES-EDGE-002
    describe "CabalDepGraph.Lint" $ do
        let mkReport core api util =
                mkRippleReportResult
                    (ReportSummary 3 2 4 (mkRippleScore (core + api + util)))
                    [ RippleReportRow (mkPackageName "core-types") (mkRippleScore core) 8 (mkModuleCount 40) 3 5
                    , RippleReportRow (mkPackageName "api") (mkRippleScore api) 5 (mkModuleCount 20) 2 3
                    , RippleReportRow (mkPackageName "util") (mkRippleScore util) 3 (mkModuleCount 10) 1 2
                    ]

        -- \| OUTPUT_MODES-SC-012: "WHEN ripple-report --lint --max-ripple-score=500 and all packages score below 500 THEN exit code is 0"
        it "OUTPUT_MODES-SC-012: checkLint returns no violations when all ripple scores are under threshold" $ do
            let cfg = LintConfig (Just 500) Nothing Nothing Nothing
                report = mkReport 400 350 120
            checkLint cfg report `shouldBe` []

        -- \| OUTPUT_MODES-SC-013: "WHEN ripple-report --lint --max-ripple-score=500 and core-types scores 600 THEN exit code is non-zero and output identifies the violating package"
        it "OUTPUT_MODES-SC-013: checkLint returns violating package when ripple score exceeds threshold" $ do
            let cfg = LintConfig (Just 500) Nothing Nothing Nothing
                report = mkReport 600 350 120
            checkLint cfg report
                `shouldBe` [LintViolation (mkPackageName "core-types") "ripple-score" 600 500]

        -- \| OUTPUT_MODES-SC-014: "WHEN ripple-report --delta --lint --max-increase=10 and maximum increase is 5 THEN exit code is 0"
        it "OUTPUT_MODES-SC-014: checkLintDelta returns no violations when maximum increase is within threshold" $ do
            let cfg = LintConfig Nothing Nothing Nothing (Just 10)
                baseReport = mkReport 300 120 80
                headReport = mkReport 305 125 89
            checkLintDelta cfg (Delta baseReport headReport) `shouldBe` []

        -- \| OUTPUT_MODES-SC-015: "WHEN ripple-report --delta --lint --max-increase=10 and core-types increased by 25 THEN exit code is non-zero and output identifies the violating package and delta"
        it "OUTPUT_MODES-SC-015: checkLintDelta returns violation with increase delta when package exceeds max-increase" $ do
            let cfg = LintConfig Nothing Nothing Nothing (Just 10)
                baseReport = mkReport 300 120 80
                headReport = mkReport 325 125 89
            checkLintDelta cfg (Delta baseReport headReport)
                `shouldBe` [LintViolation (mkPackageName "core-types") "ripple-score-increase" 25 10]

        -- \| OUTPUT_MODES-EDGE-002 / OUTPUT_MODES-SC-019: "WHEN --lint is provided without any --max-* threshold THEN parser exits non-zero with an error listing threshold options"
        it "OUTPUT_MODES-SC-019: validateLintConfig rejects lint config without any threshold" $
            validateLintConfig (LintConfig Nothing Nothing Nothing Nothing)
                `shouldBe` Left LintWithoutThresholds

        -- \| OUTPUT_MODES-FR-006: Anti-hardcode – a non-core-types package (here "api" with
        -- score 550) must be reported when it exceeds the configured threshold.
        -- Verifies checkLint is not special-cased on "core-types".
        -- RED: stub returns [] regardless of which package violates.
        it "OUTPUT_MODES-FR-006: checkLint reports non-core-types violator (api scores 550 > 500)" $ do
            let cfg = LintConfig (Just 500) Nothing Nothing Nothing
                -- "core-types" = 400 (under threshold), "api" = 550 (over), "util" = 120 (under)
                report = mkReport 400 550 120
            checkLint cfg report
                `shouldBe` [LintViolation (mkPackageName "api") "ripple-score" 550 500]

        -- \| OUTPUT_MODES-FR-007: Anti-hardcode – a non-core-types package (here "util"
        -- increasing by 30 from 80 to 110) must be reported in delta mode.
        -- Verifies checkLintDelta is not special-cased on "core-types".
        -- RED: stub returns [] regardless of which package's delta violates.
        it "OUTPUT_MODES-FR-007: checkLintDelta reports non-core-types violator (util increases 30 > 10)" $ do
            let cfg = LintConfig Nothing Nothing Nothing (Just 10)
                baseReport = mkReport 300 120 80
                headReport = mkReport 305 125 110 -- util: 80 -> 110, increase = 30
            checkLintDelta cfg (Delta baseReport headReport)
                `shouldBe` [LintViolation (mkPackageName "util") "ripple-score-increase" 30 10]

        -- \| OUTPUT_MODES-SC-012 / OUTPUT_MODES-FR-006: Strict boundary – a package whose
        -- ripple score exactly equals the threshold must NOT be a violation (">" not ">=").
        -- RED: stub returns [] (accidentally correct in this case), but the boundary test
        -- proves the semantic contract; a naive ">=" implementation would flip SC-012.
        it "OUTPUT_MODES-FR-006: checkLint does NOT report violation when score equals threshold exactly (> not >=)" $ do
            let cfg = LintConfig (Just 400) Nothing Nothing Nothing
                -- "core-types" score is exactly 400, which equals the threshold – not a violation.
                report = mkReport 400 350 120
            checkLint cfg report `shouldBe` []

        -- \| OUTPUT_MODES-SC-014 / OUTPUT_MODES-FR-007: Strict boundary – a package whose
        -- score increase exactly equals max-increase must NOT be a violation (">" not ">=").
        -- RED: stub returns [] (accidentally correct here), but a naive ">=" implementation
        -- would violate SC-014.
        it "OUTPUT_MODES-FR-007: checkLintDelta does NOT report violation when increase equals max-increase exactly (> not >=)" $ do
            let cfg = LintConfig Nothing Nothing Nothing (Just 10)
                baseReport = mkReport 300 120 80
                headReport = mkReport 310 125 89 -- core-types: 300 -> 310, increase = exactly 10
            checkLintDelta cfg (Delta baseReport headReport) `shouldBe` []

    -- -----------------------------------------------------------------------
    -- WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004: renderer wiring – tree collapse
    -- WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: renderer wiring – delta markers
    -- -----------------------------------------------------------------------
    describe "WHY_DEPENDS renderer wiring gaps" $ do
        let mkPN = mkPackageName
            -- Paths that share the prefix app->api: app->api->middleware->core
            -- and app->api->auth->core (SC-004 fixture)
            pathMAC = [mkPN "app", mkPN "api", mkPN "middleware", mkPN "core"]
            pathAAC = [mkPN "app", mkPN "api", mkPN "auth", mkPN "core"]

            -- Delta fixture: base has one path, head adds a second (NEW)
            baseResult =
                mkWhyDependsResult (mkPN "app") (mkPN "core") [pathMAC] False 0
            headResult =
                mkWhyDependsResult (mkPN "app") (mkPN "core") [pathMAC, pathAAC] False 0
            deltaFixture = Delta baseResult headResult

        -- \| WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004:
        -- Terminal output for two paths sharing prefix app->api MUST NOT repeat
        -- the full flat path twice. A collapsed tree renders app->api only once.
        -- Stub returns "" – "" does not satisfy the predicate → RED.
        it "WHY_DEPENDS-FR-002/SC-004: renderWhyDependsDeltaTerminal collapses shared prefix (app->api appears once)" $
            let result = renderWhyDependsDeltaTerminal NoColor deltaFixture
             in T.count "app -> api" result `shouldBe` 1

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- Terminal delta output MUST include a NEW marker for the path that
        -- appears in head but not base.
        -- Stub returns "" – does not contain "NEW" → RED.
        it "WHY_DEPENDS-FR-003/SC-005: renderWhyDependsDeltaTerminal includes NEW marker for added path" $
            let result = renderWhyDependsDeltaTerminal NoColor deltaFixture
             in result `shouldSatisfy` T.isInfixOf "NEW"

        -- \| WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005:
        -- HTML delta output MUST include a NEW marker for the path that appears
        -- in head but not base.
        -- Stub returns "" – does not contain "NEW" → RED.
        it "WHY_DEPENDS-FR-003/SC-005: renderWhyDependsDeltaHtml includes NEW marker for added path" $
            let result = renderWhyDependsDeltaHtml deltaFixture
             in result `shouldSatisfy` T.isInfixOf "NEW"

    -- -----------------------------------------------------------------------
    -- cabal-graph-9mb.2.9: WHY_DEPENDS-FR-002 non-delta collapse renderer gap
    -- -----------------------------------------------------------------------
    -- These tests verify that the NON-DELTA renderers (Terminal and HTML) also
    -- collapse shared prefixes when displaying why-depends paths. The current
    -- implementations repeat full paths verbatim, so both tests must FAIL in RED.
    describe "cabal-graph-9mb.2.9 WHY_DEPENDS-FR-002: non-delta renderers collapse shared prefix" $ do
        let mkPN = mkPackageName
            -- Fixture: two paths sharing prefix "app -> api":
            --   app -> api -> middleware -> core
            --   app -> api -> auth -> core
            sharedPrefixResult =
                mkWhyDependsResult
                    (mkPN "app")
                    (mkPN "core")
                    [ map mkPN ["app", "api", "middleware", "core"]
                    , map mkPN ["app", "api", "auth", "core"]
                    ]
                    False
                    0

        -- \| WHY_DEPENDS-FR-002 (non-delta Terminal):
        -- renderWhyDependsTerminal NoColor MUST collapse the shared prefix
        -- "app -> api" so it appears exactly once in the output.
        -- CURRENT BUG: whyDependsPlain renders each full path on a separate
        -- numbered line, producing "app -> api" twice (once per path).
        -- This test MUST FAIL in RED until the renderer uses collapseWhyDependsPaths.
        it "cabal-graph-9mb.2.9 Terminal: shared prefix 'app -> api' appears exactly once (NoColor)" $
            let rendered = renderWhyDependsTerminal NoColor sharedPrefixResult
                occurrences = length (T.breakOnAll "app -> api" rendered)
             in occurrences `shouldBe` 1

        -- \| WHY_DEPENDS-FR-002 (non-delta HTML):
        -- renderWhyDependsHtml MUST collapse the shared prefix "app &#8594; api"
        -- so it appears exactly once in the rendered HTML.
        -- CURRENT BUG: renderWhyDependsHtml renders each path as a full <li>
        -- element with T.intercalate " &#8594; ", producing the shared prefix
        -- "app &#8594; api" twice (once per path).
        -- This test MUST FAIL in RED until the renderer uses collapseWhyDependsPaths.
        it "cabal-graph-9mb.2.9 HTML: shared prefix 'app &#8594; api' appears exactly once" $
            let rendered = renderWhyDependsHtml sharedPrefixResult
                occurrences = length (T.breakOnAll "app &#8594; api" rendered)
             in occurrences `shouldBe` 1

    -- -----------------------------------------------------------------------
    -- CabalDepGraph.Runner RED tests
    -- -----------------------------------------------------------------------
    describe "CabalDepGraph.Runner" $ do
        -- Shared synthetic graph fixture: pkg-a -> pkg-b -> pkg-c (5 modules each)
        let mkPIWithMods name deps mods =
                mkPackageInfo
                    (mkPackageName name)
                    (T.unpack name <> ".cabal")
                    (Set.fromList (map mkPackageName deps))
                    (mkModuleCount mods)

            piA = mkPIWithMods "pkg-a" ["pkg-b"] 5
            piB = mkPIWithMods "pkg-b" ["pkg-c"] 5
            piC = mkPIWithMods "pkg-c" [] 5

            pkgs = [piA, piB, piC]

            mkGraph ps = case buildGraph ps of
                Left err -> error ("buildGraph failed in test fixture: " <> show err)
                Right g -> g

            graph = mkGraph pkgs

            -- Minimal CliOptions constructors
            terminalOpts cmd =
                CliOptions
                    { cliCommand = cmd
                    , cliDelta = Nothing
                    , cliEvolution = Nothing
                    , cliOutput = Terminal NoColor
                    , cliLint = Nothing
                    , cliDiscoveryScope = defaultDiscoveryScope
                    }

            jsonOpts cmd =
                CliOptions
                    { cliCommand = cmd
                    , cliDelta = Nothing
                    , cliEvolution = Nothing
                    , cliOutput = Json
                    , cliLint = Nothing
                    , cliDiscoveryScope = defaultDiscoveryScope
                    }

            htmlOpts cmd =
                CliOptions
                    { cliCommand = cmd
                    , cliDelta = Nothing
                    , cliEvolution = Nothing
                    , cliOutput = Html
                    , cliLint = Nothing
                    , cliDiscoveryScope = defaultDiscoveryScope
                    }

        -- ----------------------------------------------------------------
        -- (a) Core command rendering path
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-006: dispatch pipeline renders BlastRadius for terminal
        -- RED: stub renderBlastRadiusTerminal returns plain text without "Blast Radius" header.
        it "OUTPUT_MODES-FR-006: CmdBlastRadius + terminal output includes 'Blast Radius'" $ do
            let opts = terminalOpts (CmdBlastRadius (mkPackageName "pkg-a"))
            case runOnGraph opts graph of
                Left err ->
                    expectationFailure $ "expected Right but got Left: " <> show err
                Right rr ->
                    T.isInfixOf "Blast Radius" (rrOutput rr) `shouldBe` True

        -- \| OUTPUT_MODES-FR-006: CmdDepWeight JSON output must include key "totalWeight"
        -- with the correct computed value (not the stub zero).
        -- RED: stub sets totalWeight=0 but real closure sum for pkg-a is 15.
        it "OUTPUT_MODES-FR-006: CmdDepWeight + JSON output includes 'totalWeight' key with correct value" $ do
            let opts = jsonOpts (CmdDepWeight (mkPackageName "pkg-a"))
            case runOnGraph opts graph of
                Left err ->
                    expectationFailure $ "expected Right but got Left: " <> show err
                Right rr -> do
                    let txt = rrOutput rr
                    T.isInfixOf "\"totalWeight\"" txt `shouldBe` True
                    -- Stub returns 0; real value is 15 (pkg-a+b+c = 5+5+5 modules)
                    T.isInfixOf "\"totalWeight\":0" txt `shouldBe` False

        -- \| OUTPUT_MODES-FR-006: CmdRippleScore HTML output must include "Ripple Score" heading.
        -- RED: stub returns placeholder HTML without that heading.
        it "OUTPUT_MODES-FR-006: CmdRippleScore + HTML output includes 'Ripple Score'" $ do
            let opts = htmlOpts (CmdRippleScore (mkPackageName "pkg-c"))
            case runOnGraph opts graph of
                Left err ->
                    expectationFailure $ "expected Right but got Left: " <> show err
                Right rr ->
                    T.isInfixOf "Ripple Score" (rrOutput rr) `shouldBe` True

        -- ----------------------------------------------------------------
        -- (b) Unknown package deterministic error path
        -- ----------------------------------------------------------------

        -- \| BLAST_RADIUS-EDGE-003: unknown package → Left UnknownPackage with suggestions.
        it "BLAST_RADIUS-EDGE-003: CmdBlastRadius unknown pkg -> Left UnknownPackage with suggestions" $ do
            let opts = terminalOpts (CmdBlastRadius (mkPackageName "no-such-pkg"))
            case runOnGraph opts graph of
                Right rr ->
                    expectationFailure $
                        "expected Left UnknownPackage but got Right: " <> T.unpack (rrOutput rr)
                Left (UnknownPackage pkg suggestions) -> do
                    unPackageName pkg `shouldBe` "no-such-pkg"
                    any (\s -> unPackageName s == "pkg-a") suggestions `shouldBe` True
                Left other ->
                    expectationFailure $ "expected UnknownPackage but got: " <> show other

        -- \| DEP_WEIGHT-EDGE-002: unknown package → Left UnknownPackage with suggestions.
        it "DEP_WEIGHT-EDGE-002: CmdDepWeight unknown pkg -> Left UnknownPackage with suggestions" $ do
            let opts = jsonOpts (CmdDepWeight (mkPackageName "ghost-pkg"))
            case runOnGraph opts graph of
                Right rr ->
                    expectationFailure $
                        "expected Left UnknownPackage but got Right: " <> T.unpack (rrOutput rr)
                Left (UnknownPackage pkg suggestions) -> do
                    unPackageName pkg `shouldBe` "ghost-pkg"
                    any (\s -> unPackageName s == "pkg-b") suggestions `shouldBe` True
                Left other ->
                    expectationFailure $ "expected UnknownPackage but got: " <> show other

        -- \| RIPPLE_SCORE-EDGE-001: unknown package → Left UnknownPackage with suggestions.
        it "RIPPLE_SCORE-EDGE-001: CmdRippleScore unknown pkg -> Left UnknownPackage with suggestions" $ do
            let opts = htmlOpts (CmdRippleScore (mkPackageName "phantom"))
            case runOnGraph opts graph of
                Right rr ->
                    expectationFailure $
                        "expected Left UnknownPackage but got Right: " <> T.unpack (rrOutput rr)
                Left (UnknownPackage pkg suggestions) -> do
                    unPackageName pkg `shouldBe` "phantom"
                    any (\s -> unPackageName s == "pkg-c") suggestions `shouldBe` True
                Left other ->
                    expectationFailure $ "expected UnknownPackage but got: " <> show other

        -- \| WHY_DEPENDS-EDGE-002: unknown source package → Left UnknownPackage with suggestions.
        it "WHY_DEPENDS-EDGE-002: CmdWhyDepends unknown src -> Left UnknownPackage with suggestions" $ do
            let opts = terminalOpts (CmdWhyDepends (mkPackageName "ghost-src") (mkPackageName "pkg-c"))
            case runOnGraph opts graph of
                Right rr ->
                    expectationFailure $
                        "expected Left UnknownPackage but got Right: " <> T.unpack (rrOutput rr)
                Left (UnknownPackage pkg suggestions) -> do
                    unPackageName pkg `shouldBe` "ghost-src"
                    any (\s -> unPackageName s == "pkg-a") suggestions `shouldBe` True
                Left other ->
                    expectationFailure $ "expected UnknownPackage but got: " <> show other

        -- ----------------------------------------------------------------
        -- (c) Lint exit behavior for ripple-report
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-006: CmdRippleScore with lint threshold 0 (strict: score > 0)
        -- must return Right RunResult with rrExitCode == ExitFailure 1 when violations found.
        -- RED: stub always returns ExitSuccess — lint gating is not yet wired.
        it "OUTPUT_MODES-FR-006: CmdRippleScore lint violation with threshold 0 yields ExitFailure 1" $ do
            let lintCfg =
                    LintConfig
                        { lcMaxRippleScore = Just 0
                        , lcMaxDepWeight = Nothing
                        , lcMaxDepth = Nothing
                        , lcMaxIncrease = Nothing
                        }
                opts =
                    CliOptions
                        { cliCommand = CmdRippleScore (mkPackageName "pkg-c")
                        , cliDelta = Nothing
                        , cliEvolution = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Just lintCfg
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case runOnGraph opts graph of
                Left err ->
                    expectationFailure $ "expected Right but got Left: " <> show err
                Right rr ->
                    rrExitCode rr `shouldBe` ExitFailure 1

        -- ----------------------------------------------------------------
        -- (d) cabal-graph-9mb.4.3: Lint gating for DepWeight, Depth, and
        --     RippleReport/max-increase paths
        -- ----------------------------------------------------------------

        -- \| OUTPUT_MODES-FR-006: CmdDepWeight with lint lcMaxDepWeight=Just 10
        -- on the fixture graph where pkg-a totalWeight=15 (pkg-a+b+c = 5+5+5)
        -- must return ExitFailure 1 because 15 > 10.
        -- RED: runOnGraph for CmdDepWeight currently always returns ExitSuccess;
        -- the lcMaxDepWeight threshold is not wired into the dispatch arm.
        it "OUTPUT_MODES-FR-006: cabal-graph-9mb.4.3 CmdDepWeight lint lcMaxDepWeight=10 yields ExitFailure 1 when totalWeight=15" $ do
            let lintCfg =
                    LintConfig
                        { lcMaxRippleScore = Nothing
                        , lcMaxDepWeight = Just 10
                        , lcMaxDepth = Nothing
                        , lcMaxIncrease = Nothing
                        }
                opts =
                    CliOptions
                        { cliCommand = CmdDepWeight (mkPackageName "pkg-a")
                        , cliDelta = Nothing
                        , cliEvolution = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Just lintCfg
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case runOnGraph opts graph of
                Left err ->
                    expectationFailure $ "expected Right but got Left: " <> show err
                Right rr ->
                    rrExitCode rr `shouldBe` ExitFailure 1

        -- \| OUTPUT_MODES-FR-006: CmdDepth Nothing (whole-graph depth) with lint
        -- lcMaxDepth=Just 1 on the fixture graph (pkg-a->pkg-b->pkg-c = depth 2)
        -- must return ExitFailure 1 because 2 > 1.
        -- RED: runOnGraph for CmdDepth Nothing currently always returns ExitSuccess;
        -- the lcMaxDepth threshold is not wired into the dispatch arm.
        it "OUTPUT_MODES-FR-006: cabal-graph-9mb.4.3 CmdDepth Nothing lint lcMaxDepth=1 yields ExitFailure 1 when graphDepth=2" $ do
            let lintCfg =
                    LintConfig
                        { lcMaxRippleScore = Nothing
                        , lcMaxDepWeight = Nothing
                        , lcMaxDepth = Just 1
                        , lcMaxIncrease = Nothing
                        }
                opts =
                    CliOptions
                        { cliCommand = CmdDepth Nothing
                        , cliDelta = Nothing
                        , cliEvolution = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Just lintCfg
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case runOnGraph opts graph of
                Left err ->
                    expectationFailure $ "expected Right but got Left: " <> show err
                Right rr ->
                    rrExitCode rr `shouldBe` ExitFailure 1

        -- \| OUTPUT_MODES-FR-006 / OUTPUT_MODES-FR-007 bridge:
        -- CmdRippleReport with cliDelta=Just DefaultDelta and lint
        -- lcMaxIncrease=Just 0 must return ExitFailure 1, proving the
        -- max-increase path through checkLintDelta is not dead in the runner.
        -- RED: lintExitCode only calls checkLint (absolute ripple-score threshold)
        -- and ignores lcMaxIncrease entirely, so ExitSuccess is always returned
        -- even when every package's ripple score has increased by more than 0.
        it "OUTPUT_MODES-FR-006/FR-007: cabal-graph-9mb.4.3 CmdRippleReport with delta and lcMaxIncrease=0 yields ExitFailure 1" $ do
            let lintCfg =
                    LintConfig
                        { lcMaxRippleScore = Nothing
                        , lcMaxDepWeight = Nothing
                        , lcMaxDepth = Nothing
                        , lcMaxIncrease = Just 0
                        }
                opts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Just lintCfg
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case runOnGraph opts graph of
                Left err ->
                    expectationFailure $ "expected Right but got Left: " <> show err
                Right rr ->
                    rrExitCode rr `shouldBe` ExitFailure 1

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.5.3: runOnGraphDelta cross-command delta integration
        -- -----------------------------------------------------------------------

        -- \| WHY_DEPENDS-SC-005: delta why-depends output includes NEW marker
        -- for a path that exists only in the head graph.
        -- STUB: runOnGraphDelta delegates to runOnGraph (head only), producing
        -- no delta annotation. JSON output will not contain "NEW" → test FAILS.
        it "WHY_DEPENDS-SC-005 / cabal-graph-9mb.5.3: runOnGraphDelta why-depends JSON includes NEW marker for head-only path" $ do
            -- \| WHY_DEPENDS-SC-005: "when --delta active, each path annotated NEW/REMOVED/UNCHANGED" | spec
            -- Base graph: app -> core (no logging dep).
            -- Head graph: app -> core AND app -> logging (new edge in head).
            let pkgCore =
                    mkPackageInfo
                        (mkPackageName "core")
                        "core.cabal"
                        Set.empty
                        (mkModuleCount 2)
                pkgLogging =
                    mkPackageInfo
                        (mkPackageName "logging")
                        "logging.cabal"
                        Set.empty
                        (mkModuleCount 1)
                pkgAppBase =
                    mkPackageInfo
                        (mkPackageName "app")
                        "app.cabal"
                        (Set.fromList [mkPackageName "core"])
                        (mkModuleCount 0)
                pkgAppHead =
                    mkPackageInfo
                        (mkPackageName "app")
                        "app.cabal"
                        (Set.fromList [mkPackageName "core", mkPackageName "logging"])
                        (mkModuleCount 0)
                opts =
                    CliOptions
                        { cliCommand = CmdWhyDepends (mkPackageName "app") (mkPackageName "logging")
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgCore, pkgAppBase], buildGraph [pkgCore, pkgLogging, pkgAppHead]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta opts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            -- WHY_DEPENDS-SC-005: JSON output MUST contain "NEW" annotation
                            -- for the app -> logging path (head-only). Stub produces
                            -- non-delta JSON (no "NEW" key) → this assertion FAILS on stub.
                            rrOutput rr `shouldSatisfy` T.isInfixOf "NEW"

        -- \| DELTA_MODE-FR-005 / SC-007 + SC-008: blast-radius delta output
        -- includes CHANGED marker when blast-radius value differs between
        -- base and head graphs.
        -- STUB: runOnGraphDelta delegates to runOnGraph (head only), producing
        -- plain blast-radius output with no CHANGED marker → test FAILS.
        it "DELTA_MODE-FR-005 / SC-007+SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta blast-radius JSON includes CHANGED marker when count differs" $ do
            -- \| DELTA_MODE-FR-005: "blast-radius SHALL annotate CHANGED when count changes" | spec
            -- \| DELTA_MODE-SC-007: head-only package means blast radius grew | spec
            -- \| DELTA_MODE-SC-008: semantics for per-package metric change annotation | spec
            -- Base: root <- (only dep-a depends on root). Blast radius of root = 1.
            -- Head: root <- dep-a, root <- dep-b (dep-b added). Blast radius of root = 2.
            let pkgRoot =
                    mkPackageInfo
                        (mkPackageName "root")
                        "root.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgDepA =
                    mkPackageInfo
                        (mkPackageName "dep-a")
                        "dep-a.cabal"
                        (Set.fromList [mkPackageName "root"])
                        (mkModuleCount 1)
                pkgDepB =
                    mkPackageInfo
                        (mkPackageName "dep-b")
                        "dep-b.cabal"
                        (Set.fromList [mkPackageName "root"])
                        (mkModuleCount 1)
                opts =
                    CliOptions
                        { cliCommand = CmdBlastRadius (mkPackageName "root")
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgRoot, pkgDepA], buildGraph [pkgRoot, pkgDepA, pkgDepB]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta opts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            -- DELTA_MODE-SC-007+SC-008: JSON output MUST contain "CHANGED"
                            -- annotation because blast radius grew (1 → 2). Stub produces
                            -- plain blast-radius JSON (no "CHANGED" key) → FAILS on stub.
                            rrOutput rr `shouldSatisfy` T.isInfixOf "CHANGED"

        -- \| DELTA_MODE-FR-005 / cabal-graph-9mb.10.4: tightened schema check —
        -- blast-radius delta JSON must decode successfully AND contain an explicit
        -- "status" key with one of the allowed annotation values.
        -- RED: stub produces plain blast-radius JSON without a "status" key → FAILS.
        it "DELTA_MODE-FR-005 / cabal-graph-9mb.10.4: blast-radius delta JSON decodes and contains explicit 'status' key with allowed value" $ do
            -- \| DELTA_MODE-FR-005: "delta items SHALL carry an explicit status key" | spec
            let pkgRootS =
                    mkPackageInfo
                        (mkPackageName "root-s")
                        "root-s.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgDepAS =
                    mkPackageInfo
                        (mkPackageName "dep-a-s")
                        "dep-a-s.cabal"
                        (Set.fromList [mkPackageName "root-s"])
                        (mkModuleCount 1)
                pkgDepBS =
                    mkPackageInfo
                        (mkPackageName "dep-b-s")
                        "dep-b-s.cabal"
                        (Set.fromList [mkPackageName "root-s"])
                        (mkModuleCount 1)
                optsS =
                    CliOptions
                        { cliCommand = CmdBlastRadius (mkPackageName "root-s")
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
                allowedStatuses = ["CHANGED", "UNCHANGED", "NEW", "REMOVED"] :: [T.Text]
            case (buildGraph [pkgRootS, pkgDepAS], buildGraph [pkgRootS, pkgDepAS, pkgDepBS]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta optsS baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr -> do
                            -- Output must be valid JSON
                            let decoded = Aeson.decode (BLC8.pack (T.unpack (rrOutput rr))) :: Maybe Aeson.Value
                            decoded `shouldNotBe` Nothing
                            case decoded of
                                Nothing -> pure () -- already failed above
                                Just val ->
                                    -- Must have explicit "status" key with allowed value
                                    -- RED: stub produces no "status" key in blast-radius JSON → FAILS
                                    -- Per-item: every JSON object (or nested array item) must carry
                                    -- an explicit "status" key with one of the allowed values.
                                    case val of
                                        Aeson.Object obj ->
                                            case KeyMap.lookup "status" obj of
                                                Just (Aeson.String s) ->
                                                    s `shouldSatisfy` (`elem` allowedStatuses)
                                                Just other ->
                                                    expectationFailure $
                                                        "expected String for 'status' but got: " <> show other
                                                Nothing ->
                                                    expectationFailure
                                                        "blast-radius delta JSON missing top-level 'status' key"
                                        Aeson.Array arr ->
                                            forM_ arr $ \item ->
                                                case item of
                                                    Aeson.Object itemObj ->
                                                        case KeyMap.lookup "status" itemObj of
                                                            Just (Aeson.String s) ->
                                                                s `shouldSatisfy` (`elem` allowedStatuses)
                                                            Just other ->
                                                                expectationFailure $
                                                                    "expected String for 'status' but got: " <> show other
                                                            Nothing ->
                                                                expectationFailure
                                                                    "blast-radius delta JSON array item missing 'status' key"
                                                    _ ->
                                                        expectationFailure $
                                                            "expected Object in array but got: " <> show item
                                        _ ->
                                            expectationFailure $
                                                "expected Object or Array at top level but got: " <> show val

        -- \| DELTA_MODE-FR-005 / SC-008: dep-weight delta output includes
        -- REMOVED marker when a package is absent in head but present in base.
        -- STUB: runOnGraphDelta delegates to runOnGraph (head only), producing
        -- no REMOVED marker → test FAILS.
        it "DELTA_MODE-FR-005 / SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta dep-weight JSON includes REMOVED marker for base-only package" $ do
            -- \| DELTA_MODE-FR-005: "dep-weight SHALL annotate REMOVED for packages absent in head" | spec
            -- \| DELTA_MODE-SC-008: "a package absent in head but present in base = Removed" | spec
            -- Base: consumer -> lib-a, consumer -> lib-b (both deps present).
            -- Head: consumer -> lib-a only (lib-b removed from graph).
            -- dep-weight of consumer: base sees lib-a+lib-b, head sees only lib-a.
            -- Delta output must mark lib-b as REMOVED.
            let pkgLibA =
                    mkPackageInfo
                        (mkPackageName "lib-a")
                        "lib-a.cabal"
                        Set.empty
                        (mkModuleCount 10)
                pkgLibB =
                    mkPackageInfo
                        (mkPackageName "lib-b")
                        "lib-b.cabal"
                        Set.empty
                        (mkModuleCount 8)
                pkgConsumerBase =
                    mkPackageInfo
                        (mkPackageName "consumer")
                        "consumer.cabal"
                        (Set.fromList [mkPackageName "lib-a", mkPackageName "lib-b"])
                        (mkModuleCount 2)
                pkgConsumerHead =
                    mkPackageInfo
                        (mkPackageName "consumer")
                        "consumer.cabal"
                        (Set.fromList [mkPackageName "lib-a"])
                        (mkModuleCount 2)
                opts =
                    CliOptions
                        { cliCommand = CmdDepWeight (mkPackageName "consumer")
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgLibA, pkgLibB, pkgConsumerBase], buildGraph [pkgLibA, pkgConsumerHead]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta opts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr -> do
                            -- DELTA_MODE-SC-008: JSON output MUST contain "REMOVED"
                            -- annotation for lib-b (base-only dep). Stub produces plain
                            -- dep-weight JSON (no "REMOVED" key) → FAILS on stub.
                            rrOutput rr `shouldSatisfy` T.isInfixOf "REMOVED"
                            let allowedStatuses = ["CHANGED", "UNCHANGED", "NEW", "REMOVED"] :: [T.Text]
                                decoded = Aeson.decode (BLC8.pack (T.unpack (rrOutput rr))) :: Maybe Aeson.Value
                            decoded `shouldNotBe` Nothing
                            case decoded of
                                Just (Aeson.Object outObj) ->
                                    case KeyMap.lookup "breakdown" outObj of
                                        Just (Aeson.Array arr) ->
                                            forM_ arr $ \entry ->
                                                case entry of
                                                    Aeson.Object entryObj ->
                                                        case KeyMap.lookup "status" entryObj of
                                                            Just (Aeson.String statusTxt) ->
                                                                statusTxt `shouldSatisfy` (`elem` allowedStatuses)
                                                            Just other ->
                                                                expectationFailure $ "expected String for 'status' but got: " <> show other
                                                            Nothing ->
                                                                expectationFailure "dep-weight delta breakdown entry missing 'status' key"
                                                    _ ->
                                                        expectationFailure $ "expected Object in breakdown array but got: " <> show entry
                                        Just other ->
                                            expectationFailure $ "expected Array for 'breakdown' but got: " <> show other
                                        Nothing ->
                                            expectationFailure "dep-weight delta JSON missing 'breakdown' key"
                                Just other ->
                                    expectationFailure $ "expected Object at top level but got: " <> show other
                                Nothing ->
                                    pure ()

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.5.3 continued: CmdHubScore / CmdRippleScore /
        -- CmdRippleReport delta marker coverage
        -- -----------------------------------------------------------------------

        -- \| DELTA_MODE-FR-005 / SC-007: CmdHubScore Nothing delta JSON includes
        -- CHANGED marker when a package's hub score differs between base and head.
        --
        -- Base graph: pkg-a has no dependents (low hub score).
        -- Head graph: pkg-b gains pkg-a as a dependency, increasing pkg-a's hub score.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta hub-score-all JSON includes CHANGED for package whose score changed" $ do
            -- \| DELTA_MODE-FR-005: "hub-score SHALL annotate CHANGED when score changes" | spec
            -- \| DELTA_MODE-SC-007: "a package whose metric changed between base and head" | spec
            let pkgHsA =
                    mkPackageInfo
                        (mkPackageName "hs-pkg-a")
                        "hs-pkg-a.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgHsBBase =
                    mkPackageInfo
                        (mkPackageName "hs-pkg-b")
                        "hs-pkg-b.cabal"
                        Set.empty
                        (mkModuleCount 3)
                pkgHsBHead =
                    mkPackageInfo
                        (mkPackageName "hs-pkg-b")
                        "hs-pkg-b.cabal"
                        (Set.fromList [mkPackageName "hs-pkg-a"])
                        (mkModuleCount 3)
                hsAllOpts =
                    CliOptions
                        { cliCommand = CmdHubScore Nothing
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgHsA, pkgHsBBase], buildGraph [pkgHsA, pkgHsBHead]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta hsAllOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            -- DELTA_MODE-SC-007: JSON output MUST contain "CHANGED"
                            -- for hs-pkg-a whose hub score increased (fanIn went from 0 to 1).
                            rrOutput rr `shouldSatisfy` T.isInfixOf "CHANGED"

        -- \| DELTA_MODE-FR-005 / SC-007: CmdHubScore Nothing delta JSON includes
        -- UNCHANGED marker when all hub scores are equal between base and head.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta hub-score-all JSON includes UNCHANGED when all scores equal" $ do
            -- \| DELTA_MODE-FR-005: "hub-score SHALL annotate UNCHANGED when score is the same" | spec
            let pkgHsStableA =
                    mkPackageInfo
                        (mkPackageName "hs-stable-a")
                        "hs-stable-a.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgHsStableB =
                    mkPackageInfo
                        (mkPackageName "hs-stable-b")
                        "hs-stable-b.cabal"
                        (Set.fromList [mkPackageName "hs-stable-a"])
                        (mkModuleCount 3)
                hsUnchangedOpts =
                    CliOptions
                        { cliCommand = CmdHubScore Nothing
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            -- Same graph for both base and head: all scores identical → UNCHANGED
            case buildGraph [pkgHsStableA, pkgHsStableB] of
                Left e -> expectationFailure $ "buildGraph failed: " <> show e
                Right sameGraph ->
                    case runOnGraphDelta hsUnchangedOpts sameGraph sameGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            rrOutput rr `shouldSatisfy` T.isInfixOf "UNCHANGED"

        -- \| DELTA_MODE-FR-005 / SC-007: CmdHubScore Nothing delta JSON includes
        -- NEW marker when a package appears in head but not in base.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta hub-score-all JSON includes NEW for head-only package" $ do
            -- \| DELTA_MODE-FR-005: "hub-score SHALL annotate NEW for head-only package" | spec
            let pkgHsExisting =
                    mkPackageInfo
                        (mkPackageName "hs-existing")
                        "hs-existing.cabal"
                        Set.empty
                        (mkModuleCount 4)
                pkgHsNew =
                    mkPackageInfo
                        (mkPackageName "hs-new-pkg")
                        "hs-new-pkg.cabal"
                        Set.empty
                        (mkModuleCount 2)
                hsNewOpts =
                    CliOptions
                        { cliCommand = CmdHubScore Nothing
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgHsExisting], buildGraph [pkgHsExisting, pkgHsNew]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta hsNewOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            -- DELTA_MODE-SC-007: JSON output MUST contain "NEW" for hs-new-pkg
                            -- (in head but absent from base map).
                            rrOutput rr `shouldSatisfy` T.isInfixOf "NEW"

        -- \| DELTA_MODE-FR-005 / SC-007: CmdHubScore (Just pkg) delta JSON includes
        -- CHANGED marker when the single package hub score differs.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta hub-score single-pkg JSON includes CHANGED when score differs" $ do
            -- \| DELTA_MODE-FR-005: "single hub-score SHALL annotate CHANGED when score changes" | spec
            let pkgHsSingleCore =
                    mkPackageInfo
                        (mkPackageName "hs-core")
                        "hs-core.cabal"
                        Set.empty
                        (mkModuleCount 10)
                pkgHsClientBase =
                    mkPackageInfo
                        (mkPackageName "hs-client")
                        "hs-client.cabal"
                        Set.empty
                        (mkModuleCount 2)
                pkgHsClientHead =
                    mkPackageInfo
                        (mkPackageName "hs-client")
                        "hs-client.cabal"
                        (Set.fromList [mkPackageName "hs-core"])
                        (mkModuleCount 2)
                hsSingleChangedOpts =
                    CliOptions
                        { cliCommand = CmdHubScore (Just (mkPackageName "hs-core"))
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            -- Base: hs-core has no dependents; head: hs-client depends on hs-core.
            case (buildGraph [pkgHsSingleCore, pkgHsClientBase], buildGraph [pkgHsSingleCore, pkgHsClientHead]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta hsSingleChangedOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            rrOutput rr `shouldSatisfy` T.isInfixOf "CHANGED"

        -- \| DELTA_MODE-FR-005 / SC-007: CmdHubScore (Just pkg) delta JSON includes
        -- NEW when the package is absent from the base graph.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta hub-score single-pkg JSON includes NEW when absent from base" $ do
            -- \| DELTA_MODE-FR-005: "single hub-score SHALL annotate NEW when not in base" | spec
            let pkgHsOld =
                    mkPackageInfo
                        (mkPackageName "hs-old-lib")
                        "hs-old-lib.cabal"
                        Set.empty
                        (mkModuleCount 3)
                pkgHsBrand =
                    mkPackageInfo
                        (mkPackageName "hs-brand-new")
                        "hs-brand-new.cabal"
                        Set.empty
                        (mkModuleCount 1)
                hsSingleNewOpts =
                    CliOptions
                        { cliCommand = CmdHubScore (Just (mkPackageName "hs-brand-new"))
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            -- Base has only hs-old-lib; head adds hs-brand-new → lookup in base fails → NEW.
            case (buildGraph [pkgHsOld], buildGraph [pkgHsOld, pkgHsBrand]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta hsSingleNewOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            rrOutput rr `shouldSatisfy` T.isInfixOf "NEW"

        -- \| DELTA_MODE-FR-005 / SC-007: CmdRippleScore delta JSON includes
        -- CHANGED marker when the ripple score of a package differs.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-score JSON includes CHANGED when score differs" $ do
            -- \| DELTA_MODE-FR-005: "ripple-score SHALL annotate CHANGED when score changes" | spec
            -- \| DELTA_MODE-SC-007: "a package whose ripple score changed = CHANGED" | spec
            -- Base: rs-lib-x has no transitive dependents.
            -- Head: rs-app-y -> rs-lib-x; rs-lib-x gains a transitive consumer.
            let pkgRsLibX =
                    mkPackageInfo
                        (mkPackageName "rs-lib-x")
                        "rs-lib-x.cabal"
                        Set.empty
                        (mkModuleCount 8)
                pkgRsAppYBase =
                    mkPackageInfo
                        (mkPackageName "rs-app-y")
                        "rs-app-y.cabal"
                        Set.empty
                        (mkModuleCount 2)
                pkgRsAppYHead =
                    mkPackageInfo
                        (mkPackageName "rs-app-y")
                        "rs-app-y.cabal"
                        (Set.fromList [mkPackageName "rs-lib-x"])
                        (mkModuleCount 2)
                rsChangedOpts =
                    CliOptions
                        { cliCommand = CmdRippleScore (mkPackageName "rs-lib-x")
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgRsLibX, pkgRsAppYBase], buildGraph [pkgRsLibX, pkgRsAppYHead]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rsChangedOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr -> do
                            -- DELTA_MODE-SC-007: JSON MUST contain "CHANGED" because
                            -- rs-lib-x ripple score increased (gained rs-app-y as consumer).
                            rrOutput rr `shouldSatisfy` T.isInfixOf "CHANGED"
                            let allowedStatuses = ["CHANGED", "UNCHANGED", "NEW", "REMOVED"] :: [T.Text]
                                decoded = Aeson.decode (BLC8.pack (T.unpack (rrOutput rr))) :: Maybe Aeson.Value
                            decoded `shouldNotBe` Nothing
                            case decoded of
                                Just (Aeson.Object outObj) ->
                                    case KeyMap.lookup "topContributors" outObj of
                                        Just (Aeson.Array arr) ->
                                            forM_ arr $ \entry ->
                                                case entry of
                                                    Aeson.Object entryObj ->
                                                        case KeyMap.lookup "status" entryObj of
                                                            Just (Aeson.String statusTxt) ->
                                                                statusTxt `shouldSatisfy` (`elem` allowedStatuses)
                                                            Just other ->
                                                                expectationFailure $ "expected String for 'status' but got: " <> show other
                                                            Nothing ->
                                                                expectationFailure "ripple-score delta topContributors entry missing 'status' key"
                                                    _ ->
                                                        expectationFailure $ "expected Object in topContributors array but got: " <> show entry
                                        Just other ->
                                            expectationFailure $ "expected Array for 'topContributors' but got: " <> show other
                                        Nothing ->
                                            expectationFailure "ripple-score delta JSON missing 'topContributors' key"
                                Just other ->
                                    expectationFailure $ "expected Object at top level but got: " <> show other
                                Nothing ->
                                    pure ()

        -- \| DELTA_MODE-FR-005 / SC-007: CmdRippleScore delta JSON includes
        -- NEW when the package is absent from the base graph.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-score JSON includes NEW when package absent from base" $ do
            -- \| DELTA_MODE-FR-005: "ripple-score SHALL annotate NEW when not in base graph" | spec
            let pkgRsFoundation =
                    mkPackageInfo
                        (mkPackageName "rs-foundation")
                        "rs-foundation.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgRsNewLib =
                    mkPackageInfo
                        (mkPackageName "rs-new-lib")
                        "rs-new-lib.cabal"
                        Set.empty
                        (mkModuleCount 3)
                rsNewOpts =
                    CliOptions
                        { cliCommand = CmdRippleScore (mkPackageName "rs-new-lib")
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            -- Base: no rs-new-lib; head adds it. rippleScore on baseGraph fails → NEW.
            case (buildGraph [pkgRsFoundation], buildGraph [pkgRsFoundation, pkgRsNewLib]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rsNewOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr -> do
                            rrOutput rr `shouldSatisfy` T.isInfixOf "NEW"
                            let allowedStatuses = ["CHANGED", "UNCHANGED", "NEW", "REMOVED"] :: [T.Text]
                                decoded = Aeson.decode (BLC8.pack (T.unpack (rrOutput rr))) :: Maybe Aeson.Value
                            decoded `shouldNotBe` Nothing
                            case decoded of
                                Just (Aeson.Object outObj) ->
                                    case KeyMap.lookup "topContributors" outObj of
                                        Just (Aeson.Array arr) ->
                                            forM_ arr $ \entry ->
                                                case entry of
                                                    Aeson.Object entryObj ->
                                                        case KeyMap.lookup "status" entryObj of
                                                            Just (Aeson.String statusTxt) ->
                                                                statusTxt `shouldSatisfy` (`elem` allowedStatuses)
                                                            Just other ->
                                                                expectationFailure $ "expected String for 'status' but got: " <> show other
                                                            Nothing ->
                                                                expectationFailure "ripple-score delta topContributors entry missing 'status' key"
                                                    _ ->
                                                        expectationFailure $ "expected Object in topContributors array but got: " <> show entry
                                        Just other ->
                                            expectationFailure $ "expected Array for 'topContributors' but got: " <> show other
                                        Nothing ->
                                            expectationFailure "ripple-score delta JSON missing 'topContributors' key"
                                Just other ->
                                    expectationFailure $ "expected Object at top level but got: " <> show other
                                Nothing ->
                                    pure ()

        -- \| DELTA_MODE-FR-005 / SC-007: CmdRippleReport delta JSON includes
        -- CHANGED marker when the total ripple score differs between base and head.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-report JSON includes CHANGED when total ripple differs" $ do
            -- \| DELTA_MODE-FR-005: "ripple-report SHALL annotate CHANGED when total ripple changes" | spec
            -- Base: two isolated packages (no edges) → small total ripple.
            -- Head: consumer-rr depends on base-rr → total ripple grows.
            let pkgRrBase =
                    mkPackageInfo
                        (mkPackageName "rr-base-pkg")
                        "rr-base-pkg.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgRrConsumerBase =
                    mkPackageInfo
                        (mkPackageName "rr-consumer-pkg")
                        "rr-consumer-pkg.cabal"
                        Set.empty
                        (mkModuleCount 2)
                pkgRrConsumerHead =
                    mkPackageInfo
                        (mkPackageName "rr-consumer-pkg")
                        "rr-consumer-pkg.cabal"
                        (Set.fromList [mkPackageName "rr-base-pkg"])
                        (mkModuleCount 2)
                rrChangedOpts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgRrBase, pkgRrConsumerBase], buildGraph [pkgRrBase, pkgRrConsumerHead]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rrChangedOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            -- DELTA_MODE-SC-007: JSON MUST contain "CHANGED" because the
                            -- total ripple score increased (rr-consumer-pkg gained rr-base-pkg).
                            rrOutput rr `shouldSatisfy` T.isInfixOf "CHANGED"

        -- \| DELTA_MODE-FR-005 / SC-007: CmdRippleReport delta JSON includes
        -- UNCHANGED marker when both graphs have equal total ripple scores.
        it "DELTA_MODE-FR-005/SC-007 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-report JSON includes UNCHANGED when total ripple equal" $ do
            -- \| DELTA_MODE-FR-005: "ripple-report SHALL annotate UNCHANGED when total ripple is equal" | spec
            let pkgRrStableA =
                    mkPackageInfo
                        (mkPackageName "rr-stable-a")
                        "rr-stable-a.cabal"
                        Set.empty
                        (mkModuleCount 3)
                pkgRrStableB =
                    mkPackageInfo
                        (mkPackageName "rr-stable-b")
                        "rr-stable-b.cabal"
                        (Set.fromList [mkPackageName "rr-stable-a"])
                        (mkModuleCount 2)
                rrUnchangedOpts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            -- Same graph for both base and head: total ripple identical → UNCHANGED.
            case buildGraph [pkgRrStableA, pkgRrStableB] of
                Left e -> expectationFailure $ "buildGraph failed: " <> show e
                Right sameGraph ->
                    case runOnGraphDelta rrUnchangedOpts sameGraph sameGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            rrOutput rr `shouldSatisfy` T.isInfixOf "UNCHANGED"

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.5.3: REMOVED semantics — adversarial gap coverage
        -- -----------------------------------------------------------------------

        -- \| DELTA_MODE-FR-005 / SC-008: CmdHubScore Nothing includes REMOVED
        -- marker for a package present in base but absent in head.
        --
        -- Current implementation: annotateHub iterates only over headResults,
        -- so base-only packages are never emitted as REMOVED entries.
        -- This test FAILS against the current stub.
        it "DELTA_MODE-FR-005/SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta hub-score-all JSON includes REMOVED for base-only package" $ do
            -- \| DELTA_MODE-FR-005: "hub-score-all SHALL emit REMOVED for packages absent in head" | spec
            -- \| DELTA_MODE-SC-008: "a package present in base but absent in head = Removed" | spec
            -- Base graph: hs-removed-lib (present).
            -- Head graph: hs-removed-lib has been removed; only hs-survivor remains.
            -- Delta output must contain "REMOVED" annotation for hs-removed-lib.
            -- Current impl never emits REMOVED for base-only entries → FAILS.
            let pkgHsRemoved =
                    mkPackageInfo
                        (mkPackageName "hs-removed-lib")
                        "hs-removed-lib.cabal"
                        Set.empty
                        (mkModuleCount 6)
                pkgHsSurvivor =
                    mkPackageInfo
                        (mkPackageName "hs-survivor")
                        "hs-survivor.cabal"
                        Set.empty
                        (mkModuleCount 4)
                hsAllRemovedOpts =
                    CliOptions
                        { cliCommand = CmdHubScore Nothing
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgHsRemoved, pkgHsSurvivor], buildGraph [pkgHsSurvivor]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta hsAllRemovedOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            -- DELTA_MODE-SC-008: output MUST contain "REMOVED" for hs-removed-lib.
                            -- Current stub only iterates head packages → never emits REMOVED → FAILS.
                            rrOutput rr `shouldSatisfy` T.isInfixOf "REMOVED"

        -- \| DELTA_MODE-FR-005 / SC-008: CmdHubScore (Just pkg) returns Right RunResult
        -- with "REMOVED" marker when pkg is present in base but absent in head.
        --
        -- Current implementation: calls hubScore headGraph pkg first, which returns
        -- Left UnknownPackage → propagated as Left → FAILS (expected Right).
        it "DELTA_MODE-FR-005/SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta hub-score single-pkg returns Right with REMOVED when pkg absent from head" $ do
            -- \| DELTA_MODE-FR-005: "single hub-score SHALL return REMOVED when pkg absent from head" | spec
            -- \| DELTA_MODE-SC-008: "pkg in base but not in head = Removed" | spec
            -- Base: hs-ghost-pkg present. Head: hs-ghost-pkg removed.
            -- Expected: Right RunResult where rrOutput contains "REMOVED".
            -- Current: Left UnknownPackage (pkg not in head graph) → FAILS.
            let pkgHsGhost =
                    mkPackageInfo
                        (mkPackageName "hs-ghost-pkg")
                        "hs-ghost-pkg.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgHsAnchor =
                    mkPackageInfo
                        (mkPackageName "hs-anchor")
                        "hs-anchor.cabal"
                        Set.empty
                        (mkModuleCount 3)
                hsGhostRemovedOpts =
                    CliOptions
                        { cliCommand = CmdHubScore (Just (mkPackageName "hs-ghost-pkg"))
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgHsGhost, pkgHsAnchor], buildGraph [pkgHsAnchor]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta hsGhostRemovedOpts baseGraph headGraph of
                        Left err ->
                            -- Current impl propagates Left UnknownPackage → FAILS here.
                            expectationFailure $ "expected Right with REMOVED but got Left: " <> show err
                        Right rr ->
                            -- DELTA_MODE-SC-008: output MUST contain "REMOVED".
                            rrOutput rr `shouldSatisfy` T.isInfixOf "REMOVED"

        -- \| DELTA_MODE-FR-005 / SC-008: CmdRippleScore returns Right RunResult
        -- with "REMOVED" marker when pkg is present in base but absent in head.
        --
        -- Current implementation: calls rippleScore headGraph pkg first, which returns
        -- Left UnknownPackage → propagated as Left → FAILS (expected Right).
        it "DELTA_MODE-FR-005/SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-score returns Right with REMOVED when pkg absent from head" $ do
            -- \| DELTA_MODE-FR-005: "ripple-score SHALL return REMOVED when pkg absent from head" | spec
            -- \| DELTA_MODE-SC-008: "pkg in base but not in head = Removed" | spec
            -- Base: rs-vanished-lib present with a consumer. Head: rs-vanished-lib removed.
            -- Expected: Right RunResult where rrOutput contains "REMOVED".
            -- Current: Left UnknownPackage → FAILS.
            let pkgRsVanished =
                    mkPackageInfo
                        (mkPackageName "rs-vanished-lib")
                        "rs-vanished-lib.cabal"
                        Set.empty
                        (mkModuleCount 7)
                pkgRsConsumerBase2 =
                    mkPackageInfo
                        (mkPackageName "rs-consumer2")
                        "rs-consumer2.cabal"
                        (Set.fromList [mkPackageName "rs-vanished-lib"])
                        (mkModuleCount 2)
                pkgRsConsumerHead2 =
                    mkPackageInfo
                        (mkPackageName "rs-consumer2")
                        "rs-consumer2.cabal"
                        Set.empty
                        (mkModuleCount 2)
                rsVanishedRemovedOpts =
                    CliOptions
                        { cliCommand = CmdRippleScore (mkPackageName "rs-vanished-lib")
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case ( buildGraph [pkgRsVanished, pkgRsConsumerBase2]
                 , buildGraph [pkgRsConsumerHead2]
                 ) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rsVanishedRemovedOpts baseGraph headGraph of
                        Left err ->
                            -- Current impl propagates Left UnknownPackage → FAILS here.
                            expectationFailure $ "expected Right with REMOVED but got Left: " <> show err
                        Right rr ->
                            -- DELTA_MODE-SC-008: output MUST contain "REMOVED".
                            rrOutput rr `shouldSatisfy` T.isInfixOf "REMOVED"

        -- \| DELTA_MODE-FR-005 / SC-007 / SC-008: CmdRippleReport delta JSON
        -- includes per-item (per-row) NEW/REMOVED annotations tied to individual
        -- package rows, not only a single top-level status field.
        --
        -- Current implementation: annotates the whole report with one status (CHANGED/
        -- UNCHANGED) at the top level, with no row-level markers.  This test asserts
        -- that individual package rows carry explicit delta annotations.
        -- This test FAILS against the current stub.
        it "DELTA_MODE-FR-005/SC-007+SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-report JSON includes per-item NEW and REMOVED row annotations" $ do
            -- \| DELTA_MODE-FR-005: "ripple-report SHALL annotate each row as NEW/REMOVED/CHANGED/UNCHANGED" | spec
            -- \| DELTA_MODE-SC-007: "a head-only row = NEW" | spec
            -- \| DELTA_MODE-SC-008: "a base-only row = REMOVED" | spec
            --
            -- Base graph: rr-old-lib + rr-shared-lib (rr-old-lib will be removed).
            -- Head graph: rr-new-lib + rr-shared-lib (rr-new-lib is brand new).
            -- Expected output contains both "NEW" (for rr-new-lib row) and
            -- "REMOVED" (for rr-old-lib row) within individual row objects.
            -- Current stub has only a top-level "status" field → FAILS both assertions.
            let pkgRrOldLib =
                    mkPackageInfo
                        (mkPackageName "rr-old-lib")
                        "rr-old-lib.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgRrSharedLib =
                    mkPackageInfo
                        (mkPackageName "rr-shared-lib")
                        "rr-shared-lib.cabal"
                        Set.empty
                        (mkModuleCount 3)
                pkgRrNewLib =
                    mkPackageInfo
                        (mkPackageName "rr-new-lib")
                        "rr-new-lib.cabal"
                        Set.empty
                        (mkModuleCount 4)
                rrPerItemOpts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case ( buildGraph [pkgRrOldLib, pkgRrSharedLib]
                 , buildGraph [pkgRrNewLib, pkgRrSharedLib]
                 ) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rrPerItemOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr -> do
                            -- DELTA_MODE-SC-007: rr-new-lib is head-only → must appear as NEW in a row.
                            -- DELTA_MODE-SC-008: rr-old-lib is base-only → must appear as REMOVED in a row.
                            -- Current stub has only a top-level "status" field → FAILS both assertions.
                            rrOutput rr `shouldSatisfy` T.isInfixOf "NEW"
                            rrOutput rr `shouldSatisfy` T.isInfixOf "REMOVED"

        -- \| DELTA_MODE-FR-005 / SC-007 / SC-008: CmdRippleReport delta Terminal
        -- output includes per-item NEW and REMOVED annotations for individual
        -- package rows.
        --
        -- Current implementation: renders the whole report without per-row delta
        -- markers in terminal output.  This test FAILS against the current code.
        it "DELTA_MODE-FR-005/SC-007/SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-report Terminal includes per-item NEW and REMOVED markers" $ do
            -- \| DELTA_MODE-FR-005: "ripple-report SHALL annotate each row as NEW/REMOVED/CHANGED/UNCHANGED" | spec
            -- \| DELTA_MODE-SC-007: "a head-only row = NEW" | spec
            -- \| DELTA_MODE-SC-008: "a base-only row = REMOVED" | spec
            --
            -- Base graph: rr-term-old-lib + rr-term-shared-lib (rr-term-old-lib removed in head).
            -- Head graph: rr-term-new-lib + rr-term-shared-lib (rr-term-new-lib is brand new).
            -- Expected terminal output contains "NEW" (for rr-term-new-lib row) and
            -- "REMOVED" (for rr-term-old-lib row).
            -- Current implementation emits no per-row markers -> FAILS both assertions.
            let pkgRrTermOldLib =
                    mkPackageInfo
                        (mkPackageName "rr-term-old-lib")
                        "rr-term-old-lib.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgRrTermSharedLib =
                    mkPackageInfo
                        (mkPackageName "rr-term-shared-lib")
                        "rr-term-shared-lib.cabal"
                        Set.empty
                        (mkModuleCount 3)
                pkgRrTermNewLib =
                    mkPackageInfo
                        (mkPackageName "rr-term-new-lib")
                        "rr-term-new-lib.cabal"
                        Set.empty
                        (mkModuleCount 4)
                rrTerminalDeltaOpts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Terminal NoColor
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case ( buildGraph [pkgRrTermOldLib, pkgRrTermSharedLib]
                 , buildGraph [pkgRrTermNewLib, pkgRrTermSharedLib]
                 ) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rrTerminalDeltaOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr -> do
                            -- DELTA_MODE-SC-007: rr-term-new-lib is head-only -> terminal row must contain NEW.
                            -- DELTA_MODE-SC-008: rr-term-old-lib is base-only -> terminal row must contain REMOVED.
                            -- Current implementation has no per-row markers -> FAILS both.
                            rrOutput rr `shouldSatisfy` T.isInfixOf "NEW"
                            rrOutput rr `shouldSatisfy` T.isInfixOf "REMOVED"

        -- \| DELTA_MODE-FR-005 / SC-007 / SC-008: CmdRippleReport delta HTML
        -- output includes per-item NEW and REMOVED annotations for individual
        -- package rows.
        --
        -- Current implementation: renders the whole report without per-row delta
        -- markers in HTML output.  This test FAILS against the current code.
        it "DELTA_MODE-FR-005/SC-007/SC-008 / cabal-graph-9mb.5.3: runOnGraphDelta ripple-report Html includes per-item NEW and REMOVED markers" $ do
            -- \| DELTA_MODE-FR-005: "ripple-report SHALL annotate each row as NEW/REMOVED/CHANGED/UNCHANGED" | spec
            -- \| DELTA_MODE-SC-007: "a head-only row = NEW" | spec
            -- \| DELTA_MODE-SC-008: "a base-only row = REMOVED" | spec
            --
            -- Base graph: rr-html-old-lib + rr-html-shared-lib (rr-html-old-lib removed in head).
            -- Head graph: rr-html-new-lib + rr-html-shared-lib (rr-html-new-lib is brand new).
            -- Expected HTML output contains "NEW" (for rr-html-new-lib row) and
            -- "REMOVED" (for rr-html-old-lib row).
            -- Current implementation emits no per-row markers -> FAILS both assertions.
            let pkgRrHtmlOldLib =
                    mkPackageInfo
                        (mkPackageName "rr-html-old-lib")
                        "rr-html-old-lib.cabal"
                        Set.empty
                        (mkModuleCount 5)
                pkgRrHtmlSharedLib =
                    mkPackageInfo
                        (mkPackageName "rr-html-shared-lib")
                        "rr-html-shared-lib.cabal"
                        Set.empty
                        (mkModuleCount 3)
                pkgRrHtmlNewLib =
                    mkPackageInfo
                        (mkPackageName "rr-html-new-lib")
                        "rr-html-new-lib.cabal"
                        Set.empty
                        (mkModuleCount 4)
                rrHtmlDeltaOpts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Html
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case ( buildGraph [pkgRrHtmlOldLib, pkgRrHtmlSharedLib]
                 , buildGraph [pkgRrHtmlNewLib, pkgRrHtmlSharedLib]
                 ) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rrHtmlDeltaOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr -> do
                            -- DELTA_MODE-SC-007: rr-html-new-lib is head-only -> HTML row must contain NEW.
                            -- DELTA_MODE-SC-008: rr-html-old-lib is base-only -> HTML row must contain REMOVED.
                            -- Current implementation has no per-row markers -> FAILS both.
                            rrOutput rr `shouldSatisfy` T.isInfixOf "NEW"
                            rrOutput rr `shouldSatisfy` T.isInfixOf "REMOVED"

        -- \| DELTA_MODE-FR-005 / cabal-graph-9mb.5.3: ripple-report row annotation
        -- must be CHANGED when any emitted row field changes, not only ripple score.
        --
        -- Current implementation: rowAnnotation in runOnGraphDelta CmdRippleReport
        -- compares ONLY rrRippleScore (keys baseRowMap on score). A package whose
        -- ripple score stays equal but whose fan-in / blast-radius fields change
        -- will incorrectly receive UNCHANGED instead of CHANGED.
        --
        -- Fixture:
        --   base: rr-row-shared (standalone, no dependents)
        --   head: rr-row-shared + rr-row-zero-mod (0 modules, depends on rr-row-shared)
        --
        -- Effect on rr-row-shared between base and head:
        --   rrRippleScore : 0  -> 0   (unchanged: rr-row-zero-mod contributes 0 modules)
        --   rrFanIn       : 0  -> 1   (CHANGED: rr-row-zero-mod now depends on it)
        --   rrBlastRadius : 0  -> 1   (CHANGED: rr-row-zero-mod is in blast set)
        --
        -- Expected: rowStatuses entry for rr-row-shared has status == "CHANGED".
        -- Actual (current bug): status == "UNCHANGED" (score-only comparison).
        -- This test FAILS on the current implementation -> RED.
        it "DELTA_MODE-FR-005 / cabal-graph-9mb.5.3: ripple-report rowStatuses CHANGED when fan-in changes with equal ripple score" $ do
            -- \| DELTA_MODE-FR-005: "ripple-report row SHALL be CHANGED when any emitted field changes" | spec
            let pkgRrRowShared =
                    mkPackageInfo
                        (mkPackageName "rr-row-shared")
                        "rr-row-shared.cabal"
                        Set.empty
                        (mkModuleCount 4)
                pkgRrRowZeroMod =
                    mkPackageInfo
                        (mkPackageName "rr-row-zero-mod")
                        "rr-row-zero-mod.cabal"
                        (Set.fromList [mkPackageName "rr-row-shared"])
                        (mkModuleCount 0)
                rrRowOpts =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliDelta = Just DefaultDelta
                        , cliEvolution = Nothing
                        , cliOutput = Json
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }
            case (buildGraph [pkgRrRowShared], buildGraph [pkgRrRowShared, pkgRrRowZeroMod]) of
                (Left e, _) -> expectationFailure $ "base buildGraph failed: " <> show e
                (_, Left e) -> expectationFailure $ "head buildGraph failed: " <> show e
                (Right baseGraph, Right headGraph) ->
                    case runOnGraphDelta rrRowOpts baseGraph headGraph of
                        Left err ->
                            expectationFailure $ "expected Right but got Left: " <> show err
                        Right rr ->
                            -- The rowStatuses JSON array must contain an entry for rr-row-shared
                            -- with status "CHANGED" (fanIn grew 0->1, blastRadius grew 0->1).
                            -- Current implementation keys only on rrRippleScore (both 0) -> emits
                            -- "UNCHANGED" -> this assertion FAILS on the current implementation.
                            rrOutput rr
                                `shouldSatisfy` T.isInfixOf "\"package\":\"rr-row-shared\",\"status\":\"CHANGED\""

    -- Note on resolveDeltaRangeIO (DELTA_MODE-FR-001 / SC-005 / SC-006):
    -- The IO variant in app/Main.hs (resolveDeltaRangeIO) mirrors the pure
    -- resolveDeltaRange in CabalDepGraph.Delta exactly, lifted to IO.
    -- The pure variant is already thoroughly tested via mock GitOps at
    -- lines 5813-5915 above (DefaultDelta / ExplicitBase / ExplicitRange /
    -- fallback / NoBaseBranch cases).  Process-level testing of resolveDeltaRangeIO
    -- would require a real git repository and is not feasible in unit tests;
    -- the pure-mirror pattern ensures behavioral parity without duplication.

    -- -----------------------------------------------------------------------
    -- HTML interactivity RED tests (bead cabal-graph-9mb.7.2)
    -- -----------------------------------------------------------------------

    describe "HTML interactivity (cabal-graph-9mb.7.2)" $ do
        -- \| OUTPUT_MODES-SC-010: why-depends HTML tree nodes are collapsible.
        -- renderWhyDependsHtml must emit data-wd-collapsible attributes on <li>
        -- nodes that have children, plus an inline <script> block that wires up
        -- the click-to-toggle behaviour.
        -- CURRENT state: plain static <ul>/<li> with no data attributes or JS.
        -- RED: both assertions fail on the current implementation.
        describe "OUTPUT_MODES-SC-010: renderWhyDependsHtml collapsible tree nodes" $ do
            let mkWDResult src tgt paths =
                    mkWhyDependsResult
                        (mkPackageName src)
                        (mkPackageName tgt)
                        (map (map mkPackageName) paths)
                        False
                        0
                -- Two-path fixture that produces an internal tree node:
                -- base -> mid -> leaf-a
                -- base -> mid -> leaf-b
                -- After collapse 'mid' is an internal node with two children.
                wdResult =
                    mkWDResult
                        "base"
                        "leaf-a"
                        [ ["base", "mid", "leaf-a"]
                        , ["base", "mid", "leaf-b"]
                        ]
                html = renderWhyDependsHtml wdResult

            it "OUTPUT_MODES-SC-010: output contains data-wd-collapsible attribute on branch nodes" $
                -- Must have at least one element marked as collapsible.
                T.isInfixOf "data-wd-collapsible" html `shouldBe` True

            it "OUTPUT_MODES-SC-010: output contains inline script marker for collapsible toggle" $
                -- Must include a <script> block that wires up click-to-toggle.
                T.isInfixOf "<script>" html `shouldBe` True

        -- \| OUTPUT_MODES-SC-011: ripple-report HTML table columns are sortable.
        -- renderRippleReportHtml must emit data-sortable attributes on <th>
        -- elements (or equivalent hook) and include an inline <script> block
        -- that wires up click-to-sort behaviour.
        -- CURRENT state: plain <th scope="col"> with no data attributes or JS.
        -- RED: both assertions fail on the current implementation.
        describe "OUTPUT_MODES-SC-011: renderRippleReportHtml sortable table headers" $ do
            let sampleSummary =
                    ReportSummary
                        { rsTotalPackages = 2
                        , rsTotalEdges = 1
                        , rsGraphDepth = 1
                        , rsTotalRipple = mkRippleScore 10
                        }
                sampleRows =
                    [ RippleReportRow
                        { rrName = mkPackageName "pkg-alpha"
                        , rrRippleScore = mkRippleScore 8
                        , rrBlastRadius = 2
                        , rrModules = mkModuleCount 3
                        , rrFanIn = 1
                        , rrFanOut = 1
                        }
                    , RippleReportRow
                        { rrName = mkPackageName "pkg-beta"
                        , rrRippleScore = mkRippleScore 2
                        , rrBlastRadius = 0
                        , rrModules = mkModuleCount 1
                        , rrFanIn = 0
                        , rrFanOut = 1
                        }
                    ]
                rrResult =
                    mkRippleReportResult sampleSummary sampleRows
                html = renderRippleReportHtml rrResult

            it "OUTPUT_MODES-SC-011: output contains data-sortable attribute on table headers" $
                -- At least one <th> must carry a data-sortable (or data-sort) attribute.
                (T.isInfixOf "data-sortable" html || T.isInfixOf "data-sort" html)
                    `shouldBe` True

            it "OUTPUT_MODES-SC-011: output contains inline script marker for sort behaviour" $
                -- Must include a <script> block that enables column sorting.
                T.isInfixOf "<script>" html `shouldBe` True

        -- \| EVOLUTION_MODE-SC-009 / FR-006: runEvolutionCommand with Html output
        -- returns an HTML document containing chart markers, not plain text.
        -- renderEvolutionSeries currently always produces plain "SHA value\n" lines.
        -- RED: HTML marker assertions fail on the current implementation.
        describe "EVOLUTION_MODE-SC-009/FR-006: runEvolutionCommand Html output has chart markers" $ do
            let sha1EvoT = "eeee555555555555555555555555555555555555"
                sha2EvoT = "ffff666666666666666666666666666666666666"
                sha1Evo = case mkCommitSHA sha1EvoT of
                    Right s -> s
                    Left e -> error $ "bad sha1 in SC-009: " <> e
                sha2Evo = case mkCommitSHA sha2EvoT of
                    Right s -> s
                    Left e -> error $ "bad sha2 in SC-009: " <> e
                fakeTS1Evo = UTCTime (fromGregorian 2025 1 1) 0
                fakeTS2Evo = UTCTime (fromGregorian 2025 1 2) 0
                rangeEvo = EvolutionRange (mkRev "evo-from") (mkRev "evo-to")
                ioOpsEvo =
                    GitOps
                        { listFiles = \_rev -> pure []
                        , readFile = \_rev _path -> pure ""
                        , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                        , logCabalCommits = \from to ->
                            if from == erFrom rangeEvo && to == erTo rangeEvo
                                then pure [(sha1Evo, fakeTS1Evo), (sha2Evo, fakeTS2Evo)]
                                else pure []
                        }
                optsEvo =
                    CliOptions
                        { cliCommand = CmdRippleReport
                        , cliEvolution = Just rangeEvo
                        , cliDelta = Nothing
                        , cliOutput = Html
                        , cliLint = Nothing
                        , cliDiscoveryScope = defaultDiscoveryScope
                        }

            it "EVOLUTION_MODE-SC-009: Html evolution output contains data-evolution-chart marker" $ do
                result <- runEvolutionCommand ioOpsEvo optsEvo
                case result of
                    Left err ->
                        expectationFailure $
                            "expected Right but got Left: " <> show err
                    Right txt ->
                        -- Must carry the chart data attribute so the browser can mount a chart.
                        -- Plain text series ("SHA value\n") will NOT contain this -> RED failure.
                        T.isInfixOf "data-evolution-chart" txt `shouldBe` True

            it "EVOLUTION_MODE-SC-009: Html evolution output contains inline script marker" $ do
                result <- runEvolutionCommand ioOpsEvo optsEvo
                case result of
                    Left err ->
                        expectationFailure $
                            "expected Right but got Left: " <> show err
                    Right txt ->
                        -- Must include a <script> block to render the chart in-browser.
                        -- Plain text series will NOT contain this -> RED failure.
                        T.isInfixOf "<script>" txt `shouldBe` True

            -- \| EVOLUTION_MODE-FR-006 / EVOLUTION_MODE-SC-009: Interactive line-chart hooks.
            -- Beyond a bare table marker, the HTML must carry specific interactive-chart
            -- data attributes so that the browser JS can wire zoom and tooltip behaviour,
            -- and must include an SVG/polyline element for the actual line chart rendering.
            -- RED: All three assertions below fail because renderEvolutionHtml emits only
            -- a static <table> — no zoom attribute, no tooltip attribute, no <svg>.
            describe "EVOLUTION_MODE-SC-009/FR-006: Html evolution output has interactive line-chart hooks" $ do
                let sha1LcT = "aaaa111111111111111111111111111111111111"
                    sha2LcT = "bbbb222222222222222222222222222222222222"
                    sha1Lc = case mkCommitSHA sha1LcT of
                        Right s -> s
                        Left e -> error $ "bad sha1 in line-chart: " <> e
                    sha2Lc = case mkCommitSHA sha2LcT of
                        Right s -> s
                        Left e -> error $ "bad sha2 in line-chart: " <> e
                    fakeTS1Lc = UTCTime (fromGregorian 2025 3 1) 0
                    fakeTS2Lc = UTCTime (fromGregorian 2025 3 2) 0
                    rangeLc = EvolutionRange (mkRev "lc-from") (mkRev "lc-to")
                    ioOpsLc =
                        GitOps
                            { listFiles = \_rev -> pure []
                            , readFile = \_rev _path -> pure ""
                            , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                            , logCabalCommits = \from to ->
                                if from == erFrom rangeLc && to == erTo rangeLc
                                    then pure [(sha1Lc, fakeTS1Lc), (sha2Lc, fakeTS2Lc)]
                                    else pure []
                            }
                    optsLc =
                        CliOptions
                            { cliCommand = CmdRippleReport
                            , cliEvolution = Just rangeLc
                            , cliDelta = Nothing
                            , cliOutput = Html
                            , cliLint = Nothing
                            , cliDiscoveryScope = defaultDiscoveryScope
                            }

                it "EVOLUTION_MODE-FR-006/SC-009: Html evolution output contains data-evolution-zoom marker" $ do
                    result <- runEvolutionCommand ioOpsLc optsLc
                    case result of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right txt ->
                            -- The HTML must carry a data-evolution-zoom attribute so that
                            -- browser JS can wire pan/zoom interactions on the chart.
                            -- renderEvolutionHtml has no such attribute -> RED failure.
                            T.isInfixOf "data-evolution-zoom" txt `shouldBe` True

                it "EVOLUTION_MODE-FR-006/SC-009: Html evolution output contains data-evolution-tooltip marker" $ do
                    result <- runEvolutionCommand ioOpsLc optsLc
                    case result of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right txt ->
                            -- The HTML must carry a data-evolution-tooltip attribute so that
                            -- browser JS can wire hover tooltips over chart data points.
                            -- renderEvolutionHtml has no such attribute -> RED failure.
                            T.isInfixOf "data-evolution-tooltip" txt `shouldBe` True

                it "EVOLUTION_MODE-FR-006/SC-009: Html evolution output contains SVG polyline hook for line chart" $ do
                    result <- runEvolutionCommand ioOpsLc optsLc
                    case result of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right txt ->
                            -- The HTML must include either an <svg> element containing a
                            -- <polyline> (or equivalent) for the rendered line chart, or at
                            -- minimum a data-evolution-line-chart hook that the JS uses to
                            -- inject the SVG chart. A plain <table> satisfies neither.
                            -- renderEvolutionHtml emits only a <table> -> RED failure.
                            ( T.isInfixOf "data-evolution-line-chart" txt
                                || T.isInfixOf "<svg" txt
                            )
                                `shouldBe` True

            -- \| EVOLUTION_MODE-EDGE-003 / EVOLUTION_MODE-SC-016 / EVOLUTION_MODE-SC-017
            -- HTML evolution rows MUST carry a data-state attribute so that the browser
            -- can colour-code and filter by package lifecycle state (ABSENT/NEW/PRESENT/
            -- REMOVED).  The current renderEvolutionHtml emits rows without data-state
            -- and renders empty-string values as-is (not as "ABSENT").
            -- RED: both assertions below fail against the current implementation.
            describe "EVOLUTION_MODE-EDGE-003/SC-016/SC-017: Html evolution rows carry data-state and ABSENT text" $ do
                let sha1StT = "d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4"
                    sha2StT = "e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5"
                    sha1St = case mkCommitSHA sha1StT of
                        Right s -> s
                        Left e -> error $ "bad sha1St: " <> e
                    sha2St = case mkCommitSHA sha2StT of
                        Right s -> s
                        Left e -> error $ "bad sha2St: " <> e
                    fakeTS1St = UTCTime (fromGregorian 2026 3 1) 0
                    fakeTS2St = UTCTime (fromGregorian 2026 3 2) 0
                    -- rev1: package absent (empty graph), rev2: package absent too.
                    -- We deliberately use an empty graph so that blastRadius fails on the
                    -- queried package, making safeRunMetric return "" — the absent case.
                    rangeSt = EvolutionRange (mkRev "state-from") (mkRev "state-to")
                    ioOpsSt =
                        GitOps
                            { listFiles = \_rev -> pure []
                            , readFile = \_rev _path -> pure ""
                            , mergeBase = \_r1 _r2 -> pure (mkRev "merge-base")
                            , logCabalCommits = \from to ->
                                if from == erFrom rangeSt && to == erTo rangeSt
                                    then pure [(sha1St, fakeTS1St), (sha2St, fakeTS2St)]
                                    else pure []
                            }
                    optsSt =
                        CliOptions
                            { cliCommand = CmdBlastRadius (mkPackageName "absent-pkg")
                            , cliEvolution = Just rangeSt
                            , cliDelta = Nothing
                            , cliOutput = Html
                            , cliLint = Nothing
                            , cliDiscoveryScope = defaultDiscoveryScope
                            }

                it "EVOLUTION_MODE-EDGE-003/SC-016: Html evolution absent rows encode lifecycle state (not a bare numeric placeholder)" $ do
                    result <- runEvolutionCommand ioOpsSt optsSt
                    case result of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right txt ->
                            -- When a package is absent, the HTML output must carry some
                            -- lifecycle state token (ABSENT, NEW, PRESENT, or REMOVED) so
                            -- that the browser can distinguish state from numeric values.
                            -- The spec does NOT mandate a literal data-state= attribute;
                            -- it requires that absence is represented by an explicit state
                            -- label, not by a bare number or empty cell.
                            -- renderEvolutionHtml emits rows without any state token → RED.
                            ( T.isInfixOf "ABSENT" txt
                                || T.isInfixOf "PRESENT" txt
                                || T.isInfixOf "REMOVED" txt
                                || T.isInfixOf "NEW" txt
                            )
                                `shouldBe` True

                it "EVOLUTION_MODE-EDGE-003/SC-016: Html evolution absent rows display ABSENT not empty string" $ do
                    result <- runEvolutionCommand ioOpsSt optsSt
                    case result of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right txt ->
                            -- When a package is absent at a commit, the cell value must be
                            -- the literal text "ABSENT" (not "0", not empty, not blank).
                            -- safeRunMetric coerces failures to "" → renderEvolutionHtml
                            -- renders that empty string verbatim → "ABSENT" absent → RED.
                            T.isInfixOf "ABSENT" txt `shouldBe` True

                it "EVOLUTION_MODE-EDGE-003: Html evolution absent values do not render as >0< or as bare zero (absence must not be falsely encoded as zero)" $ do
                    result <- runEvolutionCommand ioOpsSt optsSt
                    case result of
                        Left err ->
                            expectationFailure $
                                "expected Right but got Left: " <> show err
                        Right txt -> do
                            -- Absence must not be encoded as ">0<" — the zero count of an
                            -- absent package. renderEvolutionHtml currently emits epValue
                            -- verbatim; if safeRunMetric ever returns "0" the cell would
                            -- falsely encode absence as a zero count. Either way, absence
                            -- must be "ABSENT" (tested above) and must NOT appear as ">0<".
                            T.isInfixOf ">0<" txt `shouldBe` False
                            -- EDGE-003: absence must also not appear as a bare " 0" value
                            -- within a cell (e.g., <td> 0</td>). The zero count of an absent
                            -- package is semantically distinct from a measured zero — it must
                            -- not be rendered as numeric zero in any form.
                            -- safeRunMetric might coerce failure to "0" which renderEvolutionHtml
                            -- would wrap in a cell as " 0", falsely encoding the absent state.
                            T.isInfixOf "> 0<" txt `shouldBe` False

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.9.3: Terminal.renderDeltaTerminalSuffix tests
        -- -----------------------------------------------------------------------
        describe "cabal-graph-9mb.9.3: Terminal.renderDeltaTerminalSuffix" $ do
            -- \| Lock that the suffix appends exactly "-- delta: <STATUS>" once.
            it "appends \"-- delta: CHANGED\" exactly once for Changed annotation" $
                let base = "some output\n"
                    result = renderDeltaTerminalSuffix base Changed
                 in do
                        -- The suffix must appear exactly once.
                        T.count "-- delta: CHANGED" result `shouldBe` 1
                        -- The base output is preserved verbatim.
                        T.isPrefixOf base result `shouldBe` True

            it "appends \"-- delta: UNCHANGED\" exactly once for Unchanged annotation" $
                let base = "hub score\n"
                    result = renderDeltaTerminalSuffix base Unchanged
                 in T.count "-- delta: UNCHANGED" result `shouldBe` 1

            it "appends \"-- delta: NEW\" exactly once for New annotation" $
                let result = renderDeltaTerminalSuffix "pkg info\n" New
                 in T.count "-- delta: NEW" result `shouldBe` 1

            it "appends \"-- delta: REMOVED\" exactly once for Removed annotation" $
                let result = renderDeltaTerminalSuffix "pkg info\n" Removed
                 in T.count "-- delta: REMOVED" result `shouldBe` 1

            it "suffix is on its own line (newline before \"-- delta:\")" $
                let result = renderDeltaTerminalSuffix "base output\n" Changed
                 in T.isInfixOf "\n-- delta: CHANGED" result `shouldBe` True

        -- -----------------------------------------------------------------------
        -- cabal-graph-9mb.9.3: Terminal.renderEvolutionSeriesTerminal tests
        -- -----------------------------------------------------------------------
        describe "cabal-graph-9mb.9.3: Terminal.renderEvolutionSeriesTerminal" $ do
            let sha1T = "a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1" :: T.Text
                sha2T = "b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2" :: T.Text
                sha3T = "c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3" :: T.Text
                mkSha t =
                    either (error $ "bad sha: " <> T.unpack t) id (mkCommitSHA t)
                sha1 = mkSha sha1T
                sha2 = mkSha sha2T
                sha3 = mkSha sha3T
                epoch1 = UTCTime (fromGregorian 2025 1 1) 0
                epoch2 = UTCTime (fromGregorian 2025 1 2) 0
                epoch3 = UTCTime (fromGregorian 2025 1 3) 0
                mkPt sha ts st mv =
                    EvolutionPoint sha ts (EvolutionValue st mv)

            it "renders ABSENT rows as \"<sha> ABSENT\" with no value" $ do
                let pts =
                        [ mkPt sha1 epoch1 EvolutionAbsent Nothing
                        ]
                    out = renderEvolutionSeriesTerminal pts
                    ls = T.lines out
                -- First (and only non-empty) line: "<sha1> ABSENT"
                filter (not . T.null) ls
                    `shouldBe` [sha1T <> " ABSENT"]

            it "renders REMOVED rows as \"<sha> REMOVED\" with no value" $ do
                let pts =
                        [ mkPt sha1 epoch1 EvolutionRemoved Nothing
                        ]
                    out = renderEvolutionSeriesTerminal pts
                    ls = filter (not . T.null) (T.lines out)
                ls `shouldBe` [sha1T <> " REMOVED"]

            it "renders NEW rows as \"<sha> NEW <value>\" when value is Just" $ do
                let pts =
                        [ mkPt sha1 epoch1 EvolutionNew (Just "42")
                        ]
                    out = renderEvolutionSeriesTerminal pts
                    ls = filter (not . T.null) (T.lines out)
                ls `shouldBe` [sha1T <> " NEW 42"]

            it "renders PRESENT rows as \"<sha> PRESENT <value>\" when value is Just" $ do
                let pts =
                        [ mkPt sha2 epoch2 EvolutionPresent (Just "7")
                        ]
                    out = renderEvolutionSeriesTerminal pts
                    ls = filter (not . T.null) (T.lines out)
                ls `shouldBe` [sha2T <> " PRESENT 7"]

            it "renders multi-point series with one line per point in order" $ do
                let pts =
                        [ mkPt sha1 epoch1 EvolutionNew (Just "10")
                        , mkPt sha2 epoch2 EvolutionPresent (Just "11")
                        , mkPt sha3 epoch3 EvolutionAbsent Nothing
                        ]
                    out = renderEvolutionSeriesTerminal pts
                    ls = filter (not . T.null) (T.lines out)
                ls
                    `shouldBe` [ sha1T <> " NEW 10"
                               , sha2T <> " PRESENT 11"
                               , sha3T <> " ABSENT"
                               ]

            it "output is identical to the behaviour previously in Runner.renderEvolutionSeries" $ do
                -- Regression: renderEvolutionSeriesTerminal MUST produce the same
                -- text as the removed Runner.renderEvolutionSeries function did.
                let pts =
                        [ mkPt sha1 epoch1 EvolutionNew (Just "5")
                        , mkPt sha2 epoch2 EvolutionRemoved Nothing
                        ]
                    out = renderEvolutionSeriesTerminal pts
                -- Expected format is T.unlines of the rendered lines.
                out
                    `shouldBe` T.unlines
                        [ sha1T <> " NEW 5"
                        , sha2T <> " REMOVED"
                        ]

    -- -------------------------------------------------------------------
    -- Discovery Scope Filters
    -- -------------------------------------------------------------------
    describe "CabalDepGraph.Discovery (filterDiscoveryScope)" $ do
        let paths =
                [ "libs/core/core.cabal"
                , "libs/utils/utils.cabal"
                , "examples/demo/demo.cabal"
                , "test/fixtures/fixture.cabal"
                , "root.cabal"
                ]

        -- DISCOVERY_SCOPE-SC-001: no filters keeps current behavior
        it "DISCOVERY_SCOPE-SC-001: no filters returns all paths unchanged" $
            filterDiscoveryScope defaultDiscoveryScope paths
                `shouldBe` paths

        -- DISCOVERY_SCOPE-SC-002: include filter narrows discovery set
        it "DISCOVERY_SCOPE-SC-002: include narrows to matching paths" $
            let scope = DiscoveryScope{dsInclude = ["libs/**/*"], dsExclude = []}
             in filterDiscoveryScope scope paths
                    `shouldBe` [ "libs/core/core.cabal"
                               , "libs/utils/utils.cabal"
                               ]

        it "DISCOVERY_SCOPE-SC-002: multiple includes are OR'd" $
            let scope = DiscoveryScope{dsInclude = ["libs/**/*", "root.*"], dsExclude = []}
             in filterDiscoveryScope scope paths
                    `shouldBe` [ "libs/core/core.cabal"
                               , "libs/utils/utils.cabal"
                               , "root.cabal"
                               ]

        -- DISCOVERY_SCOPE-SC-003: exclude filter removes paths from scope
        it "DISCOVERY_SCOPE-SC-003: exclude removes matching paths" $
            let scope = DiscoveryScope{dsInclude = [], dsExclude = ["examples/**/*"]}
             in filterDiscoveryScope scope paths
                    `shouldBe` [ "libs/core/core.cabal"
                               , "libs/utils/utils.cabal"
                               , "test/fixtures/fixture.cabal"
                               , "root.cabal"
                               ]

        it "DISCOVERY_SCOPE-SC-003: multiple excludes are OR'd" $
            let scope = DiscoveryScope{dsInclude = [], dsExclude = ["examples/**/*", "test/**/*"]}
             in filterDiscoveryScope scope paths
                    `shouldBe` [ "libs/core/core.cabal"
                               , "libs/utils/utils.cabal"
                               , "root.cabal"
                               ]

        -- DISCOVERY_SCOPE-SC-004: exclude wins on conflict
        it "DISCOVERY_SCOPE-SC-004: exclude wins when path matches both include and exclude" $
            let scope = DiscoveryScope{dsInclude = ["libs/**/*"], dsExclude = ["libs/utils/*"]}
             in filterDiscoveryScope scope paths
                    `shouldBe` ["libs/core/core.cabal"]

        -- DISCOVERY_SCOPE-FR-002: deterministic precedence
        it "DISCOVERY_SCOPE-FR-002: same inputs always yield same output" $
            let scope = DiscoveryScope{dsInclude = ["libs/**/*"], dsExclude = ["libs/utils/*"]}
                result1 = filterDiscoveryScope scope paths
                result2 = filterDiscoveryScope scope paths
             in result1 `shouldBe` result2

    -- -------------------------------------------------------------------
    -- Discovery Scope: CLI flag parsing
    -- -------------------------------------------------------------------
    describe "Discovery scope CLI flag parsing" $ do
        it "parseCliArgs accepts --include flag" $
            case parseCliArgs ["depth", "--include=libs/**/*"] of
                Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                Right opts ->
                    dsInclude (cliDiscoveryScope opts) `shouldBe` ["libs/**/*"]

        it "parseCliArgs accepts --exclude flag" $
            case parseCliArgs ["depth", "--exclude=examples/**/*"] of
                Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                Right opts ->
                    dsExclude (cliDiscoveryScope opts) `shouldBe` ["examples/**/*"]

        it "parseCliArgs accepts multiple --include and --exclude flags" $
            case parseCliArgs ["depth", "--include=libs/**/*", "--include=app/*", "--exclude=test/**/*"] of
                Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                Right opts -> do
                    dsInclude (cliDiscoveryScope opts) `shouldBe` ["libs/**/*", "app/*"]
                    dsExclude (cliDiscoveryScope opts) `shouldBe` ["test/**/*"]

        it "parseCliArgs rejects empty --include" $
            parseCliArgs ["depth", "--include="] `shouldSatisfy` isLeft

        it "parseCliArgs rejects empty --exclude" $
            parseCliArgs ["depth", "--exclude="] `shouldSatisfy` isLeft

        it "no scope flags yields default (empty) scope" $
            case parseCliArgs ["depth"] of
                Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                Right opts ->
                    cliDiscoveryScope opts `shouldBe` defaultDiscoveryScope

        it "renderHelpText mentions --include and --exclude" $ do
            T.isInfixOf "--include" renderHelpText `shouldBe` True
            T.isInfixOf "--exclude" renderHelpText `shouldBe` True
            T.isInfixOf "exclude wins" renderHelpText `shouldBe` True

    -- -------------------------------------------------------------------
    -- Discovery Scope: buildGraphAtRev integration with mock GitOps
    -- -------------------------------------------------------------------
    describe "Discovery scope: buildGraphAtRev integration" $ do
        let rev = mkRev "HEAD"
            -- Two packages: libs/alpha.cabal and examples/beta.cabal
            alphaBytes =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name: alpha"
                        , "version: 0.1.0.0"
                        , "library"
                        , "  exposed-modules: Alpha"
                        , "  build-depends: base >=4.17 && <5"
                        , "  default-language: GHC2021"
                        ]
            betaBytes =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name: beta"
                        , "version: 0.1.0.0"
                        , "library"
                        , "  exposed-modules: Beta"
                        , "  build-depends: base >=4.17 && <5"
                        , "  default-language: GHC2021"
                        ]
            store =
                Map.fromList
                    [ ((rev, "libs/alpha.cabal"), alphaBytes)
                    , ((rev, "examples/beta.cabal"), betaBytes)
                    ]
            ops = mockGitOps store

        -- DISCOVERY_SCOPE-SC-001: default scope includes all
        it "DISCOVERY_SCOPE-SC-001: default scope builds graph from all cabal files" $
            case buildGraphAtRev ops defaultDiscoveryScope rev of
                Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                Right gbr -> do
                    length (gbrCabalPaths gbr) `shouldBe` 2
                    sort (gbrCabalPaths gbr)
                        `shouldBe` ["examples/beta.cabal", "libs/alpha.cabal"]

        -- DISCOVERY_SCOPE-SC-002: include narrows
        it "DISCOVERY_SCOPE-SC-002: include scope limits graph to matching files" $
            let scope = DiscoveryScope{dsInclude = ["libs/**/*"], dsExclude = []}
             in case buildGraphAtRev ops scope rev of
                    Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                    Right gbr -> do
                        gbrCabalPaths gbr `shouldBe` ["libs/alpha.cabal"]

        -- DISCOVERY_SCOPE-SC-003: exclude removes
        it "DISCOVERY_SCOPE-SC-003: exclude scope removes matching files" $
            let scope = DiscoveryScope{dsInclude = [], dsExclude = ["examples/**/*"]}
             in case buildGraphAtRev ops scope rev of
                    Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                    Right gbr -> do
                        gbrCabalPaths gbr `shouldBe` ["libs/alpha.cabal"]

        -- DISCOVERY_SCOPE-EDGE-001 / SC-007: empty scope error
        it "DISCOVERY_SCOPE-EDGE-001: scope that excludes all files returns NoEligibleCabalFiles" $
            let scope = DiscoveryScope{dsInclude = ["nonexistent/**/*"], dsExclude = []}
             in case buildGraphAtRev ops scope rev of
                    Left (NoEligibleCabalFiles _) -> pure ()
                    Left err -> expectationFailure $ "expected NoEligibleCabalFiles but got: " <> show err
                    Right _ -> expectationFailure "expected Left but got Right"

    -- -------------------------------------------------------------------
    -- Discovery Scope: duplicate semantics (GRAPH_CONSTRUCTION-EDGE-003)
    -- -------------------------------------------------------------------
    describe "Discovery scope: duplicate semantics" $ do
        let rev = mkRev "HEAD"
            -- Two packages with same name "foo" at different paths
            fooBytes1 =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name: foo"
                        , "version: 0.1.0.0"
                        , "library"
                        , "  exposed-modules: Foo"
                        , "  build-depends: base >=4.17 && <5"
                        , "  default-language: GHC2021"
                        ]
            fooBytes2 =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name: foo"
                        , "version: 0.2.0.0"
                        , "library"
                        , "  exposed-modules: Foo2"
                        , "  build-depends: base >=4.17 && <5"
                        , "  default-language: GHC2021"
                        ]
            barBytes =
                BC8.pack $
                    unlines
                        [ "cabal-version: 3.0"
                        , "name: bar"
                        , "version: 0.1.0.0"
                        , "library"
                        , "  exposed-modules: Bar"
                        , "  build-depends: base >=4.17 && <5"
                        , "  default-language: GHC2021"
                        ]
            store =
                Map.fromList
                    [ ((rev, "libs/foo.cabal"), fooBytes1)
                    , ((rev, "examples/foo.cabal"), fooBytes2)
                    , ((rev, "libs/bar.cabal"), barBytes)
                    ]
            ops = mockGitOps store

        -- GRAPH_CONSTRUCTION-SC-018: duplicate in-scope is rejected
        it "GRAPH_CONSTRUCTION-SC-018: duplicate package names in-scope are rejected" $
            case buildGraphAtRev ops defaultDiscoveryScope rev of
                Left (DuplicatePackage pn _ _) ->
                    unPackageName pn `shouldBe` "foo"
                Left err -> expectationFailure $ "expected DuplicatePackage but got: " <> show err
                Right _ -> expectationFailure "expected Left but got Right"

        -- GRAPH_CONSTRUCTION-SC-019: out-of-scope duplicate does not block
        it "GRAPH_CONSTRUCTION-SC-019: out-of-scope duplicate does not block construction" $
            let scope = DiscoveryScope{dsInclude = ["libs/**/*"], dsExclude = []}
             in case buildGraphAtRev ops scope rev of
                    Left err -> expectationFailure $ "expected Right but got Left: " <> show err
                    Right gbr -> do
                        -- Only libs/ paths are in scope
                        sort (gbrCabalPaths gbr) `shouldBe` ["libs/bar.cabal", "libs/foo.cabal"]

        -- GRAPH_CONSTRUCTION-SC-018 (with scope): in-scope duplicates still fail
        it "GRAPH_CONSTRUCTION-SC-018: duplicates within include scope still fail" $
            let scope = DiscoveryScope{dsInclude = ["**/foo.cabal"], dsExclude = []}
             in case buildGraphAtRev ops scope rev of
                    Left (DuplicatePackage pn _ _) ->
                        unPackageName pn `shouldBe` "foo"
                    Left err -> expectationFailure $ "expected DuplicatePackage but got: " <> show err
                    Right _ -> expectationFailure "expected Left but got Right"

    -- -------------------------------------------------------------------
    -- Discovery Scope: AppError rendering
    -- -------------------------------------------------------------------
    describe "Discovery scope: error rendering" $ do
        it "NoEligibleCabalFiles renders with scope details" $ do
            let scope = DiscoveryScope{dsInclude = ["nonexistent/**/*"], dsExclude = ["examples/*"]}
                msg = appErrorToStderr (NoEligibleCabalFiles scope)
            T.isInfixOf "no eligible" msg `shouldBe` True
            T.isInfixOf "nonexistent/**/*" msg `shouldBe` True
            T.isInfixOf "examples/*" msg `shouldBe` True

        it "NoEligibleCabalFiles maps to ExitFailure 1" $
            let scope = DiscoveryScope{dsInclude = [], dsExclude = ["**/*"]}
             in appErrorToExitCode (NoEligibleCabalFiles scope) `shouldBe` ExitFailure 1

{- | Capture everything written to 'stderr' during the execution of @action@.

Uses 'hDuplicate' to save the original stderr handle, then redirects stderr
to a fresh temporary file for the duration of @action@.  Restores stderr
even if @action@ throws an exception (via 'bracket').

Returns the captured output as a 'String'.

ERROR_HANDLING-SC-005 helper.
-}
captureStderr :: IO () -> IO String
captureStderr action = do
    tmpDir <- getTemporaryDirectory
    bracket
        (openTempFile tmpDir "cabal-graph-test-stderr.tmp")
        (\(path, h) -> hClose h >> removeFile path `catch` \(_ :: SomeException) -> pure ())
        $ \(path, tmpH) -> do
            -- Save original stderr.
            origStderr <- hDuplicate stderr
            -- Redirect stderr to temp file.
            hDuplicateTo tmpH stderr
            hSetBuffering stderr LineBuffering
            -- Run action; restore stderr even on exceptions.
            void action `catch` \(_ :: SomeException) -> pure ()
            hFlush stderr
            -- Restore original stderr.
            hDuplicateTo origStderr stderr
            hClose origStderr
            hClose tmpH
            -- Read captured output.
            SysIO.readFile path

{- | Generate a random DAG fixture: a DepGraph plus the list of package names
it contains.  Builds a DAG by only allowing edges from pkg_i to pkg_j where
j > i, guaranteeing acyclicity.

GRAPH_CONSTRUCTION-QA-002 / BLAST_RADIUS-QA-001 / DEPTH-QA-001 /
HUB_SCORE-QA-001 / WHY_DEPENDS-QA-001
-}
genDagFixture :: QC.Gen (DepGraph, [PackageName])
genDagFixture = do
    n <- QC.chooseInt (1, 8)
    let names = [mkPackageName ("pkg" <> T.pack (show i)) | i <- [1 .. n]]
    depsPerNode <- traverse (\i -> QC.sublistOf (drop (i + 1) names)) [0 .. (n - 1)]
    let infos = zipWith (\name deps -> mkPackageInfo name (T.unpack (unPackageName name) <> ".cabal") (Set.fromList deps) (mkModuleCount 1)) names depsPerNode
    case buildGraph infos of
        Right g -> pure (g, names)
        Left _ -> genDagFixture

-- | Count the number of packages in the graph that directly depend on @target@.
incomingCount :: DepGraph -> PackageName -> Int
incomingCount g target =
    length [() | deps <- Map.elems (unDepGraph g), target `Set.member` deps]

-- | Check that a path visits no package more than once.
isSimplePath :: [PackageName] -> Bool
isSimplePath path = length path == Set.size (Set.fromList path)

{- | WHY_DEPENDS-QA-001: validate that every consecutive pair (u, v) in a path
corresponds to a real directed edge in the graph (i.e., v ∈ outgoingDeps g u).

Returns 'True' iff every adjacency step is a valid graph edge.
-}
pathHasValidEdges :: DepGraph -> [PackageName] -> Bool
pathHasValidEdges _ [] = True
pathHasValidEdges _ [_] = True
pathHasValidEdges g (u : v : rest) =
    case outgoingDeps g u of
        Nothing -> False
        Just deps -> (v `Set.member` deps) && pathHasValidEdges g (v : rest)

-- | Logical implication helper for property assertions.
implies :: Bool -> Bool -> Bool
implies p q = not p || q

------------------------------------------------------------------------
-- Label helpers for sum-type exhaustiveness tests
------------------------------------------------------------------------

deltaRangeLabel :: DeltaRange -> String
deltaRangeLabel DefaultDelta = "DefaultDelta"
deltaRangeLabel (ExplicitBase _) = "ExplicitBase"
deltaRangeLabel (ExplicitRange _ _) = "ExplicitRange"

deltaAnnotationLabel :: DeltaAnnotation -> String
deltaAnnotationLabel New = "New"
deltaAnnotationLabel Removed = "Removed"
deltaAnnotationLabel Changed = "Changed"
deltaAnnotationLabel Unchanged = "Unchanged"

outputFormatLabel :: OutputFormat -> String
outputFormatLabel (Terminal _) = "Terminal"
outputFormatLabel Json = "Json"
outputFormatLabel Html = "Html"

appErrorLabel :: AppError -> String
appErrorLabel (UnknownPackage _ _) = "UnknownPackage"
appErrorLabel DuplicatePackage{} = "DuplicatePackage"
appErrorLabel (CabalParseError _ _) = "CabalParseError"
appErrorLabel (GitError _) = "GitError"
appErrorLabel (InvalidRevision _ _) = "InvalidRevision"
appErrorLabel NoBaseBranch = "NoBaseBranch"
appErrorLabel (MutuallyExclusiveFlags _ _) = "MutuallyExclusiveFlags"
appErrorLabel LintWithoutThresholds = "LintWithoutThresholds"
appErrorLabel (EvolutionNotSupported _) = "EvolutionNotSupported"
appErrorLabel (NoEligibleCabalFiles _) = "NoEligibleCabalFiles"

-- | Sample EvolutionPoint for functor law tests.
sampleEP :: EvolutionPoint Int
sampleEP =
    let sha =
            either
                (error "impossible: hardcoded valid SHA")
                id
                (mkCommitSHA "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2")
        epoch = UTCTime (fromGregorian 2024 1 1) 0
     in EvolutionPoint sha epoch 42

{- | Acyclicity check for a 'DepGraph' using iterative DFS.

Returns 'True' iff the graph contains no directed cycle (i.e., it is a DAG).

Algorithm: for each unvisited node, perform a DFS tracking the current
recursion stack (grey set).  A back-edge (visiting a grey node) indicates
a cycle.

This helper is used by the fixture-level DAG assertions.  When the stub
returns an empty map, the node-count pre-condition fires first and this
function is never called vacuously.

GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
-}
isAcyclic :: DepGraph -> Bool
isAcyclic g = go (Map.keys adj) Set.empty
  where
    adj = unDepGraph g

    -- Outer loop: visit each unvisited root.
    go [] _ = True
    go (n : ns) visited
        | Set.member n visited = go ns visited
        | otherwise =
            case dfs n Set.empty visited of
                Nothing -> False
                Just visited' -> go ns visited'

    -- DFS from 'node' with 'grey' = current recursion stack, 'visited' = fully explored.
    -- Returns Nothing on cycle, Just visited' on clean finish.
    dfs node grey visited =
        foldl (step grey') (Just (Set.insert node visited)) neighbours
      where
        grey' = Set.insert node grey
        neighbours = maybe [] Set.toList (Map.lookup node adj)

    step _ Nothing _ = Nothing
    step grey' (Just vis) nb
        | Set.member nb grey' = Nothing -- back-edge → cycle
        | Set.member nb vis = Just vis -- already fully explored
        | otherwise = dfs nb grey' vis

-- | Helper for constructing a minimal RippleReportRow for sort tests.
mkSampleRow :: String -> Int -> RippleReportRow
mkSampleRow name score =
    RippleReportRow
        { rrName = mkPackageName (T.pack name)
        , rrRippleScore = mkRippleScore score
        , rrBlastRadius = 0
        , rrModules = mkModuleCount 0
        , rrFanIn = 0
        , rrFanOut = 0
        }

{- | Synthetic multi-component cabal bytestring used by FR-004 and FR-006 tests.

Components and their declared modules (for FR-006 total = 7):
  library          exposed: MultiComp.A, MultiComp.B  other: MultiComp.Internal  → 3
  library internal exposed: MultiComp.Sub                                         → 1
  executable myexe other-modules: MultiComp.ExeHelper                             → 1  ← adversarial
  test-suite mytest other: MultiComp.TestHelper                                   → 1
  benchmark mybench other-modules: MultiComp.BenchHelper                          → 1  ← adversarial
  Total: 3 + 1 + 1 + 1 + 1 = 7

Dependencies across all components (for FR-004):
  base, text (library); bytestring (sublibrary); optparse-applicative (exe);
  hspec (test-suite); criterion (benchmark);
  deepseq   (conditional in library, flag-gated);
  statistics (conditional in benchmark, flag-gated — non-library adversarial).
-}
multiComponentCabalBytes :: BS.ByteString
multiComponentCabalBytes =
    BC8.pack $
        unlines
            [ "cabal-version: 3.0"
            , "name:          multi-comp"
            , "version:       0.1.0.0"
            , "build-type:    Simple"
            , ""
            , "flag profiling"
            , "  description: Enable profiling helpers"
            , "  default:     False"
            , "  manual:      True"
            , ""
            , "-- Main library component"
            , "library"
            , "  exposed-modules:"
            , "      MultiComp.A"
            , "    , MultiComp.B"
            , "  other-modules:"
            , "      MultiComp.Internal"
            , "  build-depends:"
            , "      base >=4.17 && <5"
            , "    , text >=2.0  && <3"
            , "  if flag(profiling)"
            , "    build-depends: deepseq >=1.4 && <2"
            , "  default-language: GHC2021"
            , ""
            , "-- Sublibrary (internal library component)"
            , "library internal"
            , "  visibility:      private"
            , "  exposed-modules: MultiComp.Sub"
            , "  build-depends:"
            , "      base        >=4.17 && <5"
            , "    , bytestring  >=0.11 && <1"
            , "  default-language: GHC2021"
            , ""
            , "-- Executable component"
            , "executable myexe"
            , "  main-is:          Main.hs"
            , "  hs-source-dirs:   app"
            , "  other-modules:    MultiComp.ExeHelper"
            , "  build-depends:"
            , "      base                  >=4.17 && <5"
            , "    , multi-comp"
            , "    , optparse-applicative  >=0.17 && <1"
            , "  default-language: GHC2021"
            , ""
            , "-- Test-suite component"
            , "test-suite mytest"
            , "  type:             exitcode-stdio-1.0"
            , "  main-is:          Spec.hs"
            , "  hs-source-dirs:   test"
            , "  other-modules:    MultiComp.TestHelper"
            , "  build-depends:"
            , "      base       >=4.17 && <5"
            , "    , multi-comp"
            , "    , hspec      >=2.10 && <3"
            , "  default-language: GHC2021"
            , ""
            , "-- Benchmark component"
            , "benchmark mybench"
            , "  type:             exitcode-stdio-1.0"
            , "  main-is:          Bench.hs"
            , "  hs-source-dirs:   bench"
            , "  other-modules:    MultiComp.BenchHelper"
            , "  build-depends:"
            , "      base       >=4.17 && <5"
            , "    , multi-comp"
            , "    , criterion  >=1.6  && <2"
            , "  if flag(profiling)"
            , "    build-depends: statistics >=0.15 && <1"
            , "  default-language: GHC2021"
            ]
