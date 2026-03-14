module CabalDepGraph.Query.RippleReport (
    -- * Query
    rippleReport,
) where

import CabalDepGraph.Graph (DepGraph, moduleCountOf, unDepGraph)
import CabalDepGraph.Query.Depth (graphDepth)
import CabalDepGraph.Query.HubScore (hubScore)
import CabalDepGraph.Query.RippleScore (rippleScore)
import CabalDepGraph.Score.Types (
    DepthResult (..),
    HubScoreResult (..),
    ReportSummary (..),
    RippleReportResult,
    RippleReportRow (..),
    RippleScoreResult (..),
    mkRippleReportResult,
    mkRippleScore,
    unRippleScore,
 )
import CabalDepGraph.Types (PackageName, mkModuleCount)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set

{- | Build full ripple report for all packages.

RIPPLE_REPORT-FR-001 / RIPPLE_REPORT-FR-002
-}
rippleReport :: DepGraph -> RippleReportResult
rippleReport graph =
    let fwdMap = unDepGraph graph
        pkgs = Map.keys fwdMap
        rows = map (mkRow graph) pkgs
        summary = mkSummary graph fwdMap rows
     in mkRippleReportResult summary rows

{- | Build a single report row for a package.

RIPPLE_REPORT-FR-001
-}
mkRow ::
    DepGraph ->
    PackageName ->
    RippleReportRow
mkRow graph pkg =
    let rs = case rippleScore graph pkg of
            Right r -> r
            Left e -> error $ "impossible: rippleScore failed for known package: " <> show e
        hs = case hubScore graph pkg of
            Right h -> h
            Left e -> error $ "impossible: hubScore failed for known package: " <> show e
        mc = case moduleCountOf graph pkg of
            Just m -> m
            Nothing -> mkModuleCount 0
     in RippleReportRow
            { rrName = pkg
            , rrRippleScore = rsScore rs
            , rrBlastRadius = rsBlastRadiusCount rs
            , rrModules = mc
            , rrFanIn = hsFanIn hs
            , rrFanOut = hsFanOut hs
            }

{- | Build summary statistics for the report.

RIPPLE_REPORT-FR-002
-}
mkSummary ::
    DepGraph ->
    Map.Map PackageName (Set.Set PackageName) ->
    [RippleReportRow] ->
    ReportSummary
mkSummary graph fwdMap rows =
    ReportSummary
        { rsTotalPackages = Map.size fwdMap
        , rsTotalEdges = sum (map Set.size (Map.elems fwdMap))
        , rsGraphDepth = drDepth (graphDepth graph)
        , rsTotalRipple = mkRippleScore (sum (map (unRippleScore . rrRippleScore) rows))
        }
