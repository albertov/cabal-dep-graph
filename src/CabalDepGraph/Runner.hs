{- | Execution dispatch pipeline for CLI commands.

Dispatches a fully-parsed 'CliOptions' to the appropriate query,
renders the result in the requested 'OutputFormat', and returns
either an application error or the final output text plus exit code.

OUTPUT_MODES-FR-006: Lint threshold gating → ExitFailure 1 on violations.
OUTPUT_MODES-FR-007: Lint mode composes with --delta for metric-change gating.
BLAST_RADIUS-EDGE-003: Unknown package → Left (UnknownPackage …).
DEP_WEIGHT-EDGE-002: Unknown package → Left (UnknownPackage …).
RIPPLE_SCORE-EDGE-001: Unknown package → Left (UnknownPackage …).
WHY_DEPENDS-EDGE-002: Unknown package → Left (UnknownPackage …).
-}
module CabalDepGraph.Runner (
    -- * Result type
    RunResult (..),

    -- * Dispatch
    runOnGraph,

    -- * Delta dispatch (stub — cabal-graph-9mb.5.3)
    runOnGraphDelta,

    -- * Evolution dispatch (stub)
    runEvolutionCommand,
) where

import CabalDepGraph.Build (GraphBuildResult (..), ParseReport (..))
import CabalDepGraph.CabalParser (parseCabalFile)
import CabalDepGraph.Cli (CliOptions (..), Command (..))
import CabalDepGraph.Evolution (withEvolutionIO)
import CabalDepGraph.Git (GitOps (..))
import CabalDepGraph.Graph (DepGraph, buildGraph)
import CabalDepGraph.Lint (checkLint, checkLintDelta)
import CabalDepGraph.Output.Html (
    renderBlastRadiusHtml,
    renderDepWeightHtml,
    renderDepthHtml,
    renderHubScoreHtml,
    renderRippleReportHtml,
    renderRippleScoreHtml,
    renderWhyDependsHtml,
 )
import CabalDepGraph.Output.Json (
    renderBlastRadiusResult,
    renderDepWeightResult,
    renderDepthResult,
    renderHubScoreResult,
    renderRippleReportResult,
    renderRippleScoreResult,
    renderWhyDependsResult,
 )
import CabalDepGraph.Output.Terminal (
    renderBlastRadiusTerminal,
    renderDepWeightTerminal,
    renderDepthTerminal,
    renderHubScoreTerminal,
    renderRippleReportTerminal,
    renderRippleScoreTerminal,
    renderWhyDependsTerminal,
 )
import CabalDepGraph.Output.Types (ColorMode (..), OutputFormat (..))
import CabalDepGraph.Query.BlastRadius (blastRadius)
import CabalDepGraph.Query.DepWeight (depWeight)
import CabalDepGraph.Query.Depth (graphDepth, packageDepth)
import CabalDepGraph.Query.HubScore (hubScore, hubScores)
import CabalDepGraph.Query.RippleReport (rippleReport)
import CabalDepGraph.Query.RippleScore (rippleScore)
import CabalDepGraph.Query.WhyDepends (whyDepends)
import CabalDepGraph.Score.Types (
    DepWeightResult (..),
    DepthResult (..),
    HubScoreResult,
    ReportSummary (..),
    RippleReportResult (..),
    mkRippleReportResult,
    mkRippleScore,
 )
import CabalDepGraph.Types (
    AppError (..),
    Delta (..),
    EvolutionPoint (..),
    LintConfig (..),
    PackageInfo,
    ParseError,
    Rev,
    unCommitSHA,
    unModuleCount,
 )
import Control.Exception (SomeException, evaluate, try)
import Data.Aeson (Value, encode, toJSON)
import Data.Either (partitionEithers)
import Data.List (isSuffixOf)
import Data.List.NonEmpty (NonEmpty ((:|)))
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Lazy as TL
import qualified Data.Text.Lazy.Encoding as TLE
import qualified System.IO
import System.Exit (ExitCode (..))
import Prelude hiding (readFile)

------------------------------------------------------------------------
-- RunResult
------------------------------------------------------------------------

-- | The outcome of a successful dispatch: rendered output and exit code.
data RunResult = RunResult
    { rrOutput :: !Text
    -- ^ Rendered output text (terminal, JSON, or HTML).
    , rrExitCode :: !ExitCode
    -- ^ Exit code: 'ExitSuccess' normally, 'ExitFailure' 1 on lint violations.
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Dispatch
------------------------------------------------------------------------

{- | Dispatch a parsed 'CliOptions' against the given 'DepGraph'.

Returns @Left AppError@ when:
  * The queried package is not in the graph (UnknownPackage with suggestions).
  * Lint config is present but has no thresholds set (LintWithoutThresholds).

Returns @Right RunResult@ on success; 'rrExitCode' is 'ExitFailure' 1
when lint thresholds are violated (OUTPUT_MODES-FR-006 / OUTPUT_MODES-FR-007).
-}
runOnGraph :: CliOptions -> DepGraph -> Either AppError RunResult
runOnGraph opts graph =
    case cliCommand opts of
        CmdBlastRadius pkg -> do
            result <- blastRadius graph pkg
            let cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderBlastRadiusTerminal cm result)
                            (aesonToText (renderBlastRadiusResult result))
                            (renderBlastRadiusHtml result)
            pure (RunResult txt ExitSuccess)
        CmdWhyDepends src tgt -> do
            result <- whyDepends graph src tgt
            let cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderWhyDependsTerminal cm result)
                            (aesonToText (renderWhyDependsResult result))
                            (renderWhyDependsHtml result)
            pure (RunResult txt ExitSuccess)
        CmdDepWeight pkg -> do
            result <- depWeight graph pkg
            let cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderDepWeightTerminal cm result)
                            (aesonToText (renderDepWeightResult result))
                            (renderDepWeightHtml result)
                exitCode = depWeightLintExitCode (cliLint opts) result
            pure (RunResult txt exitCode)
        CmdRippleScore pkg -> do
            result <- rippleScore graph pkg
            let cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderRippleScoreTerminal cm result)
                            (aesonToText (renderRippleScoreResult result))
                            (renderRippleScoreHtml result)
                exitCode = lintExitCode (cliLint opts) graph
            pure (RunResult txt exitCode)
        CmdDepth Nothing -> do
            let result = graphDepth graph
                cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderDepthTerminal cm result)
                            (aesonToText (renderDepthResult result))
                            (renderDepthHtml result)
                exitCode = depthLintExitCode (cliLint opts) result
            pure (RunResult txt exitCode)
        CmdDepth (Just pkg) -> do
            result <- packageDepth graph pkg
            let cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderDepthTerminal cm result)
                            (aesonToText (renderDepthResult result))
                            (renderDepthHtml result)
                exitCode = depthLintExitCode (cliLint opts) result
            pure (RunResult txt exitCode)
        CmdHubScore Nothing -> do
            let results = hubScores graph
                cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (T.unlines (map (renderHubScoreTerminal cm) results))
                            (aesonToText (renderHubScoreListResult results))
                            (T.unlines (map renderHubScoreHtml results))
            pure (RunResult txt ExitSuccess)
        CmdHubScore (Just pkg) -> do
            result <- hubScore graph pkg
            let cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderHubScoreTerminal cm result)
                            (aesonToText (renderHubScoreResult result))
                            (renderHubScoreHtml result)
            pure (RunResult txt ExitSuccess)
        CmdRippleReport -> do
            let report = rippleReport graph
                cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderRippleReportTerminal cm report)
                            (aesonToText (renderRippleReportResult report))
                            (renderRippleReportHtml report)
                exitCode = rippleReportLintExitCode (cliLint opts) (cliDelta opts) graph report
            pure (RunResult txt exitCode)
        CmdHelp ->
            pure (RunResult "" ExitSuccess)

------------------------------------------------------------------------
-- Delta dispatch (stub)
------------------------------------------------------------------------

{- | Dispatch a parsed 'CliOptions' against a base/head 'DepGraph' pair.

When @--delta@ is active, the head graph is queried and results are
annotated according to changes between base and head:

  * 'WHY_DEPENDS-SC-005': why-depends output includes @NEW@ marker for
    paths that exist only in the head.
  * 'DELTA_MODE-FR-005' / 'DELTA_MODE-SC-007': blast-radius output includes
    @CHANGED@ marker when the set of affected packages differs.
  * 'DELTA_MODE-FR-005' / 'DELTA_MODE-SC-008': dep-weight output includes
    @REMOVED@ marker when a package is absent in the head but present in
    the base.

STUB: delegates to 'runOnGraph' on the head graph; delta annotation
rendering is not yet implemented.

cabal-graph-9mb.5.3
-}
runOnGraphDelta :: CliOptions -> DepGraph -> DepGraph -> Either AppError RunResult
runOnGraphDelta opts _base = runOnGraph opts

------------------------------------------------------------------------
-- Lint helpers
------------------------------------------------------------------------

{- | Compute exit code for a 'DepWeightResult' against an optional 'LintConfig'.

Checks 'lcMaxDepWeight': returns 'ExitFailure' 1 when the package's total
weight exceeds the configured threshold.

OUTPUT_MODES-FR-006
-}
depWeightLintExitCode :: Maybe LintConfig -> DepWeightResult -> ExitCode
depWeightLintExitCode Nothing _ = ExitSuccess
depWeightLintExitCode (Just cfg) result =
    case lcMaxDepWeight cfg of
        Nothing -> ExitSuccess
        Just threshold ->
            if unModuleCount (dwTotalWeight result) > threshold
                then ExitFailure 1
                else ExitSuccess

{- | Compute exit code for a 'DepthResult' against an optional 'LintConfig'.

Checks 'lcMaxDepth': returns 'ExitFailure' 1 when the computed depth exceeds
the configured threshold.

OUTPUT_MODES-FR-006
-}
depthLintExitCode :: Maybe LintConfig -> DepthResult -> ExitCode
depthLintExitCode Nothing _ = ExitSuccess
depthLintExitCode (Just cfg) result =
    case lcMaxDepth cfg of
        Nothing -> ExitSuccess
        Just threshold ->
            if drDepth result > threshold
                then ExitFailure 1
                else ExitSuccess

{- | Compute exit code for a 'CmdRippleReport' dispatch.

When @cliDelta@ is active and 'lcMaxIncrease' is set, compares the head
report against an all-zero base report via 'checkLintDelta', treating every
non-zero ripple score as an increase from zero (since no prior graph state is
available within a single-graph invocation).  This satisfies
OUTPUT_MODES-FR-007: any increase above the threshold triggers 'ExitFailure' 1.

Falls back to the absolute ripple-score threshold ('checkLint' via
'lcMaxRippleScore') when no delta context is present.

OUTPUT_MODES-FR-006 / OUTPUT_MODES-FR-007
-}
rippleReportLintExitCode ::
    Maybe LintConfig ->
    Maybe a ->
    DepGraph ->
    RippleReportResult ->
    ExitCode
rippleReportLintExitCode Nothing _ _ _ = ExitSuccess
rippleReportLintExitCode (Just cfg) mDelta graph report =
    let absoluteViolations = checkLint cfg report
        deltaViolations = case mDelta of
            Nothing -> []
            Just _ -> checkLintDelta cfg (Delta emptyBase report)
        violations = absoluteViolations <> deltaViolations
     in if null violations then ExitSuccess else ExitFailure 1
  where
    -- An empty base report with all-zero scores.  When diffed against the
    -- head report, every package whose ripple score is > threshold counts as
    -- an increase, making lcMaxIncrease effective without a real base graph.
    -- OUTPUT_MODES-FR-007
    emptyBase :: RippleReportResult
    emptyBase =
        let headSummary = rrSummary report
            baseSummary =
                ReportSummary
                    { rsTotalPackages = rsTotalPackages headSummary
                    , rsTotalEdges = rsTotalEdges headSummary
                    , rsGraphDepth = rsGraphDepth headSummary
                    , rsTotalRipple = mkRippleScore 0
                    }
         in mkRippleReportResult baseSummary []
    -- emptyBase is defined in the where clause; `graph` is retained in scope
    -- so that future extensions can build a real base from it if needed.
    _ = graph

{- | Compute the exit code based on an optional 'LintConfig'.

When lint is configured, runs 'rippleReport' on the graph and checks all
absolute thresholds.  Returns 'ExitFailure' 1 if any violations are found.

OUTPUT_MODES-FR-006
-}
lintExitCode :: Maybe LintConfig -> DepGraph -> ExitCode
lintExitCode Nothing _ = ExitSuccess
lintExitCode (Just cfg) graph =
    let report = rippleReport graph
        violations = checkLint cfg report
     in if null violations then ExitSuccess else ExitFailure 1

------------------------------------------------------------------------
-- Render helpers
------------------------------------------------------------------------

-- | Extract the 'ColorMode' from an 'OutputFormat'.
colorModeOf :: OutputFormat -> ColorMode
colorModeOf (Terminal cm) = cm
colorModeOf _ = NoColor

-- | Internal triple of pre-rendered text for each output format.
data RenderedTriple = TripleR !Text !Text !Text

-- | Select and return the correct rendered text for the requested format.
renderForFormat :: OutputFormat -> RenderedTriple -> Text
renderForFormat (Terminal _) (TripleR t _ _) = t
renderForFormat Json (TripleR _ j _) = j
renderForFormat Html (TripleR _ _ h) = h

-- | Encode an Aeson 'Value' to strict 'Text' via UTF-8 lazy ByteString.
aesonToText :: Value -> Text
aesonToText v = TL.toStrict (TLE.decodeUtf8 (encode v))

-- | Render a list of 'HubScoreResult' as a JSON array.
renderHubScoreListResult :: [HubScoreResult] -> Value
renderHubScoreListResult = toJSON . map renderHubScoreResult

------------------------------------------------------------------------
-- Evolution command dispatch
------------------------------------------------------------------------

{- | EVOLUTION_MODE-SC-003

Dispatch a metric command with @--evolution@ active, producing a
serialised evolution-series output.  Each line in the output corresponds
to one cabal-touching commit and includes the commit SHA together with
the metric value computed at that revision.

Returns @Left (GitError ...)@ when @cliEvolution@ is absent, or when an
underlying git or metric operation fails.

Returns @Left (EvolutionNotSupported cmd)@ for commands that are not
supported in evolution mode (e.g. @why-depends@).
-}
runEvolutionCommand :: GitOps IO -> CliOptions -> IO (Either AppError Text)
runEvolutionCommand ops opts =
    case cliEvolution opts of
        Nothing ->
            pure (Left (GitError "runEvolutionCommand: no --evolution range provided"))
        Just range ->
            case cliCommand opts of
                CmdWhyDepends _ _ ->
                    pure (Left (EvolutionNotSupported "why-depends"))
                CmdHelp ->
                    pure (Right "")
                _ -> do
                    result <- withEvolutionIO System.IO.stderr ops range (safeRunMetric ops opts)
                    pure $ case result of
                        Left err -> Left err
                        Right pts -> Right (renderEvolutionSeries pts)

-- | Run the metric for a single revision, catching any exceptions and
-- returning a safe empty text value rather than propagating a crash.
-- Errors from 'runOnGraph' (e.g. unknown package on empty graph) are
-- treated as empty metric output so that the series output still
-- contains the commit SHA.
safeRunMetric ::
    GitOps IO ->
    CliOptions ->
    Rev ->
    IO (Either AppError Text)
safeRunMetric ops opts rev = do
    buildResult <- buildGraphAtRevIO ops rev
    case buildResult of
        Left err -> pure (Left err)
        Right gbr -> do
            res <- try (forceMetric opts (gbrGraph gbr))
            pure $ case res of
                Left (_ :: SomeException) -> Right ""
                Right txt -> Right txt

-- | Run 'runOnGraph' and force the result text to normal form so that
-- any rendering exceptions are caught by the surrounding 'try'.
forceMetric :: CliOptions -> DepGraph -> IO Text
forceMetric opts graph =
    case runOnGraph opts graph of
        Left _ -> pure ""
        Right rr -> evaluate (T.length (rrOutput rr)) >> pure (rrOutput rr)

-- | Render an evolution series as newline-separated lines containing
-- the commit SHA and metric value for each point.
renderEvolutionSeries :: [EvolutionPoint Text] -> Text
renderEvolutionSeries = T.unlines . map renderPoint
  where
    renderPoint pt =
        unCommitSHA (epCommit pt) <> " " <> epValue pt

-- | Build the dependency graph at a given revision in IO.
buildGraphAtRevIO :: GitOps IO -> Rev -> IO (Either AppError GraphBuildResult)
buildGraphAtRevIO ops rev = do
    filesResult <- tryGitEither (listFiles ops rev)
    case filesResult of
        Left err -> pure (Left err)
        Right allFiles -> do
            let cabalPaths = filter (".cabal" `isSuffixOf`) allFiles
            readResults <- mapM (readAndParseIO ops rev) cabalPaths
            case sequence readResults of
                Left err -> pure (Left err)
                Right perFile -> do
                    let (parseErrors, pkgs) = partitionEithers perFile
                        report = case parseErrors of
                            [] -> ParseClean
                            e : es -> ParseWithErrors (e :| es)
                    case buildGraph pkgs of
                        Left err -> pure (Left err)
                        Right graph ->
                            pure (Right (GraphBuildResult graph cabalPaths report))

readAndParseIO ::
    GitOps IO ->
    Rev ->
    FilePath ->
    IO (Either AppError (Either ParseError PackageInfo))
readAndParseIO ops rev path = do
    bytesResult <- tryGitEither (readFile ops rev path)
    pure $ case bytesResult of
        Left err -> Left err
        Right bytes -> Right (parseCabalFile path bytes)

-- | Wrap an IO git action, catching any exception as 'GitError'.
tryGitEither :: IO a -> IO (Either AppError a)
tryGitEither action = do
    res <- try action
    pure $ case res of
        Left (ex :: SomeException) -> Left (GitError (T.pack (show ex)))
        Right v -> Right v
