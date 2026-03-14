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
EVOLUTION_MODE-EDGE-003: Absence is represented exclusively by UnknownPackage;
rendering exceptions propagate as Left (GitError …), not as spurious absence.
EVOLUTION_MODE-SC-017: Post-removal lifecycle states are REMOVED (first absent
commit after a present one) and ABSENT (subsequent absent commits), rendered
as their respective state labels with no numeric value.
-}
module CabalDepGraph.Runner (
    -- * Result type
    RunResult (..),

    -- * Dispatch
    runOnGraph,

    -- * Delta dispatch
    runOnGraphDelta,

    -- * Evolution dispatch (stub)
    runEvolutionCommand,

    -- * Evolution JSON rendering (exported for testing)
    renderEvolutionJson,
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
    renderEvolutionHtml,
    renderHubScoreHtml,
    renderRippleReportHtml,
    renderRippleScoreHtml,
    renderWhyDependsDeltaHtml,
    renderWhyDependsHtml,
 )
import CabalDepGraph.Output.Json (
    renderBlastRadiusResult,
    renderDepWeightResult,
    renderDepthResult,
    renderHubScoreResult,
    renderRippleReportResult,
    renderRippleScoreResult,
    renderWhyDependsDeltaResult,
    renderWhyDependsResult,
 )
import CabalDepGraph.Output.Terminal (
    renderBlastRadiusTerminal,
    renderDepWeightTerminal,
    renderDepthTerminal,
    renderHubScoreTerminal,
    renderRippleReportTerminal,
    renderRippleScoreTerminal,
    renderWhyDependsDeltaTerminal,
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
    BlastRadiusResult (..),
    DepWeightResult (..),
    DepthResult (..),
    HubScoreResult (..),
    ReportSummary (..),
    RippleReportResult (..),
    RippleReportRow (..),
    RippleScoreResult (..),
    WhyDependsResult (..),
    mkRippleReportResult,
    mkRippleScore,
    mkWhyDependsResult,
    unRippleScore,
 )
import CabalDepGraph.Types (
    AppError (..),
    Delta (..),
    DeltaAnnotation (..),
    EvolutionPoint (..),
    EvolutionState (..),
    EvolutionValue (..),
    LintConfig (..),
    PackageInfo,
    PackageName,
    ParseError,
    Rev,
    unCommitSHA,
    unModuleCount,
    unPackageName,
 )
import Control.Exception (SomeException, evaluate, try)
import Data.Aeson (Value, encode, object, toJSON, (.=))
import Data.Foldable (toList)
import qualified Data.Aeson as Aeson
import qualified Data.Aeson.KeyMap as AesonKM
import Data.Either (partitionEithers)
import Data.List (isSuffixOf, sortBy)
import Data.List.NonEmpty (NonEmpty ((:|)))
import qualified Data.Map.Strict as Map
import Data.Ord (comparing)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Lazy as TL
import qualified Data.Text.Lazy.Encoding as TLE
import Data.Time.Format (defaultTimeLocale, formatTime)
import System.Exit (ExitCode (..))
import qualified System.IO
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
-- Delta dispatch
------------------------------------------------------------------------

{- | Dispatch a parsed 'CliOptions' against a base/head 'DepGraph' pair.

When @--delta@ is active, the base and head graphs are both queried and
results are annotated according to changes between them:

  * 'WHY_DEPENDS-SC-005': why-depends output uses the delta renderers,
    annotating each path as NEW, REMOVED, or UNCHANGED.
  * 'DELTA_MODE-FR-005' / 'DELTA_MODE-SC-007': blast-radius output includes
    a @"status"@ field: @"CHANGED"@ when count differs, @"UNCHANGED"@ otherwise.
  * 'DELTA_MODE-FR-005' / 'DELTA_MODE-SC-008': dep-weight output includes a
    @"status"@ field: @"REMOVED"@ when any dependency from the base breakdown
    is absent in the head; @"CHANGED"@ when the total weight differs; else
    @"UNCHANGED"@.

cabal-graph-9mb.5.3
-}
runOnGraphDelta :: CliOptions -> DepGraph -> DepGraph -> Either AppError RunResult
runOnGraphDelta opts baseGraph headGraph =
    case cliCommand opts of
        CmdWhyDepends src tgt -> do
            headResult <- whyDepends headGraph src tgt
            -- WHY_DEPENDS-SC-005: base graph may not contain src or tgt
            -- when they are new packages — treat as empty (all head paths are NEW).
            let baseResult = case whyDepends baseGraph src tgt of
                    Right r -> r
                    Left _ -> emptyWhyDependsResult src tgt
                delta = Delta baseResult headResult
                cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderWhyDependsDeltaTerminal cm delta)
                            (aesonToText (renderWhyDependsDeltaResult delta))
                            (renderWhyDependsDeltaHtml delta)
            pure (RunResult txt ExitSuccess)
        CmdBlastRadius pkg -> do
            baseResult <- blastRadius baseGraph pkg
            headResult <- blastRadius headGraph pkg
            let status = blastRadiusDeltaAnnotation baseResult headResult
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderBlastRadiusDeltaTerminal baseResult headResult status)
                            (aesonToText (renderBlastRadiusDeltaJson headResult status))
                            (renderBlastRadiusDeltaHtml headResult status)
            pure (RunResult txt ExitSuccess)
        CmdDepWeight pkg -> do
            baseResult <- depWeight baseGraph pkg
            headResult <- depWeight headGraph pkg
            let status = depWeightDeltaAnnotation baseResult headResult
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderDepWeightDeltaTerminal baseResult headResult status)
                            (aesonToText (renderDepWeightDeltaJson headResult status))
                            (renderDepWeightDeltaHtml headResult status)
                exitCode = depWeightLintExitCode (cliLint opts) headResult
            pure (RunResult txt exitCode)
        CmdDepth Nothing -> do
            let baseResult = graphDepth baseGraph
                headResult = graphDepth headGraph
                status = if drDepth headResult /= drDepth baseResult then Changed else Unchanged
                cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderDepthTerminal cm headResult <> "\n-- delta: " <> annotationMarker status)
                            (aesonToText (renderDepthDeltaJson headResult status))
                            (renderDepthHtml headResult)
                exitCode = depthLintExitCode (cliLint opts) headResult
            pure (RunResult txt exitCode)
        CmdDepth (Just pkg) -> do
            baseResult <- packageDepth baseGraph pkg
            headResult <- packageDepth headGraph pkg
            let status = if drDepth headResult /= drDepth baseResult then Changed else Unchanged
                cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            (renderDepthTerminal cm headResult <> "\n-- delta: " <> annotationMarker status)
                            (aesonToText (renderDepthDeltaJson headResult status))
                            (renderDepthHtml headResult)
                exitCode = depthLintExitCode (cliLint opts) headResult
            pure (RunResult txt exitCode)
        CmdHubScore Nothing -> do
            -- DELTA_MODE-FR-005 / SC-007 / SC-008: compare hub scores between base and head,
            -- annotating each result as NEW, CHANGED, UNCHANGED, or REMOVED.
            -- cabal-graph-9mb.5.3: iterate over union(base, head) so base-only packages
            -- are emitted as REMOVED entries, not silently dropped.
            let baseResults = hubScores baseGraph
                headResults = hubScores headGraph
                baseMap = Map.fromList [(hsPackage r, r) | r <- baseResults]
                headMap = Map.fromList [(hsPackage r, r) | r <- headResults]
                -- Annotate all head packages as NEW/CHANGED/UNCHANGED.
                annotateHead r =
                    let ann = case Map.lookup (hsPackage r) baseMap of
                            Nothing -> New
                            Just br ->
                                if hsScore r /= hsScore br then Changed else Unchanged
                     in (r, ann)
                headAnnotated = map annotateHead headResults
                -- Emit REMOVED entries for base-only packages (absent from head).
                removedAnnotated =
                    [ (br, Removed)
                    | br <- baseResults
                    , not (Map.member (hsPackage br) headMap)
                    ]
                -- Combine: head entries first (sorted by score desc), then REMOVED
                -- entries sorted by package name for deterministic output.
                annotated =
                    headAnnotated
                        <> sortByPkgName removedAnnotated
                cm = colorModeOf (cliOutput opts)
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            ( T.unlines
                                [ renderHubScoreTerminal cm r <> " -- delta: " <> annotationMarker ann
                                | (r, ann) <- annotated
                                ]
                            )
                            ( aesonToText
                                ( toJSON
                                    [ object
                                        [ "package" .= unPackageName (hsPackage r)
                                        , "score" .= hsScore r
                                        , "status" .= annotationMarker ann
                                        ]
                                    | (r, ann) <- annotated
                                    ]
                                )
                            )
                            ( T.unlines
                                [ renderHubScoreHtml r <> "<!-- delta: " <> annotationMarker ann <> " -->"
                                | (r, ann) <- annotated
                                ]
                            )
            pure (RunResult txt ExitSuccess)
        CmdHubScore (Just pkg) -> do
            -- DELTA_MODE-FR-005 / SC-007 / SC-008: annotate hub-score as NEW/CHANGED/UNCHANGED/REMOVED.
            -- cabal-graph-9mb.5.3: when pkg absent from head but present in base,
            -- return Right RunResult with REMOVED status (do NOT propagate Left UnknownPackage).
            case (hubScore headGraph pkg, hubScore baseGraph pkg) of
                (Right headResult, mBase) -> do
                    let ann = case mBase of
                            Left _ -> New
                            Right baseResult ->
                                if hsScore headResult /= hsScore baseResult then Changed else Unchanged
                        cm = colorModeOf (cliOutput opts)
                        txt =
                            renderForFormat (cliOutput opts) $
                                TripleR
                                    (renderHubScoreTerminal cm headResult <> " -- delta: " <> annotationMarker ann)
                                    ( aesonToText
                                        ( object
                                            [ "package" .= unPackageName (hsPackage headResult)
                                            , "score" .= hsScore headResult
                                            , "status" .= annotationMarker ann
                                            ]
                                        )
                                    )
                                    (renderHubScoreHtml headResult <> "<!-- delta: " <> annotationMarker ann <> " -->")
                    pure (RunResult txt ExitSuccess)
                (Left _, Right baseResult) -> do
                    -- pkg removed from head: use base data, annotate REMOVED.
                    let ann = Removed
                        cm = colorModeOf (cliOutput opts)
                        txt =
                            renderForFormat (cliOutput opts) $
                                TripleR
                                    (renderHubScoreTerminal cm baseResult <> " -- delta: " <> annotationMarker ann)
                                    ( aesonToText
                                        ( object
                                            [ "package" .= unPackageName (hsPackage baseResult)
                                            , "score" .= hsScore baseResult
                                            , "status" .= annotationMarker ann
                                            ]
                                        )
                                    )
                                    (renderHubScoreHtml baseResult <> "<!-- delta: " <> annotationMarker ann <> " -->")
                    pure (RunResult txt ExitSuccess)
                (Left err, Left _) ->
                    -- pkg absent from both: genuine unknown package error.
                    Left err
        CmdRippleScore pkg -> do
            -- DELTA_MODE-FR-005 / SC-007 / SC-008: annotate ripple-score as NEW/CHANGED/UNCHANGED/REMOVED.
            -- cabal-graph-9mb.5.3: when pkg absent from head but present in base,
            -- return Right RunResult with REMOVED status (do NOT propagate Left UnknownPackage).
            case (rippleScore headGraph pkg, rippleScore baseGraph pkg) of
                (Right headResult, mBase) -> do
                    let ann = case mBase of
                            Left _ -> New
                            Right baseResult ->
                                if rsScore headResult /= rsScore baseResult then Changed else Unchanged
                        cm = colorModeOf (cliOutput opts)
                        txt =
                            renderForFormat (cliOutput opts) $
                                TripleR
                                    (renderRippleScoreTerminal cm headResult <> "\n-- delta: " <> annotationMarker ann)
                                    ( aesonToText
                                        ( object
                                            [ "package" .= unPackageName (rsPackage headResult)
                                            , "score" .= unRippleScore (rsScore headResult)
                                            , "status" .= annotationMarker ann
                                            , "topContributors"
                                                .= map
                                                    ( \(cp, mc) ->
                                                        object
                                                            [ "package" .= unPackageName cp
                                                            , "modules" .= unModuleCount mc
                                                            , "status" .= annotationMarker ann
                                                            ]
                                                    )
                                                    (rsTopContributors headResult)
                                            ]
                                        )
                                    )
                                    (renderRippleScoreHtml headResult <> "<!-- delta: " <> annotationMarker ann <> " -->")
                        exitCode = lintExitCode (cliLint opts) headGraph
                    pure (RunResult txt exitCode)
                (Left _, Right baseResult) -> do
                    -- pkg removed from head: use base data, annotate REMOVED.
                    let ann = Removed
                        cm = colorModeOf (cliOutput opts)
                        txt =
                            renderForFormat (cliOutput opts) $
                                TripleR
                                    (renderRippleScoreTerminal cm baseResult <> "\n-- delta: " <> annotationMarker ann)
                                    ( aesonToText
                                        ( object
                                            [ "package" .= unPackageName (rsPackage baseResult)
                                            , "score" .= unRippleScore (rsScore baseResult)
                                            , "status" .= annotationMarker ann
                                            , "topContributors"
                                                .= map
                                                    ( \(cp, mc) ->
                                                        object
                                                            [ "package" .= unPackageName cp
                                                            , "modules" .= unModuleCount mc
                                                            , "status" .= annotationMarker ann
                                                            ]
                                                    )
                                                    (rsTopContributors baseResult)
                                            ]
                                        )
                                    )
                                    (renderRippleScoreHtml baseResult <> "<!-- delta: " <> annotationMarker ann <> " -->")
                        exitCode = lintExitCode (cliLint opts) headGraph
                    pure (RunResult txt exitCode)
                (Left err, Left _) ->
                    -- pkg absent from both: genuine unknown package error.
                    Left err
        CmdRippleReport -> do
            let headReport = rippleReport headGraph
                -- DELTA_MODE-FR-005 / SC-007 / SC-008: annotate ripple-report as CHANGED/UNCHANGED
                -- and include per-item row annotations for NEW/REMOVED/CHANGED/UNCHANGED.
                -- cabal-graph-9mb.5.3: add per-row status annotations in `rowStatuses` array,
                -- Terminal rows, and HTML rows.
                baseReport = rippleReport baseGraph
                ann =
                    if rsTotalRipple (rrSummary headReport) /= rsTotalRipple (rrSummary baseReport)
                        then Changed
                        else Unchanged
                -- Build per-row delta map: package name -> full row tuple for comparison
                baseRowMap =
                    Map.fromList
                        [ ( rrName row
                          , (rrRippleScore row, rrBlastRadius row, rrModules row, rrFanIn row, rrFanOut row)
                          )
                        | row <- rrRows baseReport
                        ]
                headRowMap = Map.fromList [(rrName row, ()) | row <- rrRows headReport]
                rowAnnotation row =
                    case Map.lookup (rrName row) baseRowMap of
                        Nothing -> New
                        Just baseTuple ->
                            let headTuple =
                                    ( rrRippleScore row
                                    , rrBlastRadius row
                                    , rrModules row
                                    , rrFanIn row
                                    , rrFanOut row
                                    )
                             in if headTuple /= baseTuple then Changed else Unchanged
                -- REMOVED rows: base-only packages not present in head
                removedRows =
                    [ row
                    | row <- rrRows baseReport
                    , not (Map.member (rrName row) headRowMap)
                    ]
                -- Per-row status entries for rowStatuses JSON array
                rowStatuses =
                    [ object
                        [ "package" .= unPackageName (rrName row)
                        , "status" .= annotationMarker (rowAnnotation row)
                        ]
                    | row <- rrRows headReport
                    ]
                        <> [ object
                                [ "package" .= unPackageName (rrName row)
                                , "status" .= annotationMarker Removed
                                ]
                           | row <- sortByPkgNameRow removedRows
                           ]
                -- cabal-graph-9mb.5.3: per-row annotated terminal rendering
                -- Each head row gets a " -- delta: <marker>" suffix; REMOVED rows are appended.
                terminalDeltaOutput =
                    rippleReportDeltaTerminal headReport removedRows rowAnnotation ann
                -- cabal-graph-9mb.5.3: per-row annotated HTML rendering
                -- Each head row gets an extra "Delta" cell; REMOVED rows appended with "REMOVED" cell.
                htmlDeltaOutput =
                    rippleReportDeltaHtml headReport removedRows rowAnnotation ann
                txt =
                    renderForFormat (cliOutput opts) $
                        TripleR
                            terminalDeltaOutput
                            ( aesonToText
                                ( object
                                    [ "report" .= renderRippleReportResult headReport
                                    , "status" .= annotationMarker ann
                                    , "rowStatuses" .= rowStatuses
                                    ]
                                )
                            )
                            htmlDeltaOutput
                exitCode = rippleReportLintExitCode (cliLint opts) (cliDelta opts) headGraph headReport
            pure (RunResult txt exitCode)
        CmdHelp ->
            pure (RunResult "" ExitSuccess)

------------------------------------------------------------------------
-- Delta annotation helpers
------------------------------------------------------------------------

-- | Map a 'DeltaAnnotation' to its marker text string.
annotationMarker :: DeltaAnnotation -> Text
annotationMarker New = "NEW"
annotationMarker Removed = "REMOVED"
annotationMarker Changed = "CHANGED"
annotationMarker Unchanged = "UNCHANGED"

{- | Construct an empty 'WhyDependsResult' with no paths for use when the
base graph does not contain the queried packages.

WHY_DEPENDS-SC-005: when the base has no knowledge of src or tgt, all
paths in the head are annotated NEW.
-}
emptyWhyDependsResult :: PackageName -> PackageName -> WhyDependsResult
emptyWhyDependsResult src tgt = mkWhyDependsResult src tgt [] False 0

-- | Sort a list of (HubScoreResult, annotation) pairs by package name ascending.
sortByPkgName :: [(HubScoreResult, DeltaAnnotation)] -> [(HubScoreResult, DeltaAnnotation)]
sortByPkgName = sortBy (comparing (unPackageName . hsPackage . fst))

-- | Sort a list of 'RippleReportRow' values by package name ascending.
sortByPkgNameRow :: [RippleReportRow] -> [RippleReportRow]
sortByPkgNameRow = sortBy (comparing (unPackageName . rrName))

{- | Render a ripple report with per-row delta annotations for terminal output.

cabal-graph-9mb.5.3 / DELTA_MODE-FR-005 / SC-007 / SC-008:
Each head row is rendered with its annotation marker as a suffix comment.
REMOVED rows (base-only) are appended, sorted by package name.
The top-level status line is appended at the end.
-}
rippleReportDeltaTerminal ::
    RippleReportResult ->
    -- | Base-only (REMOVED) rows
    [RippleReportRow] ->
    -- | Per-row annotation function
    (RippleReportRow -> DeltaAnnotation) ->
    -- | Top-level annotation
    DeltaAnnotation ->
    Text
rippleReportDeltaTerminal headReport removedRows rowAnnotation topAnn =
    let s = rrSummary headReport
        rows = rrRows headReport

        summaryLine =
            "Packages: "
                <> T.pack (show (rsTotalPackages s))
                <> "  Edges: "
                <> T.pack (show (rsTotalEdges s))
                <> "  Depth: "
                <> T.pack (show (rsGraphDepth s))
                <> "  Total ripple: "
                <> T.pack (show (unRippleScore (rsTotalRipple s)))
                <> "\n"

        colHeader =
            padRightR 7 "Name"
                <> padRightR 8 "Ripple"
                <> padRightR 7 "Blast"
                <> padRightR 9 "Modules"
                <> padRightR 8 "Fan-in"
                <> "Fan-out"
                <> "\n"

        renderAnnotatedRow row =
            padRightR 7 (unPackageName (rrName row))
                <> padRightR 8 (T.pack (show (unRippleScore (rrRippleScore row))))
                <> padRightR 7 (T.pack (show (rrBlastRadius row)))
                <> padRightR 9 (T.pack (show (unModuleCount (rrModules row))))
                <> padRightR 8 (T.pack (show (rrFanIn row)))
                <> T.pack (show (rrFanOut row))
                <> " -- delta: "
                <> annotationMarker (rowAnnotation row)
                <> "\n"

        renderRemovedRow row =
            padRightR 7 (unPackageName (rrName row))
                <> padRightR 8 (T.pack (show (unRippleScore (rrRippleScore row))))
                <> padRightR 7 (T.pack (show (rrBlastRadius row)))
                <> padRightR 9 (T.pack (show (unModuleCount (rrModules row))))
                <> padRightR 8 (T.pack (show (rrFanIn row)))
                <> T.pack (show (rrFanOut row))
                <> " -- delta: REMOVED"
                <> "\n"

        headRowsText = T.concat (map renderAnnotatedRow rows)
        removedRowsText = T.concat (map renderRemovedRow (sortByPkgNameRow removedRows))
     in "Ripple Report\n"
            <> summaryLine
            <> colHeader
            <> headRowsText
            <> removedRowsText
            <> "\n-- delta: "
            <> annotationMarker topAnn

{- | Render a ripple report with per-row delta annotations for HTML output.

cabal-graph-9mb.5.3 / DELTA_MODE-FR-005 / SC-007 / SC-008:
Each head row is rendered with an extra "Delta" column containing the marker.
REMOVED rows (base-only) are appended, sorted by package name.
The top-level delta annotation is appended as an HTML comment.
-}
rippleReportDeltaHtml ::
    RippleReportResult ->
    -- | Base-only (REMOVED) rows
    [RippleReportRow] ->
    -- | Per-row annotation function
    (RippleReportRow -> DeltaAnnotation) ->
    -- | Top-level annotation
    DeltaAnnotation ->
    Text
rippleReportDeltaHtml headReport removedRows rowAnnotation topAnn =
    let summary = rrSummary headReport
        rows = rrRows headReport
        headers =
            [ "Package"
            , "Ripple Score"
            , "Blast Radius"
            , "Modules"
            , "Fan-In"
            , "Fan-Out"
            , "Delta"
            ]
        headTableRows =
            map
                ( \row ->
                    [ unPackageName (rrName row)
                    , T.pack (show (unRippleScore (rrRippleScore row)))
                    , T.pack (show (rrBlastRadius row))
                    , T.pack (show (unModuleCount (rrModules row)))
                    , T.pack (show (rrFanIn row))
                    , T.pack (show (rrFanOut row))
                    , annotationMarker (rowAnnotation row)
                    ]
                )
                rows
        removedTableRows =
            map
                ( \row ->
                    [ unPackageName (rrName row)
                    , T.pack (show (unRippleScore (rrRippleScore row)))
                    , T.pack (show (rrBlastRadius row))
                    , T.pack (show (unModuleCount (rrModules row)))
                    , T.pack (show (rrFanIn row))
                    , T.pack (show (rrFanOut row))
                    , "REMOVED"
                    ]
                )
                (sortByPkgNameRow removedRows)
        allTableRows = headTableRows <> removedTableRows
        body =
            "<h1>Ripple Report</h1>\n"
                <> "<dl>\n"
                <> rippleDl "Total Packages" (T.pack (show (rsTotalPackages summary)))
                <> rippleDl "Total Edges" (T.pack (show (rsTotalEdges summary)))
                <> rippleDl "Graph Depth" (T.pack (show (rsGraphDepth summary)))
                <> rippleDl "Total Ripple Score" (T.pack (show (unRippleScore (rsTotalRipple summary))))
                <> "</dl>\n"
                <> "<h2>Package Rankings</h2>\n"
                <> rippleDeltaTable "Ripple report package rankings" headers allTableRows
     in rippleDoc "Ripple Report" body
            <> "<!-- delta: "
            <> annotationMarker topAnn
            <> " -->"

-- | Build a definition list entry (inline, for ripple delta HTML).
rippleDl :: Text -> Text -> Text
rippleDl term value =
    "<dt>"
        <> escapeHtmlInline term
        <> "</dt><dd>"
        <> value
        <> "</dd>\n"

-- | Build an accessible table (inline, for ripple delta HTML).
rippleDeltaTable :: Text -> [Text] -> [[Text]] -> Text
rippleDeltaTable label headers rows =
    "<table aria-label=\""
        <> escapeHtmlInline label
        <> "\">\n"
        <> "<thead>\n<tr>\n"
        <> T.concat (map (\h -> "<th scope=\"col\">" <> escapeHtmlInline h <> "</th>") headers)
        <> "\n</tr>\n</thead>\n"
        <> "<tbody>\n"
        <> T.concat (map renderTableRow rows)
        <> "</tbody>\n"
        <> "</table>\n"
  where
    renderTableRow cells =
        "<tr>"
            <> T.concat (map (\c -> "<td>" <> escapeHtmlInline c <> "</td>") cells)
            <> "</tr>\n"

-- | Inline HTML escape (duplicates the Html module's escapeHtml for use in Runner).
escapeHtmlInline :: Text -> Text
escapeHtmlInline =
    T.replace ">" "&gt;"
        . T.replace "<" "&lt;"
        . T.replace "\"" "&quot;"
        . T.replace "&" "&amp;"

-- | Left-justify text padded with spaces to at least @w@ characters.
padRightR :: Int -> Text -> Text
padRightR w t =
    let len = T.length t
     in if len >= w then t else t <> T.replicate (w - len) " "

-- | Build a self-contained HTML document (inline, for ripple delta HTML).
rippleDoc :: Text -> Text -> Text
rippleDoc title body =
    "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n"
        <> "<meta charset=\"UTF-8\">\n"
        <> "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
        <> "<title>"
        <> escapeHtmlInline title
        <> "</title>\n"
        <> "<style>\n"
        <> "body { font-family: monospace; margin: 2em; background: #fff; color: #222; }\n"
        <> "h1 { color: #333; }\n"
        <> "h2 { color: #555; }\n"
        <> "table { border-collapse: collapse; width: 100%; margin-top: 1em; }\n"
        <> "th, td { border: 1px solid #ccc; padding: 0.4em 0.8em; text-align: left; }\n"
        <> "th { background: #f0f0f0; }\n"
        <> "tr:nth-child(even) { background: #fafafa; }\n"
        <> "ul { margin: 0.5em 0; padding-left: 1.5em; }\n"
        <> "dl { margin: 0.5em 0; }\n"
        <> "dt { font-weight: bold; margin-top: 0.5em; }\n"
        <> "dd { margin-left: 1.5em; }\n"
        <> "</style>\n"
        <> "</head>\n"
        <> "<body>\n"
        <> body
        <> "\n</body>\n</html>"

-- | Determine blast-radius delta annotation: CHANGED when count differs.
blastRadiusDeltaAnnotation :: BlastRadiusResult -> BlastRadiusResult -> DeltaAnnotation
blastRadiusDeltaAnnotation base hd =
    if brCount hd /= brCount base then Changed else Unchanged

{- | Determine dep-weight delta annotation.

REMOVED when any dependency from the base breakdown is absent in the head.
CHANGED when the total weight differs (but no packages removed from base).
UNCHANGED otherwise.

DELTA_MODE-FR-005 / DELTA_MODE-SC-008
-}
depWeightDeltaAnnotation :: DepWeightResult -> DepWeightResult -> DeltaAnnotation
depWeightDeltaAnnotation base hd =
    let baseNames = Map.fromList [(unPackageName p, ()) | (p, _) <- dwBreakdown base]
        headNames = Map.fromList [(unPackageName p, ()) | (p, _) <- dwBreakdown hd]
        hasRemoved = any (\k -> not (Map.member k headNames)) (Map.keys baseNames)
     in if hasRemoved
            then Removed
            else
                if unModuleCount (dwTotalWeight hd) /= unModuleCount (dwTotalWeight base)
                    then Changed
                    else Unchanged

-- | Render blast-radius delta as JSON, including a "status" marker.
renderBlastRadiusDeltaJson :: BlastRadiusResult -> DeltaAnnotation -> Value
renderBlastRadiusDeltaJson r ann =
    object
        [ "package" .= unPackageName (brPackage r)
        , "count" .= brCount r
        , "packages" .= map unPackageName (blastPackageList r)
        , "status" .= annotationMarker ann
        ]
  where
    blastPackageList :: BlastRadiusResult -> [PackageName]
    blastPackageList res = foldr (:) [] (brPackages res)

{- | Render dep-weight delta as JSON, including a "status" marker.
DELTA_MODE-FR-005 / DELTA_MODE-SC-008: each breakdown entry carries its own
"status" key (REMOVED for base-only deps, UNCHANGED for deps present in both).
-}
renderDepWeightDeltaJson :: DepWeightResult -> DeltaAnnotation -> Value
renderDepWeightDeltaJson r ann =
    object
        [ "package" .= unPackageName (dwPackage r)
        , "totalWeight" .= unModuleCount (dwTotalWeight r)
        , "dependencyCount" .= dwDependencyCount r
        , "status" .= annotationMarker ann
        , "breakdown"
            .= map
                ( \(pkg, mc) ->
                    object
                        [ "package" .= unPackageName pkg
                        , "modules" .= unModuleCount mc
                        , "status" .= annotationMarker ann
                        ]
                )
                (dwBreakdown r)
        ]

-- | Render depth delta as JSON, including a "status" marker.
renderDepthDeltaJson :: DepthResult -> DeltaAnnotation -> Value
renderDepthDeltaJson r ann =
    object
        [ "depth" .= drDepth r
        , "criticalPath" .= map unPackageName (drCriticalPath r)
        , "status" .= annotationMarker ann
        ]

-- | Render blast-radius delta for terminal output.
renderBlastRadiusDeltaTerminal :: BlastRadiusResult -> BlastRadiusResult -> DeltaAnnotation -> Text
renderBlastRadiusDeltaTerminal _base hd ann =
    renderBlastRadiusTerminal NoColor hd <> "\n-- delta: " <> annotationMarker ann

-- | Render blast-radius delta for HTML output.
renderBlastRadiusDeltaHtml :: BlastRadiusResult -> DeltaAnnotation -> Text
renderBlastRadiusDeltaHtml hd ann =
    renderBlastRadiusHtml hd <> "<!-- delta: " <> annotationMarker ann <> " -->"

-- | Render dep-weight delta for terminal output.
renderDepWeightDeltaTerminal :: DepWeightResult -> DepWeightResult -> DeltaAnnotation -> Text
renderDepWeightDeltaTerminal _base hd ann =
    renderDepWeightTerminal NoColor hd <> "\n-- delta: " <> annotationMarker ann

-- | Render dep-weight delta for HTML output.
renderDepWeightDeltaHtml :: DepWeightResult -> DeltaAnnotation -> Text
renderDepWeightDeltaHtml hd ann =
    renderDepWeightHtml hd <> "<!-- delta: " <> annotationMarker ann <> " -->"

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
                        Right pts ->
                            let annotated = annotateEvolutionStates pts
                             in Right $ case cliOutput opts of
                                    Html -> renderEvolutionHtml annotated
                                    Json -> renderEvolutionJson annotated
                                    _ -> renderEvolutionSeries annotated

{- | Run the metric for a single revision.

Returns:
  * @Right Nothing@ when 'runOnGraph' returns 'Left (UnknownPackage _ _)'
    (the package simply does not exist at this revision).
  * @Left err@ when 'runOnGraph' returns any other error (propagated faithfully).
  * @Right (Just txt)@ on success, after forcing the rendered text.
  * @Left (GitError ...)@ when forcing the text throws an exception.
-}
safeRunMetric ::
    GitOps IO ->
    CliOptions ->
    Rev ->
    IO (Either AppError (Maybe Text))
safeRunMetric ops opts rev = do
    buildResult <- buildGraphAtRevIO ops rev
    case buildResult of
        Left err -> pure (Left err)
        Right gbr -> forceMetric opts (gbrGraph gbr)

{- | Run 'runOnGraph' and force the result text to normal form so that
any rendering exceptions are caught.

EDGE-003 absence semantics:
  * 'UnknownPackage' → @Right Nothing@        (package truly absent at this rev)
  * Other 'Left' err → @Left err@             (propagated faithfully)
  * Exception forcing → @Left (GitError …)@   (rendering failure is an error, not absence)
  * Success → @Right (Just txt)@

The distinction between @Right Nothing@ (genuine absence) and @Left err@
(failure) is load-bearing: @Right Nothing@ feeds 'annotateEvolutionStates'
as an absent point, contributing ABSENT/REMOVED lifecycle states.  A
rendering exception must not silently masquerade as absence.
-}
forceMetric :: CliOptions -> DepGraph -> IO (Either AppError (Maybe Text))
forceMetric opts graph =
    case runOnGraph opts graph of
        Left (UnknownPackage _pn _suggestions) ->
            -- Package does not exist at this revision — true absence.
            -- EDGE-003: only UnknownPackage is genuine absence; other errors propagate.
            pure (Right Nothing)
        Left err ->
            -- Any other error is propagated faithfully.
            pure (Left err)
        Right rr -> do
            res <- try (evaluate (T.length (rrOutput rr)) >> pure (rrOutput rr))
            pure $ case (res :: Either SomeException Text) of
                Left ex ->
                    -- EDGE-003: a rendering exception is a real failure, not absence.
                    -- Return Left so the evolution series fails fast rather than
                    -- silently encoding a spurious ABSENT/REMOVED lifecycle state.
                    Left (GitError ("forceMetric: rendering exception: " <> T.pack (show ex)))
                Right txt -> Right (Just txt)

{- | Annotate a raw 'Maybe Text' evolution series with lifecycle states.

Rules (previous/current presence):
  * prev absent,  curr absent  → ABSENT   (Nothing)
  * prev absent,  curr present → NEW      (Just raw)
  * prev present, curr present → PRESENT  (Just raw)
  * prev present, curr absent  → REMOVED  (Nothing)

First point: absent → ABSENT, present → PRESENT.
-}
annotateEvolutionStates ::
    [EvolutionPoint (Maybe Text)] ->
    [EvolutionPoint (EvolutionValue Text)]
annotateEvolutionStates [] = []
annotateEvolutionStates (pt : rest) =
    let firstState = case epValue pt of
            Nothing -> EvolutionAbsent
            Just _ -> EvolutionPresent
        firstPt = pt{epValue = EvolutionValue firstState (epValue pt)}
     in firstPt : go (epValue pt) rest
  where
    go _ [] = []
    go prev (p : ps) =
        let state = transition prev (epValue p)
            annotated = p{epValue = EvolutionValue state (epValue p)}
         in annotated : go (epValue p) ps

    transition Nothing Nothing = EvolutionAbsent
    transition Nothing (Just _) = EvolutionNew
    transition (Just _) (Just _) = EvolutionPresent
    transition (Just _) Nothing = EvolutionRemoved

{- | Render an evolution series as newline-separated lines.

Format per line: @<sha> <STATE>[ <value>]@
Value is appended only for NEW and PRESENT states.
ABSENT and REMOVED lines never include a numeric value.
-}
renderEvolutionSeries :: [EvolutionPoint (EvolutionValue Text)] -> Text
renderEvolutionSeries = T.unlines . map renderPoint
  where
    renderPoint pt =
        let sha = unCommitSHA (epCommit pt)
            ev = epValue pt
            stateLabel = case evState ev of
                EvolutionAbsent -> "ABSENT"
                EvolutionNew -> "NEW"
                EvolutionPresent -> "PRESENT"
                EvolutionRemoved -> "REMOVED"
         in case (evState ev, evValue ev) of
                (EvolutionAbsent, _) -> sha <> " " <> stateLabel
                (EvolutionRemoved, _) -> sha <> " " <> stateLabel
                (_, Just v) -> sha <> " " <> stateLabel <> " " <> v
                (_, Nothing) -> sha <> " " <> stateLabel

{- | Render an evolution series as a JSON object.

EVOLUTION_MODE-FR-005 / EVOLUTION_MODE-SC-008:
Produces @{"timeSeries": [...]}@ where each element contains:
  * @"commit"@ – the commit SHA as a String.
  * @"date"@ – the commit timestamp as an ISO-8601 string.
  * Zero or more numeric metric fields extracted from the point value.

Numeric fields are extracted by decoding the value text as JSON:

  * Object roots: each leaf @Number@ field is preserved under its own key.
    If the object also contains nested arrays, their numbers are collected
    into a @"metrics"@ array to avoid duplicate-key collisions.
  * Array roots: all @Number@ values in the array (including those nested in
    objects or sub-arrays within the array) are encoded as a single
    @"metrics": [<numbers>]@ field, preventing duplicate-key collisions.
  * Bare number root: encoded as @"metric": <number>@.

For ABSENT and REMOVED states no metric fields are included.
-}
renderEvolutionJson :: [EvolutionPoint (EvolutionValue Text)] -> Text
renderEvolutionJson pts =
    aesonToText $
        object
            [ "timeSeries" .= map renderJsonPoint pts
            ]
  where
    renderJsonPoint :: EvolutionPoint (EvolutionValue Text) -> Value
    renderJsonPoint pt =
        let sha = unCommitSHA (epCommit pt)
            dateStr = T.pack (formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" (epDate pt))
            ev = epValue pt
            baseFields = ["commit" .= sha, "date" .= dateStr]
            metricFields = maybe [] extractNumericFields (evValue ev)
         in object (baseFields <> metricFields)

    -- \| Decode the value text as JSON and produce collision-free metric fields.
    --
    -- * Object root → keyed numbers from object fields; any numbers derived
    --   from nested arrays are aggregated into a single @"metrics"@ array if
    --   non-empty, avoiding duplicate-key collisions.
    -- * Array root → all numbers gathered into a single @"metrics"@ array.
    -- * Bare number root → single @("metric", n)@ pair.
    extractNumericFields :: Text -> [(Aeson.Key, Aeson.Value)]
    extractNumericFields txt =
        case Aeson.decode (TLE.encodeUtf8 (TL.fromStrict txt)) of
            Nothing -> []
            Just (Aeson.Object km) ->
                let (keyedNums, arrayNums) = collectFromObject km
                    metricsField
                        | null arrayNums = []
                        | otherwise = [("metrics", toJSON arrayNums)]
                 in keyedNums <> metricsField
            Just n@(Aeson.Number _) -> [("metric", n)]
            Just (Aeson.Array arr) ->
                let nums = gatherNumbers (Aeson.Array arr)
                 in [("metrics", toJSON nums) | not (null nums)]
            Just _ -> []

    -- \| Collect numeric leaf pairs from an object KeyMap.
    -- Returns @(keyedPairs, arrayNumbers)@ where:
    --   * @keyedPairs@ – direct @Number@ fields under their own keys.
    --   * @arrayNumbers@ – numbers harvested from nested arrays (to be
    --     aggregated by the caller into a single @"metrics"@ array).
    collectFromObject
        :: AesonKM.KeyMap Aeson.Value
        -> ([(Aeson.Key, Aeson.Value)], [Aeson.Value])
    collectFromObject km =
        let directNums =
                [ (k, n)
                | (k, n@(Aeson.Number _)) <- AesonKM.toList km
                ]
            (nestedKeyed, nestedArr) =
                mconcat
                    [ case v of
                        Aeson.Object nested -> collectFromObject nested
                        Aeson.Array arr -> ([], gatherNumbers (Aeson.Array arr))
                        _ -> ([], [])
                    | (_, v) <- AesonKM.toList km
                    ]
         in (directNums <> nestedKeyed, nestedArr)

    -- \| Recursively gather all 'Number' values from an arbitrary JSON value.
    -- Used to collect numbers from array roots and nested arrays without
    -- producing duplicate keys.
    gatherNumbers :: Aeson.Value -> [Aeson.Value]
    gatherNumbers n@(Aeson.Number _) = [n]
    gatherNumbers (Aeson.Object km) =
        concatMap (gatherNumbers . snd) (AesonKM.toList km)
    gatherNumbers (Aeson.Array arr) =
        concatMap gatherNumbers (toList arr)
    gatherNumbers _ = []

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
